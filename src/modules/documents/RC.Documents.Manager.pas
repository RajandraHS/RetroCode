unit RC.Documents.Manager;
{ Owns the list of open documents and every disk operation on them.
  It never shows a dialog: UI flows live in RC.Documents.Actions. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes,
  RC.Core.Types, RC.Core.Interfaces, RC.Text.Codec, RC.Documents.Recovery;

type
  TDocumentManager = class(TInterfacedObject, IDocumentManager)
  private
    FServices: IServiceRegistry;
    FFs: IFileSystem;
    FBus: IEventBus;
    FSettings: ISettings;
    FLog: ILogger;
    FRecovery: TRecoveryStore;
    FList: TInterfaceList;
    FActive: IDocument;
    FCounter: Integer;
    FNotified: TStringList;   { doc id -> stamp key already reported to the user }
    function Factory: IDocumentFactory;
    procedure Fire(const Topic: string; const Doc: IDocument);
    function StampKey(const S: TFileStamp): string;
    function ConfiguredEol: TEolStyle;
    function ConfiguredEncoding: TTextEncoding;
    function DoSave(const Doc: IDocument; Force, Quiet: Boolean; out Err: string): Boolean;
    function LoadInto(const Doc: IDocument; const Path: string; out Err: string): Boolean;
  public
    constructor Create(const AServices: IServiceRegistry; const AFs: IFileSystem;
      const ABus: IEventBus; const ASettings: ISettings; const ALog: ILogger);
    destructor Destroy; override;

    function NewDocument: IDocument;
    function OpenFile(const Path: string; out Doc: IDocument; out Err: string): Boolean;
    function Save(const Doc: IDocument; out Err: string): Boolean;
    function SaveForced(const Doc: IDocument; out Err: string): Boolean;
    function SaveQuiet(const Doc: IDocument; out Err: string): Boolean;
    function SaveAs(const Doc: IDocument; const Path: string; out Err: string): Boolean;
    function Reload(const Doc: IDocument; out Err: string): Boolean;
    procedure Close(const Doc: IDocument);
    function Count: Integer;
    function Items(Index: Integer): IDocument;
    function IndexOf(const Doc: IDocument): Integer;
    function FindByPath(const Path: string): IDocument;
    function GetActive: IDocument;
    procedure SetActive(const Doc: IDocument);
    function DirtyCount: Integer;
    procedure FlushRecovery;
    function RestoreRecovered: Integer;
    procedure DiscardRecovery(const Doc: IDocument);
    procedure AcknowledgeDiskState(const Doc: IDocument);
    procedure ShutdownKeepRecovery;
    procedure CheckExternalChanges;
  end;

function SamePath(const A, B: string): Boolean;

implementation

function SamePath(const A, B: string): Boolean;
begin
  {$IFDEF WINDOWS}
  Result := SameText(ExpandFileName(A), ExpandFileName(B));
  {$ELSE}
  Result := ExpandFileName(A) = ExpandFileName(B);
  {$ENDIF}
end;

constructor TDocumentManager.Create(const AServices: IServiceRegistry; const AFs: IFileSystem;
  const ABus: IEventBus; const ASettings: ISettings; const ALog: ILogger);
begin
  inherited Create;
  FServices := AServices;
  FFs := AFs;
  FBus := ABus;
  FSettings := ASettings;
  FLog := ALog;
  FRecovery := TRecoveryStore.Create(AFs, ALog);
  FList := TInterfaceList.Create;
  FNotified := TStringList.Create;
end;

destructor TDocumentManager.Destroy;
begin
  FActive := nil;
  FList.Free;
  FNotified.Free;
  FRecovery.Free;
  inherited Destroy;
end;

function TDocumentManager.Factory: IDocumentFactory;
begin
  Result := FServices.Need(IDocumentFactory) as IDocumentFactory;
end;

procedure TDocumentManager.Fire(const Topic: string; const Doc: IDocument);
var
  D: TDocumentEventData;
begin
  D := TDocumentEventData.Create;
  try
    D.Doc := Doc;
    FBus.Publish(Topic, D);
  finally
    D.Doc := nil;
    D.Free;
  end;
end;

function TDocumentManager.StampKey(const S: TFileStamp): string;
begin
  Result := BoolToStr(S.Exists, '1', '0') + '/' + IntToStr(S.Size) + '/' + IntToStr(S.Time);
end;

function TDocumentManager.ConfiguredEol: TEolStyle;
var
  V: string;
begin
  V := FSettings.GetStr('files.eol');
  if V = 'LF' then Result := eolLF
  else if V = 'CRLF' then Result := eolCRLF
  else Result := PlatformDefaultEol;
end;

function TDocumentManager.ConfiguredEncoding: TTextEncoding;
begin
  if FSettings.GetStr('files.encoding') = 'UTF-8 with BOM' then Result := teUTF8BOM
  else Result := teUTF8;
end;

function TDocumentManager.NewDocument: IDocument;
begin
  Inc(FCounter);
  Result := Factory.CreateDocument(FCounter);
  Result.Eol := ConfiguredEol;
  Result.Encoding := ConfiguredEncoding;
  Result.FinalNewline := False;
  Result.ResetContent('');
  FList.Add(Result);
  Fire(EV_DOC_OPENED, Result);
  SetActive(Result);
end;

function TDocumentManager.LoadInto(const Doc: IDocument; const Path: string; out Err: string): Boolean;
var
  Bytes: TBytes;
  Bom: Integer;
  Enc: TTextEncoding;
  Text: string;
  Stamp: TFileStamp;
  MaxBytes: Int64;
begin
  Result := False;
  Err := '';
  Stamp := FFs.GetStamp(Path);
  if not Stamp.Exists then
  begin
    Err := 'The file does not exist: ' + Path;
    Exit;
  end;
  MaxBytes := Int64(FSettings.GetInt('files.maxSizeMB')) * 1024 * 1024;
  if Stamp.Size > MaxBytes then
  begin
    Err := Format('The file is %d MB, above the %d MB limit (Settings > Files).',
      [Stamp.Size div (1024 * 1024), FSettings.GetInt('files.maxSizeMB')]);
    Exit;
  end;
  try
    Bytes := FFs.ReadAllBytes(Path);
  except
    on E: Exception do begin Err := E.Message; Exit; end;
  end;
  if LooksBinary(Bytes) then
  begin
    Err := 'This looks like a binary file. RetroCode only opens text files: ' + Path;
    Exit;
  end;
  Enc := DetectEncoding(Bytes, Bom);
  Text := DecodeBytes(Bytes, Enc);
  Doc.Encoding := Enc;
  Doc.Eol := DetectEol(Text, ConfiguredEol);
  Doc.FinalNewline := EndsWithLineBreak(Text);
  Doc.ResetContent(Text);      { clears undo + modified; must come last }
  Doc.DiskStamp := Stamp;
  Result := True;
end;

function TDocumentManager.OpenFile(const Path: string; out Doc: IDocument; out Err: string): Boolean;
var
  Full: string;
begin
  Err := '';
  Full := ExpandFileName(Path);
  Doc := FindByPath(Full);
  if Doc <> nil then
  begin
    SetActive(Doc);
    Exit(True);
  end;
  Inc(FCounter);
  Doc := Factory.CreateDocument(FCounter);
  Doc.FilePath := Full;
  if not LoadInto(Doc, Full, Err) then
  begin
    Doc.Dispose;
    Doc := nil;
    Exit(False);
  end;
  FList.Add(Doc);
  Fire(EV_DOC_OPENED, Doc);
  SetActive(Doc);
  FLog.Info('Opened ' + Full);
  Result := True;
end;

function TDocumentManager.DoSave(const Doc: IDocument; Force, Quiet: Boolean; out Err: string): Boolean;
var
  Text: string;
  Current: TFileStamp;
begin
  Result := False;
  Err := '';
  if Doc.FilePath = '' then
  begin
    Err := 'The document has no file name yet.';
    Exit;
  end;
  Current := FFs.GetStamp(Doc.FilePath);
  if (not Force) and Current.Exists and Doc.DiskStamp.Exists and
     not StampsEqual(Current, Doc.DiskStamp) then
  begin
    Err := ERR_SAVE_CONFLICT;
    Exit;
  end;
  if not Quiet then
  begin
    if FSettings.GetBool('files.trimTrailingWhitespace') then Doc.TrimTrailingWhitespace;
    if FSettings.GetBool('files.insertFinalNewline') and (Doc.Lines.Count > 0) then
      Doc.FinalNewline := True;
  end;
  Text := JoinLines(Doc.Lines, Doc.Eol, Doc.FinalNewline);
  if not CanEncode(Text, Doc.Encoding) then
  begin
    Err := 'The text contains characters that cannot be stored as ' + EncodingName[Doc.Encoding] +
      '. Use "Save with Encoding: UTF-8" instead. Nothing was written.';
    Exit;
  end;
  try
    FFs.WriteAllBytesAtomic(Doc.FilePath, EncodeText(Text, Doc.Encoding));
  except
    on E: Exception do
    begin
      Err := E.Message;     { document stays modified: nothing is lost }
      FLog.Error('Save failed: ' + E.Message);
      Exit;
    end;
  end;
  Doc.DiskStamp := FFs.GetStamp(Doc.FilePath);
  Doc.Modified := False;
  FRecovery.Discard(Doc.Id);
  Fire(EV_DOC_SAVED, Doc);
  Result := True;
end;

function TDocumentManager.Save(const Doc: IDocument; out Err: string): Boolean;
begin
  Result := DoSave(Doc, False, False, Err);
end;

function TDocumentManager.SaveQuiet(const Doc: IDocument; out Err: string): Boolean;
begin
  Result := DoSave(Doc, False, True, Err);
end;

function TDocumentManager.SaveForced(const Doc: IDocument; out Err: string): Boolean;
begin
  Result := DoSave(Doc, True, False, Err);
end;

function TDocumentManager.SaveAs(const Doc: IDocument; const Path: string; out Err: string): Boolean;
var
  Other: IDocument;
  OldPath: string;
  OldStamp: TFileStamp;
begin
  Err := '';
  Other := FindByPath(Path);
  if (Other <> nil) and (Other <> Doc) then
  begin
    Err := 'That file is already open in another tab. Close it first.';
    Exit(False);
  end;
  OldPath := Doc.FilePath;
  OldStamp := Doc.DiskStamp;
  Doc.FilePath := ExpandFileName(Path);
  Doc.DiskStamp := EmptyStamp;      { new target: no conflict check }
  Result := DoSave(Doc, True, False, Err);
  if Result then
    Fire(EV_DOC_RENAMED, Doc)
  else
  begin
    Doc.FilePath := OldPath;
    Doc.DiskStamp := OldStamp;
  end;
end;

function TDocumentManager.Reload(const Doc: IDocument; out Err: string): Boolean;
begin
  if Doc.FilePath = '' then
  begin
    Err := 'Nothing to reload: the document was never saved.';
    Exit(False);
  end;
  Result := LoadInto(Doc, Doc.FilePath, Err);
  if Result then
  begin
    FRecovery.Discard(Doc.Id);
    Fire(EV_DOC_MODIFIED, Doc);
  end;
end;

procedure TDocumentManager.Close(const Doc: IDocument);
var
  I: Integer;
  Keep: IDocument;
begin
  I := IndexOf(Doc);
  if I < 0 then Exit;
  Keep := Doc;                     { keep alive through the notifications }
  if FActive = Keep then FActive := nil;
  FRecovery.Discard(Keep.Id);
  FList.Delete(I);
  Fire(EV_DOC_CLOSED, Keep);
  Keep.Dispose;
end;

function TDocumentManager.Count: Integer;
begin
  Result := FList.Count;
end;

function TDocumentManager.Items(Index: Integer): IDocument;
begin
  Result := FList[Index] as IDocument;
end;

function TDocumentManager.IndexOf(const Doc: IDocument): Integer;
var
  I: Integer;
begin
  for I := 0 to FList.Count - 1 do
    if (FList[I] as IDocument).Id = Doc.Id then Exit(I);
  Result := -1;
end;

function TDocumentManager.FindByPath(const Path: string): IDocument;
var
  I: Integer;
  D: IDocument;
begin
  Result := nil;
  if Path = '' then Exit;
  for I := 0 to FList.Count - 1 do
  begin
    D := FList[I] as IDocument;
    if (D.FilePath <> '') and SamePath(D.FilePath, Path) then Exit(D);
  end;
end;

function TDocumentManager.GetActive: IDocument;
begin
  Result := FActive;
end;

procedure TDocumentManager.SetActive(const Doc: IDocument);
begin
  if (Doc = nil) and (FActive = nil) then Exit;
  if (Doc <> nil) and (FActive <> nil) and (Doc.Id = FActive.Id) then Exit;
  if (Doc <> nil) and (IndexOf(Doc) < 0) then Exit;
  FActive := Doc;
  Fire(EV_DOC_ACTIVATED, Doc);
end;

function TDocumentManager.DirtyCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FList.Count - 1 do
    if (FList[I] as IDocument).Modified then Inc(Result);
end;

procedure TDocumentManager.FlushRecovery;
var
  I: Integer;
  D: IDocument;
begin
  for I := 0 to FList.Count - 1 do
  begin
    D := FList[I] as IDocument;
    if D.Modified then FRecovery.Snapshot(D);
  end;
end;

procedure TDocumentManager.DiscardRecovery(const Doc: IDocument);
begin
  FRecovery.Discard(Doc.Id);
end;

function TDocumentManager.RestoreRecovered: Integer;
var
  Entries: TRecoveryEntries;
  I: Integer;
  Doc: IDocument;
begin
  Result := 0;
  Entries := FRecovery.LoadAll;
  for I := 0 to High(Entries) do
  begin
    Inc(FCounter);
    Doc := Factory.CreateDocument(FCounter);
    if Entries[I].Path <> '' then Doc.FilePath := Entries[I].Path;
    Doc.Eol := Entries[I].Eol;
    Doc.Encoding := Entries[I].Encoding;
    Doc.FinalNewline := Entries[I].FinalNewline;
    Doc.ResetContent(Entries[I].Text);
    if Entries[I].Path <> '' then Doc.DiskStamp := FFs.GetStamp(Entries[I].Path);
    Doc.GotoLine(Entries[I].CaretLine, Entries[I].CaretCol);
    Doc.Modified := True;          { it is unsaved work by definition }
    { The old snapshot is replaced by one under the new id on the next flush. }
    FRecovery.Discard(Entries[I].Id);
    FList.Add(Doc);
    Fire(EV_DOC_OPENED, Doc);
    Inc(Result);
  end;
  if Result > 0 then
  begin
    FlushRecovery;
    SetActive(FList[0] as IDocument);
  end;
end;

procedure TDocumentManager.AcknowledgeDiskState(const Doc: IDocument);
begin
  if Doc.FilePath <> '' then Doc.DiskStamp := FFs.GetStamp(Doc.FilePath);
end;

procedure TDocumentManager.ShutdownKeepRecovery;
var
  I: Integer;
  D: IDocument;
begin
  FActive := nil;
  for I := FList.Count - 1 downto 0 do
  begin
    D := FList[I] as IDocument;
    FList.Delete(I);
    D.Dispose;
  end;
end;

procedure TDocumentManager.CheckExternalChanges;
var
  I: Integer;
  D: IDocument;
  Cur: TFileStamp;
  Key, Err: string;
begin
  for I := 0 to FList.Count - 1 do
  begin
    D := FList[I] as IDocument;
    if D.FilePath = '' then Continue;
    Cur := FFs.GetStamp(D.FilePath);
    if StampsEqual(Cur, D.DiskStamp) then Continue;
    if (not D.Modified) and Cur.Exists and FSettings.GetBool('files.autoReload') then
    begin
      if Reload(D, Err) then
        FLog.Info('Reloaded (changed on disk): ' + D.FilePath)
      else
        FLog.Warn('Auto reload failed: ' + Err);
      Continue;
    end;
    Key := StampKey(Cur);
    if FNotified.Values[D.Id] = Key then Continue;     { user already knows }
    FNotified.Values[D.Id] := Key;
    Fire(EV_DOC_EXTERNAL, D);
    { Fire may have shown a dialog that closed documents: stop iterating by index. }
    Break;
  end;
end;

end.
