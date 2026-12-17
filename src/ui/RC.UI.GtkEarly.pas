unit RC.UI.GtkEarly;
{ MUST be the first unit in the program's uses clause, before "Interfaces".

  The LCL reads its system colours (button face, window background ...) once,
  while GTK starts up. To get the classic grey look the theme therefore has to
  be selected BEFORE that happens: this unit writes a small gtkrc file and
  points GTK2_RC_FILES at it from its initialization section.
  On Windows (and any non-GTK2 build) this unit does nothing. }
{$mode objfpc}{$H+}

interface

implementation

{$IFDEF LCLGTK2}
uses
  SysUtils, Classes;

function c_setenv(Name, Value: PChar; Overwrite: LongInt): LongInt; cdecl; external 'c' name 'setenv';

const
  RcText =
    'gtk-theme-name = "Raleigh"'#10 +
    'gtk-font-name = "Sans 9"'#10 +
    'gtk-button-images = 0'#10 +
    'gtk-menu-images = 0'#10 +
    'gtk-enable-animations = 0'#10 +
    'gtk-toolbar-style = GTK_TOOLBAR_TEXT'#10 +
    'style "retro" {'#10 +
    '  bg[NORMAL]       = "#c0c0c0"'#10 +
    '  bg[PRELIGHT]     = "#d0d0d0"'#10 +
    '  bg[ACTIVE]       = "#a8a8a8"'#10 +
    '  bg[INSENSITIVE]  = "#c0c0c0"'#10 +
    '  bg[SELECTED]     = "#000080"'#10 +
    '  fg[SELECTED]     = "#ffffff"'#10 +
    '  fg[INSENSITIVE]  = "#808080"'#10 +
    '  base[SELECTED]   = "#000080"'#10 +
    '  text[SELECTED]   = "#ffffff"'#10 +
    '}'#10 +
    'class "GtkWidget" style "retro"'#10 +
    'style "retro-edit" {'#10 +
    '  base[NORMAL]     = "#ffffff"'#10 +
    '  text[NORMAL]     = "#000000"'#10 +
    '}'#10 +
    'class "GtkEntry" style "retro-edit"'#10 +
    'class "GtkTreeView" style "retro-edit"'#10;

procedure InstallTheme;
var
  Dir, FileName: string;
  L: TStringList;
begin
  { Respect an explicit choice made by the user or a packager. }
  if GetEnvironmentVariable('RETROCODE_NATIVE_THEME') <> '' then Exit;
  try
    Dir := GetEnvironmentVariable('XDG_CONFIG_HOME');
    if Dir = '' then Dir := IncludeTrailingPathDelimiter(GetUserDir) + '.config';
    Dir := IncludeTrailingPathDelimiter(Dir) + 'retrocode';
    ForceDirectories(Dir);
    FileName := IncludeTrailingPathDelimiter(Dir) + 'gtkrc';
    L := TStringList.Create;
    try
      L.Text := RcText;
      L.SaveToFile(FileName);
    finally
      L.Free;
    end;
    c_setenv('GTK2_RC_FILES', PChar(FileName), 1);
  except
    { cosmetic only: if it fails the default theme is used }
  end;
end;

initialization
  InstallTheme;
{$ENDIF}

end.
