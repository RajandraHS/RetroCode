unit RC.App.Bootstrap;
{ Composition root: the only place that knows every concrete class.
  It builds the shared infrastructure, registers the modules, and runs. }
{$mode objfpc}{$H+}

interface

procedure RunApplication;

implementation

uses
  SysUtils, Classes, Forms, Dialogs, Controls,
  {$IFDEF UNIX} BaseUnix, {$ENDIF}
  RC.Core.Types, RC.Core.Interfaces, RC.Core.EventBus, RC.Core.Services,
  RC.Core.Commands, RC.Core.Logger, RC.Core.ModuleHost,
  RC.Infra.FileSystem, RC.UI.Classic,
  RC.Settings.Module, RC.Documents.Module, RC.Editor.Module,
  RC.Workspace.Module, RC.Terminal.Module, RC.Shell.Module;

type
  TCrashGuard = class
  private
    FLog: ILogger;
    FShowing: Boolean;
  public
    constructor Create(const ALog: ILogger);
    procedure Handle(Sender: TObject; E: Exception);
  end;

constructor TCrashGuard.Create(const ALog: ILogger);
begin
  inherited Create;
  FLog := ALog;
end;

procedure TCrashGuard.Handle(Sender: TObject; E: Exception);
begin
  FLog.Error('Unhandled exception: ' + E.ClassName + ': ' + E.Message);
  if FShowing then Exit;       { never stack error dialogs }
  FShowing := True;
  try
    MessageDlg('Unexpected error',
      'Something went wrong:' + LineEnding + E.Message + LineEnding + LineEnding +
      'Your unsaved work is protected by automatic recovery snapshots.' + LineEnding +
      'Details were written to the log file (Help > Open Log File).',
      mtError, [mbOK], 0);
  finally
    FShowing := False;
  end;
end;

procedure RunApplication;
var
  Fs: IFileSystem;
  Log: ILogger;
  Bus: IEventBus;
  Services: IServiceRegistry;
  Commands: ICommandRegistry;
  Ctx: IAppContext;
  Host: TModuleHost;
  Guard: TCrashGuard;
begin
  {$IFDEF UNIX}
  { A shell that dies must never kill us with SIGPIPE when we write to it. }
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  {$ENDIF}

  Fs := TDiskFileSystem.Create;
  Log := TFileLogger.Create(Fs.ConfigDir + 'retrocode.log', llInfo);
  Log.Info('---- ' + APP_NAME + ' ' + APP_VERSION + ' starting ----');
  Bus := TEventBus.Create(Log);
  Services := TServiceRegistry.Create;
  Commands := TCommandRegistry.Create(Log);
  Services.Provide(IFileSystem, Fs);
  Services.Provide(ILogger, Log);
  Services.Provide(IEventBus, Bus);
  Services.Provide(ICommandRegistry, Commands);
  Ctx := TAppContext.Create(Services, Bus, Commands, Log, Fs);

  Application.Title := APP_NAME;
  Application.Initialize;
  ApplyClassicLook;

  Guard := TCrashGuard.Create(Log);
  Host := TModuleHost.Create;
  try
    Application.OnException := @Guard.Handle;
    Host.Add(TSettingsModule.Create);
    Host.Add(TDocumentsModule.Create);
    Host.Add(TEditorModule.Create);
    Host.Add(TWorkspaceModule.Create);
    Host.Add(TTerminalModule.Create);
    Host.Add(TShellModule.Create);
    try
      Host.InitializeAll(Ctx);
      Host.StartAll;
    except
      on E: Exception do
      begin
        Log.Error('Startup failed: ' + E.ClassName + ': ' + E.Message);
        MessageDlg('Cannot start ' + APP_NAME, E.Message, mtError, [mbOK], 0);
        Host.StopAll;
        Exit;
      end;
    end;
    Application.Run;
    Host.StopAll;
    Log.Info('---- clean shutdown ----');
  finally
    Application.OnException := nil;
    Host.Free;
    Guard.Free;
  end;
end;

end.
