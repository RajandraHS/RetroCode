unit RC.Core.Commands;
{ Every user-visible action is a command: menu items, shortcuts and the
  command palette are all just different front ends to this registry. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, RC.Core.Interfaces;

type
  TCommandRegistry = class(TInterfacedObject, ICommandRegistry)
  private
    type
      TEntry = record
        Info: TCommandInfo;
        Run: TCommandProc;
        Enabled: TCommandEnabledFn;
      end;
  private
    FItems: array of TEntry;
    FLog: ILogger;
    function IndexOfId(const Id: string): Integer;
  public
    constructor Create(const ALog: ILogger);
    procedure Add(const Id, Title, Category, Shortcut: string;
      Run: TCommandProc; Enabled: TCommandEnabledFn = nil);
    function Execute(const Id: string): Boolean;
    function IsEnabled(const Id: string): Boolean;
    function Count: Integer;
    function InfoAt(Index: Integer): TCommandInfo;
    function Find(const Id: string; out Info: TCommandInfo): Boolean;
  end;

implementation

constructor TCommandRegistry.Create(const ALog: ILogger);
begin
  inherited Create;
  FLog := ALog;
end;

function TCommandRegistry.IndexOfId(const Id: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FItems) do
    if SameText(FItems[I].Info.Id, Id) then Exit(I);
  Result := -1;
end;

procedure TCommandRegistry.Add(const Id, Title, Category, Shortcut: string;
  Run: TCommandProc; Enabled: TCommandEnabledFn);
var
  I: Integer;
begin
  I := IndexOfId(Id);
  if I < 0 then
  begin
    I := Length(FItems);
    SetLength(FItems, I + 1);
  end;
  FItems[I].Info.Id := Id;
  FItems[I].Info.Title := Title;
  FItems[I].Info.Category := Category;
  FItems[I].Info.Shortcut := Shortcut;
  FItems[I].Run := Run;
  FItems[I].Enabled := Enabled;
end;

function TCommandRegistry.IsEnabled(const Id: string): Boolean;
var
  I: Integer;
begin
  I := IndexOfId(Id);
  if I < 0 then Exit(False);
  if Assigned(FItems[I].Enabled) then
  begin
    try
      Result := FItems[I].Enabled();
    except
      Result := False;
    end;
  end
  else
    Result := True;
end;

function TCommandRegistry.Execute(const Id: string): Boolean;
var
  I: Integer;
begin
  I := IndexOfId(Id);
  Result := (I >= 0) and IsEnabled(Id);
  if not Result then Exit;
  try
    FItems[I].Run();
  except
    on E: Exception do
    begin
      { A command must never take the application down. }
      if FLog <> nil then FLog.Error('Command "' + Id + '" failed: ' + E.ClassName + ': ' + E.Message);
      raise;  { surfaced by Application.OnException as a friendly dialog }
    end;
  end;
end;

function TCommandRegistry.Count: Integer;
begin
  Result := Length(FItems);
end;

function TCommandRegistry.InfoAt(Index: Integer): TCommandInfo;
begin
  Result := FItems[Index].Info;
end;

function TCommandRegistry.Find(const Id: string; out Info: TCommandInfo): Boolean;
var
  I: Integer;
begin
  I := IndexOfId(Id);
  Result := I >= 0;
  if Result then Info := FItems[I].Info;
end;

end.
