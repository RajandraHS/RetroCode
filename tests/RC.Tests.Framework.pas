unit RC.Tests.Framework;
{ A tiny dependency-free test runner (works with a bare FPC install). }
{$mode objfpc}{$H+}

interface

uses
  SysUtils;

type
  TTestProc = procedure;

procedure Suite(const Name: string);
procedure Test(const Name: string; Proc: TTestProc);
procedure Check(Condition: Boolean; const Msg: string = 'condition is false');
procedure CheckEq(const Expected, Actual: string; const Msg: string = '');
procedure CheckEq(Expected, Actual: Int64; const Msg: string = '');
procedure CheckRaises(Proc: TTestProc; ExceptionClass: ExceptClass; const Msg: string = '');
function Summary: Integer;

implementation

var
  Passed, Failed: Integer;
  Failures: array of string;
  CurrentSuite: string;

type
  ETestFailure = class(Exception);

procedure Suite(const Name: string);
begin
  CurrentSuite := Name;
  WriteLn;
  WriteLn('== ', Name);
end;

procedure Test(const Name: string; Proc: TTestProc);
begin
  try
    Proc;
    Inc(Passed);
    WriteLn('  ok   ', Name);
  except
    on E: Exception do
    begin
      Inc(Failed);
      SetLength(Failures, Length(Failures) + 1);
      Failures[High(Failures)] := CurrentSuite + ' / ' + Name + ': ' + E.Message;
      WriteLn('  FAIL ', Name, ' -> ', E.Message);
    end;
  end;
end;

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise ETestFailure.Create(Msg);
end;

procedure CheckEq(const Expected, Actual: string; const Msg: string);
begin
  if Expected <> Actual then
    raise ETestFailure.Create(Msg + ' expected "' + Expected + '" but got "' + Actual + '"');
end;

procedure CheckEq(Expected, Actual: Int64; const Msg: string);
begin
  if Expected <> Actual then
    raise ETestFailure.CreateFmt('%s expected %d but got %d', [Msg, Expected, Actual]);
end;

procedure CheckRaises(Proc: TTestProc; ExceptionClass: ExceptClass; const Msg: string);
begin
  try
    Proc;
  except
    on E: Exception do
    begin
      if E is ExceptionClass then Exit;
      raise ETestFailure.Create(Msg + ' raised ' + E.ClassName + ' instead of ' + ExceptionClass.ClassName);
    end;
  end;
  raise ETestFailure.Create(Msg + ' did not raise ' + ExceptionClass.ClassName);
end;

function Summary: Integer;
var
  I: Integer;
begin
  WriteLn;
  WriteLn('----------------------------------------');
  WriteLn(Passed, ' passed, ', Failed, ' failed');
  for I := 0 to High(Failures) do WriteLn('  * ', Failures[I]);
  if Failed = 0 then Result := 0 else Result := 1;
end;

end.
