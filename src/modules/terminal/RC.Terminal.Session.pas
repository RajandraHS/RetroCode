unit RC.Terminal.Session;
{ One shell process connected through pipes. Polled from a timer: no threads,
  therefore no races, and shutting down can never deadlock. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Process,
  {$IFDEF UNIX} BaseUnix, {$ENDIF}
  RC.Core.Types;

type
  TTerminalSession = class
  private
    FProcess: TProcess;
    FExitReported: Boolean;
    FStartError: string;
  public
    destructor Destroy; override;
    { ShellExe = '' selects the platform default. }
    function Start(const ShellExe, WorkDir: string): Boolean;
    function IsRunning: Boolean;
    { Returns whatever output is available right now ('' if none). }
    function ReadAvailable: string;
    { True once, the first time the process is found dead. }
    function JustExited(out ExitCode: Integer): Boolean;
    function SendLine(const Line: string): Boolean;
    { Linux: SIGINT to the foreground commands of the shell, not to the shell. }
    procedure Interrupt;
    procedure Stop;
    property StartError: string read FStartError;
  end;

function DefaultShell: string;

implementation

function DefaultShell: string;
begin
  {$IFDEF WINDOWS}
  Result := GetEnvironmentVariable('COMSPEC');
  if Result = '' then Result := 'cmd.exe';
  {$ELSE}
  Result := GetEnvironmentVariable('SHELL');
  if (Result = '') or not FileExists(Result) then Result := '/bin/sh';
  {$ENDIF}
end;

destructor TTerminalSession.Destroy;
begin
  Stop;
  inherited Destroy;
end;

function TTerminalSession.Start(const ShellExe, WorkDir: string): Boolean;
var
  Exe: string;
begin
  Stop;
  FStartError := '';
  FExitReported := False;
  Exe := ShellExe;
  if Exe = '' then Exe := DefaultShell;
  FProcess := TProcess.Create(nil);
  try
    FProcess.Options := [poUsePipes, poStderrToOutput, poNoConsole];
    FProcess.ShowWindow := swoHIDE;
    if (WorkDir <> '') and DirectoryExists(WorkDir) then FProcess.CurrentDirectory := WorkDir;
    {$IFDEF WINDOWS}
    FProcess.Executable := Exe;
    if SameText(ExtractFileName(Exe), 'cmd.exe') then
    begin
      FProcess.Parameters.Add('/Q');
      FProcess.Parameters.Add('/K');
      FProcess.Parameters.Add('chcp 65001>nul');
    end;
    {$ELSE}
    { setsid gives the shell its own process group so the whole tree can be stopped. }
    if FileExists('/usr/bin/setsid') then
    begin
      FProcess.Executable := '/usr/bin/setsid';
      FProcess.Parameters.Add(Exe);
    end
    else
      FProcess.Executable := Exe;
    {$ENDIF}
    FProcess.Execute;
    Result := True;
  except
    on E: Exception do
    begin
      FStartError := 'Could not start "' + Exe + '": ' + E.Message;
      FreeAndNil(FProcess);
      Result := False;
    end;
  end;
end;

function TTerminalSession.IsRunning: Boolean;
begin
  Result := (FProcess <> nil) and FProcess.Running;
end;

function TTerminalSession.ReadAvailable: string;
var
  N: Integer;
begin
  Result := '';
  if FProcess = nil then Exit;
  try
    N := FProcess.Output.NumBytesAvailable;
    if N > 65536 then N := 65536;
    if N > 0 then
    begin
      SetLength(Result, N);
      N := FProcess.Output.Read(Result[1], N);
      SetLength(Result, N);
    end;
  except
    Result := '';
  end;
end;

function TTerminalSession.JustExited(out ExitCode: Integer): Boolean;
begin
  Result := False;
  ExitCode := 0;
  if (FProcess = nil) or FExitReported or FProcess.Running then Exit;
  FExitReported := True;
  ExitCode := FProcess.ExitStatus;
  Result := True;
end;

function TTerminalSession.SendLine(const Line: string): Boolean;
var
  S: string;
begin
  Result := False;
  if not IsRunning then Exit;
  {$IFDEF WINDOWS}
  S := Line + #13#10;
  {$ELSE}
  S := Line + #10;
  {$ENDIF}
  try
    FProcess.Input.WriteBuffer(S[1], Length(S));
    Result := True;
  except
    Result := False;     { broken pipe: the shell died; the poll reports it }
  end;
end;

procedure TTerminalSession.Interrupt;
{$IFDEF UNIX}
var
  P: TProcess;
begin
  if not IsRunning then Exit;
  P := TProcess.Create(nil);
  try
    P.Executable := 'pkill';
    P.Parameters.Add('-INT');
    P.Parameters.Add('-P');
    P.Parameters.Add(IntToStr(FProcess.ProcessID));
    P.Options := [poWaitOnExit, poNoConsole];
    try
      P.Execute;
    except
      { pkill missing: nothing else we can safely do }
    end;
  finally
    P.Free;
  end;
end;
{$ELSE}
begin
  { Windows has no portable per-command interrupt for piped consoles; use Restart. }
end;
{$ENDIF}

procedure TTerminalSession.Stop;
var
  I: Integer;
begin
  if FProcess = nil then Exit;
  try
    if FProcess.Running then
    begin
      {$IFDEF UNIX}
      fpKill(-FProcess.ProcessID, SIGTERM);    { whole group }
      {$ENDIF}
      FProcess.Terminate(0);
      for I := 1 to 20 do
      begin
        if not FProcess.Running then Break;
        Sleep(25);
      end;
      {$IFDEF UNIX}
      if FProcess.Running then fpKill(-FProcess.ProcessID, SIGKILL);
      {$ENDIF}
    end;
  except
  end;
  FreeAndNil(FProcess);
end;

end.
