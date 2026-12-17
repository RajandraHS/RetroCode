program RetroCodeTests;
{ Headless test suite. Needs only the Free Pascal compiler (no Lazarus, no display):

    fpc -MObjFPC -Sh -Fu../src/core -Fu../src/infra ... RetroCodeTests.lpr   (see tests/run.sh)

  Exit code 0 = all tests passed. }
{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX} cthreads, {$ENDIF}
  SysUtils, RC.Tests.Framework, RC.Tests.Pure, RC.Tests.Disk;

begin
  RunPureTests;
  RunDiskTests;
  ExitCode := Summary;
end.
