unit RC.Core.ModuleHost;
{ Application context + dependency-ordered module lifecycle. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, RC.Core.Types, RC.Core.Interfaces;

type
  TAppContext = class(TInterfacedObject, IAppContext)
  private
    FServices: IServiceRegistry;
    FEvents: IEventBus;
    FCommands: ICommandRegistry;
    FLog: ILogger;
    FFileSystem: IFileSystem;
  public
    constructor Create(const AServices: IServiceRegistry; const AEvents: IEventBus;
      const ACommands: ICommandRegistry; const ALog: ILogger; const AFs: IFileSystem);
    function GetServices: IServiceRegistry;
    function GetEvents: IEventBus;
    function GetCommands: ICommandRegistry;
    function GetLog: ILogger;
    function GetFileSystem: IFileSystem;
    function GetSettings: ISettings;
  end;

  TModuleHost = class
  private
    FModules: array of IModule;     { registration order }
    FOrder: array of Integer;       { dependency order (indexes into FModules) }
    FStarted: Integer;
    FCtx: IAppContext;
    function IndexOfName(const AName: string): Integer;
    procedure Resolve;
  public
    procedure Add(const M: IModule);
    procedure InitializeAll(const Ctx: IAppContext);
    procedure StartAll;
    procedure StopAll;   { reverse order; tolerant of failures }
  end;

implementation

{ TAppContext }

constructor TAppContext.Create(const AServices: IServiceRegistry; const AEvents: IEventBus;
  const ACommands: ICommandRegistry; const ALog: ILogger; const AFs: IFileSystem);
begin
  inherited Create;
  FServices := AServices;
  FEvents := AEvents;
  FCommands := ACommands;
  FLog := ALog;
  FFileSystem := AFs;
end;

function TAppContext.GetServices: IServiceRegistry; begin Result := FServices; end;
function TAppContext.GetEvents: IEventBus; begin Result := FEvents; end;
function TAppContext.GetCommands: ICommandRegistry; begin Result := FCommands; end;
function TAppContext.GetLog: ILogger; begin Result := FLog; end;
function TAppContext.GetFileSystem: IFileSystem; begin Result := FFileSystem; end;

function TAppContext.GetSettings: ISettings;
begin
  Result := FServices.Need(ISettings) as ISettings;
end;

{ TModuleHost }

procedure TModuleHost.Add(const M: IModule);
begin
  SetLength(FModules, Length(FModules) + 1);
  FModules[High(FModules)] := M;
end;

function TModuleHost.IndexOfName(const AName: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FModules) do
    if SameText(FModules[I].Name, AName) then Exit(I);
  Result := -1;
end;

procedure TModuleHost.Resolve;
var
  State: array of Byte;   { 0 = new, 1 = visiting, 2 = done }

  procedure Visit(I: Integer);
  var
    Deps: TStringList;
    D, J: Integer;
  begin
    if State[I] = 2 then Exit;
    if State[I] = 1 then
      raise EModuleError.Create('Circular module dependency at "' + FModules[I].Name + '"');
    State[I] := 1;
    Deps := TStringList.Create;
    try
      Deps.CommaText := FModules[I].Dependencies;
      for D := 0 to Deps.Count - 1 do
      begin
        if Trim(Deps[D]) = '' then Continue;
        J := IndexOfName(Trim(Deps[D]));
        if J < 0 then
          raise EModuleError.CreateFmt('Module "%s" requires missing module "%s"',
            [FModules[I].Name, Deps[D]]);
        Visit(J);
      end;
    finally
      Deps.Free;
    end;
    State[I] := 2;
    SetLength(FOrder, Length(FOrder) + 1);
    FOrder[High(FOrder)] := I;
  end;

var
  I: Integer;
begin
  SetLength(FOrder, 0);
  SetLength(State, Length(FModules));
  for I := 0 to High(State) do State[I] := 0;
  for I := 0 to High(FModules) do Visit(I);
end;

procedure TModuleHost.InitializeAll(const Ctx: IAppContext);
var
  I: Integer;
begin
  FCtx := Ctx;
  Resolve;
  for I := 0 to High(FOrder) do
  begin
    Ctx.Log.Info('Initialize module: ' + FModules[FOrder[I]].Name);
    FModules[FOrder[I]].Initialize(Ctx);
  end;
end;

procedure TModuleHost.StartAll;
begin
  FStarted := 0;
  while FStarted < Length(FOrder) do
  begin
    FCtx.Log.Info('Start module: ' + FModules[FOrder[FStarted]].Name);
    FModules[FOrder[FStarted]].Start;
    Inc(FStarted);
  end;
end;

procedure TModuleHost.StopAll;
var
  I: Integer;
begin
  for I := FStarted - 1 downto 0 do
    try
      FModules[FOrder[I]].Stop;
    except
      on E: Exception do
        if FCtx <> nil then FCtx.Log.Error('Stop failed (' + FModules[FOrder[I]].Name + '): ' + E.Message);
    end;
  FStarted := 0;
end;

end.
