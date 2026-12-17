unit RC.Text.Fuzzy;
{ Subsequence fuzzy matching for Quick Open and the Command Palette. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils;

{ Returns -1 when Pattern does not match; otherwise higher is better. }
function FuzzyScore(const Pattern, Text: string): Integer;

implementation

function IsSeparator(C: Char): Boolean;
begin
  Result := C in ['/', '\', '.', '_', '-', ' ', ':'];
end;

function FuzzyScore(const Pattern, Text: string): Integer;
var
  P, T, LastMatch: Integer;
  PL, TL: string;
begin
  if Pattern = '' then Exit(0);
  PL := LowerCase(Pattern);
  TL := LowerCase(Text);
  Result := 0;
  P := 1;
  LastMatch := 0;
  for T := 1 to Length(TL) do
  begin
    if P > Length(PL) then Break;
    if TL[T] = PL[P] then
    begin
      Inc(Result, 10);
      if (LastMatch > 0) and (T = LastMatch + 1) then Inc(Result, 15);           { consecutive }
      if (T = 1) or IsSeparator(TL[T - 1]) then Inc(Result, 20);               { word start }
      if (T > 1) and (Text[T] in ['A'..'Z']) and (Text[T - 1] in ['a'..'z']) then
        Inc(Result, 12);                                                       { camelCase hump }
      LastMatch := T;
      Inc(P);
    end;
  end;
  if P <= Length(PL) then Exit(-1);
  { prefer shorter candidates and matches in the file name part }
  Dec(Result, Length(Text) div 8);
  if Pos(PL, TL) > 0 then Inc(Result, 25);
end;

end.
