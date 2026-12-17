unit RC.Documents.Module;
{ Documents module: document list, disk I/O, auto save, hot exit. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, ExtCtrls,
  RC.Core.Types, RC.Core.Interfaces, RC.Settings.Store,
  RC.Documents.Manager, RC.Documents.AutoSave, RC.Documents.Actions;

type
  TDocumentsModule = class(TInterfacedObject, IModule)
  private
    FCtx: IAppContext;
    FManager: TDocumentManager;
    FManagerIntf: IDocumentManager;
    FActions: TDocumentActions;
    FActionsIntf: IDocumentActions;
    FAutoSaver: TAutoSaver;
    FTimer: TTimer;
    FLastRecovery: QWord;
    FLastExternalCheck: QWord;
    procedure DefineSettings;
    procedure OnTimer(Sender: TObject);
  public
    function Name: string;
    function Dependencies: string;
    procedure Initialize(const Ctx: IAppContext);
    procedure Start;
    procedure Stop;
  end;

implementation

function TDocumentsModule.Name: string; begin Result := 'documents'; end;
function TDocumentsModule.Dependencies: string; begin Result := 'settings'; end;

procedure TDocumentsModule.DefineSettings;
var
  S: ISettings;
begin
  S := FCtx.Settings;
  S.Define(EnumDef('files.autoSave', 'Files/Auto Save', 'Auto save',
    'After delay: saves a file shortly after you stop typing. On focus change: when you switch tab or window. Untitled files are never auto saved (they are protected by recovery snapshots).',
    '"Off","After delay","On focus change"', 'After delay'));
  S.Define(IntDef('files.autoSaveDelay', 'Files/Auto Save', 'Auto save delay (ms)',
    'Idle time before "After delay" saves.', 1000, 200, 60000));

  S.Define(BoolDef('files.trimTrailingWhitespace', 'Files/Saving', 'Trim trailing whitespace on save',
    'Applied on manual saves only, never on auto save.', False));
  S.Define(BoolDef('files.insertFinalNewline', 'Files/Saving', 'Ensure file ends with a newline', '', False));
  S.Define(EnumDef('files.eol', 'Files/Saving', 'Default line ending for new files',
    'Auto uses the platform default (LF on Linux, CRLF on Windows). Existing files keep their own.',
    'Auto,LF,CRLF', 'Auto'));
  S.Define(EnumDef('files.encoding', 'Files/Saving', 'Default encoding for new files', '',
    '"UTF-8","UTF-8 with BOM"', 'UTF-8'));
  S.Define(IntDef('files.maxSizeMB', 'Files/Saving', 'Largest file to open (MB)',
    'Bigger files are refused so the editor stays responsive.', 64, 1, 2048));

  S.Define(BoolDef('files.hotExit', 'Files/Recovery', 'Remember unsaved work when closing',
    'Unsaved changes are kept (also across crashes and power loss) and restored on the next start, without asking.', True));
  S.Define(IntDef('files.recoveryInterval', 'Files/Recovery', 'Recovery snapshot interval (seconds)', '', 5, 1, 300));
  S.Define(BoolDef('files.autoReload', 'Files/External Changes', 'Reload unmodified files changed on disk',
    'If you have unsaved edits you are always asked first.', True));

  S.Define(HiddenDef('session.lastDir', ''));
  S.Define(HiddenDef('session.files', ''));
  S.Define(HiddenDef('session.active', ''));
end;

procedure TDocumentsModule.Initialize(const Ctx: IAppContext);
begin
  FCtx := Ctx;
  DefineSettings;
  FManager := TDocumentManager.Create(Ctx.Services, Ctx.FileSystem, Ctx.Events, Ctx.Settings, Ctx.Log);
  FManagerIntf := FManager;
  Ctx.Services.Provide(IDocumentManager, FManagerIntf);
  FActions := TDocumentActions.Create(Ctx, FManagerIntf);
  FActionsIntf := FActions;
  Ctx.Services.Provide(IDocumentActions, FActionsIntf);
end;

procedure TDocumentsModule.Start;
begin
  FActions.RegisterCommands;
  FAutoSaver := TAutoSaver.Create(FManagerIntf, FCtx.Settings, FCtx.Events, FCtx.Log);
  FTimer := TTimer.Create(nil);
  FTimer.Interval := 250;
  FTimer.OnTimer := @OnTimer;
  FTimer.Enabled := True;
  FLastRecovery := GetTickCount64;
  FLastExternalCheck := GetTickCount64;
end;

procedure TDocumentsModule.OnTimer(Sender: TObject);
var
  Now64: QWord;
begin
  Now64 := GetTickCount64;
  try
    FAutoSaver.Tick;
    if Now64 - FLastRecovery >= QWord(FCtx.Settings.GetInt('files.recoveryInterval')) * 1000 then
    begin
      FLastRecovery := Now64;
      if FCtx.Settings.GetBool('files.hotExit') then FManagerIntf.FlushRecovery;
    end;
  except
    on E: Exception do FCtx.Log.Error('Documents timer: ' + E.Message);
  end;
end;

procedure TDocumentsModule.Stop;
begin
  if FTimer <> nil then
  begin
    FTimer.Enabled := False;
    FreeAndNil(FTimer);
  end;
  FreeAndNil(FAutoSaver);
  FActionsIntf := nil;
  FActions := nil;
  FManagerIntf := nil;
  FManager := nil;
  FCtx := nil;
end;

end.
