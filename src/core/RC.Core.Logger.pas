unit RC.Core.Logger;
{ Append-only file logger with size-based rotation. Logging never raises. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, SyncObjs, RC.Core.Types, RC.Core.Interfaces;

type
  TFileLogger = class(TInterfacedObject, ILogger)
  private
    FPath: string;
    FMinLevel: TLogLevel;
    FLock: TCriticalSection;
    FMaxBytes: Int64;
    procedure Rotate;
  public
    constructor Create(const APath: string; AMinLevel: TLogLevel = llInfo);
    destructor Destroy; override;
    procedure Log(Level: TLogLevel; const Msg: string);
    procedure Debug(const Msg: string);
    procedure Info(const Msg: string);
    procedure Warn(const Msg: string);
    procedure Error(const Msg: string);
  end;

  { Discards everything: used by unit tests. }
  TNullLogger = class(TInterfacedObject, ILogger)
  public
    procedure Log(Level: TLogLevel; const Msg: string);
    procedure Debug(const Msg: string);
    procedure Info(const Msg: string);
    procedure Warn(const Msg: string);
    procedure Error(const Msg: string);
  end;

implementation

const
  LevelTag: array[TLogLevel] of string = ('DEBUG', 'INFO ', 'WARN ', 'ERROR');

constructor TFileLogger.Create(const APath: string; AMinLevel: TLogLevel);
begin
  inherited Create;
  FPath := APath;
  FMinLevel := AMinLevel;
  FMaxBytes := 512 * 1024;
  FLock := TCriticalSection.Create;
end;

destructor TFileLogger.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

procedure TFileLogger.Rotate;
var
  SR: TSearchRec;
begin
  try
    if FindFirst(FPath, faAnyFile, SR) = 0 then
    begin
      if SR.Size > FMaxBytes then
      begin
        SysUtils.DeleteFile(FPath + '.1');
        RenameFile(FPath, FPath + '.1');
      end;
      FindClose(SR);
    end;
  except
  end;
end;

procedure TFileLogger.Log(Level: TLogLevel; const Msg: string);
var
  F: TextFile;
  Opened: Boolean;
begin
  if Level < FMinLevel then Exit;
  FLock.Enter;
  try
    try
      Rotate;
      AssignFile(F, FPath);
      Opened := False;
      try
        if FileExists(FPath) then Append(F) else Rewrite(F);
        Opened := True;
        WriteLn(F, FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now), ' ', LevelTag[Level], ' ', Msg);
      finally
        if Opened then CloseFile(F);
      end;
    except
      { logging must never break the application }
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TFileLogger.Debug(const Msg: string); begin Log(llDebug, Msg); end;
procedure TFileLogger.Info(const Msg: string);  begin Log(llInfo, Msg); end;
procedure TFileLogger.Warn(const Msg: string);  begin Log(llWarn, Msg); end;
procedure TFileLogger.Error(const Msg: string); begin Log(llError, Msg); end;

procedure TNullLogger.Log(Level: TLogLevel; const Msg: string); begin end;
procedure TNullLogger.Debug(const Msg: string); begin end;
procedure TNullLogger.Info(const Msg: string);  begin end;
procedure TNullLogger.Warn(const Msg: string);  begin end;
procedure TNullLogger.Error(const Msg: string); begin end;

end.
