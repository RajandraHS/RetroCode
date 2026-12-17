unit RC.Tests.Disk;
{ Tests that touch the real disk (in a private temp directory): atomic writes,
  settings persistence, the document manager and crash recovery. No GUI. }
{$mode objfpc}{$H+}

interface

procedure RunDiskTests;

implementation

uses
  SysUtils, Classes,
  RC.Core.Types, RC.Core.Interfaces, RC.Core.EventBus, RC.Core.Services, RC.Core.Logger,
  RC.Text.Codec, RC.Infra.FileSystem, RC.Settings.Store, RC.Documents.Manager,
  RC.Documents.Recovery, RC.Tests.Framework;

{ ------------------------------------------------------------ fakes }

type
  TFakeDoc = class(TInterfacedObject, IDocument)
  private
    FId, FPath, FLang: string;
    FLines: TStringList;
    FModified, FFinalNl, FReadOnly: Boolean;
    FEol: TEolStyle;
    FEnc: TTextEncoding;
    FStamp: TFileStamp;
    FTick: QWord;
  public
    constructor Create(ANumber: Integer);
    destructor Destroy; override;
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
    procedure Edit(const NewText: string);
  end;

  TFakeFactory = class(TInterfacedObject, IDocumentFactory)
  public
    function CreateDocument(const UntitledNumber: Integer): IDocument;
    function LanguageForFile(const FileName: string): string;
    function LanguageName(const LanguageId: string): string;
    procedure ListLanguages(Strings: TStrings);
  end;

constructor TFakeDoc.Create(ANumber: Integer);
var G: TGUID;
begin
  inherited Create;
  CreateGUID(G);
  FId := GUIDToString(G) + IntToStr(ANumber);
  FLines := TStringList.Create;
  FStamp := EmptyStamp;
  FTick := GetTickCount64;
end;
destructor TFakeDoc.Destroy; begin FLines.Free; inherited Destroy; end;
function TFakeDoc.GetId: string; begin Result := FId; end;
function TFakeDoc.GetFilePath: string; begin Result := FPath; end;
procedure TFakeDoc.SetFilePath(const Value: string); begin FPath := Value; end;
function TFakeDoc.GetTitle: string; begin Result := ExtractFileName(FPath); end;
function TFakeDoc.GetModified: Boolean; begin Result := FModified; end;
procedure TFakeDoc.SetModified(Value: Boolean); begin FModified := Value; end;
function TFakeDoc.GetEol: TEolStyle; begin Result := FEol; end;
procedure TFakeDoc.SetEol(Value: TEolStyle); begin FEol := Value; end;
function TFakeDoc.GetEncoding: TTextEncoding; begin Result := FEnc; end;
procedure TFakeDoc.SetEncoding(Value: TTextEncoding); begin FEnc := Value; end;
function TFakeDoc.GetFinalNewline: Boolean; begin Result := FFinalNl; end;
procedure TFakeDoc.SetFinalNewline(Value: Boolean); begin FFinalNl := Value; end;
function TFakeDoc.GetLanguageId: string; begin Result := FLang; end;
procedure TFakeDoc.SetLanguageId(const Value: string); begin FLang := Value; end;
function TFakeDoc.GetStamp: TFileStamp; begin Result := FStamp; end;
procedure TFakeDoc.SetStamp(const Value: TFileStamp); begin FStamp := Value; end;
function TFakeDoc.GetLastEditTick: QWord; begin Result := FTick; end;
function TFakeDoc.GetLines: TStrings; begin Result := FLines; end;
function TFakeDoc.GetView: TComponent; begin Result := nil; end;
function TFakeDoc.GetCaretLine: Integer; begin Result := 1; end;
function TFakeDoc.GetCaretCol: Integer; begin Result := 1; end;
function TFakeDoc.GetReadOnly: Boolean; begin Result := FReadOnly; end;
procedure TFakeDoc.SetReadOnly(Value: Boolean); begin FReadOnly := Value; end;
procedure TFakeDoc.ResetContent(const Text: string);
begin FLines.Text := Text; FModified := False; Inc(FTick); end;
procedure TFakeDoc.GotoLine(Line, Col: Integer); begin end;
procedure TFakeDoc.FocusView; begin end;
procedure TFakeDoc.TrimTrailingWhitespace;
var I: Integer;
begin for I := 0 to FLines.Count - 1 do FLines[I] := TrimRightSpaces(FLines[I]); end;
procedure TFakeDoc.Dispose; begin end;
procedure TFakeDoc.Edit(const NewText: string);
begin FLines.Text := NewText; FModified := True; Inc(FTick); end;

function TFakeFactory.CreateDocument(const UntitledNumber: Integer): IDocument;
begin Result := TFakeDoc.Create(UntitledNumber) as IDocument; end;
function TFakeFactory.LanguageForFile(const FileName: string): string; begin Result := 'plaintext'; end;
function TFakeFactory.LanguageName(const LanguageId: string): string; begin Result := 'Plain'; end;
procedure TFakeFactory.ListLanguages(Strings: TStrings); begin end;

type
  TCatcher = class
  public
    External: Integer;
    Changed: Integer;
    procedure OnExternal(const Topic: string; Data: TObject);
    procedure OnChanged(const Topic: string; Data: TObject);
  end;
procedure TCatcher.OnExternal(const Topic: string; Data: TObject); begin Inc(External); end;
procedure TCatcher.OnChanged(const Topic: string; Data: TObject); begin Inc(Changed); end;

{ ------------------------------------------------------------ fixture }

var
  GDir: string;
  GFs: IFileSystem;
  GLog: ILogger;
  GBus: IEventBus;
  GStore: TSettingsStore;
  GSettings: ISettings;
  GServices: IServiceRegistry;
  GMgr: IDocumentManager;

procedure DefineAll(S: ISettings);
begin
  S.Define(BoolDef('files.trimTrailingWhitespace', 'F', 't', '', False));
  S.Define(BoolDef('files.insertFinalNewline', 'F', 't', '', False));
  S.Define(EnumDef('files.eol', 'F', 't', '', 'Auto,LF,CRLF', 'LF'));
  S.Define(EnumDef('files.encoding', 'F', 't', '', '"UTF-8","UTF-8 with BOM"', 'UTF-8'));
  S.Define(IntDef('files.maxSizeMB', 'F', 't', '', 64, 1, 2048));
  S.Define(BoolDef('files.autoReload', 'F', 't', '', True));
end;

function NewManager: IDocumentManager;
begin
  Result := TDocumentManager.Create(GServices, GFs, GBus, GSettings, GLog);
end;

procedure Setup;
begin
  GDir := IncludeTrailingPathDelimiter(GetTempDir) + 'rctest-' + IntToStr(GetTickCount64 mod 10000000) +
    '-' + IntToStr(Random(100000)) + PathDelim;
  ForceDirectories(GDir + 'cfg');
  GLog := TNullLogger.Create;
  GFs := TDiskFileSystem.Create(GDir + 'cfg');
  GBus := TEventBus.Create(GLog);
  GStore := TSettingsStore.Create(GFs, GLog, GBus);
  GSettings := GStore;
  DefineAll(GSettings);
  GServices := TServiceRegistry.Create;
  GServices.Provide(IDocumentFactory, TFakeFactory.Create);
  GMgr := NewManager;
end;

procedure RemoveTree(const Dir: string);
var
  SR: TSearchRec;
begin
  if FindFirst(Dir + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then RemoveTree(Dir + SR.Name + PathDelim)
      else DeleteFile(Dir + SR.Name);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
  RemoveDir(Dir);
end;

procedure Teardown;
begin
  GMgr := nil;
  GSettings := nil;
  GStore := nil;
  GFs := nil;
  RemoveTree(GDir);
end;

function Raw(const S: string): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if S <> '' then Move(S[1], Result[0], Length(S));
end;

procedure WriteRaw(const Name: string; const B: TBytes);
var FS: TFileStream;
begin
  FS := TFileStream.Create(GDir + Name, fmCreate);
  try
    if Length(B) > 0 then FS.WriteBuffer(B[0], Length(B));
  finally FS.Free; end;
end;

function ReadRaw(const Name: string): string;
var B: TBytes;
begin
  B := GFs.ReadAllBytes(GDir + Name);
  SetLength(Result, Length(B));
  if Length(B) > 0 then Move(B[0], Result[1], Length(B));
end;

function CountTempLitter: Integer;
var SR: TSearchRec;
begin
  Result := 0;
  if FindFirst(GDir + '.*', faAnyFile, SR) = 0 then
  begin
    repeat
      if Pos('.rc-tmp-', SR.Name) > 0 then Inc(Result);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
end;

{ ------------------------------------------------------------ file system }

procedure T_AtomicWrite;
begin
  Setup;
  try
    GFs.WriteAllBytesAtomic(GDir + 'a.txt', Raw('first'));
    CheckEq('first', ReadRaw('a.txt'));
    GFs.WriteAllBytesAtomic(GDir + 'a.txt', Raw('second, longer'));
    CheckEq('second, longer', ReadRaw('a.txt'));
    GFs.WriteAllBytesAtomic(GDir + 'a.txt', Raw(''));
    CheckEq('', ReadRaw('a.txt'), 'empty write');
    CheckEq(0, CountTempLitter, 'no temp files left behind');
  finally Teardown; end;
end;

procedure T_AtomicWriteFailure;
var Raised: Boolean;
begin
  Setup;
  try
    GFs.WriteAllBytesAtomic(GDir + 'keep.txt', Raw('precious'));
    Raised := False;
    try
      GFs.WriteAllBytesAtomic(GDir + 'no-such-dir' + PathDelim + 'x.txt', Raw('data'));
    except
      on EFileSystemError do Raised := True;
    end;
    Check(Raised, 'writing into a missing directory must raise EFileSystemError');
    CheckEq('precious', ReadRaw('keep.txt'));
  finally Teardown; end;
end;

procedure T_ReadMissing;
var Raised: Boolean;
begin
  Setup;
  try
    Raised := False;
    try GFs.ReadAllBytes(GDir + 'ghost.txt'); except on EFileSystemError do Raised := True; end;
    Check(Raised);
    Check(not GFs.GetStamp(GDir + 'ghost.txt').Exists);
  finally Teardown; end;
end;

procedure T_Stamp;
var A, B: TFileStamp;
begin
  Setup;
  try
    GFs.WriteAllBytesAtomic(GDir + 's.txt', Raw('12345'));
    A := GFs.GetStamp(GDir + 's.txt');
    Check(A.Exists); CheckEq(5, A.Size);
    GFs.WriteAllBytesAtomic(GDir + 's.txt', Raw('1234567890'));
    B := GFs.GetStamp(GDir + 's.txt');
    Check(not StampsEqual(A, B), 'a change must be detectable');
  finally Teardown; end;
end;

{ ------------------------------------------------------------ settings }

procedure T_SettingsDefaultsAndClamp;
begin
  Setup;
  try
    CheckEq(64, GSettings.GetInt('files.maxSizeMB'));
    GSettings.SetInt('files.maxSizeMB', 999999);
    CheckEq(2048, GSettings.GetInt('files.maxSizeMB'), 'clamped to max');
    GSettings.SetInt('files.maxSizeMB', -5);
    CheckEq(1, GSettings.GetInt('files.maxSizeMB'), 'clamped to min');
    GSettings.SetStr('files.eol', 'banana');
    CheckEq('LF', GSettings.GetStr('files.eol'), 'invalid enum falls back to default');
    Check(GSettings.IsDefault('files.eol'));
    GSettings.ResetToDefault('files.maxSizeMB');
    Check(GSettings.IsDefault('files.maxSizeMB'));
  finally Teardown; end;
end;

procedure T_SettingsPersistence;
var S2: TSettingsStore; I2: ISettings;
begin
  Setup;
  try
    GSettings.SetBool('files.trimTrailingWhitespace', True);
    GSettings.SetStr('files.eol', 'CRLF');
    GSettings.Save;
    S2 := TSettingsStore.Create(GFs, GLog, GBus);
    I2 := S2;
    DefineAll(I2);
    S2.Load;
    Check(I2.GetBool('files.trimTrailingWhitespace'));
    CheckEq('CRLF', I2.GetStr('files.eol'));
    Check(I2.IsDefault('files.autoReload'));
  finally I2 := nil; Teardown; end;
end;

procedure T_SettingsUnknownKeysSurvive;
var S2: TSettingsStore; I2: ISettings; Txt: string;
begin
  Setup;
  try
    WriteRaw('cfg' + PathDelim + 'settings.json', Raw('{"future.feature": "keep me", "files.eol": "CRLF"}'));
    S2 := TSettingsStore.Create(GFs, GLog, GBus);
    I2 := S2;
    DefineAll(I2);
    S2.Load;
    I2.SetBool('files.autoReload', False);     { forces a save }
    I2.Save;
    Txt := ReadRaw('cfg' + PathDelim + 'settings.json');
    Check(Pos('future.feature', Txt) > 0, 'unknown key must survive a save');
  finally I2 := nil; Teardown; end;
end;

procedure T_SettingsCorruptFile;
var S2: TSettingsStore; I2: ISettings; SR: TSearchRec; Found: Boolean;
begin
  Setup;
  try
    WriteRaw('cfg' + PathDelim + 'settings.json', Raw('{ this is not json'));
    S2 := TSettingsStore.Create(GFs, GLog, GBus);
    I2 := S2;
    DefineAll(I2);
    S2.Load;
    CheckEq('LF', I2.GetStr('files.eol'), 'defaults after a corrupt file');
    Found := False;
    if FindFirst(GDir + 'cfg' + PathDelim + 'settings.json.corrupt-*', faAnyFile, SR) = 0 then
    begin Found := True; FindClose(SR); end;
    Check(Found, 'the corrupt file must be kept aside, not destroyed');
  finally I2 := nil; Teardown; end;
end;

procedure T_SettingsEvents;
var C: TCatcher;
begin
  Setup;
  C := TCatcher.Create;
  try
    GBus.Subscribe(EV_SETTINGS_CHANGED, @C.OnChanged);
    GSettings.SetInt('files.maxSizeMB', 10);
    GSettings.SetInt('files.maxSizeMB', 10);        { same value: no event }
    GSettings.ResetToDefault('files.maxSizeMB');
    CheckEq(2, C.Changed);
  finally GBus.UnsubscribeAll(C); C.Free; Teardown; end;
end;

{ ------------------------------------------------------------ documents }

procedure RoundtripCase(const Name, Content: string);
var Doc: IDocument; Err: string;
begin
  WriteRaw(Name, Raw(Content));
  Check(GMgr.OpenFile(GDir + Name, Doc, Err), Name + ': open failed: ' + Err);
  Check(not Doc.Modified, Name + ': freshly opened file must not be modified');
  Check(GMgr.Save(Doc, Err), Name + ': save failed: ' + Err);
  CheckEq(Content, ReadRaw(Name), Name + ': an unedited save must be byte-identical');
  GMgr.Close(Doc);
end;

procedure T_ByteExactRoundtrip;
begin
  Setup;
  try
    RoundtripCase('lf-final.txt', 'a'#10'b'#10);
    RoundtripCase('crlf-nofinal.txt', 'a'#13#10'b');
    RoundtripCase('bom.txt', #$EF#$BB#$BF'caf'#$C3#$A9#10);
    RoundtripCase('utf16le.txt', #$FF#$FE'h'#0'i'#0#13#0#10#0'x'#0);
    RoundtripCase('latin1.txt', 'caf'#$E9#10);
    RoundtripCase('empty.txt', '');
    RoundtripCase('only-newline.txt', #10);
    RoundtripCase('cr-only.txt', 'a'#13'b'#13);
    RoundtripCase('trailing-spaces.txt', 'x   '#10'y'#9#10);
  finally Teardown; end;
end;

procedure T_MixedEndingsNormalised;
var Doc: IDocument; Err: string;
begin
  Setup;
  try
    WriteRaw('mixed.txt', Raw('a'#13#10'b'#10'c'#13#10));
    GMgr.OpenFile(GDir + 'mixed.txt', Doc, Err);
    Check(Doc.Eol = eolCRLF, 'dominant ending is kept');
    GMgr.Save(Doc, Err);
    CheckEq('a'#13#10'b'#13#10'c'#13#10, ReadRaw('mixed.txt'));
  finally Teardown; end;
end;

procedure T_SaveEditedAndTrim;
var Doc: IDocument; Err: string;
begin
  Setup;
  try
    WriteRaw('e.txt', Raw('one'#10));
    GMgr.OpenFile(GDir + 'e.txt', Doc, Err);
    (Doc as TFakeDoc).Edit('one  '#10'two   ');
    GSettings.SetBool('files.trimTrailingWhitespace', True);
    GSettings.SetBool('files.insertFinalNewline', True);
    Check(GMgr.Save(Doc, Err), Err);
    CheckEq('one'#10'two'#10, ReadRaw('e.txt'), 'trim + final newline on manual save');
    Check(not Doc.Modified);
    (Doc as TFakeDoc).Edit('three   ');
    Doc.FinalNewline := False;        { forced to True by the previous manual save }
    Check(GMgr.SaveQuiet(Doc, Err), Err);
    CheckEq('three   ', ReadRaw('e.txt'), 'SaveQuiet (auto save) must not trim');
  finally Teardown; end;
end;

procedure T_SaveConflict;
var Doc: IDocument; Err: string;
begin
  Setup;
  try
    WriteRaw('c.txt', Raw('original'#10));
    GMgr.OpenFile(GDir + 'c.txt', Doc, Err);
    WriteRaw('c.txt', Raw('changed behind our back, longer'#10));
    (Doc as TFakeDoc).Edit('my edit');
    Check(not GMgr.Save(Doc, Err), 'must refuse to overwrite');
    CheckEq(ERR_SAVE_CONFLICT, Err);
    CheckEq('changed behind our back, longer'#10, ReadRaw('c.txt'), 'disk untouched');
    Check(Doc.Modified, 'document keeps its unsaved state');
    Check(GMgr.SaveForced(Doc, Err), Err);
    CheckEq('my edit'#10, ReadRaw('c.txt'), 'the original final newline is preserved');
  finally Teardown; end;
end;

procedure T_LossyLatin1Refused;
var Doc: IDocument; Err: string;
begin
  Setup;
  try
    WriteRaw('l.txt', Raw('caf'#$E9#10));
    GMgr.OpenFile(GDir + 'l.txt', Doc, Err);
    Check(Doc.Encoding = teLatin1);
    (Doc as TFakeDoc).Edit('euro '#$E2#$82#$AC);
    Check(not GMgr.Save(Doc, Err), 'data loss must be refused');
    CheckEq('caf'#$E9#10, ReadRaw('l.txt'), 'file untouched');
    Doc.Encoding := teUTF8;
    Check(GMgr.Save(Doc, Err), Err);
    CheckEq('euro '#$E2#$82#$AC#10, ReadRaw('l.txt'), 'saved as UTF-8, final newline preserved');
  finally Teardown; end;
end;

procedure T_OpenErrors;
var Doc: IDocument; Err: string; B: TBytes;
begin
  Setup;
  try
    Check(not GMgr.OpenFile(GDir + 'missing.txt', Doc, Err)); Check(Err <> '');
    WriteRaw('bin.dat', Raw('MZ'#0#0#0'binary'));
    Check(not GMgr.OpenFile(GDir + 'bin.dat', Doc, Err)); Check(Pos('binary', Err) > 0);
    SetLength(B, 2 * 1024 * 1024 + 10);
    FillChar(B[0], Length(B), Ord('x'));
    WriteRaw('big.txt', B);
    GSettings.SetInt('files.maxSizeMB', 1);
    Check(not GMgr.OpenFile(GDir + 'big.txt', Doc, Err), 'over the size limit');
    CheckEq(0, GMgr.Count, 'failed opens leave nothing behind');
  finally Teardown; end;
end;

procedure T_SaveAs;
var Doc, Other: IDocument; Err: string;
begin
  Setup;
  try
    Doc := GMgr.NewDocument;
    (Doc as TFakeDoc).Edit('fresh');
    Check(not GMgr.Save(Doc, Err), 'untitled has no path');
    Check(GMgr.SaveAs(Doc, GDir + 'new.txt', Err), Err);
    CheckEq('fresh', ReadRaw('new.txt'));
    CheckEq(GDir + 'new.txt', Doc.FilePath);
    Check(not Doc.Modified);
    WriteRaw('taken.txt', Raw('x'));
    GMgr.OpenFile(GDir + 'taken.txt', Other, Err);
    Check(not GMgr.SaveAs(Doc, GDir + 'taken.txt', Err), 'target open in another tab');
    CheckEq(GDir + 'new.txt', Doc.FilePath, 'failed SaveAs keeps the old path');
  finally Teardown; end;
end;

procedure T_OpenSameFileTwice;
var A, B: IDocument; Err: string;
begin
  Setup;
  try
    WriteRaw('same.txt', Raw('x'));
    GMgr.OpenFile(GDir + 'same.txt', A, Err);
    GMgr.OpenFile(GDir + 'same.txt', B, Err);
    CheckEq(1, GMgr.Count);
    Check(A.Id = B.Id);
  finally Teardown; end;
end;

{ ------------------------------------------------------------ recovery }

procedure T_RecoveryAfterCrash;
var Doc: IDocument; Err: string; Mgr2: IDocumentManager; Restored: IDocument;
begin
  Setup;
  try
    WriteRaw('r.txt', Raw('disk version'#10));
    GMgr.OpenFile(GDir + 'r.txt', Doc, Err);
    (Doc as TFakeDoc).Edit('unsaved work'#10'line 2');
    Doc.FinalNewline := False;
    GMgr.FlushRecovery;
    { simulate a crash: the manager vanishes without any shutdown }
    Mgr2 := NewManager;
    CheckEq(1, Mgr2.RestoreRecovered, 'one document must come back');
    Restored := Mgr2.Items(0);
    CheckEq(2, Restored.Lines.Count);
    CheckEq('unsaved work', Restored.Lines[0], 'text restored');
    CheckEq('line 2', Restored.Lines[1], 'text restored');
    Check(not Restored.FinalNewline, 'final-newline flag restored');
    Check(Restored.Modified, 'restored work is flagged unsaved');
    CheckEq(GDir + 'r.txt', Restored.FilePath);
    CheckEq('disk version'#10, ReadRaw('r.txt'), 'the file on disk was never touched');
  finally Mgr2 := nil; Teardown; end;
end;

procedure T_RecoveryUntitled;
var Doc: IDocument; Mgr2: IDocumentManager;
begin
  Setup;
  try
    Doc := GMgr.NewDocument;
    (Doc as TFakeDoc).Edit('scratch notes');
    GMgr.FlushRecovery;
    Mgr2 := NewManager;
    CheckEq(1, Mgr2.RestoreRecovered);
    CheckEq('', Mgr2.Items(0).FilePath);
    CheckEq('scratch notes', Trim(Mgr2.Items(0).Lines.Text));
  finally Mgr2 := nil; Teardown; end;
end;

procedure T_RecoveryClearedBySave;
var Doc: IDocument; Err: string; Mgr2: IDocumentManager;
begin
  Setup;
  try
    WriteRaw('s.txt', Raw('a'));
    GMgr.OpenFile(GDir + 's.txt', Doc, Err);
    (Doc as TFakeDoc).Edit('b');
    GMgr.FlushRecovery;
    GMgr.Save(Doc, Err);
    Mgr2 := NewManager;
    CheckEq(0, Mgr2.RestoreRecovered, 'a saved document needs no recovery');
  finally Mgr2 := nil; Teardown; end;
end;

procedure T_RecoveryClearedByClose;
var Doc: IDocument; Err: string; Mgr2: IDocumentManager;
begin
  Setup;
  try
    WriteRaw('d.txt', Raw('a'));
    GMgr.OpenFile(GDir + 'd.txt', Doc, Err);
    (Doc as TFakeDoc).Edit('b');
    GMgr.FlushRecovery;
    GMgr.Close(Doc);          { explicit "don't save" }
    Mgr2 := NewManager;
    CheckEq(0, Mgr2.RestoreRecovered);
  finally Mgr2 := nil; Teardown; end;
end;

procedure T_RecoveryKeptOnShutdown;
var Doc: IDocument; Err: string; Mgr2: IDocumentManager;
begin
  Setup;
  try
    WriteRaw('k.txt', Raw('a'));
    GMgr.OpenFile(GDir + 'k.txt', Doc, Err);
    (Doc as TFakeDoc).Edit('keep me');
    GMgr.FlushRecovery;
    GMgr.ShutdownKeepRecovery;
    CheckEq(0, GMgr.Count);
    Mgr2 := NewManager;
    CheckEq(1, Mgr2.RestoreRecovered, 'hot exit keeps unsaved work');
  finally Mgr2 := nil; Teardown; end;
end;

procedure T_RecoveryUnreadableKept;
var Mgr2: IDocumentManager;
begin
  Setup;
  try
    ForceDirectories(GDir + 'cfg' + PathDelim + 'recovery');
    WriteRaw('cfg' + PathDelim + 'recovery' + PathDelim + 'bad.rcv.json', Raw('not json at all'));
    Mgr2 := NewManager;
    CheckEq(0, Mgr2.RestoreRecovered, 'garbage is skipped, not fatal');
    Check(GFs.FileExists(GDir + 'cfg' + PathDelim + 'recovery' + PathDelim + 'bad.rcv.json'),
      'unreadable recovery data is kept for manual rescue');
  finally Mgr2 := nil; Teardown; end;
end;

{ ------------------------------------------------------------ external changes }

procedure T_ExternalAutoReload;
var Doc: IDocument; Err: string;
begin
  Setup;
  try
    WriteRaw('x.txt', Raw('v1'#10));
    GMgr.OpenFile(GDir + 'x.txt', Doc, Err);
    WriteRaw('x.txt', Raw('version two, changed'#10));
    GMgr.CheckExternalChanges;
    CheckEq('version two, changed', Trim(Doc.Lines.Text), 'unmodified document follows the disk');
    Check(not Doc.Modified);
  finally Teardown; end;
end;

procedure T_ExternalConflictNotifiedOnce;
var Doc: IDocument; Err: string; C: TCatcher;
begin
  Setup;
  C := TCatcher.Create;
  try
    GBus.Subscribe(EV_DOC_EXTERNAL, @C.OnExternal);
    WriteRaw('y.txt', Raw('v1'#10));
    GMgr.OpenFile(GDir + 'y.txt', Doc, Err);
    (Doc as TFakeDoc).Edit('my unsaved edit');
    WriteRaw('y.txt', Raw('someone else changed this file'#10));
    GMgr.CheckExternalChanges;
    GMgr.CheckExternalChanges;
    GMgr.CheckExternalChanges;
    CheckEq(1, C.External, 'the user is asked once, not on every poll');
    CheckEq('my unsaved edit', Trim(Doc.Lines.Text), 'unsaved edits are never auto-replaced');
    GMgr.AcknowledgeDiskState(Doc);
    Check(GMgr.Save(Doc, Err), 'after acknowledging, saving is allowed: ' + Err);
  finally GBus.UnsubscribeAll(C); C.Free; Teardown; end;
end;

procedure T_ExternalDeleted;
var Doc: IDocument; Err: string; C: TCatcher;
begin
  Setup;
  C := TCatcher.Create;
  try
    GBus.Subscribe(EV_DOC_EXTERNAL, @C.OnExternal);
    WriteRaw('z.txt', Raw('v1'));
    GMgr.OpenFile(GDir + 'z.txt', Doc, Err);
    DeleteFile(GDir + 'z.txt');
    GMgr.CheckExternalChanges;
    CheckEq(1, C.External, 'deletion is reported');
    Check(Doc.Lines.Count > 0, 'content stays in the editor');
    Check(GMgr.Save(Doc, Err), 'saving recreates the file: ' + Err);
    Check(GFs.FileExists(GDir + 'z.txt'));
  finally GBus.UnsubscribeAll(C); C.Free; Teardown; end;
end;

procedure RunDiskTests;
begin
  Randomize;
  Suite('File system');
  Test('atomic write leaves no litter', @T_AtomicWrite);
  Test('failed write keeps the old file', @T_AtomicWriteFailure);
  Test('reading a missing file', @T_ReadMissing);
  Test('stamps detect changes', @T_Stamp);
  Suite('Settings store');
  Test('defaults, clamping, enum validation', @T_SettingsDefaultsAndClamp);
  Test('persistence', @T_SettingsPersistence);
  Test('unknown keys survive', @T_SettingsUnknownKeysSurvive);
  Test('corrupt file is kept aside', @T_SettingsCorruptFile);
  Test('change events only on real changes', @T_SettingsEvents);
  Suite('Document manager');
  Test('byte-exact roundtrip (LF/CRLF/CR/BOM/UTF-16/Latin-1/empty)', @T_ByteExactRoundtrip);
  Test('mixed line endings are normalised to the dominant one', @T_MixedEndingsNormalised);
  Test('trim / final newline / quiet save', @T_SaveEditedAndTrim);
  Test('save conflict refuses to overwrite', @T_SaveConflict);
  Test('lossy Latin-1 save is refused', @T_LossyLatin1Refused);
  Test('open errors (missing, binary, too big)', @T_OpenErrors);
  Test('save as', @T_SaveAs);
  Test('same file opens once', @T_OpenSameFileTwice);
  Suite('Crash recovery (hot exit)');
  Test('restores unsaved edits after a crash', @T_RecoveryAfterCrash);
  Test('restores untitled documents', @T_RecoveryUntitled);
  Test('saving clears the snapshot', @T_RecoveryClearedBySave);
  Test('closing without saving clears the snapshot', @T_RecoveryClearedByClose);
  Test('normal exit keeps unsaved work', @T_RecoveryKeptOnShutdown);
  Test('unreadable snapshots are skipped and kept', @T_RecoveryUnreadableKept);
  Suite('External file changes');
  Test('unmodified document reloads silently', @T_ExternalAutoReload);
  Test('conflict is reported once and never auto-overwritten', @T_ExternalConflictNotifiedOnce);
  Test('deleted file is reported, content kept', @T_ExternalDeleted);
end;

end.
