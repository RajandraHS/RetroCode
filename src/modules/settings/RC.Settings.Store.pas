unit RC.Settings.Store;
{ ISettings implementation backed by one JSON file.

  * Only values that differ from their default are written (small, diff-friendly).
  * Unknown keys are preserved, so downgrading never destroys newer settings.
  * A corrupt file is moved aside (never silently overwritten) and defaults are used.
  * Values are validated on read: a hand-edited bad value can't crash a module. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, fpjson, jsonparser,
  RC.Core.Types, RC.Core.Interfaces;

type
  TSettingsStore = class(TInterfacedObject, ISettings)
  private
    FFs: IFileSystem;
    FLog: ILogger;
    FEvents: IEventBus;
    FPath: string;
    FDefs: array of TSettingDef;
    FValues: TStringList;      { Key=Value, only explicit (non default) overrides + unknown keys }
    FDirty: Boolean;
    function DefIndex(const Key: string): Integer;
    function RawValue(const Key: string; out Def: TSettingDef): string;
    procedure Store(const Key, Value: string);
    procedure Notify(const Key: string);
    function Normalize(const Def: TSettingDef; const V: string): string;
  public
    constructor Create(const AFs: IFileSystem; const ALog: ILogger; const AEvents: IEventBus;
      const AFileName: string = 'settings.json');
    destructor Destroy; override;
    procedure Load;

    procedure Define(const Def: TSettingDef);
    function DefinitionCount: Integer;
    function DefinitionAt(Index: Integer): TSettingDef;
    function FindDefinition(const Key: string; out Def: TSettingDef): Boolean;
    function GetBool(const Key: string): Boolean;
    function GetInt(const Key: string): Integer;
    function GetStr(const Key: string): string;
    procedure SetBool(const Key: string; Value: Boolean);
    procedure SetInt(const Key: string; Value: Integer);
    procedure SetStr(const Key: string; const Value: string);
    function IsDefault(const Key: string): Boolean;
    procedure ResetToDefault(const Key: string);
    procedure Save;
  end;

{ Convenience builders used by modules when defining settings. }
function BoolDef(const Key, Category, Title, Hint: string; Default: Boolean): TSettingDef;
function IntDef(const Key, Category, Title, Hint: string; Default, MinV, MaxV: Integer): TSettingDef;
function StrDef(const Key, Category, Title, Hint, Default: string): TSettingDef;
function EnumDef(const Key, Category, Title, Hint, Choices, Default: string): TSettingDef;
function FontDef(const Key, Category, Title, Hint, Default: string): TSettingDef;
function HiddenDef(const Key, Default: string): TSettingDef;

implementation

function MakeDef(const Key, Category, Title, Hint: string; Kind: TSettingKind;
  const Default: string): TSettingDef;
begin
  Result.Key := Key;
  Result.Category := Category;
  Result.Title := Title;
  Result.Hint := Hint;
  Result.Kind := Kind;
  Result.Default := Default;
  Result.MinVal := 0;
  Result.MaxVal := 0;
  Result.Choices := '';
  Result.Hidden := False;
end;

function BoolDef(const Key, Category, Title, Hint: string; Default: Boolean): TSettingDef;
begin
  Result := MakeDef(Key, Category, Title, Hint, skBool, LowerCase(BoolToStr(Default, True)));
end;

function IntDef(const Key, Category, Title, Hint: string; Default, MinV, MaxV: Integer): TSettingDef;
begin
  Result := MakeDef(Key, Category, Title, Hint, skInt, IntToStr(Default));
  Result.MinVal := MinV;
  Result.MaxVal := MaxV;
end;

function StrDef(const Key, Category, Title, Hint, Default: string): TSettingDef;
begin
  Result := MakeDef(Key, Category, Title, Hint, skString, Default);
end;

function EnumDef(const Key, Category, Title, Hint, Choices, Default: string): TSettingDef;
begin
  Result := MakeDef(Key, Category, Title, Hint, skEnum, Default);
  Result.Choices := Choices;
end;

function FontDef(const Key, Category, Title, Hint, Default: string): TSettingDef;
begin
  Result := MakeDef(Key, Category, Title, Hint, skFont, Default);
end;

function HiddenDef(const Key, Default: string): TSettingDef;
begin
  Result := MakeDef(Key, '', Key, '', skString, Default);
  Result.Hidden := True;
end;

{ TSettingsStore }

constructor TSettingsStore.Create(const AFs: IFileSystem; const ALog: ILogger;
  const AEvents: IEventBus; const AFileName: string);
begin
  inherited Create;
  FFs := AFs;
  FLog := ALog;
  FEvents := AEvents;
  FPath := FFs.ConfigDir + AFileName;
  FValues := TStringList.Create;
  FValues.CaseSensitive := True;
  FValues.NameValueSeparator := #1;   { keys and values may contain '=' }
end;

destructor TSettingsStore.Destroy;
begin
  FValues.Free;
  inherited Destroy;
end;

function TSettingsStore.DefIndex(const Key: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FDefs) do
    if FDefs[I].Key = Key then Exit(I);
  Result := -1;
end;

procedure TSettingsStore.Define(const Def: TSettingDef);
var
  I: Integer;
begin
  I := DefIndex(Def.Key);
  if I < 0 then
  begin
    I := Length(FDefs);
    SetLength(FDefs, I + 1);
  end;
  FDefs[I] := Def;
end;

function TSettingsStore.DefinitionCount: Integer;
begin
  Result := Length(FDefs);
end;

function TSettingsStore.DefinitionAt(Index: Integer): TSettingDef;
begin
  Result := FDefs[Index];
end;

function TSettingsStore.FindDefinition(const Key: string; out Def: TSettingDef): Boolean;
var
  I: Integer;
begin
  I := DefIndex(Key);
  Result := I >= 0;
  if Result then Def := FDefs[I];
end;

function TSettingsStore.Normalize(const Def: TSettingDef; const V: string): string;
var
  N: Integer;
  L: TStringList;
begin
  Result := V;
  case Def.Kind of
    skBool:
      if SameText(V, 'true') or (V = '1') then Result := 'true'
      else if SameText(V, 'false') or (V = '0') then Result := 'false'
      else Result := Def.Default;
    skInt:
      begin
        if not TryStrToInt(Trim(V), N) then N := StrToIntDef(Def.Default, 0);
        if N < Def.MinVal then N := Def.MinVal;
        if N > Def.MaxVal then N := Def.MaxVal;
        Result := IntToStr(N);
      end;
    skEnum:
      begin
        L := TStringList.Create;
        try
          L.CommaText := Def.Choices;
          if L.IndexOf(V) < 0 then Result := Def.Default;
        finally
          L.Free;
        end;
      end;
  end;
end;

function TSettingsStore.RawValue(const Key: string; out Def: TSettingDef): string;
var
  I: Integer;
begin
  I := DefIndex(Key);
  if I < 0 then
    raise ERetroError.Create('Unknown setting: ' + Key);   { a programming error: fail loudly }
  Def := FDefs[I];
  I := FValues.IndexOfName(Key);
  if I >= 0 then
    Result := Normalize(Def, FValues.ValueFromIndex[I])
  else
    Result := Def.Default;
end;

function TSettingsStore.GetBool(const Key: string): Boolean;
var
  D: TSettingDef;
begin
  Result := SameText(RawValue(Key, D), 'true');
end;

function TSettingsStore.GetInt(const Key: string): Integer;
var
  D: TSettingDef;
begin
  Result := StrToIntDef(RawValue(Key, D), StrToIntDef(D.Default, 0));
end;

function TSettingsStore.GetStr(const Key: string): string;
var
  D: TSettingDef;
begin
  Result := RawValue(Key, D);
end;

procedure TSettingsStore.Notify(const Key: string);
var
  Data: TSettingChangeData;
begin
  if FEvents = nil then Exit;
  Data := TSettingChangeData.Create;
  try
    Data.Key := Key;
    FEvents.Publish(EV_SETTINGS_CHANGED, Data);
  finally
    Data.Free;
  end;
end;

procedure TSettingsStore.Store(const Key, Value: string);
var
  Def: TSettingDef;
  Old: string;
  I: Integer;
  V: string;
begin
  Old := RawValue(Key, Def);
  V := Normalize(Def, Value);
  if V = Old then Exit;
  I := FValues.IndexOfName(Key);
  if V = Def.Default then
  begin
    if I >= 0 then FValues.Delete(I);
  end
  else if I >= 0 then
    FValues.ValueFromIndex[I] := V
  else
    FValues.Add(Key + FValues.NameValueSeparator + V);
  FDirty := True;
  Notify(Key);
end;

procedure TSettingsStore.SetBool(const Key: string; Value: Boolean);
begin
  Store(Key, LowerCase(BoolToStr(Value, True)));
end;

procedure TSettingsStore.SetInt(const Key: string; Value: Integer);
begin
  Store(Key, IntToStr(Value));
end;

procedure TSettingsStore.SetStr(const Key: string; const Value: string);
begin
  Store(Key, Value);
end;

function TSettingsStore.IsDefault(const Key: string): Boolean;
begin
  Result := FValues.IndexOfName(Key) < 0;
end;

procedure TSettingsStore.ResetToDefault(const Key: string);
var
  I: Integer;
begin
  I := FValues.IndexOfName(Key);
  if I < 0 then Exit;
  FValues.Delete(I);
  FDirty := True;
  Notify(Key);
end;

procedure TSettingsStore.Load;
var
  Bytes: TBytes;
  Text: string;
  Root: TJSONData;
  Obj: TJSONObject;
  I: Integer;
  Bad: string;
begin
  FValues.Clear;
  if not FFs.FileExists(FPath) then Exit;
  try
    Bytes := FFs.ReadAllBytes(FPath);
    SetLength(Text, Length(Bytes));
    if Length(Bytes) > 0 then Move(Bytes[0], Text[1], Length(Bytes));
    Root := GetJSON(Text);
    try
      if not (Root is TJSONObject) then raise EJSONParser.Create('root is not an object');
      Obj := TJSONObject(Root);
      for I := 0 to Obj.Count - 1 do
        case Obj.Items[I].JSONType of
          jtString, jtNumber, jtBoolean:
            FValues.Add(Obj.Names[I] + FValues.NameValueSeparator + Obj.Items[I].AsString);
        end;
    finally
      Root.Free;
    end;
  except
    on E: Exception do
    begin
      FValues.Clear;
      Bad := FPath + '.corrupt-' + FormatDateTime('yyyymmdd-hhnnss', Now);
      FLog.Error('settings.json unreadable (' + E.Message + '); moved to ' + Bad);
      RenameFile(FPath, Bad);
    end;
  end;
  FDirty := False;
end;

procedure TSettingsStore.Save;
var
  Obj: TJSONObject;
  I: Integer;
  S: string;
  Bytes: TBytes;
  Def: TSettingDef;
begin
  if not FDirty then Exit;
  Obj := TJSONObject.Create;
  try
    for I := 0 to FValues.Count - 1 do
    begin
      if FindDefinition(FValues.Names[I], Def) and (Def.Kind in [skBool]) then
        Obj.Add(FValues.Names[I], FValues.ValueFromIndex[I] = 'true')
      else if FindDefinition(FValues.Names[I], Def) and (Def.Kind = skInt) then
        Obj.Add(FValues.Names[I], StrToIntDef(FValues.ValueFromIndex[I], 0))
      else
        Obj.Add(FValues.Names[I], FValues.ValueFromIndex[I]);
    end;
    S := Obj.FormatJSON([foSingleLineArray], 2) + LineEnding;
  finally
    Obj.Free;
  end;
  SetLength(Bytes, Length(S));
  if Length(S) > 0 then Move(S[1], Bytes[0], Length(S));
  try
    FFs.WriteAllBytesAtomic(FPath, Bytes);
    FDirty := False;
  except
    on E: Exception do FLog.Error('Saving settings failed: ' + E.Message);
  end;
end;

end.
