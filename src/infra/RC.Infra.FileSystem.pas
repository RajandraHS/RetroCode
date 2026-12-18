unit RC.Infra.FileSystem;
{ Real disk implementation of IFileSystem.

  Reliability rules implemented here:
   * Writes go to a temp file in the SAME directory, are fsync'ed, then renamed
     over the target. A crash or full disk can never leave a half-written file.
   * Symlinked targets are resolved first, so a link is never replaced by a file.
   * Existing Unix permission bits are preserved.
   * Every failure becomes an EFileSystemError with a readable message. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes,
  {$IFDEF UNIX} BaseUnix, {$ENDIF}
  RC.Core.Types, RC.Core.Interfaces;

type
  TDiskFileSystem = class(TInterfacedObject, IFileSystem)
  private
    FConfigDir: string;
    function ResolveLink(const Path: string): string;
  public
    constructor Create(const AConfigDirOverride: string = '');
    function ReadAllBytes(const Path: string): TBytes;
    procedure WriteAllBytesAtomic(const Path: string; const Data: TBytes);
    function FileExists(const Path: string): Boolean;
    function DirectoryExists(const Path: string): Boolean;
    function GetStamp(const Path: string): TFileStamp;
    function ListDirectory(const Dir: string): TDirEntries;
    function ConfigDir: string;
    function EnsureDirectory(const Dir: string): Boolean;
    function DeleteFile(const Path: string): Boolean;
  end;

implementation

{$IFDEF WINDOWS}
{ The single Win32 call we need is declared here instead of pulling in the whole
  `Windows` unit: that unit re-declares names such as FindClose with different
  signatures and would shadow the SysUtils versions used throughout this file. }
const
  MOVEFILE_REPLACE_EXISTING = $00000001;
  MOVEFILE_WRITE_THROUGH    = $00000008;

function MoveFileExW(lpExistingFileName, lpNewFileName: PWideChar; dwFlags: LongWord): LongBool;
  stdcall; external 'kernel32.dll' name 'MoveFileExW';
{$ENDIF}

constructor TDiskFileSystem.Create(const AConfigDirOverride: string);
begin
  inherited Create;
  if AConfigDirOverride <> '' then
    FConfigDir := IncludeTrailingPathDelimiter(AConfigDirOverride)
  else
  begin
    {$IFDEF UNIX}
    FConfigDir := GetEnvironmentVariable('XDG_CONFIG_HOME');
    if FConfigDir = '' then FConfigDir := IncludeTrailingPathDelimiter(GetUserDir) + '.config';
    FConfigDir := IncludeTrailingPathDelimiter(FConfigDir) + 'retrocode' + PathDelim;
    {$ELSE}
    FConfigDir := IncludeTrailingPathDelimiter(GetAppConfigDir(False));
    {$ENDIF}
  end;
end;

function TDiskFileSystem.ConfigDir: string;
begin
  EnsureDirectory(FConfigDir);
  Result := FConfigDir;
end;

function TDiskFileSystem.EnsureDirectory(const Dir: string): Boolean;
begin
  Result := SysUtils.DirectoryExists(Dir) or ForceDirectories(Dir);
end;

function TDiskFileSystem.FileExists(const Path: string): Boolean;
begin
  Result := SysUtils.FileExists(Path);
end;

function TDiskFileSystem.DirectoryExists(const Path: string): Boolean;
begin
  Result := SysUtils.DirectoryExists(Path);
end;

function TDiskFileSystem.DeleteFile(const Path: string): Boolean;
begin
  Result := SysUtils.DeleteFile(Path);
end;

function TDiskFileSystem.ReadAllBytes(const Path: string): TBytes;
var
  FS: TFileStream;
begin
  Result := nil;
  try
    FS := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Result, FS.Size);
      if FS.Size > 0 then FS.ReadBuffer(Result[0], FS.Size);
    finally
      FS.Free;
    end;
  except
    on E: Exception do
      raise EFileSystemError.CreateFmt('Cannot read "%s": %s', [Path, E.Message]);
  end;
end;

function TDiskFileSystem.ResolveLink(const Path: string): string;
{$IFDEF UNIX}
var
  Depth: Integer;
  Target: string;
begin
  Result := Path;
  for Depth := 1 to 8 do
  begin
    Target := fpReadLink(Result);
    if Target = '' then Exit;
    if (Target[1] <> '/') then Target := ExtractFilePath(Result) + Target;
    Result := Target;
  end;
end;
{$ELSE}
begin
  Result := Path;
end;
{$ENDIF}

procedure TDiskFileSystem.WriteAllBytesAtomic(const Path: string; const Data: TBytes);
var
  Target, Tmp, Dir: string;
  FS: TFileStream;
  {$IFDEF UNIX} St: Stat; HaveMode: Boolean; {$ENDIF}
  Renamed: Boolean;
begin
  Target := ResolveLink(Path);
  Dir := ExtractFilePath(ExpandFileName(Target));
  if Dir = '' then Dir := GetCurrentDir + PathDelim;
  Tmp := Dir + '.' + ExtractFileName(Target) + '.rc-tmp-' + IntToStr(GetTickCount64 mod 1000000);
  Renamed := False;
  {$IFDEF UNIX}
  HaveMode := (fpStat(Target, St) = 0);
  {$ENDIF}
  try
    try
      FS := TFileStream.Create(Tmp, fmCreate);
      try
        if Length(Data) > 0 then FS.WriteBuffer(Data[0], Length(Data));
        if not FileFlush(FS.Handle) then
          raise EFileSystemError.Create('flush to disk failed (disk full or I/O error)');
      finally
        FS.Free;
      end;
      {$IFDEF UNIX}
      if HaveMode then fpChmod(Tmp, St.st_mode and &7777);
      if fpRename(Tmp, Target) <> 0 then
        raise EFileSystemError.Create('rename failed, errno ' + IntToStr(fpgeterrno));
      Renamed := True;
      {$ENDIF}
      {$IFDEF WINDOWS}
      if not MoveFileExW(PWideChar(UTF8Decode(Tmp)), PWideChar(UTF8Decode(Target)),
        MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
        raise EFileSystemError.Create('MoveFileEx failed, error ' + IntToStr(GetLastOSError));
      Renamed := True;
      {$ENDIF}
    except
      on E: Exception do
        raise EFileSystemError.CreateFmt('Cannot save "%s": %s', [Path, E.Message]);
    end;
  finally
    if not Renamed then SysUtils.DeleteFile(Tmp);  { never leave temp litter behind }
  end;
end;

function TDiskFileSystem.GetStamp(const Path: string): TFileStamp;
var
  SR: TSearchRec;
begin
  Result := EmptyStamp;
  if FindFirst(Path, faAnyFile and not faDirectory, SR) = 0 then
  begin
    Result.Exists := True;
    Result.Size := SR.Size;
    Result.Time := SR.Time;
    FindClose(SR);
  end;
end;

function TDiskFileSystem.ListDirectory(const Dir: string): TDirEntries;
var
  SR: TSearchRec;
  N: Integer;
  Base: string;
begin
  Result := nil;
  Base := IncludeTrailingPathDelimiter(Dir);
  if FindFirst(Base + '*', faAnyFile, SR) <> 0 then Exit;
  try
    N := 0;
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if N >= Length(Result) then SetLength(Result, N * 2 + 32);
      Result[N].Name := SR.Name;
      Result[N].IsDir := (SR.Attr and faDirectory) <> 0;
      Inc(N);
    until FindNext(SR) <> 0;
    SetLength(Result, N);
  finally
    FindClose(SR);
  end;
end;

end.
