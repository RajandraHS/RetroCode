unit RC.Workspace.FindInFiles;
{ Search across the workspace (Ctrl+Shift+F). Reads files from disk,
  skips binaries and huge files, can be cancelled at any time. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, Forms, StdCtrls, ExtCtrls, Graphics, LCLType,
  RC.Core.Types, RC.Core.Interfaces, RC.Text.Codec, RC.UI.Util, RC.Workspace.Search;

type
  PHit = ^THit;
  THit = record
    Path: string;
    Line, Col: Integer;
  end;

  TFindInFilesForm = class(TForm)
  private
    FCtx: IAppContext;
    FPattern, FMasks: TEdit;
    FCase, FWord, FRegex: TCheckBox;
    FGo, FStop: TButton;
    FResults: TListBox;
    FStatus: TLabel;
    FHits: TFPList;
    FBusy, FCancel: Boolean;
    procedure ClearHits;
    procedure GoClick(Sender: TObject);
    procedure StopClick(Sender: TObject);
    procedure ResultDblClick(Sender: TObject);
    procedure PatternKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure RunSearch;
    procedure SearchFile(const Path: string; Matcher: TLineMatcher; MaxHits: Integer);
  public
    constructor CreateDialog(const ACtx: IAppContext);
    destructor Destroy; override;
    procedure Present(const Seed: string);
  end;

procedure ShowFindInFiles(const ACtx: IAppContext; const Seed: string);

implementation

var
  GForm: TFindInFilesForm = nil;

procedure ShowFindInFiles(const ACtx: IAppContext; const Seed: string);
begin
  if GForm = nil then GForm := TFindInFilesForm.CreateDialog(ACtx);
  GForm.Present(Seed);
end;

constructor TFindInFilesForm.CreateDialog(const ACtx: IAppContext);
var
  Row: TPanel;
  L: TLabel;

  function NewRow: TPanel;
  begin
    Result := TPanel.Create(Self);
    Result.Parent := Self;
    Result.Align := alTop;
    Result.Height := 30;
    Result.BevelOuter := bvNone;
  end;

begin
  inherited CreateNew(Application);
  FCtx := ACtx;
  FHits := TFPList.Create;
  Caption := 'Find in Files';
  Width := 760;
  Height := 520;
  Position := poMainFormCenter;
  KeyPreview := True;
  OnKeyDown := @FormKey;

  FResults := TListBox.Create(Self);
  FResults.Parent := Self;
  FResults.Align := alClient;
  FResults.OnDblClick := @ResultDblClick;

  FStatus := TLabel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.BorderSpacing.Around := 4;

  Row := NewRow;
  L := TLabel.Create(Row); L.Parent := Row; L.Caption := 'Files:'; L.Width := 50; L.Layout := tlCenter; L.AutoSize := False;
  FMasks := TEdit.Create(Row); FMasks.Parent := Row;
  FMasks.TextHint := 'e.g. *.pas;*.inc  (empty = all files)';
  ArrangeRow(Row, [L], [], FMasks, 4);
  Row.Top := 0;

  Row := NewRow;
  FStop := TButton.Create(Row); FStop.Parent := Row; FStop.Caption := 'Stop'; FStop.Width := 60; FStop.Enabled := False; FStop.OnClick := @StopClick;
  FGo := TButton.Create(Row); FGo.Parent := Row; FGo.Caption := 'Search'; FGo.Width := 80; FGo.OnClick := @GoClick;
  FRegex := TCheckBox.Create(Row); FRegex.Parent := Row; FRegex.Caption := 'Regex'; FRegex.Width := 60;
  FWord := TCheckBox.Create(Row); FWord.Parent := Row; FWord.Caption := 'Whole word'; FWord.Width := 90;
  FCase := TCheckBox.Create(Row); FCase.Parent := Row; FCase.Caption := 'Match case'; FCase.Width := 90;
  L := TLabel.Create(Row); L.Parent := Row; L.Caption := 'Find:'; L.Width := 50; L.Layout := tlCenter; L.AutoSize := False;
  FPattern := TEdit.Create(Row); FPattern.Parent := Row;
  FPattern.OnKeyDown := @PatternKey;
  ArrangeRow(Row, [L], [FStop, FGo, FRegex, FWord, FCase], FPattern, 4);
  Row.Top := 0;
end;

destructor TFindInFilesForm.Destroy;
begin
  FCancel := True;
  ClearHits;
  FHits.Free;
  if GForm = Self then GForm := nil;
  inherited Destroy;
end;

procedure TFindInFilesForm.Present(const Seed: string);
begin
  if Seed <> '' then FPattern.Text := Seed;
  Show;
  BringToFront;
  SafeSetFocus(FPattern);
  FPattern.SelectAll;
end;

procedure TFindInFilesForm.ClearHits;
var
  I: Integer;
begin
  for I := 0 to FHits.Count - 1 do Dispose(PHit(FHits[I]));
  FHits.Clear;
  if FResults <> nil then FResults.Items.Clear;
end;

procedure TFindInFilesForm.PatternKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    RunSearch;
    Key := 0;
  end;
end;

procedure TFindInFilesForm.FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    if FBusy then FCancel := True else Close;
    Key := 0;
  end;
end;

procedure TFindInFilesForm.GoClick(Sender: TObject); begin RunSearch; end;
procedure TFindInFilesForm.StopClick(Sender: TObject); begin FCancel := True; end;

procedure TFindInFilesForm.SearchFile(const Path: string; Matcher: TLineMatcher; MaxHits: Integer);
var
  Bytes: TBytes;
  Bom: Integer;
  Content, Line, Rel: string;
  P, Q, N, MPos, MLen: Integer;
  H: PHit;
  Stamp: TFileStamp;
  WS: IWorkspace;
begin
  Stamp := FCtx.FileSystem.GetStamp(Path);
  if (not Stamp.Exists) or (Stamp.Size > 5 * 1024 * 1024) then Exit;
  try
    Bytes := FCtx.FileSystem.ReadAllBytes(Path);
  except
    Exit;     { unreadable file: skip silently, the search must go on }
  end;
  if LooksBinary(Bytes) then Exit;
  Content := DecodeBytes(Bytes, DetectEncoding(Bytes, Bom));
  WS := FCtx.Services.Need(IWorkspace) as IWorkspace;
  Rel := WS.RelativePath(Path);
  P := 1;
  N := 0;
  while (P <= Length(Content)) and (FHits.Count < MaxHits) do
  begin
    Q := P;
    while (Q <= Length(Content)) and (Content[Q] <> #10) do Inc(Q);
    Line := Copy(Content, P, Q - P);
    if (Line <> '') and (Line[Length(Line)] = #13) then SetLength(Line, Length(Line) - 1);
    Inc(N);
    if Matcher.Find(Line, MPos, MLen) then
    begin
      New(H);
      H^.Path := Path;
      H^.Line := N;
      H^.Col := MPos;
      FHits.Add(H);
      FResults.Items.Add(Rel + ':' + IntToStr(N) + ':  ' + Trim(Copy(Line, 1, 200)));
    end;
    P := Q + 1;
  end;
end;

procedure TFindInFilesForm.RunSearch;
var
  WS: IWorkspace;
  Files: TStringList;
  Matcher: TLineMatcher;
  I, MaxHits: Integer;
  LastPump: QWord;
begin
  if FBusy then Exit;
  if Trim(FPattern.Text) = '' then Exit;
  WS := FCtx.Services.Need(IWorkspace) as IWorkspace;
  if WS.Root = '' then
  begin
    FStatus.Caption := 'Open a folder first (File > Open Folder).';
    Exit;
  end;
  try
    Matcher := TLineMatcher.Create(FPattern.Text, FCase.Checked, FWord.Checked, FRegex.Checked);
  except
    on E: Exception do
    begin
      FStatus.Caption := 'Invalid regular expression: ' + E.Message;
      Exit;
    end;
  end;
  FBusy := True;
  FCancel := False;
  FGo.Enabled := False;
  FStop.Enabled := True;
  Files := TStringList.Create;
  FResults.Items.BeginUpdate;
  try
    ClearHits;
    MaxHits := FCtx.Settings.GetInt('search.maxResults');
    FStatus.Caption := 'Scanning...';
    WS.CollectFiles(Files, FCtx.Settings.GetInt('workspace.maxIndexedFiles'));
    LastPump := GetTickCount64;
    for I := 0 to Files.Count - 1 do
    begin
      if FCancel or (FHits.Count >= MaxHits) then Break;
      if not MatchesFileMasks(ExtractFileName(Files[I]), FMasks.Text) then Continue;
      SearchFile(Files[I], Matcher, MaxHits);
      if GetTickCount64 - LastPump > 80 then
      begin
        LastPump := GetTickCount64;
        FStatus.Caption := Format('Searching... %d/%d files, %d matches', [I + 1, Files.Count, FHits.Count]);
        FResults.Items.EndUpdate;
        Application.ProcessMessages;
        if Application.Terminated then Exit;
        FResults.Items.BeginUpdate;
      end;
    end;
    if FCancel then FStatus.Caption := Format('Stopped. %d matches so far.', [FHits.Count])
    else if FHits.Count >= MaxHits then FStatus.Caption := Format('First %d matches shown (limit reached).', [MaxHits])
    else FStatus.Caption := Format('%d matches in %d files scanned (files on disk; unsaved edits are not searched).', [FHits.Count, Files.Count]);
  finally
    FResults.Items.EndUpdate;
    Files.Free;
    Matcher.Free;
    FBusy := False;
    FGo.Enabled := True;
    FStop.Enabled := False;
  end;
end;

procedure TFindInFilesForm.ResultDblClick(Sender: TObject);
var
  I: Integer;
  H: PHit;
  Docs: IDocumentManager;
  Doc: IDocument;
  Err: string;
begin
  I := FResults.ItemIndex;
  if (I < 0) or (I >= FHits.Count) then Exit;
  H := PHit(FHits[I]);
  Docs := FCtx.Services.Need(IDocumentManager) as IDocumentManager;
  if Docs.OpenFile(H^.Path, Doc, Err) then
    Doc.GotoLine(H^.Line, H^.Col)
  else
    FStatus.Caption := Err;
end;

end.
