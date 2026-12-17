program RetroCode;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  RC.UI.GtkEarly,   // must stay before Interfaces: selects the classic GTK theme
  Interfaces, // the LCL widgetset (GTK2 on Linux, Win32 on Windows)
  Forms,
  RC.App.Bootstrap;

begin
  RunApplication;
end.
