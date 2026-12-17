unit RC.UI.Classic;
{ Makes the application look like a late-90s desktop program.

  Windows: the executable carries no "visual styles" manifest, so Windows draws
           the classic grey bevelled controls on its own. Nothing to do here.
  Linux  : GTK2 is switched to its built-in engine-less "Raleigh" theme with
           grey colours, bevelled widgets and no icons on buttons or menus. }
{$mode objfpc}{$H+}

interface

procedure ApplyClassicLook;

implementation

procedure ApplyClassicLook;
begin
  { GTK: done earlier by RC.UI.GtkEarly (it has to precede widgetset start-up).
    Windows: the missing visual-styles manifest already gives the classic look.
    Kept as the single hook for any future per-platform tweak after start-up. }
end;

end.
