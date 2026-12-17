unit RC.Workspace.Service;
{ IWorkspace implementation: the open folder and a safe, bounded directory walker. }
{$mode objfpc}{$H+}
{$WARN 5044 OFF}  // faSymLink exists on both Windows and Unix in FPC 3.2

interface

uses
  SysUtils, Classes, RC.Core.Types, RC.Core.Interfaces;

type
  TWorkspace = class(TInterfacedObject, IWorkspace)
  private
    FFs: IFileSystem;
    FSettings: ISettings;
    FBus: IEventBus;
    FRoot: string;
  public
    constructor Create(const AFs: IFileSystem; const ASettings: ISettings; const ABus: IEventBus);
    function GetRoot: string;
    procedure OpenFolder(const Path: string);
    procedure CloseFolder;
    procedure CollectFiles(Files: TStrings; MaxFiles: Integer);
    function RelativePath(const FullPath: string): string;
  end;

{ True when Name is listed in the ';' separated exclusion list. }
function IsExcludedName(const Name, ExcludeList: string): Boolean;

implementation

function IsExcludedName(const Name, ExcludeList: string): Boolean;
begin
  Result := (Name <> '') and (Pos(';' + LowerCase(Name) + ';', ';' + LowerCase(ExcludeList) + ';') > 0);
end;

constructor TWorkspace.Create(const AFs: IFileSystem; const ASettings: ISettings;
  const ABus: IEventBus);
begin
  inherited Create;
  FFs := AFs;
  FSettings := ASettings;
  FBus := ABus;
end;

function TWorkspace.GetRoot: string;
begin
  Result := FRoot;
end;

procedure TWorkspace.OpenFolder(const Path: string);
var
  Full: string;
begin
  Full := ExcludeTrailingPathDelimiter(ExpandFileName(Path));
  if not FFs.DirectoryExists(Full) then
    raise EFileSystemError.Create('Folder does not exist: ' + Path);
  FRoot := Full;
  FSettings.SetStr('session.folder', FRoot);
  FBus.Publish(EV_WORKSPACE_CHANGED, nil);
end;

procedure TWorkspace.CloseFolder;
begin
  FRoot := '';
  FSettings.SetStr('session.folder', '');
  FBus.Publish(EV_WORKSPACE_CHANGED, nil);
end;

procedure TWorkspace.CollectFiles(Files: TStrings; MaxFiles: Integer);
var
  Stack: TStringList;
  Dir, Excl: string;
  Entries: TDirEntries;
  I: Integer;
  SR: TSearchRec;
  IsLink: Boolean;
begin
  Files.Clear;
  if FRoot = '' then Exit;
  Excl := FSettings.GetStr('search.excludeDirs');
  Stack := TStringList.Create;
  try
    Stack.Add(FRoot);
    while (Stack.Count > 0) and (Files.Count < MaxFiles) do
    begin
      Dir := Stack[Stack.Count - 1];
      Stack.Delete(Stack.Count - 1);
      Entries := FFs.ListDirectory(Dir);
      for I := 0 to High(Entries) do
      begin
        if Files.Count >= MaxFiles then Break;
        if Entries[I].IsDir then
        begin
          if IsExcludedName(Entries[I].Name, Excl) then Continue;
          { never follow directory symlinks: avoids endless loops }
          IsLink := (FindFirst(IncludeTrailingPathDelimiter(Dir) + Entries[I].Name, faAnyFile, SR) = 0)
                    and ((SR.Attr and faSymLink) <> 0);
          FindClose(SR);
          if not IsLink then Stack.Add(IncludeTrailingPathDelimiter(Dir) + Entries[I].Name);
        end
        else
          Files.Add(IncludeTrailingPathDelimiter(Dir) + Entries[I].Name);
      end;
    end;
  finally
    Stack.Free;
  end;
end;

function TWorkspace.RelativePath(const FullPath: string): string;
var
  Prefix: string;
begin
  Result := FullPath;
  if FRoot = '' then Exit;
  Prefix := IncludeTrailingPathDelimiter(FRoot);
  if Copy(FullPath, 1, Length(Prefix)) = Prefix then
    Result := Copy(FullPath, Length(Prefix) + 1, MaxInt);
end;

end.
