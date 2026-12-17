unit RC.Workspace.Module;
{ Workspace module: open folder, explorer panel, Find in Files. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Dialogs, Controls,
  RC.Core.Types, RC.Core.Interfaces, RC.Settings.Store,
  RC.Workspace.Service, RC.Workspace.Explorer, RC.Workspace.FindInFiles;

type
  TWorkspaceModule = class(TInterfacedObject, IModule, IWorkspaceUI)
  private
    FCtx: IAppContext;
    FWorkspace: TWorkspace;
    FWorkspaceIntf: IWorkspace;
    FExplorer: TExplorerPanel;
    procedure CmdOpenFolder;
    procedure CmdCloseFolder;
    procedure CmdFindInFiles;
    procedure CmdRefresh;
    function HasFolder: Boolean;
  public
    function Name: string;
    function Dependencies: string;
    procedure Initialize(const Ctx: IAppContext);
    procedure Start;
    procedure Stop;
    function CreateExplorer(AParent: TComponent): TComponent;
    function IsExplorerVisible: Boolean;
  end;

implementation

function TWorkspaceModule.Name: string; begin Result := 'workspace'; end;
function TWorkspaceModule.Dependencies: string; begin Result := 'settings,documents'; end;

procedure TWorkspaceModule.Initialize(const Ctx: IAppContext);
var
  S: ISettings;
begin
  FCtx := Ctx;
  S := Ctx.Settings;
  S.Define(StrDef('search.excludeDirs', 'Workspace/Search', 'Folders ignored by search and Quick Open',
    'Names separated by ";". Matches folder names at any depth.',
    '.git;.hg;.svn;node_modules;__pycache__;.idea;.vscode;.cache;backup;lib'));
  S.Define(IntDef('search.maxResults', 'Workspace/Search', 'Maximum results in Find in Files', '', 5000, 100, 100000));
  S.Define(IntDef('workspace.maxIndexedFiles', 'Workspace/Search', 'Maximum files indexed per folder',
    'Protects memory on huge folders (Quick Open and search).', 50000, 1000, 500000));
  S.Define(BoolDef('explorer.showHidden', 'Workspace/Explorer', 'Show hidden files (names starting with ".")', '', False));
  S.Define(HiddenDef('session.folder', ''));
  FWorkspace := TWorkspace.Create(Ctx.FileSystem, S, Ctx.Events);
  FWorkspaceIntf := FWorkspace;
  Ctx.Services.Provide(IWorkspace, FWorkspaceIntf);
  Ctx.Services.Provide(IWorkspaceUI, Self);
end;

function TWorkspaceModule.HasFolder: Boolean;
begin
  Result := FWorkspaceIntf.Root <> '';
end;

procedure TWorkspaceModule.Start;
var
  Last: string;
begin
  FCtx.Commands.Add('workspace.openFolder',  'Open Folder...', 'File', 'Ctrl+Shift+O', @CmdOpenFolder);
  FCtx.Commands.Add('workspace.closeFolder', 'Close Folder',   'File', '', @CmdCloseFolder, @HasFolder);
  FCtx.Commands.Add('search.findInFiles', 'Find in Files', 'Search', 'Ctrl+Shift+F', @CmdFindInFiles);
  FCtx.Commands.Add('explorer.refresh', 'Refresh Explorer', 'View', '', @CmdRefresh, @HasFolder);
  Last := FCtx.Settings.GetStr('session.folder');
  if (Last <> '') and FCtx.FileSystem.DirectoryExists(Last) then
    try
      FWorkspaceIntf.OpenFolder(Last);
    except
      on E: Exception do FCtx.Log.Warn('Could not restore folder: ' + E.Message);
    end;
end;

procedure TWorkspaceModule.Stop;
begin
  FExplorer := nil;
  FWorkspaceIntf := nil;
  FWorkspace := nil;
  FCtx := nil;
end;

procedure TWorkspaceModule.CmdOpenFolder;
var
  Dlg: TSelectDirectoryDialog;
begin
  Dlg := TSelectDirectoryDialog.Create(nil);
  try
    Dlg.Title := 'Open Folder';
    if FWorkspaceIntf.Root <> '' then Dlg.InitialDir := FWorkspaceIntf.Root
    else Dlg.InitialDir := FCtx.Settings.GetStr('session.lastDir');
    if Dlg.Execute then
      try
        FWorkspaceIntf.OpenFolder(Dlg.FileName);
      except
        on E: Exception do MessageDlg('Open Folder', E.Message, mtError, [mbOK], 0);
      end;
  finally
    Dlg.Free;
  end;
end;

procedure TWorkspaceModule.CmdCloseFolder;
begin
  FWorkspaceIntf.CloseFolder;
end;

procedure TWorkspaceModule.CmdFindInFiles;
var
  Docs: IDocumentManager;
  Seed: string;
begin
  Seed := '';
  Docs := FCtx.Services.Need(IDocumentManager) as IDocumentManager;
  ShowFindInFiles(FCtx, Seed);
end;

procedure TWorkspaceModule.CmdRefresh;
begin
  if FExplorer <> nil then FExplorer.Refresh;
end;

function TWorkspaceModule.CreateExplorer(AParent: TComponent): TComponent;
begin
  FExplorer := TExplorerPanel.Create(AParent, FCtx);
  Result := FExplorer;
end;

function TWorkspaceModule.IsExplorerVisible: Boolean;
begin
  Result := (FExplorer <> nil) and FExplorer.Visible;
end;

end.
