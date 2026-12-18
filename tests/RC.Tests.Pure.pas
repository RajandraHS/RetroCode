unit RC.Tests.Pure;
{ Tests of pure logic: codec, fuzzy, search matcher, terminal buffer,
  event bus, services, commands, module host. }
{$mode objfpc}{$H+}

interface

procedure RunPureTests;

implementation

uses
  SysUtils, Classes,
  RC.Core.Types, RC.Core.Interfaces, RC.Core.EventBus, RC.Core.Services, RC.Core.Commands,
  RC.Core.Logger, RC.Core.ModuleHost, RC.Text.Codec, RC.Text.Fuzzy,
  RC.Workspace.Search, RC.Workspace.Service, RC.Terminal.Buffer, RC.Tests.Framework;

function Bytes(const S: string): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if S <> '' then Move(S[1], Result[0], Length(S));
end;

function Str(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then Move(B[0], Result[1], Length(B));
end;

{ ---------------- codec ---------------- }

procedure T_DetectUtf8;
var Bom: Integer;
begin
  Check(DetectEncoding(Bytes('plain ascii'), Bom) = teUTF8);
  Check(DetectEncoding(Bytes('caf'#$C3#$A9), Bom) = teUTF8, 'valid multibyte utf-8');
end;

procedure T_DetectBoms;
var Bom: Integer;
begin
  Check(DetectEncoding(Bytes(#$EF#$BB#$BF'x'), Bom) = teUTF8BOM); CheckEq(3, Bom);
  Check(DetectEncoding(Bytes(#$FF#$FE'x'#0), Bom) = teUTF16LE); CheckEq(2, Bom);
  Check(DetectEncoding(Bytes(#$FE#$FF#0'x'), Bom) = teUTF16BE);
end;

procedure T_DetectLatin1;
var Bom: Integer;
begin
  Check(DetectEncoding(Bytes('caf'#$E9), Bom) = teLatin1, 'lone 0xE9 is not valid utf-8');
  Check(DetectEncoding(Bytes(#$C3), Bom) = teLatin1, 'truncated sequence');
  Check(DetectEncoding(Bytes(#$C0#$80), Bom) = teLatin1, 'overlong encoding rejected');
end;

procedure T_Roundtrip;
var
  Enc: TTextEncoding;
  S: string;
begin
  S := 'Hello '#$C3#$A9#$E2#$82#$AC' end';       { e-acute + euro sign }
  for Enc := teUTF8 to teUTF16BE do
    CheckEq(S, DecodeBytes(EncodeText(S, Enc), Enc), 'roundtrip ' + EncodingName[Enc]);
  { Latin-1 can hold e-acute but not the euro sign }
  CheckEq('caf'#$C3#$A9, DecodeBytes(EncodeText('caf'#$C3#$A9, teLatin1), teLatin1));
end;

procedure T_Utf16Strings;
{ Regression: UTF-16 decoding once returned a string tagged CP_UTF8 (UTF8Encode).
  Where the system code page is not UTF-8 (Windows) such a string no longer
  compared equal to, or concatenated cleanly with, the plain UTF-8 strings used
  everywhere else, and non-ASCII text came out garbled. }
var
  S, D: string;
  B: TBytes;
  Enc: TTextEncoding;
begin
  { U+00E9 U+20AC, then U+1F600 (outside the BMP: a surrogate pair) }
  S := 'caf'#$C3#$A9#$E2#$82#$AC' '#$F0#$9F#$98#$80' end';
  for Enc := teUTF16LE to teUTF16BE do
  begin
    D := DecodeBytes(EncodeText(S, Enc), Enc);
    CheckEq(Length(S), Length(D), 'byte length ' + EncodingName[Enc]);
    CheckEq(S, D, 'text ' + EncodingName[Enc]);
    Check(D + '!' = S + '!', 'concatenation ' + EncodingName[Enc]);
  end;
  { exact bytes: BOM, then U+00E9 and U+20AC in the requested byte order }
  B := EncodeText(#$C3#$A9#$E2#$82#$AC, teUTF16LE);
  CheckEq(Int64(6), Length(B), 'LE length');
  Check((B[0] = $FF) and (B[1] = $FE) and (B[2] = $E9) and (B[3] = $00)
    and (B[4] = $AC) and (B[5] = $20), 'LE bytes');
  B := EncodeText(#$C3#$A9#$E2#$82#$AC, teUTF16BE);
  Check((B[0] = $FE) and (B[1] = $FF) and (B[2] = $00) and (B[3] = $E9)
    and (B[4] = $20) and (B[5] = $AC), 'BE bytes');
end;

procedure T_BomWrittenAndSkipped;
var B: TBytes;
begin
  B := EncodeText('abc', teUTF8BOM);
  CheckEq(6, Length(B));
  CheckEq('abc', DecodeBytes(B, teUTF8BOM), 'BOM must not leak into the text');
end;

procedure T_CanEncode;
begin
  Check(CanEncode('caf'#$C3#$A9, teLatin1));
  Check(not CanEncode(#$E2#$82#$AC, teLatin1), 'euro sign is not Latin-1');
  Check(CanEncode(#$E2#$82#$AC, teUTF8));
end;

procedure T_Binary;
begin
  Check(LooksBinary(Bytes('ab'#0'cd')));
  Check(not LooksBinary(Bytes('text only')));
  Check(not LooksBinary(EncodeText('wide text', teUTF16LE)), 'UTF-16 is text');
end;

procedure T_Eol;
begin
  Check(DetectEol('a'#13#10'b'#13#10, eolLF) = eolCRLF);
  Check(DetectEol('a'#10'b'#10'c'#13#10, eolCRLF) = eolLF, 'majority wins');
  Check(DetectEol('a'#13'b'#13, eolLF) = eolCR);
  Check(DetectEol('no breaks', eolCRLF) = eolCRLF, 'default when no line break');
end;

procedure T_JoinLines;
var L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Add('a'); L.Add('b');
    CheckEq('a'#13#10'b', JoinLines(L, eolCRLF, False));
    CheckEq('a'#10'b'#10, JoinLines(L, eolLF, True));
    L.Clear;
    CheckEq('', JoinLines(L, eolLF, False));
  finally
    L.Free;
  end;
end;

procedure T_TrimRight;
begin
  CheckEq('abc', TrimRightSpaces('abc  '#9' '));
  CheckEq('  x', TrimRightSpaces('  x '), 'leading blanks stay');
  CheckEq('', TrimRightSpaces('   '));
end;

{ ---------------- fuzzy ---------------- }

procedure T_Fuzzy;
begin
  Check(FuzzyScore('', 'anything') = 0);
  Check(FuzzyScore('abc', 'xaybzc') >= 0, 'subsequence');
  Check(FuzzyScore('abc', 'acb') = -1, 'order matters');
  Check(FuzzyScore('main', 'src/main.pas') > FuzzyScore('main', 'src/domain_index.pas'),
    'word-start match should rank higher');
  Check(FuzzyScore('PAS', 'x.pas') >= 0, 'case-insensitive');
end;

{ ---------------- search matcher ---------------- }

procedure T_MatcherPlain;
var M: TLineMatcher; P, L: Integer;
begin
  M := TLineMatcher.Create('Foo', False, False, False);
  try
    Check(M.Find('say foo!', P, L)); CheckEq(5, P); CheckEq(3, L);
    Check(not M.Find('nothing', P, L));
  finally M.Free; end;
  M := TLineMatcher.Create('Foo', True, False, False);
  try
    Check(not M.Find('foo', P, L), 'match case');
    Check(M.Find('Foo', P, L));
  finally M.Free; end;
end;

procedure T_MatcherWholeWord;
var M: TLineMatcher; P, L: Integer;
begin
  M := TLineMatcher.Create('cat', False, True, False);
  try
    Check(not M.Find('concatenate', P, L));
    Check(M.Find('concatenate cat', P, L)); CheckEq(13, P);
    Check(not M.Find('cat_dog', P, L), 'underscore is a word character');
  finally M.Free; end;
end;

procedure T_MatcherRegex;
var M: TLineMatcher; P, L: Integer;
begin
  M := TLineMatcher.Create('a\d+', False, False, True);
  try
    Check(M.Find('x a123 y', P, L)); CheckEq(3, P); CheckEq(4, L);
  finally M.Free; end;
end;

procedure RaiseBadRegex;
var M: TLineMatcher;
begin
  M := TLineMatcher.Create('(unclosed', False, False, True);
  M.Free;
end;

procedure T_MatcherBadRegex;
begin
  CheckRaises(@RaiseBadRegex, Exception, 'invalid regex');
end;

procedure T_Globs;
begin
  Check(GlobMatch('*.pas', 'Unit1.PAS'));
  Check(not GlobMatch('*.pas', 'unit1.pp'));
  Check(GlobMatch('te?t.*', 'test.txt'));
  Check(MatchesFileMasks('a.inc', '*.pas;*.inc'));
  Check(MatchesFileMasks('anything', ''), 'empty mask = all');
  Check(not MatchesFileMasks('a.txt', '*.pas, *.inc'));
end;

procedure T_Excluded;
begin
  Check(IsExcludedName('.git', '.git;node_modules'));
  Check(IsExcludedName('NODE_MODULES', '.git;node_modules'), 'case-insensitive');
  Check(not IsExcludedName('src', '.git;node_modules'));
  Check(not IsExcludedName('node', '.git;node_modules'), 'whole names only');
end;

{ ---------------- terminal buffer ---------------- }

procedure T_BufLines;
var B: TTermBuffer;
begin
  B := TTermBuffer.Create(100);
  try
    B.Feed('one'#10'two'#10'thr');
    CheckEq(3, B.Lines.Count);
    CheckEq('one', B.Lines[0]); CheckEq('two', B.Lines[1]); CheckEq('thr', B.Lines[2]);
    B.Feed('ee');
    CheckEq('three', B.Lines[2]);
  finally B.Free; end;
end;

procedure T_BufCarriageReturn;
var B: TTermBuffer;
begin
  B := TTermBuffer.Create(100);
  try
    B.Feed('progress 10%'#13'progress 99%');
    CheckEq('progress 99%', B.Lines[0]);
    B.Feed(#13'ok');
    CheckEq('okogress 99%', B.Lines[0], 'CR overwrites in place');
  finally B.Free; end;
end;

procedure T_BufBackspaceTab;
var B: TTermBuffer;
begin
  B := TTermBuffer.Create(100);
  try
    B.Feed('abc'#8'X');
    CheckEq('abX', B.Lines[0]);
    B.Clear; B.Feed('a'#9'b');
    CheckEq('a       b', B.Lines[0], 'tab stops every 8 columns');
  finally B.Free; end;
end;

procedure T_BufAnsi;
var B: TTermBuffer;
begin
  B := TTermBuffer.Create(100);
  try
    B.Feed(#27'[31mred'#27'[0m plain'#27'[1;32m!'#27'[0m');
    CheckEq('red plain!', B.Lines[0], 'colour codes stripped');
    B.Clear;
    B.Feed(#27']0;window title'#7'after');
    CheckEq('after', B.Lines[0], 'OSC sequences stripped');
    B.Clear;
    B.Feed('abcdef'#13#27'[K'+'xy');
    CheckEq('xy', B.Lines[0], 'erase-to-end-of-line');
    B.Clear;
    B.Feed('split '#27); B.Feed('[3'); B.Feed('1mred');
    CheckEq('split red', B.Lines[0], 'sequence split across chunks');
  finally B.Free; end;
end;

procedure T_BufScrollback;
var B: TTermBuffer; I: Integer;
begin
  B := TTermBuffer.Create(10);
  try
    for I := 1 to 25 do B.Feed('line' + IntToStr(I) + #10);
    Check(B.Lines.Count <= 11, 'scrollback limit');
    CheckEq('line25', B.Lines[B.Lines.Count - 2]);
    Check(B.RemovedFront > 0, 'view is told lines were dropped');
    B.Ack;
    CheckEq(0, B.RemovedFront);
    Check(B.DirtyFrom = -1);
  finally B.Free; end;
end;

{ ---------------- event bus ---------------- }

type
  TListener = class
  public
    Hits: Integer;
    Last: string;
    Token: Integer;
    Bus: IEventBus;
    procedure OnEvent(const Topic: string; Data: TObject);
    procedure Boom(const Topic: string; Data: TObject);
    procedure SelfRemove(const Topic: string; Data: TObject);
  end;

procedure TListener.OnEvent(const Topic: string; Data: TObject);
begin
  Inc(Hits);
  Last := Topic;
end;

procedure TListener.Boom(const Topic: string; Data: TObject);
begin
  raise Exception.Create('handler failure');
end;

procedure TListener.SelfRemove(const Topic: string; Data: TObject);
begin
  Inc(Hits);
  Bus.Unsubscribe(Token);
end;

procedure T_BusBasics;
var Bus: IEventBus; L: TListener;
begin
  Bus := TEventBus.Create(TNullLogger.Create);
  L := TListener.Create;
  try
    Bus.Subscribe('a', @L.OnEvent);
    Bus.Publish('a'); Bus.Publish('b'); Bus.Publish('a');
    CheckEq(2, L.Hits);
    Bus.Subscribe('*', @L.OnEvent);
    Bus.Publish('zzz');
    CheckEq(3, L.Hits, 'wildcard');
    Bus.UnsubscribeAll(L);
    Bus.Publish('a');
    CheckEq(3, L.Hits, 'UnsubscribeAll');
  finally L.Free; end;
end;

procedure T_BusIsolation;
var Bus: IEventBus; L: TListener;
begin
  Bus := TEventBus.Create(TNullLogger.Create);
  L := TListener.Create;
  try
    Bus.Subscribe('x', @L.Boom);
    Bus.Subscribe('x', @L.OnEvent);
    Bus.Publish('x');
    CheckEq(1, L.Hits, 'a failing handler must not stop the others');
  finally L.Free; end;
end;

procedure T_BusUnsubscribeDuringPublish;
var Bus: IEventBus; L: TListener;
begin
  Bus := TEventBus.Create(TNullLogger.Create);
  L := TListener.Create;
  try
    L.Bus := Bus;
    L.Token := Bus.Subscribe('x', @L.SelfRemove);
    Bus.Publish('x'); Bus.Publish('x');
    CheckEq(1, L.Hits);
  finally L.Bus := nil; L.Free; end;
end;

{ ---------------- services / commands ---------------- }

type
  IFoo = interface ['{11111111-2222-3333-4444-555555555555}'] function Hi: string; end;
  TFoo = class(TInterfacedObject, IFoo) function Hi: string; end;
function TFoo.Hi: string; begin Result := 'hi'; end;

procedure T_Services;
var R: IServiceRegistry; S: IInterface;
begin
  R := TServiceRegistry.Create;
  Check(not R.TryGet(IFoo, S));
  R.Provide(IFoo, TFoo.Create);
  CheckEq('hi', (R.Need(IFoo) as IFoo).Hi);
end;

procedure RaiseMissingService;
var R: IServiceRegistry;
begin
  R := TServiceRegistry.Create;
  R.Need(IFoo);
end;

procedure T_ServiceMissing;
begin
  CheckRaises(@RaiseMissingService, EServiceNotFound);
end;

type
  TCmdProbe = class
  public
    Runs: Integer;
    Allowed: Boolean;
    procedure Run;
    function CanRun: Boolean;
  end;
procedure TCmdProbe.Run; begin Inc(Runs); end;
function TCmdProbe.CanRun: Boolean; begin Result := Allowed; end;

procedure T_Commands;
var C: ICommandRegistry; P: TCmdProbe; Info: TCommandInfo;
begin
  C := TCommandRegistry.Create(TNullLogger.Create);
  P := TCmdProbe.Create;
  try
    C.Add('a.b', 'Do It', 'Cat', 'Ctrl+K', @P.Run, @P.CanRun);
    P.Allowed := False;
    Check(not C.Execute('a.b'), 'disabled command does not run');
    CheckEq(0, P.Runs);
    P.Allowed := True;
    Check(C.Execute('A.B'), 'ids are case-insensitive');
    CheckEq(1, P.Runs);
    Check(not C.Execute('nope'));
    Check(C.Find('a.b', Info)); CheckEq('Ctrl+K', Info.Shortcut);
    C.Add('a.b', 'Renamed', 'Cat', '', @P.Run);       { re-registering replaces }
    CheckEq(1, C.Count);
  finally P.Free; end;
end;

{ ---------------- module host ---------------- }

var
  GOrder: string;

type
  TFakeModule = class(TInterfacedObject, IModule)
  private
    FName, FDeps: string;
  public
    constructor Create(const AName, ADeps: string);
    function Name: string;
    function Dependencies: string;
    procedure Initialize(const Ctx: IAppContext);
    procedure Start;
    procedure Stop;
  end;

constructor TFakeModule.Create(const AName, ADeps: string);
begin inherited Create; FName := AName; FDeps := ADeps; end;
function TFakeModule.Name: string; begin Result := FName; end;
function TFakeModule.Dependencies: string; begin Result := FDeps; end;
procedure TFakeModule.Initialize(const Ctx: IAppContext); begin GOrder := GOrder + 'i' + FName; end;
procedure TFakeModule.Start; begin GOrder := GOrder + 's' + FName; end;
procedure TFakeModule.Stop; begin GOrder := GOrder + 'x' + FName; end;

function MakeCtx: IAppContext;
var Log: ILogger;
begin
  Log := TNullLogger.Create;
  Result := TAppContext.Create(TServiceRegistry.Create, TEventBus.Create(Log),
    TCommandRegistry.Create(Log), Log, nil);
end;

procedure T_ModuleOrder;
var H: TModuleHost;
begin
  GOrder := '';
  H := TModuleHost.Create;
  try
    H.Add(TFakeModule.Create('c', 'b'));
    H.Add(TFakeModule.Create('a', ''));
    H.Add(TFakeModule.Create('b', 'a'));
    H.InitializeAll(MakeCtx);
    H.StartAll;
    H.StopAll;
    CheckEq('iaibicsasbscxcxbxa', GOrder, 'dependencies first, stop in reverse');
  finally H.Free; end;
end;

procedure RaiseCycle;
var H: TModuleHost;
begin
  H := TModuleHost.Create;
  try
    H.Add(TFakeModule.Create('a', 'b'));
    H.Add(TFakeModule.Create('b', 'a'));
    H.InitializeAll(MakeCtx);
  finally H.Free; end;
end;

procedure RaiseMissingDep;
var H: TModuleHost;
begin
  H := TModuleHost.Create;
  try
    H.Add(TFakeModule.Create('a', 'ghost'));
    H.InitializeAll(MakeCtx);
  finally H.Free; end;
end;

procedure T_ModuleErrors;
begin
  CheckRaises(@RaiseCycle, EModuleError, 'cycle');
  CheckRaises(@RaiseMissingDep, EModuleError, 'missing dependency');
end;

procedure RunPureTests;
begin
  Suite('Text codec');
  Test('detect utf-8', @T_DetectUtf8);
  Test('detect BOMs', @T_DetectBoms);
  Test('detect latin-1 / reject bad utf-8', @T_DetectLatin1);
  Test('encode/decode roundtrip', @T_Roundtrip);
  Test('UTF-16 text stays plain UTF-8 (all planes)', @T_Utf16Strings);
  Test('BOM written and skipped', @T_BomWrittenAndSkipped);
  Test('CanEncode guards lossy latin-1', @T_CanEncode);
  Test('binary detection', @T_Binary);
  Test('EOL detection', @T_Eol);
  Test('JoinLines', @T_JoinLines);
  Test('TrimRightSpaces', @T_TrimRight);
  Suite('Fuzzy matching');
  Test('scoring', @T_Fuzzy);
  Suite('Find in files matcher');
  Test('plain', @T_MatcherPlain);
  Test('whole word', @T_MatcherWholeWord);
  Test('regex', @T_MatcherRegex);
  Test('invalid regex raises', @T_MatcherBadRegex);
  Test('globs and masks', @T_Globs);
  Test('excluded directory names', @T_Excluded);
  Suite('Terminal buffer');
  Test('lines', @T_BufLines);
  Test('carriage return', @T_BufCarriageReturn);
  Test('backspace and tab', @T_BufBackspaceTab);
  Test('ANSI sequences', @T_BufAnsi);
  Test('scrollback limit', @T_BufScrollback);
  Suite('Event bus');
  Test('subscribe / publish / unsubscribe', @T_BusBasics);
  Test('failing handler is isolated', @T_BusIsolation);
  Test('unsubscribe while publishing', @T_BusUnsubscribeDuringPublish);
  Suite('Services and commands');
  Test('service registry', @T_Services);
  Test('missing service raises', @T_ServiceMissing);
  Test('command registry', @T_Commands);
  Suite('Module host');
  Test('dependency ordering and reverse stop', @T_ModuleOrder);
  Test('cycle and missing dependency detected', @T_ModuleErrors);
end;

end.
