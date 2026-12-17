unit RC.Editor.Module;
{ Editor module: owns SynEdit based documents, language support, colour schemes,
  the find bar and every text-editing command. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, Dialogs, LCLType, Graphics, Forms, StdCtrls,
  SynEdit, SynEditKeyCmds, SynEditTypes, LazUTF8,
  RC.Core.Types, RC.Core.Interfaces, RC.Text.Codec,
  RC.Settings.Store, RC.UI.Picker,
  RC.Editor.Languages, RC.UI.Schemes, RC.Editor.Document, RC.Editor.FindBar;

type
  TEditorModule = class(TInterfacedObject, IModule, IDocumentFactory, IEditorUI)
  private
    FCtx: IAppContext;
    FDocs: IDocumentManager;
    FCache: THighlighterCache;
    FFindBar: TFindBar;
    FSettingsToken: Integer;
    function ActiveSyn: TSynDocument;
    function HasDoc: Boolean;
    function HasEditableDoc: Boolean;
    procedure DefineSettings;
    procedure RegisterCommands;
    procedure ApplyAll;
    procedure SettingChanged(const Topic: string; Data: TObject);
    procedure Status(const Msg: string);
    procedure Cmd(const Id, Title, Category, Shortcut: string; Run: TCommandProc;
      NeedsEditable: Boolean = True);
    procedure RunEditorCommand(Command: TSynEditorCommand);

    procedure FocusOp(Op: Integer);
    procedure CmdUndo; procedure CmdRedo; procedure CmdCut; procedure CmdCopy;
    procedure CmdPaste; procedure CmdSelectAll;
    procedure CmdFind; procedure CmdReplace; procedure CmdFindNext; procedure CmdFindPrev;
    procedure CmdGoToLine;
    procedure CmdDuplicateLine; procedure CmdMoveUp; procedure CmdMoveDown; procedure CmdDeleteLine;
    procedure CmdIndent; procedure CmdOutdent; procedure CmdToggleComment;
    procedure CmdJoinLines; procedure CmdSortAsc; procedure CmdSortDesc;
    procedure CmdUpper; procedure CmdLower; procedure CmdTrim;
    procedure CmdLineBelow; procedure CmdLineAbove; procedure CmdSelectLine; procedure CmdNextOccurrence;
    procedure CmdCursorAbove; procedure CmdCursorBelow;
    procedure CmdZoomIn; procedure CmdZoomOut; procedure CmdZoomReset;
    procedure CmdWrap; procedure CmdLineNumbers; procedure CmdWhitespace;
    procedure CmdFoldAll; procedure CmdUnfoldAll;
    procedure CmdLanguage;
    procedure CmdEolLF; procedure CmdEolCRLF; procedure CmdEolCR;
    procedure CmdEncUtf8; procedure CmdEncUtf8Bom; procedure CmdEncLatin1;
    procedure CmdEncUtf16LE; procedure CmdEncUtf16BE;
    procedure SortLines(Descending: Boolean);
    procedure ChangeFontSize(Delta: Integer);
  public
    constructor Create;
    destructor Destroy; override;
    { IModule }
    function Name: string;
    function Dependencies: string;
    procedure Initialize(const Ctx: IAppContext);
    procedure Start;
    procedure Stop;
    { IDocumentFactory }
    function CreateDocument(const UntitledNumber: Integer): IDocument;
    function LanguageForFile(const FileName: string): string;
    function LanguageName(const LanguageId: string): string;
    procedure ListLanguages(Strings: TStrings);
    { IEditorUI }
    function CreateFindBar(AParent: TComponent): TComponent;
    function IsFindBarVisible: Boolean;
  end;

implementation

const
  CAT_EDIT = 'Edit';
  CAT_VIEW = 'View';
  CAT_FIND = 'Search';
  CAT_GO = 'Go';

constructor TEditorModule.Create;
begin
  inherited Create;
  FCache := THighlighterCache.Create;
end;

destructor TEditorModule.Destroy;
begin
  FCache.Free;
  inherited Destroy;
end;

function TEditorModule.Name: string; begin Result := 'editor'; end;
function TEditorModule.Dependencies: string; begin Result := 'settings,documents'; end;

procedure TEditorModule.DefineSettings;
var
  S: ISettings;
  FontDefault: string;
begin
  S := FCtx.Settings;
  {$IFDEF WINDOWS}
  FontDefault := 'Courier New';
  {$ELSE}
  FontDefault := 'Monospace';
  {$ENDIF}
  S.Define(FontDef('editor.fontName', 'Editor/Font', 'Font family', 'Any installed font. Fixed-width fonts work best.', FontDefault));
  S.Define(IntDef('editor.fontSize', 'Editor/Font', 'Font size', 'In points. Ctrl+mouse wheel changes this too.', 10, 6, 48));
  S.Define(IntDef('editor.extraLineSpacing', 'Editor/Font', 'Extra line spacing', 'Additional pixels between lines.', 0, 0, 12));

  S.Define(IntDef('editor.tabSize', 'Editor/Text', 'Tab size', 'Number of columns a tab character occupies.', 4, 1, 16));
  S.Define(BoolDef('editor.insertSpaces', 'Editor/Text', 'Insert spaces when pressing Tab', 'Off: a real tab character is inserted.', True));
  S.Define(BoolDef('editor.autoIndent', 'Editor/Text', 'Auto indent', 'New lines keep the indentation of the previous line.', True));
  S.Define(BoolDef('editor.wordWrap', 'Editor/Text', 'Word wrap', 'Wrap long lines at the window edge. (Alt+Z)', False));
  S.Define(BoolDef('editor.smartHome', 'Editor/Text', 'Smart Home key', 'Home jumps to the first non-blank character first.', True));
  S.Define(BoolDef('editor.virtualSpace', 'Editor/Text', 'Allow cursor past end of line', 'Lets the caret sit in the empty space after a line.', False));
  S.Define(BoolDef('editor.scrollPastEnd', 'Editor/Text', 'Scroll past last line', '', False));
  S.Define(BoolDef('editor.persistentSelection', 'Editor/Text', 'Keep selection when moving the caret', '', False));

  S.Define(BoolDef('editor.lineNumbers', 'Editor/Display', 'Line numbers', '', True));
  S.Define(BoolDef('editor.codeFolding', 'Editor/Display', 'Code folding', 'Fold markers in the gutter for supported languages.', True));
  S.Define(BoolDef('editor.showWhitespace', 'Editor/Display', 'Show whitespace characters', 'Draws dots for spaces and arrows for tabs.', False));
  S.Define(IntDef('editor.rightMargin', 'Editor/Display', 'Right margin column', 'Vertical guide line. 0 hides it.', 80, 0, 300));
  S.Define(BoolDef('editor.highlightCurrentLine', 'Editor/Display', 'Highlight current line', '', True));
  S.Define(BoolDef('editor.bracketMatching', 'Editor/Display', 'Highlight matching brackets', '', True));
  S.Define(BoolDef('editor.highlightOccurrences', 'Editor/Display', 'Highlight other occurrences of the word at the caret', '', True));
  S.Define(EnumDef('editor.cursorStyle', 'Editor/Display', 'Cursor style', '', 'Line,Block,Underline', 'Line'));
  S.Define(EnumDef('editor.colorScheme', 'Editor/Display', 'Colour scheme', 'Applies to editor and terminal.', SchemeNames, 'Classic Light'));

  S.Define(BoolDef('editor.mouseWheelZoom', 'Editor/Mouse and Cursors', 'Zoom with Ctrl + mouse wheel', '', True));
  S.Define(BoolDef('editor.multiCursor', 'Editor/Mouse and Cursors', 'Enable multiple cursors', 'Ctrl+Shift+Click adds a cursor. Ctrl+Alt+Up/Down adds above/below.', True));
end;

procedure TEditorModule.Initialize(const Ctx: IAppContext);
begin
  FCtx := Ctx;
  DefineSettings;
  Ctx.Services.Provide(IDocumentFactory, Self);
  Ctx.Services.Provide(IEditorUI, Self);
end;

procedure TEditorModule.Start;
begin
  FDocs := FCtx.Services.Need(IDocumentManager) as IDocumentManager;
  FCache.SetScheme(SchemeByName(FCtx.Settings.GetStr('editor.colorScheme')));
  RegisterCommands;
  FSettingsToken := FCtx.Events.Subscribe(EV_SETTINGS_CHANGED, @SettingChanged);
end;

procedure TEditorModule.Stop;
begin
  if FCtx <> nil then FCtx.Events.Unsubscribe(FSettingsToken);
  FFindBar := nil;   { owned by the form that parented it }
  FDocs := nil;
  FCtx := nil;
end;

{ ---- factory ---- }

function TEditorModule.CreateDocument(const UntitledNumber: Integer): IDocument;
begin
  Result := TSynDocument.Create(FCtx.Events, FCtx.Settings, FCache, UntitledNumber) as IDocument;
end;

function TEditorModule.LanguageForFile(const FileName: string): string;
begin
  Result := LanguageIdForFile(FileName);
end;

function TEditorModule.LanguageName(const LanguageId: string): string;
begin
  Result := FindLanguage(LanguageId).Name;
end;

procedure TEditorModule.ListLanguages(Strings: TStrings);
var
  I: Integer;
begin
  Strings.Clear;
  for I := 0 to LanguageCount - 1 do
    Strings.Add(LanguageAt(I).Name + '=' + LanguageAt(I).Id);
end;

function TEditorModule.CreateFindBar(AParent: TComponent): TComponent;
begin
  FFindBar := TFindBar.Create(AParent, FDocs);
  Result := FFindBar;
end;

function TEditorModule.IsFindBarVisible: Boolean;
begin
  Result := (FFindBar <> nil) and FFindBar.Visible;
end;

{ ---- settings propagation ---- }

procedure TEditorModule.ApplyAll;
var
  I: Integer;
  D: IDocument;
begin
  FCache.SetScheme(SchemeByName(FCtx.Settings.GetStr('editor.colorScheme')));
  for I := 0 to FDocs.Count - 1 do
  begin
    D := FDocs.Items(I);
    (D as TSynDocument).ApplySettings;
  end;
end;

procedure TEditorModule.SettingChanged(const Topic: string; Data: TObject);
begin
  if (Data is TSettingChangeData) and (Copy(TSettingChangeData(Data).Key, 1, 7) = 'editor.') then
    ApplyAll;
end;

procedure TEditorModule.Status(const Msg: string);
var
  D: TStatusEventData;
begin
  D := TStatusEventData.Create;
  try
    D.Text := Msg;
    FCtx.Events.Publish(EV_STATUS_MESSAGE, D);
  finally
    D.Free;
  end;
end;

function TEditorModule.ActiveSyn: TSynDocument;
var
  D: IDocument;
begin
  Result := nil;
  if FDocs = nil then Exit;
  D := FDocs.Active;
  if D <> nil then Result := D as TSynDocument;
end;

function TEditorModule.HasDoc: Boolean;
begin
  Result := ActiveSyn <> nil;
end;

function TEditorModule.HasEditableDoc: Boolean;
var
  D: TSynDocument;
begin
  D := ActiveSyn;
  Result := (D <> nil) and (not D.Editor.ReadOnly);
end;

procedure TEditorModule.Cmd(const Id, Title, Category, Shortcut: string; Run: TCommandProc;
  NeedsEditable: Boolean);
begin
  if NeedsEditable then
    FCtx.Commands.Add(Id, Title, Category, Shortcut, Run, @HasEditableDoc)
  else
    FCtx.Commands.Add(Id, Title, Category, Shortcut, Run, @HasDoc);
end;

procedure TEditorModule.RegisterCommands;
begin
  { Clipboard and undo commands act on whichever text control has the focus. }
  FCtx.Commands.Add('edit.undo',      'Undo',       CAT_EDIT, 'Ctrl+Z', @CmdUndo);
  FCtx.Commands.Add('edit.redo',      'Redo',       CAT_EDIT, 'Ctrl+Y', @CmdRedo);
  FCtx.Commands.Add('edit.redoAlt',   '',           CAT_EDIT, 'Ctrl+Shift+Z', @CmdRedo);
  FCtx.Commands.Add('edit.cut',       'Cut',        CAT_EDIT, 'Ctrl+X', @CmdCut);
  FCtx.Commands.Add('edit.copy',      'Copy',       CAT_EDIT, 'Ctrl+C', @CmdCopy);
  FCtx.Commands.Add('edit.paste',     'Paste',      CAT_EDIT, 'Ctrl+V', @CmdPaste);
  FCtx.Commands.Add('edit.selectAll', 'Select All', CAT_EDIT, 'Ctrl+A', @CmdSelectAll);

  Cmd('find.open',      'Find',                    CAT_FIND, 'Ctrl+F',       @CmdFind, False);
  Cmd('find.replace',   'Replace',                 CAT_FIND, 'Ctrl+H',       @CmdReplace, False);
  Cmd('find.next',      'Find Next',               CAT_FIND, 'F3',           @CmdFindNext, False);
  Cmd('find.previous',  'Find Previous',           CAT_FIND, 'Shift+F3',     @CmdFindPrev, False);
  Cmd('go.line',        'Go to Line...',           CAT_GO,   'Ctrl+G',       @CmdGoToLine, False);

  Cmd('edit.duplicateLine', 'Duplicate Line',      CAT_EDIT, 'Ctrl+Shift+D', @CmdDuplicateLine);
  Cmd('edit.moveLineUp',    'Move Line Up',        CAT_EDIT, 'Alt+Up',       @CmdMoveUp);
  Cmd('edit.moveLineDown',  'Move Line Down',      CAT_EDIT, 'Alt+Down',     @CmdMoveDown);
  Cmd('edit.deleteLine',    'Delete Line',         CAT_EDIT, 'Ctrl+Shift+K', @CmdDeleteLine);
  Cmd('edit.indent',        'Indent Line',         CAT_EDIT, 'Ctrl+]',       @CmdIndent);
  Cmd('edit.outdent',       'Outdent Line',        CAT_EDIT, 'Ctrl+[',       @CmdOutdent);
  Cmd('edit.toggleComment', 'Toggle Line Comment', CAT_EDIT, 'Ctrl+/',       @CmdToggleComment);
  Cmd('edit.joinLines',     'Join Lines',          CAT_EDIT, 'Ctrl+J',       @CmdJoinLines);
  Cmd('edit.sortAsc',       'Sort Lines Ascending',  CAT_EDIT, '',           @CmdSortAsc);
  Cmd('edit.sortDesc',      'Sort Lines Descending', CAT_EDIT, '',           @CmdSortDesc);
  Cmd('edit.upperCase',     'Transform to Uppercase', CAT_EDIT, '',          @CmdUpper);
  Cmd('edit.lowerCase',     'Transform to Lowercase', CAT_EDIT, '',          @CmdLower);
  Cmd('edit.trimTrailing',  'Trim Trailing Whitespace', CAT_EDIT, '',        @CmdTrim);
  Cmd('edit.insertLineBelow', 'Insert Line Below', CAT_EDIT, 'Ctrl+Enter',   @CmdLineBelow);
  Cmd('edit.insertLineAbove', 'Insert Line Above', CAT_EDIT, 'Ctrl+Shift+Enter', @CmdLineAbove);
  Cmd('edit.selectLine',    'Select Line',         CAT_EDIT, 'Ctrl+L',       @CmdSelectLine, False);
  Cmd('edit.selectNextOccurrence', 'Select Next Occurrence', CAT_EDIT, 'Ctrl+D', @CmdNextOccurrence, False);
  Cmd('edit.addCursorAbove', 'Add Cursor Above',   CAT_EDIT, 'Ctrl+Alt+Up',  @CmdCursorAbove);
  Cmd('edit.addCursorBelow', 'Add Cursor Below',   CAT_EDIT, 'Ctrl+Alt+Down', @CmdCursorBelow);

  FCtx.Commands.Add('view.zoomIn',    'Zoom In',    CAT_VIEW, 'Ctrl+=', @CmdZoomIn);
  FCtx.Commands.Add('view.zoomOut',   'Zoom Out',   CAT_VIEW, 'Ctrl+-', @CmdZoomOut);
  FCtx.Commands.Add('view.zoomReset', 'Reset Zoom', CAT_VIEW, 'Ctrl+0', @CmdZoomReset);
  FCtx.Commands.Add('view.wordWrap',     'Toggle Word Wrap',      CAT_VIEW, 'Alt+Z', @CmdWrap);
  FCtx.Commands.Add('view.lineNumbers',  'Toggle Line Numbers',   CAT_VIEW, '', @CmdLineNumbers);
  FCtx.Commands.Add('view.whitespace',   'Toggle Show Whitespace', CAT_VIEW, '', @CmdWhitespace);
  Cmd('view.foldAll',   'Fold All',   CAT_VIEW, '', @CmdFoldAll, False);
  Cmd('view.unfoldAll', 'Unfold All', CAT_VIEW, '', @CmdUnfoldAll, False);

  Cmd('editor.changeLanguage', 'Change Language Mode...', CAT_EDIT, '', @CmdLanguage, False);
  Cmd('editor.eolLF',   'End of Line: LF (Unix)',        CAT_EDIT, '', @CmdEolLF);
  Cmd('editor.eolCRLF', 'End of Line: CRLF (Windows)',   CAT_EDIT, '', @CmdEolCRLF);
  Cmd('editor.eolCR',   'End of Line: CR (classic Mac)', CAT_EDIT, '', @CmdEolCR);
  Cmd('editor.encUtf8',    'Save with Encoding: UTF-8',                CAT_EDIT, '', @CmdEncUtf8);
  Cmd('editor.encUtf8Bom', 'Save with Encoding: UTF-8 with BOM',       CAT_EDIT, '', @CmdEncUtf8Bom);
  Cmd('editor.encUtf16LE', 'Save with Encoding: UTF-16 LE',            CAT_EDIT, '', @CmdEncUtf16LE);
  Cmd('editor.encUtf16BE', 'Save with Encoding: UTF-16 BE',            CAT_EDIT, '', @CmdEncUtf16BE);
  Cmd('editor.encLatin1',  'Save with Encoding: Western (ISO 8859-1)', CAT_EDIT, '', @CmdEncLatin1);
end;

procedure TEditorModule.RunEditorCommand(Command: TSynEditorCommand);
var
  D: TSynDocument;
begin
  D := ActiveSyn;
  if D <> nil then D.Editor.CommandProcessor(Command, #0, nil);
end;

{ ---- focus based edit commands ---- }

procedure TEditorModule.FocusOp(Op: Integer);
var
  C: TWinControl;
begin
  C := Screen.ActiveControl;
  if C = nil then Exit;
  if C is TCustomSynEdit then
    with TCustomSynEdit(C) do
      case Op of
        0: Undo;
        1: Redo;
        2: CutToClipboard;
        3: CopyToClipboard;
        4: PasteFromClipboard;
        5: SelectAll;
      end
  else if C is TCustomEdit then
    with TCustomEdit(C) do
      case Op of
        0: Undo;
        2: CutToClipboard;
        3: CopyToClipboard;
        4: PasteFromClipboard;
        5: SelectAll;
      end;
end;

procedure TEditorModule.CmdUndo; begin FocusOp(0); end;
procedure TEditorModule.CmdRedo; begin FocusOp(1); end;
procedure TEditorModule.CmdCut; begin FocusOp(2); end;
procedure TEditorModule.CmdCopy; begin FocusOp(3); end;
procedure TEditorModule.CmdPaste; begin FocusOp(4); end;
procedure TEditorModule.CmdSelectAll; begin FocusOp(5); end;

{ ---- find / go ---- }

procedure TEditorModule.CmdFind; begin if FFindBar <> nil then FFindBar.OpenBar(False); end;
procedure TEditorModule.CmdReplace; begin if FFindBar <> nil then FFindBar.OpenBar(True); end;
procedure TEditorModule.CmdFindNext; begin if FFindBar <> nil then FFindBar.FindNext; end;
procedure TEditorModule.CmdFindPrev; begin if FFindBar <> nil then FFindBar.FindPrevious; end;

procedure TEditorModule.CmdGoToLine;
var
  D: TSynDocument;
  Txt: string;
  Line, Col, P: Integer;
begin
  D := ActiveSyn;
  if D = nil then Exit;
  Txt := IntToStr(D.Editor.CaretY);
  if not InputQuery('Go to Line', Format('Line number (1 - %d), optionally ":column":',
    [D.Editor.Lines.Count]), Txt) then Exit;
  Col := 1;
  P := Pos(':', Txt);
  if P > 0 then
  begin
    Col := StrToIntDef(Trim(Copy(Txt, P + 1, 10)), 1);
    Txt := Copy(Txt, 1, P - 1);
  end;
  Line := StrToIntDef(Trim(Txt), 0);
  if Line < 1 then
    Status('Not a valid line number')
  else
    D.GotoLine(Line, Col);
end;

{ ---- line operations ---- }

procedure TEditorModule.CmdDuplicateLine; begin RunEditorCommand(ecDuplicateLine); end;
procedure TEditorModule.CmdMoveUp; begin RunEditorCommand(ecMoveLineUp); end;
procedure TEditorModule.CmdMoveDown; begin RunEditorCommand(ecMoveLineDown); end;
procedure TEditorModule.CmdDeleteLine; begin RunEditorCommand(ecDeleteLine); end;
procedure TEditorModule.CmdIndent; begin RunEditorCommand(ecBlockIndent); end;
procedure TEditorModule.CmdOutdent; begin RunEditorCommand(ecBlockUnindent); end;
procedure TEditorModule.CmdUpper; begin RunEditorCommand(ecUpperCase); end;
procedure TEditorModule.CmdLower; begin RunEditorCommand(ecLowerCase); end;

procedure TEditorModule.CmdTrim;
var
  D: TSynDocument;
begin
  D := ActiveSyn;
  if D <> nil then D.TrimTrailingWhitespace;
end;

function LeadingBlanks(const S: string): Integer;
begin
  Result := 0;
  while (Result < Length(S)) and (S[Result + 1] in [' ', #9]) do Inc(Result);
end;

procedure SelectLines(E: TSynEdit; Y1, Y2: Integer; EndAtCol1: Boolean);
begin
  E.BlockBegin := Point(1, Y1);
  if EndAtCol1 and (Y2 < E.Lines.Count) then
    E.BlockEnd := Point(1, Y2 + 1)
  else
    E.BlockEnd := Point(Length(E.Lines[Y2 - 1]) + 1, Y2);
  E.CaretXY := E.BlockEnd;
end;

procedure TEditorModule.CmdToggleComment;
var
  D: TSynDocument;
  E: TSynEdit;
  Tok, Line: string;
  BB, BE: TPoint;
  Y1, Y2, Y, MinIndent, Ind, Len: Integer;
  AllCommented, AnyText, HadSel, EndAtCol1: Boolean;
  OldCaretX, OldLen: Integer;
begin
  D := ActiveSyn;
  if D = nil then Exit;
  Tok := Trim(FindLanguage(D.LanguageId).LineComment);
  if Tok = '' then
  begin
    Status('This language has no line comment syntax');
    Exit;
  end;
  E := D.Editor;
  HadSel := E.SelAvail;
  EndAtCol1 := False;
  OldCaretX := E.CaretX;
  if HadSel then
  begin
    BB := E.BlockBegin;
    BE := E.BlockEnd;
    Y1 := BB.Y;
    Y2 := BE.Y;
    if (Y2 > Y1) and (BE.X = 1) then
    begin
      Dec(Y2);
      EndAtCol1 := True;
    end;
  end
  else
  begin
    Y1 := E.CaretY;
    Y2 := Y1;
  end;
  OldLen := Length(E.Lines[Y1 - 1]);
  AllCommented := True;
  AnyText := False;
  MinIndent := MaxInt;
  for Y := Y1 to Y2 do
  begin
    Line := E.Lines[Y - 1];
    if Trim(Line) = '' then Continue;
    AnyText := True;
    Ind := LeadingBlanks(Line);
    if Ind < MinIndent then MinIndent := Ind;
    if Copy(Line, Ind + 1, Length(Tok)) <> Tok then AllCommented := False;
  end;
  if not AnyText then Exit;
  E.BeginUndoBlock;
  try
    for Y := Y1 to Y2 do
    begin
      Line := E.Lines[Y - 1];
      if Trim(Line) = '' then Continue;
      if AllCommented then
      begin
        Ind := LeadingBlanks(Line);
        Len := Length(Tok);
        if Copy(Line, Ind + Len + 1, 1) = ' ' then Inc(Len);
        E.TextBetweenPoints[Point(Ind + 1, Y), Point(Ind + Len + 1, Y)] := '';
      end
      else
        E.TextBetweenPoints[Point(MinIndent + 1, Y), Point(MinIndent + 1, Y)] := Tok + ' ';
    end;
  finally
    E.EndUndoBlock;
  end;
  { The edits above reset the selection: put it back so the command can be
    repeated (toggle, toggle) exactly like in VS Code. }
  if HadSel then SelectLines(E, Y1, Y2, EndAtCol1)
  else
  begin
    if OldCaretX > MinIndent then
      E.CaretXY := Point(OldCaretX + Length(E.Lines[Y1 - 1]) - OldLen, Y1)
    else
      E.CaretXY := Point(OldCaretX, Y1);
  end;
end;

procedure TEditorModule.CmdJoinLines;
var
  D: TSynDocument;
  E: TSynEdit;
  Y1, Y2, Y, Ind: Integer;
  Line, NextLine, Sep: string;
begin
  D := ActiveSyn;
  if D = nil then Exit;
  E := D.Editor;
  if E.SelAvail then
  begin
    Y1 := E.BlockBegin.Y;
    Y2 := E.BlockEnd.Y;
    if Y2 = Y1 then Y2 := Y1 + 1;
  end
  else
  begin
    Y1 := E.CaretY;
    Y2 := Y1 + 1;
  end;
  if Y2 > E.Lines.Count then Y2 := E.Lines.Count;
  if Y2 <= Y1 then Exit;
  E.BeginUndoBlock;
  try
    for Y := Y2 - 1 downto Y1 do
    begin
      Line := E.Lines[Y - 1];
      NextLine := E.Lines[Y];
      Ind := LeadingBlanks(NextLine);
      if (Trim(Line) = '') or (Trim(NextLine) = '') or (Line[Length(Line)] in [' ', #9]) then
        Sep := ''
      else
        Sep := ' ';
      E.TextBetweenPoints[Point(Length(Line) + 1, Y), Point(Ind + 1, Y + 1)] := Sep;
    end;
  finally
    E.EndUndoBlock;
  end;
end;

procedure TEditorModule.SortLines(Descending: Boolean);
var
  D: TSynDocument;
  E: TSynEdit;
  Y1, Y2, I: Integer;
  L: TStringList;
  Joined: string;
  HadSel, EndAtCol1: Boolean;
begin
  D := ActiveSyn;
  if D = nil then Exit;
  E := D.Editor;
  HadSel := E.SelAvail;
  EndAtCol1 := False;
  if E.SelAvail then
  begin
    Y1 := E.BlockBegin.Y;
    Y2 := E.BlockEnd.Y;
    if (Y2 > Y1) and (E.BlockEnd.X = 1) then
    begin
      Dec(Y2);
      EndAtCol1 := True;
    end;
  end
  else
  begin
    Y1 := 1;
    Y2 := E.Lines.Count;
  end;
  if Y2 <= Y1 then Exit;
  L := TStringList.Create;
  try
    for I := Y1 to Y2 do L.Add(E.Lines[I - 1]);
    L.Sort;
    Joined := '';
    if Descending then
      for I := L.Count - 1 downto 0 do
      begin
        if Joined <> '' then Joined := Joined + LineEnding;
        Joined := Joined + L[I];
      end
    else
      for I := 0 to L.Count - 1 do
      begin
        if I > 0 then Joined := Joined + LineEnding;
        Joined := Joined + L[I];
      end;
    E.BeginUndoBlock;
    try
      E.TextBetweenPoints[Point(1, Y1), Point(Length(E.Lines[Y2 - 1]) + 1, Y2)] := Joined;
    finally
      E.EndUndoBlock;
    end;
    if HadSel then SelectLines(E, Y1, Y2, EndAtCol1);
  finally
    L.Free;
  end;
end;

procedure TEditorModule.CmdSortAsc; begin SortLines(False); end;
procedure TEditorModule.CmdSortDesc; begin SortLines(True); end;

procedure TEditorModule.CmdLineBelow;
begin
  RunEditorCommand(ecLineEnd);
  RunEditorCommand(ecLineBreak);
end;

procedure TEditorModule.CmdLineAbove;
begin
  RunEditorCommand(ecLineStart);
  RunEditorCommand(ecLineBreak);
  RunEditorCommand(ecUp);
end;

procedure TEditorModule.CmdSelectLine;
var
  D: TSynDocument;
  E: TSynEdit;
  Y: Integer;
begin
  D := ActiveSyn;
  if D = nil then Exit;
  E := D.Editor;
  Y := E.CaretY;
  E.BlockBegin := Point(1, Y);
  if Y < E.Lines.Count then
    E.BlockEnd := Point(1, Y + 1)
  else
    E.BlockEnd := Point(Length(E.Lines[Y - 1]) + 1, Y);
  E.CaretXY := E.BlockEnd;
end;

procedure TEditorModule.CmdNextOccurrence;
var
  D: TSynDocument;
  E: TSynEdit;
  Word: string;
  Opts: TSynSearchOptions;
begin
  D := ActiveSyn;
  if D = nil then Exit;
  E := D.Editor;
  if not E.SelAvail then
  begin
    Word := E.GetWordAtRowCol(E.CaretXY);
    if Word = '' then Exit;
    E.SelectWord;
    Exit;
  end;
  Opts := [ssoMatchCase, ssoFindContinue];
  if E.SearchReplace(E.SelText, '', Opts) = 0 then
    E.SearchReplace(E.SelText, '', Opts + [ssoEntireScope]);
end;

procedure TEditorModule.CmdCursorAbove;
var D: TSynDocument;
begin
  D := ActiveSyn;
  if D <> nil then D.AddCursorVertical(-1);
end;

procedure TEditorModule.CmdCursorBelow;
var D: TSynDocument;
begin
  D := ActiveSyn;
  if D <> nil then D.AddCursorVertical(1);
end;

{ ---- view ---- }

procedure TEditorModule.ChangeFontSize(Delta: Integer);
begin
  FCtx.Settings.SetInt('editor.fontSize', FCtx.Settings.GetInt('editor.fontSize') + Delta);
end;

procedure TEditorModule.CmdZoomIn; begin ChangeFontSize(1); end;
procedure TEditorModule.CmdZoomOut; begin ChangeFontSize(-1); end;
procedure TEditorModule.CmdZoomReset; begin FCtx.Settings.ResetToDefault('editor.fontSize'); end;

procedure TEditorModule.CmdWrap;
begin
  FCtx.Settings.SetBool('editor.wordWrap', not FCtx.Settings.GetBool('editor.wordWrap'));
end;

procedure TEditorModule.CmdLineNumbers;
begin
  FCtx.Settings.SetBool('editor.lineNumbers', not FCtx.Settings.GetBool('editor.lineNumbers'));
end;

procedure TEditorModule.CmdWhitespace;
begin
  FCtx.Settings.SetBool('editor.showWhitespace', not FCtx.Settings.GetBool('editor.showWhitespace'));
end;

{$PUSH}{$WARN SYMBOL_DEPRECATED OFF}
procedure TEditorModule.CmdFoldAll;
var D: TSynDocument;
begin
  D := ActiveSyn;
  if D <> nil then D.Editor.FoldAll;
end;

procedure TEditorModule.CmdUnfoldAll;
var D: TSynDocument;
begin
  D := ActiveSyn;
  if D <> nil then D.Editor.UnfoldAll;
end;
{$POP}

{ ---- language / eol / encoding ---- }

procedure TEditorModule.CmdLanguage;
var
  D: TSynDocument;
  L, Names: TStringList;
  Picked, I: Integer;
begin
  D := ActiveSyn;
  if D = nil then Exit;
  L := TStringList.Create;
  Names := TStringList.Create;
  try
    ListLanguages(L);
    for I := 0 to L.Count - 1 do Names.Add(L.Names[I]);
    if PickFromList('Language Mode', 'Select the language of the current file:', Names, nil, Picked) then
      D.LanguageId := L.ValueFromIndex[Picked];
  finally
    Names.Free;
    L.Free;
  end;
end;

procedure TEditorModule.CmdEolLF;
var D: TSynDocument; begin D := ActiveSyn; if D <> nil then D.Eol := eolLF; end;
procedure TEditorModule.CmdEolCRLF;
var D: TSynDocument; begin D := ActiveSyn; if D <> nil then D.Eol := eolCRLF; end;
procedure TEditorModule.CmdEolCR;
var D: TSynDocument; begin D := ActiveSyn; if D <> nil then D.Eol := eolCR; end;
procedure TEditorModule.CmdEncUtf8;
var D: TSynDocument; begin D := ActiveSyn; if D <> nil then D.Encoding := teUTF8; end;
procedure TEditorModule.CmdEncUtf8Bom;
var D: TSynDocument; begin D := ActiveSyn; if D <> nil then D.Encoding := teUTF8BOM; end;
procedure TEditorModule.CmdEncLatin1;
var D: TSynDocument; begin D := ActiveSyn; if D <> nil then D.Encoding := teLatin1; end;
procedure TEditorModule.CmdEncUtf16LE;
var D: TSynDocument; begin D := ActiveSyn; if D <> nil then D.Encoding := teUTF16LE; end;
procedure TEditorModule.CmdEncUtf16BE;
var D: TSynDocument; begin D := ActiveSyn; if D <> nil then D.Encoding := teUTF16BE; end;

end.
