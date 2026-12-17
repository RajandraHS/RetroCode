unit RC.Documents.Recovery;
{ Crash / power-loss protection ("hot exit").
  Unsaved documents are snapshotted into the config directory as one atomic
  file each. After a crash the next start offers the work back untouched.
  The text is base64 encoded inside the JSON so no byte sequence can corrupt it. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, fpjson, jsonparser, base64,
  RC.Core.Types, RC.Core.Interfaces, RC.Text.Codec;

type
  TRecoveryEntry = record
    Id, Path, Text: string;
    Eol: TEolStyle;
    Encoding: TTextEncoding;
    FinalNewline: Boolean;
    CaretLine, CaretCol: Integer;
  end;
  TRecoveryEntries = array of TRecoveryEntry;

  TRecoveryStore = class
  private
    FFs: IFileSystem;
    FLog: ILogger;
    FDir: string;
    FTicks: TStringList;     { doc id -> LastEditTick of the last snapshot }
    function FileFor(const Id: string): string;
  public
    constructor Create(const AFs: IFileSystem; const ALog: ILogger);
    destructor Destroy; override;
    { Writes a snapshot unless the document did not change since the last one. }
    procedure Snapshot(const Doc: IDocument);
    procedure Discard(const Id: string);
    function LoadAll: TRecoveryEntries;
  end;

implementation

constructor TRecoveryStore.Create(const AFs: IFileSystem; const ALog: ILogger);
begin
  inherited Create;
  FFs := AFs;
  FLog := ALog;
  FDir := FFs.ConfigDir + 'recovery' + PathDelim;
  FTicks := TStringList.Create;
end;

destructor TRecoveryStore.Destroy;
begin
  FTicks.Free;
  inherited Destroy;
end;

function TRecoveryStore.FileFor(const Id: string): string;
begin
  Result := FDir + Id + '.rcv.json';
end;

procedure TRecoveryStore.Snapshot(const Doc: IDocument);
var
  Obj: TJSONObject;
  Text, Json: string;
  Bytes: TBytes;
  Tick: string;
begin
  Tick := IntToStr(Doc.LastEditTick);
  if FTicks.Values[Doc.Id] = Tick then Exit;
  Obj := TJSONObject.Create;
  try
    Text := JoinLines(Doc.Lines, Doc.Eol, Doc.FinalNewline);
    Obj.Add('id', Doc.Id);
    Obj.Add('path', Doc.FilePath);
    Obj.Add('eol', Ord(Doc.Eol));
    Obj.Add('encoding', Ord(Doc.Encoding));
    Obj.Add('finalNewline', Doc.FinalNewline);
    Obj.Add('caretLine', Doc.CaretLine);
    Obj.Add('caretCol', Doc.CaretCol);
    Obj.Add('text', EncodeStringBase64(Text));
    Json := Obj.AsJSON;
  finally
    Obj.Free;
  end;
  try
    FFs.EnsureDirectory(FDir);
    SetLength(Bytes, Length(Json));
    if Length(Json) > 0 then Move(Json[1], Bytes[0], Length(Json));
    FFs.WriteAllBytesAtomic(FileFor(Doc.Id), Bytes);
    FTicks.Values[Doc.Id] := Tick;
  except
    on E: Exception do FLog.Warn('Recovery snapshot failed: ' + E.Message);
  end;
end;

procedure TRecoveryStore.Discard(const Id: string);
var
  I: Integer;
begin
  FFs.DeleteFile(FileFor(Id));
  I := FTicks.IndexOfName(Id);
  if I >= 0 then FTicks.Delete(I);
end;

function TRecoveryStore.LoadAll: TRecoveryEntries;
var
  Entries: TDirEntries;
  I, N: Integer;
  Bytes: TBytes;
  Json: string;
  Root: TJSONData;
  O: TJSONObject;
  E: TRecoveryEntry;
begin
  Result := nil;
  if not FFs.DirectoryExists(FDir) then Exit;
  Entries := FFs.ListDirectory(FDir);
  N := 0;
  for I := 0 to High(Entries) do
  begin
    if Entries[I].IsDir or (Pos('.rcv.json', Entries[I].Name) = 0) then Continue;
    try
      Bytes := FFs.ReadAllBytes(FDir + Entries[I].Name);
      SetLength(Json, Length(Bytes));
      if Length(Bytes) > 0 then Move(Bytes[0], Json[1], Length(Bytes));
      Root := GetJSON(Json);
      try
        O := Root as TJSONObject;
        E.Id := O.Get('id', '');
        E.Path := O.Get('path', '');
        E.Eol := TEolStyle(O.Get('eol', 0));
        E.Encoding := TTextEncoding(O.Get('encoding', 0));
        E.FinalNewline := O.Get('finalNewline', False);
        E.CaretLine := O.Get('caretLine', 1);
        E.CaretCol := O.Get('caretCol', 1);
        E.Text := DecodeStringBase64(O.Get('text', ''));
      finally
        Root.Free;
      end;
      if E.Id = '' then Continue;
      SetLength(Result, N + 1);
      Result[N] := E;
      Inc(N);
    except
      on Ex: Exception do
      begin
        { Never delete something we could not understand: keep it for manual rescue. }
        FLog.Warn('Unreadable recovery file ' + Entries[I].Name + ': ' + Ex.Message);
      end;
    end;
  end;
end;

end.
