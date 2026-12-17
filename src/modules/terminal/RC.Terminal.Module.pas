unit RC.Terminal.Module;
{ Terminal module: docked (resizable) or detached into its own window. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, Forms, ExtCtrls,
  RC.Core.Types, RC.Core.Interfaces, RC.Settings.Store, RC.Terminal.Panel;

type
  TTerminalModule = class(TInterfacedObject, IModule, ITerminalService)
  private
    FCtx: IAppContext;
    FHost: TWinControl;
    FPanel: TTerminalPanel;
    FFloat: TForm;
    FDetached: Boolean;
    FVisible: Boolean;
    FToken: Integer;
    procedure DefineSettings;
    procedure EnsurePanel;
    procedure Place;
    procedure PanelDetachToggle(Sender: TObject);
    procedure PanelHide(Sender: TObject);
    procedure PanelResized(Sender: TObject);
    procedure FloatClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FloatMoved(Sender: TObject);
    procedure SettingChanged(const Topic: string; Data: TObject);
    procedure SaveFloatRect;
    procedure CmdToggle; procedure CmdNew; procedure CmdClear; procedure CmdInterrupt;
    procedure CmdDetach; procedure CmdDock;
    function NotDetached: Boolean;
    function IsDetachedFn: Boolean;
  public
    function Name: string;
    function Dependencies: string;
    procedure Initialize(const Ctx: IAppContext);
    procedure Start;
    procedure Stop;
    { ITerminalService }
    function IsVisible: Boolean;
    function IsDetached: Boolean;
    procedure Show;
    procedure Hide;
    procedure Toggle;
    procedure Detach;
    procedure Attach;
    procedure NewSession;
    procedure SendLine(const CommandLine: string);
    procedure SetDockHost(Host: TComponent);
    procedure PersistState;
  end;

implementation

function TTerminalModule.Name: string; begin Result := 'terminal'; end;
function TTerminalModule.Dependencies: string; begin Result := 'settings,editor,workspace'; end;

procedure TTerminalModule.DefineSettings;
var
  S: ISettings;
begin
  S := FCtx.Settings;
  S.Define(StrDef('terminal.shell', 'Terminal', 'Shell program',
    'Full path of the shell to run. Empty = $SHELL on Linux, cmd.exe on Windows.', ''));
  S.Define(BoolDef('terminal.startInWorkspace', 'Terminal', 'Start in the open folder',
    'Otherwise the shell starts in your home directory.', True));
  S.Define(FontDef('terminal.fontName', 'Terminal', 'Font family', 'Empty = same as the editor.', ''));
  S.Define(IntDef('terminal.fontSize', 'Terminal', 'Font size', '', 10, 6, 40));
  S.Define(IntDef('terminal.scrollback', 'Terminal', 'Scrollback lines', 'Older output is discarded.', 5000, 200, 200000));
  S.Define(HiddenDef('terminal.visible', 'false'));
  S.Define(HiddenDef('terminal.detached', 'false'));
  S.Define(HiddenDef('terminal.height', '220'));
  S.Define(HiddenDef('terminal.floatRect', ''));
end;

procedure TTerminalModule.Initialize(const Ctx: IAppContext);
begin
  FCtx := Ctx;
  DefineSettings;
  Ctx.Services.Provide(ITerminalService, Self);
end;

function TTerminalModule.NotDetached: Boolean; begin Result := not FDetached; end;
function TTerminalModule.IsDetachedFn: Boolean; begin Result := FDetached; end;

procedure TTerminalModule.Start;
begin
  FCtx.Commands.Add('terminal.toggle',    'Toggle Terminal',        'Terminal', 'Ctrl+`', @CmdToggle);
  FCtx.Commands.Add('terminal.new',       'New Terminal Session',   'Terminal', 'Ctrl+Shift+`', @CmdNew);
  FCtx.Commands.Add('terminal.clear',     'Clear Terminal',         'Terminal', '', @CmdClear);
  FCtx.Commands.Add('terminal.interrupt', 'Interrupt Running Command', 'Terminal', '', @CmdInterrupt);
  FCtx.Commands.Add('terminal.detach',    'Detach Terminal into Own Window', 'Terminal', '', @CmdDetach, @NotDetached);
  FCtx.Commands.Add('terminal.dock',      'Dock Terminal into Main Window',  'Terminal', '', @CmdDock, @IsDetachedFn);
  FToken := FCtx.Events.Subscribe(EV_SETTINGS_CHANGED, @SettingChanged);
end;

procedure TTerminalModule.Stop;
begin
  if FCtx <> nil then
  begin
    FCtx.Events.Unsubscribe(FToken);
    PersistState;
  end;
  if FFloat <> nil then
  begin
    FFloat.OnClose := nil;
    if FPanel <> nil then FPanel.Parent := nil;
    FreeAndNil(FFloat);
  end;
  FreeAndNil(FPanel);     { stops the shell process and its children }
  FHost := nil;
  FCtx := nil;
end;

procedure TTerminalModule.SetDockHost(Host: TComponent);
begin
  FHost := Host as TWinControl;
  FHost.Height := FCtx.Settings.GetInt('terminal.height');
  FHost.Visible := False;
  FDetached := FCtx.Settings.GetBool('terminal.detached');
  if FCtx.Settings.GetBool('terminal.visible') then Show;
end;

procedure TTerminalModule.EnsurePanel;
begin
  if FPanel <> nil then Exit;
  FPanel := TTerminalPanel.Create(nil, FCtx);
  FPanel.OnDetachToggle := @PanelDetachToggle;
  FPanel.OnHideRequest := @PanelHide;
  FPanel.OnResized := @PanelResized;
end;

procedure TTerminalModule.SaveFloatRect;
begin
  if FFloat <> nil then
    FCtx.Settings.SetStr('terminal.floatRect',
      Format('%d,%d,%d,%d', [FFloat.Left, FFloat.Top, FFloat.Width, FFloat.Height]));
end;

procedure TTerminalModule.Place;
var
  R: TStringList;
begin
  EnsurePanel;
  if FDetached then
  begin
    if FFloat = nil then
    begin
      FFloat := TForm.CreateNew(Application);
      FFloat.Caption := 'Terminal';
      FFloat.Width := 760;
      FFloat.Height := 380;
      FFloat.Position := poDefaultPosOnly;
      FFloat.OnClose := @FloatClose;
      FFloat.OnResize := @FloatMoved;
      R := TStringList.Create;
      try
        R.CommaText := FCtx.Settings.GetStr('terminal.floatRect');
        if R.Count = 4 then
        begin
          FFloat.Position := poDesigned;
          FFloat.SetBounds(StrToIntDef(R[0], 100), StrToIntDef(R[1], 100),
            StrToIntDef(R[2], 760), StrToIntDef(R[3], 380));
        end;
      finally
        R.Free;
      end;
    end;
    FPanel.Parent := FFloat;
    FPanel.Align := alClient;
    FPanel.SetDocked(False);
    if FHost <> nil then FHost.Visible := False;
    FFloat.Show;
  end
  else
  begin
    if FHost = nil then Exit;
    if FFloat <> nil then
    begin
      SaveFloatRect;
      FPanel.Parent := FHost;
      FFloat.OnClose := nil;
      FreeAndNil(FFloat);
    end;
    FPanel.Parent := FHost;
    FPanel.Align := alClient;
    FPanel.SetDocked(True);
    FHost.Visible := True;
  end;
  FPanel.StartSession;
  FPanel.FocusInput;
end;

function TTerminalModule.IsVisible: Boolean;
begin
  Result := FVisible;
end;

function TTerminalModule.IsDetached: Boolean;
begin
  Result := FDetached;
end;

procedure TTerminalModule.Show;
begin
  FVisible := True;
  Place;
  PersistState;
end;

procedure TTerminalModule.Hide;
begin
  FVisible := False;
  if FFloat <> nil then
  begin
    SaveFloatRect;
    FFloat.Hide;
  end;
  if FHost <> nil then FHost.Visible := False;
  PersistState;
end;

procedure TTerminalModule.Toggle;
begin
  if FVisible then Hide else Show;
end;

procedure TTerminalModule.Detach;
begin
  FDetached := True;
  FVisible := True;
  Place;
  PersistState;
end;

procedure TTerminalModule.Attach;
begin
  FDetached := False;
  FVisible := True;
  Place;
  PersistState;
end;

procedure TTerminalModule.NewSession;
begin
  Show;
  FPanel.Restart;
end;

procedure TTerminalModule.SendLine(const CommandLine: string);
begin
  Show;
  FPanel.SendLine(CommandLine);
end;

procedure TTerminalModule.PersistState;
begin
  if FCtx = nil then Exit;
  FCtx.Settings.SetBool('terminal.visible', FVisible);
  FCtx.Settings.SetBool('terminal.detached', FDetached);
  if (FHost <> nil) and (not FDetached) and (FHost.Height >= 80) then
    FCtx.Settings.SetInt('terminal.height', FHost.Height);
end;

procedure TTerminalModule.PanelDetachToggle(Sender: TObject);
begin
  if FDetached then Attach else Detach;
end;

procedure TTerminalModule.PanelHide(Sender: TObject);
begin
  Hide;
end;

procedure TTerminalModule.PanelResized(Sender: TObject);
begin
  PersistState;
end;

procedure TTerminalModule.FloatClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  { closing the floating window = hide the terminal and bring it home }
  CloseAction := caHide;
  SaveFloatRect;
  FDetached := False;
  FVisible := False;
  PersistState;
  if FPanel <> nil then
  begin
    FPanel.Parent := FHost;
    FPanel.Align := alClient;
    FPanel.SetDocked(True);
  end;
  if FHost <> nil then FHost.Visible := False;
end;

procedure TTerminalModule.FloatMoved(Sender: TObject);
begin
  SaveFloatRect;
end;

procedure TTerminalModule.SettingChanged(const Topic: string; Data: TObject);
var
  K: string;
begin
  if (FPanel = nil) or not (Data is TSettingChangeData) then Exit;
  K := TSettingChangeData(Data).Key;
  if (Copy(K, 1, 9) = 'terminal.') or (K = 'editor.colorScheme') or (K = 'editor.fontName') then
    FPanel.ApplySettings;
end;

procedure TTerminalModule.CmdToggle; begin Toggle; end;
procedure TTerminalModule.CmdNew; begin NewSession; end;
procedure TTerminalModule.CmdClear; begin Show; FPanel.ClearOutput; end;
procedure TTerminalModule.CmdInterrupt; begin if FPanel <> nil then FPanel.Interrupt; end;
procedure TTerminalModule.CmdDetach; begin Detach; end;
procedure TTerminalModule.CmdDock; begin Attach; end;

end.
