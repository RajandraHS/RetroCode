unit RC.Shell.Module;
{ Shell module: main window, command palette, quick open, session restore. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Forms, Dialogs,
  RC.Core.Types, RC.Core.Interfaces, RC.Settings.Store, RC.UI.Picker,
  RC.Shell.MainForm;

type
  TShellModule = class(TInterfacedObject, IModule)
  private
    FCtx: IAppContext;
    FForm: TMainForm;
    FDocs: IDocumentManager;
    FActions: IDocumentActions;
    FToken: Integer;
    procedure DefineSettings;
    procedure RegisterCommands;
    procedure RestoreSession;
    procedure DocOpened(const Topic: string; Data: TObject);
    procedure AddRecent(const Path: string);
    procedure Say(const Msg: string);
    procedure CmdPalette; procedure CmdQuickOpen; procedure CmdRecent;
    procedure CmdToggleExplorer; procedure CmdExit; procedure CmdNextTab; procedure CmdPrevTab;
    procedure CmdShortcuts; procedure CmdAbout; procedure CmdOpenLog; procedure CmdFullScreen;
  public
    function Name: string;
    function Dependencies: string;
    procedure Initialize(const Ctx: IAppContext);
    procedure Start;
    procedure Stop;
  end;

implementation

function TShellModule.Name: string; begin Result := 'shell'; end;
function TShellModule.Dependencies: string;
begin
  Result := 'settings,documents,editor,workspace,terminal';
end;

procedure TShellModule.DefineSettings;
var
  S: ISettings;
begin
  S := FCtx.Settings;
  S.Define(HiddenDef('window.rect', ''));
  S.Define(HiddenDef('window.maximized', 'false'));
  S.Define(HiddenDef('ui.explorerWidth', '230'));
  S.Define(HiddenDef('ui.explorerVisible', 'true'));
  S.Define(HiddenDef('session.recent', ''));
end;

procedure TShellModule.Initialize(const Ctx: IAppContext);
begin
  FCtx := Ctx;
  DefineSettings;
end;

procedure TShellModule.Say(const Msg: string);
var
  D: TStatusEventData;
begin
  D := TStatusEventData.Create;
  try
    D.Text := Msg;
    FCtx.Events.Publish(EV_STATUS_MESSAGE, D);
  finally
    D.Free;
  end;
end;

procedure TShellModule.RegisterCommands;
var
  C: ICommandRegistry;
begin
  C := FCtx.Commands;
  C.Add('palette.commands', 'Command Palette...', 'View', 'Ctrl+Shift+P', @CmdPalette);
  C.Add('go.quickOpen', 'Go to File...', 'Go', 'Ctrl+P', @CmdQuickOpen);
  C.Add('file.openRecent', 'Open Recent...', 'File', 'Ctrl+Alt+O', @CmdRecent);
  C.Add('view.toggleExplorer', 'Toggle Explorer', 'View', 'Ctrl+B', @CmdToggleExplorer);
  C.Add('view.fullscreen', 'Toggle Full Screen', 'View', 'F11', @CmdFullScreen);
  C.Add('tabs.next', 'Next Editor', 'Go', 'Ctrl+PgDn', @CmdNextTab);
  C.Add('tabs.prev', 'Previous Editor', 'Go', 'Ctrl+PgUp', @CmdPrevTab);
  C.Add('app.exit', 'Exit', 'File', 'Ctrl+Q', @CmdExit);
  C.Add('help.shortcuts', 'Keyboard Shortcuts', 'Help', '', @CmdShortcuts);
  C.Add('help.openLog', 'Open Log File', 'Help', '', @CmdOpenLog);
  C.Add('help.about', 'About ' + APP_NAME, 'Help', '', @CmdAbout);
end;

procedure TShellModule.Start;
begin
  FDocs := FCtx.Services.Need(IDocumentManager) as IDocumentManager;
  FActions := FCtx.Services.Need(IDocumentActions) as IDocumentActions;
  RegisterCommands;
  FToken := FCtx.Events.Subscribe(EV_DOC_OPENED, @DocOpened);
  Application.CreateForm(TMainForm, FForm);
  FForm.Attach(FCtx);
  RestoreSession;
end;

procedure TShellModule.Stop;
begin
  if FCtx <> nil then FCtx.Events.Unsubscribe(FToken);
  FForm := nil;      { the form is owned (and freed) by Application }
  FActions := nil;
  FDocs := nil;
  FCtx := nil;
end;

procedure TShellModule.RestoreSession;
var
  Restored, I: Integer;
  L: TStringList;
  Doc: IDocument;
  Err, ActivePath: string;
  Args: TStringList;
begin
  Restored := FDocs.RestoreRecovered;      { unsaved work from a previous run }
  L := TStringList.Create;
  try
    L.Text := FCtx.Settings.GetStr('session.files');
    for I := 0 to L.Count - 1 do
      if (Trim(L[I]) <> '') and (FDocs.FindByPath(L[I]) = nil) and FCtx.FileSystem.FileExists(L[I]) then
        if not FDocs.OpenFile(L[I], Doc, Err) then FCtx.Log.Warn('Session restore: ' + Err);
  finally
    L.Free;
  end;
  ActivePath := FCtx.Settings.GetStr('session.active');
  if ActivePath <> '' then
  begin
    Doc := FDocs.FindByPath(ActivePath);
    if Doc <> nil then FDocs.Active := Doc;
  end;
  { files given on the command line win }
  Args := TStringList.Create;
  try
    for I := 1 to ParamCount do
      if (ParamStr(I) <> '') and (ParamStr(I)[1] <> '-') then Args.Add(ParamStr(I));
    if Args.Count > 0 then FActions.OpenPaths(Args);
  finally
    Args.Free;
  end;
  if Restored > 0 then
    Say(Format('Restored %d unsaved document(s) from the last session.', [Restored]));
end;

procedure TShellModule.AddRecent(const Path: string);
var
  L: TStringList;
  I: Integer;
begin
  if Path = '' then Exit;
  L := TStringList.Create;
  try
    L.Text := FCtx.Settings.GetStr('session.recent');
    I := L.IndexOf(Path);
    if I >= 0 then L.Delete(I);
    L.Insert(0, Path);
    while L.Count > 20 do L.Delete(L.Count - 1);
    FCtx.Settings.SetStr('session.recent', Trim(L.Text));
  finally
    L.Free;
  end;
end;

procedure TShellModule.DocOpened(const Topic: string; Data: TObject);
begin
  if Data is TDocumentEventData then AddRecent(TDocumentEventData(Data).Doc.FilePath);
end;

procedure TShellModule.CmdPalette;
var
  Items, Details, Ids: TStringList;
  I, Picked: Integer;
  C: TCommandInfo;
begin
  Items := TStringList.Create;
  Details := TStringList.Create;
  Ids := TStringList.Create;
  try
    for I := 0 to FCtx.Commands.Count - 1 do
    begin
      C := FCtx.Commands.InfoAt(I);
      if (C.Title = '') or not FCtx.Commands.IsEnabled(C.Id) then Continue;
      Items.Add(C.Category + ': ' + C.Title);
      Details.Add(C.Shortcut);
      Ids.Add(C.Id);
    end;
    if PickFromList('Command Palette', 'Type a command:', Items, Details, Picked) then
      FCtx.Commands.Execute(Ids[Picked]);
  finally
    Ids.Free; Details.Free; Items.Free;
  end;
end;

procedure TShellModule.CmdQuickOpen;
var
  WS: IWorkspace;
  Files, Items, One: TStringList;
  I, Picked: Integer;
begin
  WS := FCtx.Services.Need(IWorkspace) as IWorkspace;
  if WS.Root = '' then
  begin
    MessageDlg('Go to File', 'Open a folder first (File > Open Folder, Ctrl+Shift+O).', mtInformation, [mbOK], 0);
    Exit;
  end;
  Files := TStringList.Create;
  Items := TStringList.Create;
  One := TStringList.Create;
  try
    WS.CollectFiles(Files, FCtx.Settings.GetInt('workspace.maxIndexedFiles'));
    for I := 0 to Files.Count - 1 do Items.Add(WS.RelativePath(Files[I]));
    if PickFromList('Go to File', 'Type part of a file name:', Items, nil, Picked) then
    begin
      One.Add(Files[Picked]);
      FActions.OpenPaths(One);
    end;
  finally
    One.Free; Items.Free; Files.Free;
  end;
end;

procedure TShellModule.CmdRecent;
var
  L, Existing, One: TStringList;
  I, Picked: Integer;
begin
  L := TStringList.Create;
  Existing := TStringList.Create;
  One := TStringList.Create;
  try
    L.Text := FCtx.Settings.GetStr('session.recent');
    for I := 0 to L.Count - 1 do
      if FCtx.FileSystem.FileExists(L[I]) then Existing.Add(L[I]);
    if Existing.Count = 0 then begin Say('No recent files.'); Exit; end;
    if PickFromList('Open Recent', 'Choose a file:', Existing, nil, Picked) then
    begin
      One.Add(Existing[Picked]);
      FActions.OpenPaths(One);
    end;
  finally
    One.Free; Existing.Free; L.Free;
  end;
end;

procedure TShellModule.CmdToggleExplorer; begin FForm.ToggleExplorer; end;
procedure TShellModule.CmdFullScreen; begin FForm.ToggleFullScreen; end;
procedure TShellModule.CmdExit; begin FForm.Close; end;
procedure TShellModule.CmdNextTab; begin FForm.CycleTab(1); end;
procedure TShellModule.CmdPrevTab; begin FForm.CycleTab(-1); end;

procedure TShellModule.CmdShortcuts;
var
  Items, Details: TStringList;
  I, Dummy: Integer;
  C: TCommandInfo;
begin
  Items := TStringList.Create;
  Details := TStringList.Create;
  try
    for I := 0 to FCtx.Commands.Count - 1 do
    begin
      C := FCtx.Commands.InfoAt(I);
      if (C.Title <> '') and (C.Shortcut <> '') then
      begin
        Items.Add(C.Category + ': ' + C.Title);
        Details.Add(C.Shortcut);
      end;
    end;
    PickFromList('Keyboard Shortcuts', 'Type to filter (read-only list):', Items, Details, Dummy);
  finally
    Details.Free; Items.Free;
  end;
end;

procedure TShellModule.CmdAbout;
var
  Plat: string;
begin
  {$IFDEF WINDOWS} Plat := 'Windows'; {$ELSE} Plat := 'Linux'; {$ENDIF}
  MessageDlg('About ' + APP_NAME,
    APP_NAME + ' ' + APP_VERSION + '  (' + Plat + ')' + LineEnding + LineEnding +
    'A small, offline, classic-looking code editor written in Free Pascal / Lazarus.' + LineEnding + LineEnding +
    'Settings and logs: ' + FCtx.FileSystem.ConfigDir,
    mtInformation, [mbOK], 0);
end;

procedure TShellModule.CmdOpenLog;
var
  Doc: IDocument;
  Err: string;
begin
  if not FDocs.OpenFile(FCtx.FileSystem.ConfigDir + 'retrocode.log', Doc, Err) then
    MessageDlg('Log file', Err, mtInformation, [mbOK], 0)
  else
    Doc.ReadOnly := True;
end;

end.
