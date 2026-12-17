unit RC.Settings.Module;
{ Settings module: provides ISettings and the settings window. No dependencies. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, RC.Core.Types, RC.Core.Interfaces,
  RC.Settings.Store, RC.Settings.Dialog;

type
  TSettingsModule = class(TInterfacedObject, IModule)
  private
    FCtx: IAppContext;
    FStore: TSettingsStore;
    FStoreIntf: ISettings;
    procedure CmdOpen;
    procedure CmdOpenJson;
  public
    function Name: string;
    function Dependencies: string;
    procedure Initialize(const Ctx: IAppContext);
    procedure Start;
    procedure Stop;
  end;

implementation

function TSettingsModule.Name: string; begin Result := 'settings'; end;
function TSettingsModule.Dependencies: string; begin Result := ''; end;

procedure TSettingsModule.Initialize(const Ctx: IAppContext);
begin
  FCtx := Ctx;
  FStore := TSettingsStore.Create(Ctx.FileSystem, Ctx.Log, Ctx.Events);
  FStoreIntf := FStore;
  Ctx.Services.Provide(ISettings, FStoreIntf);
  { Definitions are registered by the modules; the file is loaded in Start,
    after every module has had its say. Unknown keys are kept either way. }
end;

procedure TSettingsModule.Start;
begin
  FStore.Load;
  FCtx.Commands.Add('settings.open', 'Open Settings', 'Preferences', 'Ctrl+,', @CmdOpen);
  FCtx.Commands.Add('settings.openJson', 'Open settings.json', 'Preferences', '', @CmdOpenJson);
end;

procedure TSettingsModule.Stop;
begin
  if FStoreIntf <> nil then FStoreIntf.Save;
  FStoreIntf := nil;
  FStore := nil;
  FCtx := nil;
end;

procedure TSettingsModule.CmdOpen;
begin
  ShowSettingsDialog(FStoreIntf);
end;

procedure TSettingsModule.CmdOpenJson;
var
  Svc: IInterface;
  Doc: IDocument;
  Err: string;
begin
  FStoreIntf.Save;
  if FCtx.Services.TryGet(IDocumentManager, Svc) then
    (Svc as IDocumentManager).OpenFile(FCtx.FileSystem.ConfigDir + 'settings.json', Doc, Err);
end;

end.
