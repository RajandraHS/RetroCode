unit RC.Editor.Document;
{ IDocument implemented on top of SynEdit.  One document == one SynEdit.
  Nothing outside the editor module ever sees this class. }
{$mode objfpc}{$H+}
{$WARN 5079 OFF}  // SynEditWrappedView is flagged 'experimental' by the Lazarus team; it is what the IDE itself uses for word wrap.

interface

uses
  SysUtils, Classes, Graphics, Controls, LCLType, Forms,
  SynEdit, SynEditTypes, SynEditPointClasses, SynGutterBase, SynEditKeyCmds, SynEditHighlighter, SynEditMarkupHighAll,
  SynEditWrappedView, SynPluginMultiCaret, SynGutterLineNumber, SynGutterCodeFolding,
  RC.Core.Types, RC.Core.Interfaces, RC.Text.Codec,
  RC.UI.Util, RC.Editor.Languages, RC.UI.Schemes;

type
  { Shares one highlighter instance per language between all documents. }
  THighlighterCache = class
  private
    FOwner: TComponent;
    FItems: TStringList;   { languageId -> TSynCustomHighlighter }
    FScheme: TEditorScheme;
  public
    constructor Create;
    destructor Destroy; override;
    function Get(const LanguageId: string): TSynCustomHighlighter;
    procedure SetScheme(const S: TEditorScheme);
    property Scheme: TEditorScheme read FScheme;
  end;

  TSynDocument = class(TInterfacedObject, IDocument)
  private
    FId: string;
    FFilePath: string;
    FUntitledNo: Integer;
    FEditor: TSynEdit;
    FEol: TEolStyle;
    FEncoding: TTextEncoding;
    FFinalNewline: Boolean;
    FLanguageId: string;
    FStamp: TFileStamp;
    FLastEditTick: QWord;
    FUpdating: Boolean;
    FDisposed: Boolean;
    FBus: IEventBus;
    FSettings: ISettings;
    FCache: THighlighterCache;
    FMulti: TSynPluginMultiCaret;
    FWrap: TLazSynEditLineWrapPlugin;
    FOccurrences: TSynEditMarkupHighlightAllCaret;
    FSearchMark: TSynEditMarkupHighlightAll;
    procedure Fire(const Topic: string);
    procedure EditorChange(Sender: TObject);
    procedure EditorStatus(Sender: TObject; Changes: TSynStatusChanges);
    procedure EditorWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer;
      MousePos: TPoint; var Handled: Boolean);
    procedure ApplyLanguage;
  public
    constructor Create(const ABus: IEventBus; const ASettings: ISettings;
      ACache: THighlighterCache; AUntitledNo: Integer);
    destructor Destroy; override;
    procedure ApplySettings;
    procedure SetSearchHighlight(const Pattern: string; Options: TSynSearchOptions);
    { Multi-cursor: leaves a cursor behind and moves the main caret up/down. }
    procedure AddCursorVertical(DeltaY: Integer);
    property Editor: TSynEdit read FEditor;

    { IDocument }
    function GetId: string;
    function GetFilePath: string;
    procedure SetFilePath(const Value: string);
    function GetTitle: string;
    function GetModified: Boolean;
    procedure SetModified(Value: Boolean);
    function GetEol: TEolStyle;
    procedure SetEol(Value: TEolStyle);
    function GetEncoding: TTextEncoding;
    procedure SetEncoding(Value: TTextEncoding);
    function GetFinalNewline: Boolean;
    procedure SetFinalNewline(Value: Boolean);
    function GetLanguageId: string;
    procedure SetLanguageId(const Value: string);
    function GetStamp: TFileStamp;
    procedure SetStamp(const Value: TFileStamp);
    function GetLastEditTick: QWord;
    function GetLines: TStrings;
    function GetView: TComponent;
    function GetCaretLine: Integer;
    function GetCaretCol: Integer;
    function GetReadOnly: Boolean;
    procedure SetReadOnly(Value: Boolean);
    procedure ResetContent(const Text: string);
    procedure GotoLine(Line, Col: Integer);
    procedure FocusView;
    procedure TrimTrailingWhitespace;
    procedure Dispose;

    property FilePath: string read GetFilePath write SetFilePath;
    property LanguageId: string read GetLanguageId write SetLanguageId;
    property Eol: TEolStyle read GetEol write SetEol;
    property Encoding: TTextEncoding read GetEncoding write SetEncoding;
    property ReadOnly: Boolean read GetReadOnly write SetReadOnly;
  end;

implementation

{ THighlighterCache }

constructor THighlighterCache.Create;
begin
  inherited Create;
  FOwner := TComponent.Create(nil);
  FItems := TStringList.Create;
  FItems.CaseSensitive := False;
  FScheme := SchemeAt(0);
end;

destructor THighlighterCache.Destroy;
begin
  FItems.Free;
  FOwner.Free;     { frees every highlighter }
  inherited Destroy;
end;

function THighlighterCache.Get(const LanguageId: string): TSynCustomHighlighter;
var
  I: Integer;
begin
  Result := nil;
  if (LanguageId = '') or (LanguageId = LANG_PLAIN) then Exit;
  I := FItems.IndexOf(LanguageId);
  if I >= 0 then Exit(TSynCustomHighlighter(FItems.Objects[I]));
  Result := CreateHighlighterFor(LanguageId, FOwner);
  if Result <> nil then
  begin
    ApplySchemeToHighlighter(FScheme, Result);
    FItems.AddObject(LanguageId, Result);
  end;
end;

procedure THighlighterCache.SetScheme(const S: TEditorScheme);
var
  I: Integer;
begin
  FScheme := S;
  for I := 0 to FItems.Count - 1 do
    ApplySchemeToHighlighter(S, TSynCustomHighlighter(FItems.Objects[I]));
end;

{ TSynDocument }

constructor TSynDocument.Create(const ABus: IEventBus; const ASettings: ISettings;
  ACache: THighlighterCache; AUntitledNo: Integer);
var
  G: TGUID;
begin
  inherited Create;
  CreateGUID(G);
  FId := Copy(GUIDToString(G), 2, 36);
  FBus := ABus;
  FSettings := ASettings;
  FCache := ACache;
  FUntitledNo := AUntitledNo;
  FEol := PlatformDefaultEol;
  FEncoding := teUTF8;
  FLanguageId := LANG_PLAIN;
  FStamp := EmptyStamp;
  FLastEditTick := GetTickCount64;

  FEditor := TSynEdit.Create(nil);
  FEditor.BorderStyle := bsNone;
  FEditor.Visible := False;
  FEditor.OnChange := @EditorChange;
  FEditor.OnStatusChange := @EditorStatus;
  FEditor.OnMouseWheel := @EditorWheel;
  FEditor.Options := FEditor.Options + [eoTabIndent, eoGroupUndo, eoKeepCaretX, eoDragDropEditing];
  FEditor.Options2 := FEditor.Options2 + [eoCaretSkipTab, eoEnhanceEndKey];
  FEditor.BlockIndent := 4;
  FEditor.RightEdge := 80;

  FSearchMark := TSynEditMarkupHighlightAll.Create(FEditor);
  FSearchMark.MarkupInfo.Background := $0080FFFF;
  FSearchMark.MarkupInfo.Foreground := clBlack;
  FEditor.MarkupManager.AddMarkUp(FSearchMark);

  FOccurrences := TSynEditMarkupHighlightAllCaret.Create(FEditor);
  FOccurrences.MarkupInfo.Background := $00D8D8D8;
  FOccurrences.MarkupInfo.Foreground := clNone;
  FOccurrences.FullWord := True;
  FOccurrences.IgnoreKeywords := True;
  FOccurrences.Trim := True;
  FEditor.MarkupManager.AddMarkUp(FOccurrences);

  ApplySettings;
end;

destructor TSynDocument.Destroy;
begin
  Dispose;
  inherited Destroy;
end;

procedure TSynDocument.Dispose;
begin
  if FDisposed then Exit;
  FDisposed := True;
  if FEditor <> nil then
  begin
    FEditor.OnChange := nil;
    FEditor.OnStatusChange := nil;
    FEditor.OnMouseWheel := nil;
    FEditor.Parent := nil;
    FreeAndNil(FEditor);   { plugins and markups are owned by the editor }
  end;
  FMulti := nil;
  FWrap := nil;
  FOccurrences := nil;
  FSearchMark := nil;
end;

procedure TSynDocument.Fire(const Topic: string);
var
  D: TDocumentEventData;
begin
  if FDisposed or (FBus = nil) then Exit;
  D := TDocumentEventData.Create;
  try
    D.Doc := Self;
    FBus.Publish(Topic, D);
  finally
    D.Doc := nil;
    D.Free;
  end;
end;

procedure TSynDocument.EditorChange(Sender: TObject);
begin
  if FUpdating then Exit;
  FLastEditTick := GetTickCount64;
  Fire(EV_DOC_MODIFIED);
end;

procedure TSynDocument.EditorStatus(Sender: TObject; Changes: TSynStatusChanges);
begin
  if FUpdating then Exit;
  if scModified in Changes then Fire(EV_DOC_MODIFIED);
  if Changes * [scCaretX, scCaretY, scSelection, scInsertMode] <> [] then Fire(EV_DOC_CARET);
end;

procedure TSynDocument.EditorWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint; var Handled: Boolean);
var
  Size: Integer;
begin
  if (ssCtrl in Shift) and FSettings.GetBool('editor.mouseWheelZoom') then
  begin
    Size := FSettings.GetInt('editor.fontSize');
    if WheelDelta > 0 then Inc(Size) else Dec(Size);
    FSettings.SetInt('editor.fontSize', Size);   { clamped by the store; triggers ApplySettings }
    Handled := True;
  end;
end;

procedure TSynDocument.ApplySettings;
var
  S: ISettings;
  Opt: TSynEditorOptions;
  Opt2: TSynEditorOptions2;
  Name: string;
  Part: TSynGutterPartBase;
begin
  if FDisposed then Exit;
  S := FSettings;
  FEditor.BeginUpdate;
  try
    Name := S.GetStr('editor.fontName');
    if Name <> '' then FEditor.Font.Name := Name;
    FEditor.Font.Size := S.GetInt('editor.fontSize');
    FEditor.Font.Quality := fqNonAntialiased;      { crisp, bitmap-like text }
    FEditor.ExtraLineSpacing := S.GetInt('editor.extraLineSpacing');
    FEditor.TabWidth := S.GetInt('editor.tabSize');
    FEditor.BlockIndent := S.GetInt('editor.tabSize');

    Opt := FEditor.Options;
    if S.GetBool('editor.insertSpaces') then Include(Opt, eoTabsToSpaces) else Exclude(Opt, eoTabsToSpaces);
    if S.GetBool('editor.autoIndent') then Include(Opt, eoAutoIndent) else Exclude(Opt, eoAutoIndent);
    if S.GetBool('editor.showWhitespace') then Include(Opt, eoShowSpecialChars) else Exclude(Opt, eoShowSpecialChars);
    if S.GetBool('editor.bracketMatching') then Include(Opt, eoBracketHighlight) else Exclude(Opt, eoBracketHighlight);
    if S.GetBool('editor.scrollPastEnd') then Include(Opt, eoScrollPastEof) else Exclude(Opt, eoScrollPastEof);
    if S.GetBool('editor.smartHome') then Include(Opt, eoEnhanceHomeKey) else Exclude(Opt, eoEnhanceHomeKey);
    if S.GetBool('editor.virtualSpace') then Include(Opt, eoScrollPastEol) else Exclude(Opt, eoScrollPastEol);
    if S.GetInt('editor.rightMargin') = 0 then Include(Opt, eoHideRightMargin) else Exclude(Opt, eoHideRightMargin);
    FEditor.Options := Opt;
    if S.GetInt('editor.rightMargin') > 0 then FEditor.RightEdge := S.GetInt('editor.rightMargin');

    Opt2 := FEditor.Options2;
    if S.GetBool('editor.persistentSelection') then Include(Opt2, eoPersistentBlock) else Exclude(Opt2, eoPersistentBlock);
    FEditor.Options2 := Opt2;

    Name := S.GetStr('editor.cursorStyle');
    if Name = 'Block' then FEditor.InsertCaret := ctBlock
    else if Name = 'Underline' then FEditor.InsertCaret := ctHorizontalLine
    else FEditor.InsertCaret := ctVerticalLine;
    FEditor.OverwriteCaret := ctBlock;

    Part := FEditor.Gutter.Parts.ByClass[TSynGutterLineNumber, 0];
    if Part <> nil then Part.Visible := S.GetBool('editor.lineNumbers');
    Part := FEditor.Gutter.Parts.ByClass[TSynGutterCodeFolding, 0];
    if Part <> nil then Part.Visible := S.GetBool('editor.codeFolding');

    if S.GetBool('editor.highlightCurrentLine') then
      FEditor.LineHighlightColor.Background := FCache.Scheme.LineHL
    else
      FEditor.LineHighlightColor.Background := clNone;

    if S.GetBool('editor.highlightOccurrences') then
      FOccurrences.WaitTime := 350
    else
      FOccurrences.WaitTime := 0;

    { word wrap / multi cursor are plugins: created or freed on demand }
    if S.GetBool('editor.wordWrap') then
    begin
      if FWrap = nil then FWrap := TLazSynEditLineWrapPlugin.Create(FEditor);
    end
    else if FWrap <> nil then
      FreeAndNil(FWrap);

    if S.GetBool('editor.multiCursor') then
    begin
      if FMulti = nil then FMulti := TSynPluginMultiCaret.Create(FEditor);
    end
    else if FMulti <> nil then
      FreeAndNil(FMulti);

    ApplySchemeToEditor(FCache.Scheme, FEditor);
    FEditor.Highlighter := FCache.Get(FLanguageId);
    FOccurrences.Highlighter := FEditor.Highlighter;
  finally
    FEditor.EndUpdate;
  end;
end;

procedure TSynDocument.SetSearchHighlight(const Pattern: string; Options: TSynSearchOptions);
begin
  if FDisposed then Exit;
  FSearchMark.SearchOptions := Options;
  FSearchMark.SearchString := Pattern;
end;

procedure TSynDocument.AddCursorVertical(DeltaY: Integer);
begin
  if FDisposed or (FMulti = nil) then Exit;
  { Official sequence of the SynEdit multi-caret plugin: leave a caret behind
    at the current position (this switches the plugin to "adding" mode), then
    move the main caret with an ordinary movement command. Moving the caret by
    assigning CaretXY would make the plugin discard the extra carets. }
  FEditor.CommandProcessor(ecPluginMultiCaretToggleCaret, #0, nil);
  if DeltaY > 0 then FEditor.CommandProcessor(ecDown, #0, nil)
  else FEditor.CommandProcessor(ecUp, #0, nil);
end;

procedure TSynDocument.ApplyLanguage;
begin
  if FDisposed then Exit;
  FEditor.Highlighter := FCache.Get(FLanguageId);
  FOccurrences.Highlighter := FEditor.Highlighter;
end;

{ ---- IDocument ---- }

function TSynDocument.GetId: string; begin Result := FId; end;
function TSynDocument.GetFilePath: string; begin Result := FFilePath; end;

procedure TSynDocument.SetFilePath(const Value: string);
begin
  FFilePath := Value;
  if Value <> '' then
    SetLanguageId(LanguageIdForFile(Value));
end;

function TSynDocument.GetTitle: string;
begin
  if FFilePath <> '' then Result := ExtractFileName(FFilePath)
  else Result := 'Untitled-' + IntToStr(FUntitledNo);
end;

function TSynDocument.GetModified: Boolean;
begin
  Result := (not FDisposed) and FEditor.Modified;
end;

procedure TSynDocument.SetModified(Value: Boolean);
begin
  if FDisposed then Exit;
  FEditor.Modified := Value;
  if not Value then FEditor.MarkTextAsSaved;
end;

function TSynDocument.GetEol: TEolStyle; begin Result := FEol; end;
procedure TSynDocument.SetEol(Value: TEolStyle);
begin
  if FEol = Value then Exit;
  FEol := Value;
  if not FDisposed then FEditor.Modified := True;   { saving rewrites every line ending }
  Fire(EV_DOC_MODIFIED);
end;

function TSynDocument.GetEncoding: TTextEncoding; begin Result := FEncoding; end;
procedure TSynDocument.SetEncoding(Value: TTextEncoding);
begin
  if FEncoding = Value then Exit;
  FEncoding := Value;
  if not FDisposed then FEditor.Modified := True;
  Fire(EV_DOC_MODIFIED);
end;

function TSynDocument.GetFinalNewline: Boolean; begin Result := FFinalNewline; end;
procedure TSynDocument.SetFinalNewline(Value: Boolean); begin FFinalNewline := Value; end;
function TSynDocument.GetLanguageId: string; begin Result := FLanguageId; end;

procedure TSynDocument.SetLanguageId(const Value: string);
begin
  if Value = '' then FLanguageId := LANG_PLAIN else FLanguageId := Value;
  ApplyLanguage;
  Fire(EV_DOC_CARET);   { status bar refresh }
end;

function TSynDocument.GetStamp: TFileStamp; begin Result := FStamp; end;
procedure TSynDocument.SetStamp(const Value: TFileStamp); begin FStamp := Value; end;
function TSynDocument.GetLastEditTick: QWord; begin Result := FLastEditTick; end;

function TSynDocument.GetLines: TStrings;
begin
  if FDisposed then Result := nil else Result := FEditor.Lines;
end;

function TSynDocument.GetView: TComponent; begin Result := FEditor; end;

function TSynDocument.GetCaretLine: Integer;
begin
  if FDisposed then Result := 1 else Result := FEditor.CaretY;
end;

function TSynDocument.GetCaretCol: Integer;
begin
  if FDisposed then Result := 1 else Result := FEditor.CaretX;
end;

function TSynDocument.GetReadOnly: Boolean;
begin
  Result := (not FDisposed) and FEditor.ReadOnly;
end;

procedure TSynDocument.SetReadOnly(Value: Boolean);
begin
  if not FDisposed then FEditor.ReadOnly := Value;
end;

procedure TSynDocument.ResetContent(const Text: string);
var
  Pt: TPoint;
begin
  if FDisposed then Exit;
  Pt := Point(FEditor.CaretX, FEditor.CaretY);
  FUpdating := True;
  FEditor.BeginUpdate(False);
  try
    FEditor.Lines.Text := Text;
    FEditor.ClearUndo;
    FEditor.Modified := False;
    FEditor.MarkTextAsSaved;
    if Pt.Y <= FEditor.Lines.Count then FEditor.CaretXY := Pt else FEditor.CaretXY := Point(1, 1);
  finally
    FEditor.EndUpdate;
    FUpdating := False;
  end;
  FLastEditTick := GetTickCount64;
end;

procedure TSynDocument.GotoLine(Line, Col: Integer);
begin
  if FDisposed then Exit;
  if Line < 1 then Line := 1;
  if Line > FEditor.Lines.Count then Line := FEditor.Lines.Count;
  if Col < 1 then Col := 1;
  FEditor.CaretXY := Point(Col, Line);
  FEditor.TopLine := Line - (FEditor.LinesInWindow div 2);
  SafeSetFocus(FEditor);
end;

procedure TSynDocument.FocusView;
begin
  if not FDisposed then SafeSetFocus(FEditor);
end;

procedure TSynDocument.TrimTrailingWhitespace;
var
  I: Integer;
  S, T: string;
begin
  if FDisposed or FEditor.ReadOnly then Exit;
  FEditor.BeginUpdate;
  FEditor.BeginUndoBlock;
  try
    for I := 0 to FEditor.Lines.Count - 1 do
    begin
      S := FEditor.Lines[I];
      T := TrimRightSpaces(S);
      if Length(T) <> Length(S) then
        FEditor.TextBetweenPoints[Point(Length(T) + 1, I + 1), Point(Length(S) + 1, I + 1)] := '';
    end;
  finally
    FEditor.EndUndoBlock;
    FEditor.EndUpdate;
  end;
end;

end.
