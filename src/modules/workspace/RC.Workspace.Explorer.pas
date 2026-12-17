unit RC.Workspace.Explorer;
{ File explorer side panel: lazy tree, create / rename / delete with safety checks. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, ExtCtrls, ComCtrls, StdCtrls, Menus, Dialogs, Forms,
  Graphics, Clipbrd, LCLType, FileUtil,
  RC.Core.Types, RC.Core.Interfaces;

type
  TNodeInfo = class
  public
    Path: string;
    IsDir: Boolean;
    Loaded: Boolean;
  end;

  TExplorerPanel = class(TPanel)
  private
    FCtx: IAppContext;
    FWorkspace: IWorkspace;
    FHeader: TLabel;
    FTree: TTreeView;
    FEmpty: TPanel;
    FMenu: TPopupMenu;
    FTokens: array[0..1] of Integer;
    procedure ClearTree;
    procedure LoadChildren(Node: TTreeNode);
    procedure Expanding(Sender: TObject; Node: TTreeNode; var AllowExpansion: Boolean);
    procedure TreeDblClick(Sender: TObject);
    procedure TreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure MenuPopup(Sender: TObject);
    procedure WorkspaceChanged(const Topic: string; Data: TObject);
    procedure FocusGained(const Topic: string; Data: TObject);
    procedure CollectExpanded(Node: TTreeNode; Into: TStrings);
    procedure RestoreExpanded(Node: TTreeNode; From: TStrings);
    function Info(Node: TTreeNode): TNodeInfo;
    function SelectedPath: string;
    function TargetDir: string;
    function IsOpenInEditor(const Path: string; AsFolder: Boolean): Boolean;
    function ValidName(const N: string): Boolean;
    procedure MiNewFile(Sender: TObject);
    procedure MiNewFolder(Sender: TObject);
    procedure MiRename(Sender: TObject);
    procedure MiDelete(Sender: TObject);
    procedure MiCopyPath(Sender: TObject);
    procedure MiRefresh(Sender: TObject);
    procedure MiOpenFolder(Sender: TObject);
    procedure OpenFolderClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent; const ACtx: IAppContext); reintroduce;
    destructor Destroy; override;
    procedure Reload;
    procedure Refresh;
  end;

implementation

function CompareEntries(const A, B: TDirEntry): Integer;
begin
  if A.IsDir <> B.IsDir then
  begin
    if A.IsDir then Exit(-1) else Exit(1);
  end;
  Result := CompareText(A.Name, B.Name);
end;

procedure SortEntries(var E: TDirEntries);
var
  I, J: Integer;
  T: TDirEntry;
begin
  { insertion sort is fine for the few hundred entries of one directory level }
  for I := 1 to High(E) do
  begin
    T := E[I];
    J := I - 1;
    while (J >= 0) and (CompareEntries(E[J], T) > 0) do
    begin
      E[J + 1] := E[J];
      Dec(J);
    end;
    E[J + 1] := T;
  end;
end;

constructor TExplorerPanel.Create(AOwner: TComponent; const ACtx: IAppContext);
var
  Btn: TButton;
  Msg: TLabel;
  Item: TMenuItem;

  procedure AddItem(const ACaption: string; AHandler: TNotifyEvent);
  begin
    Item := TMenuItem.Create(FMenu);
    Item.Caption := ACaption;
    Item.OnClick := AHandler;
    FMenu.Items.Add(Item);
  end;

begin
  inherited Create(AOwner);
  FCtx := ACtx;
  FWorkspace := ACtx.Services.Need(IWorkspace) as IWorkspace;
  BevelOuter := bvNone;
  Caption := '';

  FHeader := TLabel.Create(Self);
  FHeader.Parent := Self;
  FHeader.Align := alTop;
  FHeader.Font.Style := [fsBold];
  FHeader.BorderSpacing.Around := 4;
  FHeader.Caption := 'EXPLORER';

  FMenu := TPopupMenu.Create(Self);
  FMenu.OnPopup := @MenuPopup;
  AddItem('New File...', @MiNewFile);
  AddItem('New Folder...', @MiNewFolder);
  AddItem('-', nil);
  AddItem('Rename...', @MiRename);
  AddItem('Delete...', @MiDelete);
  AddItem('-', nil);
  AddItem('Copy Path', @MiCopyPath);
  AddItem('Refresh', @MiRefresh);
  AddItem('Open Folder...', @MiOpenFolder);

  FTree := TTreeView.Create(Self);
  FTree.Parent := Self;
  FTree.Align := alClient;
  FTree.ReadOnly := True;
  FTree.HideSelection := False;
  FTree.ShowRoot := False;
  FTree.RowSelect := True;
  FTree.PopupMenu := FMenu;
  FTree.OnExpanding := @Expanding;
  FTree.OnDblClick := @TreeDblClick;
  FTree.OnKeyDown := @TreeKeyDown;
  FTree.ToolTips := True;

  FEmpty := TPanel.Create(Self);
  FEmpty.Parent := Self;
  FEmpty.Align := alClient;
  FEmpty.BevelOuter := bvNone;
  Msg := TLabel.Create(FEmpty);
  Msg.Parent := FEmpty;
  Msg.Align := alTop;
  Msg.WordWrap := True;
  Msg.BorderSpacing.Around := 8;
  Msg.Caption := 'No folder opened.' + LineEnding + 'Open a folder to browse and search its files.';
  Btn := TButton.Create(FEmpty);
  Btn.Parent := FEmpty;
  Btn.Caption := 'Open Folder...';
  Btn.Align := alTop;
  Btn.BorderSpacing.Around := 8;
  Btn.OnClick := @OpenFolderClick;
  Btn.Top := 200;

  FTokens[0] := ACtx.Events.Subscribe(EV_WORKSPACE_CHANGED, @WorkspaceChanged);
  FTokens[1] := ACtx.Events.Subscribe(EV_APP_FOCUS_GAINED, @FocusGained);
  Reload;
end;

destructor TExplorerPanel.Destroy;
begin
  if FCtx <> nil then
  begin
    FCtx.Events.Unsubscribe(FTokens[0]);
    FCtx.Events.Unsubscribe(FTokens[1]);
  end;
  ClearTree;
  inherited Destroy;
end;

procedure TExplorerPanel.ClearTree;
var
  N: TTreeNode;
begin
  if FTree = nil then Exit;
  N := FTree.Items.GetFirstNode;
  while N <> nil do
  begin
    if N.Data <> nil then TObject(N.Data).Free;
    N.Data := nil;
    N := N.GetNext;
  end;
  FTree.Items.Clear;
end;

function TExplorerPanel.Info(Node: TTreeNode): TNodeInfo;
begin
  if (Node <> nil) and (Node.Data <> nil) then Result := TNodeInfo(Node.Data) else Result := nil;
end;

procedure TExplorerPanel.LoadChildren(Node: TTreeNode);
var
  Inf: TNodeInfo;
  Entries: TDirEntries;
  I: Integer;
  Child: TTreeNode;
  CI: TNodeInfo;
  ShowHidden: Boolean;
  Base: string;
begin
  Inf := Info(Node);
  if (Inf = nil) or Inf.Loaded then Exit;
  { remove placeholder }
  while Node.GetFirstChild <> nil do
  begin
    if Node.GetFirstChild.Data <> nil then TObject(Node.GetFirstChild.Data).Free;
    Node.GetFirstChild.Delete;
  end;
  Inf.Loaded := True;
  ShowHidden := FCtx.Settings.GetBool('explorer.showHidden');
  Entries := FCtx.FileSystem.ListDirectory(Inf.Path);
  SortEntries(Entries);
  Base := IncludeTrailingPathDelimiter(Inf.Path);
  for I := 0 to High(Entries) do
  begin
    if (not ShowHidden) and (Copy(Entries[I].Name, 1, 1) = '.') then Continue;
    Child := FTree.Items.AddChild(Node, Entries[I].Name);
    CI := TNodeInfo.Create;
    CI.Path := Base + Entries[I].Name;
    CI.IsDir := Entries[I].IsDir;
    Child.Data := CI;
    if CI.IsDir then FTree.Items.AddChild(Child, '...');   { lazy placeholder }
  end;
end;

procedure TExplorerPanel.Expanding(Sender: TObject; Node: TTreeNode; var AllowExpansion: Boolean);
begin
  LoadChildren(Node);
end;

procedure TExplorerPanel.Reload;
var
  Root: TTreeNode;
  RI: TNodeInfo;
begin
  ClearTree;
  if FWorkspace.Root = '' then
  begin
    FEmpty.Visible := True;
    FTree.Visible := False;
    FHeader.Caption := 'EXPLORER';
    Exit;
  end;
  FEmpty.Visible := False;
  FTree.Visible := True;
  FHeader.Caption := UpperCase(ExtractFileName(FWorkspace.Root));
  Root := FTree.Items.Add(nil, ExtractFileName(FWorkspace.Root));
  RI := TNodeInfo.Create;
  RI.Path := FWorkspace.Root;
  RI.IsDir := True;
  Root.Data := RI;
  FTree.Items.AddChild(Root, '...');
  Root.Expand(False);
  if Root.Count > 0 then Root.Selected := True;
end;

procedure TExplorerPanel.CollectExpanded(Node: TTreeNode; Into: TStrings);
var
  C: TTreeNode;
begin
  while Node <> nil do
  begin
    if Node.Expanded and (Info(Node) <> nil) then Into.Add(Info(Node).Path);
    C := Node.GetFirstChild;
    if (C <> nil) then CollectExpanded(C, Into);
    Node := Node.GetNextSibling;
  end;
end;

procedure TExplorerPanel.RestoreExpanded(Node: TTreeNode; From: TStrings);
begin
  while Node <> nil do
  begin
    if (Info(Node) <> nil) and Info(Node).IsDir and (From.IndexOf(Info(Node).Path) >= 0) then
    begin
      Node.Expand(False);
      RestoreExpanded(Node.GetFirstChild, From);
    end;
    Node := Node.GetNextSibling;
  end;
end;

procedure TExplorerPanel.Refresh;
var
  Expanded: TStringList;
  SelPath: string;
  N: TTreeNode;
begin
  if FWorkspace.Root = '' then Exit;
  Expanded := TStringList.Create;
  try
    SelPath := SelectedPath;
    CollectExpanded(FTree.Items.GetFirstNode, Expanded);
    FTree.Items.BeginUpdate;
    try
      Reload;
      RestoreExpanded(FTree.Items.GetFirstNode, Expanded);
      N := FTree.Items.GetFirstNode;
      while N <> nil do
      begin
        if (Info(N) <> nil) and (Info(N).Path = SelPath) then
        begin
          N.Selected := True;
          Break;
        end;
        N := N.GetNext;
      end;
    finally
      FTree.Items.EndUpdate;
    end;
  finally
    Expanded.Free;
  end;
end;

procedure TExplorerPanel.WorkspaceChanged(const Topic: string; Data: TObject);
begin
  Reload;
end;

procedure TExplorerPanel.FocusGained(const Topic: string; Data: TObject);
begin
  if Visible and (FWorkspace.Root <> '') then Refresh;
end;

procedure TExplorerPanel.TreeDblClick(Sender: TObject);
var
  Inf: TNodeInfo;
  L: TStringList;
  Act: IDocumentActions;
begin
  Inf := Info(FTree.Selected);
  if (Inf = nil) or Inf.IsDir then Exit;
  Act := FCtx.Services.Need(IDocumentActions) as IDocumentActions;
  L := TStringList.Create;
  try
    L.Add(Inf.Path);
    Act.OpenPaths(L);
  finally
    L.Free;
  end;
end;

procedure TExplorerPanel.TreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  case Key of
    VK_RETURN: begin TreeDblClick(nil); Key := 0; end;
    VK_F2: begin MiRename(nil); Key := 0; end;
    VK_DELETE: begin MiDelete(nil); Key := 0; end;
    VK_F5: begin Refresh; Key := 0; end;
  end;
end;

function TExplorerPanel.SelectedPath: string;
begin
  if Info(FTree.Selected) <> nil then Result := Info(FTree.Selected).Path else Result := '';
end;

function TExplorerPanel.TargetDir: string;
var
  Inf: TNodeInfo;
begin
  Inf := Info(FTree.Selected);
  if Inf = nil then Exit(FWorkspace.Root);
  if Inf.IsDir then Result := Inf.Path else Result := ExtractFileDir(Inf.Path);
end;

function TExplorerPanel.IsOpenInEditor(const Path: string; AsFolder: Boolean): Boolean;
var
  Docs: IDocumentManager;
  I: Integer;
  P, Prefix: string;
begin
  Result := False;
  Docs := FCtx.Services.Need(IDocumentManager) as IDocumentManager;
  Prefix := IncludeTrailingPathDelimiter(Path);
  for I := 0 to Docs.Count - 1 do
  begin
    P := Docs.Items(I).FilePath;
    if P = '' then Continue;
    if (P = Path) or (AsFolder and (Copy(P, 1, Length(Prefix)) = Prefix)) then Exit(True);
  end;
end;

function TExplorerPanel.ValidName(const N: string): Boolean;
begin
  Result := (Trim(N) <> '') and (N <> '.') and (N <> '..') and
    (Pos('/', N) = 0) and (Pos('\', N) = 0) and (Pos(':', N) = 0);
end;

procedure TExplorerPanel.MenuPopup(Sender: TObject);
begin
  FMenu.Items[0].Enabled := FWorkspace.Root <> '';
  FMenu.Items[1].Enabled := FWorkspace.Root <> '';
  FMenu.Items[3].Enabled := (Info(FTree.Selected) <> nil) and (SelectedPath <> FWorkspace.Root);
  FMenu.Items[4].Enabled := FMenu.Items[3].Enabled;
  FMenu.Items[6].Enabled := SelectedPath <> '';
end;

procedure TExplorerPanel.MiNewFile(Sender: TObject);
var
  NewName, Full: string;
  FS: TFileStream;
  L: TStringList;
begin
  NewName := '';
  if not InputQuery('New File', 'File name:', NewName) then Exit;
  NewName := Trim(NewName);
  if not ValidName(NewName) then begin MessageDlg('New File', 'That is not a valid file name.', mtError, [mbOK], 0); Exit; end;
  Full := IncludeTrailingPathDelimiter(TargetDir) + NewName;
  if FileExists(Full) or DirectoryExists(Full) then
  begin
    MessageDlg('New File', 'An item with that name already exists.', mtError, [mbOK], 0);
    Exit;
  end;
  try
    FS := TFileStream.Create(Full, fmCreate);
    FS.Free;
  except
    on E: Exception do begin MessageDlg('New File', E.Message, mtError, [mbOK], 0); Exit; end;
  end;
  Refresh;
  L := TStringList.Create;
  try
    L.Add(Full);
    (FCtx.Services.Need(IDocumentActions) as IDocumentActions).OpenPaths(L);
  finally
    L.Free;
  end;
end;

procedure TExplorerPanel.MiNewFolder(Sender: TObject);
var
  NewName: string;
begin
  NewName := '';
  if not InputQuery('New Folder', 'Folder name:', NewName) then Exit;
  NewName := Trim(NewName);
  if not ValidName(NewName) then begin MessageDlg('New Folder', 'That is not a valid folder name.', mtError, [mbOK], 0); Exit; end;
  if not CreateDir(IncludeTrailingPathDelimiter(TargetDir) + NewName) then
    MessageDlg('New Folder', 'Could not create the folder (does it already exist?).', mtError, [mbOK], 0)
  else
    Refresh;
end;

procedure TExplorerPanel.MiRename(Sender: TObject);
var
  Inf: TNodeInfo;
  NewName, Target: string;
begin
  Inf := Info(FTree.Selected);
  if (Inf = nil) or (Inf.Path = FWorkspace.Root) then Exit;
  if IsOpenInEditor(Inf.Path, Inf.IsDir) then
  begin
    MessageDlg('Rename', 'Close the file in the editor first, then rename it.', mtInformation, [mbOK], 0);
    Exit;
  end;
  NewName := ExtractFileName(Inf.Path);
  if not InputQuery('Rename', 'New name:', NewName) then Exit;
  NewName := Trim(NewName);
  if not ValidName(NewName) then begin MessageDlg('Rename', 'That is not a valid name.', mtError, [mbOK], 0); Exit; end;
  Target := IncludeTrailingPathDelimiter(ExtractFileDir(Inf.Path)) + NewName;
  if (Target <> Inf.Path) and (FileExists(Target) or DirectoryExists(Target)) then
  begin
    MessageDlg('Rename', 'An item with that name already exists.', mtError, [mbOK], 0);
    Exit;
  end;
  if not RenameFile(Inf.Path, Target) then
    MessageDlg('Rename', 'The item could not be renamed.', mtError, [mbOK], 0)
  else
    Refresh;
end;

procedure TExplorerPanel.MiDelete(Sender: TObject);
var
  Inf: TNodeInfo;
  Ok: Boolean;
  What: string;
begin
  Inf := Info(FTree.Selected);
  if (Inf = nil) or (Inf.Path = FWorkspace.Root) then Exit;
  if IsOpenInEditor(Inf.Path, Inf.IsDir) then
  begin
    MessageDlg('Delete', 'Close the file(s) in the editor first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if Inf.IsDir then What := 'folder "' + ExtractFileName(Inf.Path) + '" and EVERYTHING inside it'
  else What := 'file "' + ExtractFileName(Inf.Path) + '"';
  if MessageDlg('Delete', 'Permanently delete the ' + What + '?' + LineEnding +
    'This cannot be undone (it does not go to the trash).', mtWarning, [mbYes, mbNo], 0) <> mrYes then Exit;
  if Inf.IsDir then Ok := DeleteDirectory(Inf.Path, False) and RemoveDir(Inf.Path)
  else Ok := DeleteFile(Inf.Path);
  if not Ok then MessageDlg('Delete', 'Some items could not be deleted.', mtError, [mbOK], 0);
  Refresh;
end;

procedure TExplorerPanel.MiCopyPath(Sender: TObject);
begin
  if SelectedPath <> '' then Clipboard.AsText := SelectedPath;
end;

procedure TExplorerPanel.MiRefresh(Sender: TObject);
begin
  Refresh;
end;

procedure TExplorerPanel.MiOpenFolder(Sender: TObject);
begin
  FCtx.Commands.Execute('workspace.openFolder');
end;

procedure TExplorerPanel.OpenFolderClick(Sender: TObject);
begin
  FCtx.Commands.Execute('workspace.openFolder');
end;

end.
