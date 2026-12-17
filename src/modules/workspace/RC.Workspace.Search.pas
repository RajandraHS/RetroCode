unit RC.Workspace.Search;
{ Line matcher used by Find in Files. Pure logic (no GUI, no disk): unit-tested. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, RegExpr;

type
  TLineMatcher = class
  private
    FPattern: string;
    FMatchCase, FWholeWord: Boolean;
    FRegex: TRegExpr;
    FLowerPattern: string;
    function IsWordChar(C: Char): Boolean;
  public
    { Raises Exception on an invalid regular expression. }
    constructor Create(const APattern: string; AMatchCase, AWholeWord, ARegex: Boolean);
    destructor Destroy; override;
    { Position is 1-based, in bytes. }
    function Find(const Line: string; out MatchPos, MatchLen: Integer): Boolean;
  end;

{ Splits "*.pas;*.txt" style masks and tests a file name against them. Empty = all. }
function MatchesFileMasks(const FileName, Masks: string): Boolean;
function GlobMatch(const Pattern, Text: string): Boolean;

implementation

function TLineMatcher.IsWordChar(C: Char): Boolean;
begin
  Result := (C in ['a'..'z', 'A'..'Z', '0'..'9', '_']) or (Ord(C) >= 128);
end;

constructor TLineMatcher.Create(const APattern: string; AMatchCase, AWholeWord, ARegex: Boolean);
begin
  inherited Create;
  FPattern := APattern;
  FMatchCase := AMatchCase;
  FWholeWord := AWholeWord;
  FLowerPattern := LowerCase(APattern);
  if ARegex then
  begin
    FRegex := TRegExpr.Create;
    try
      FRegex.ModifierI := not AMatchCase;
      if AWholeWord then FRegex.Expression := '\b(?:' + APattern + ')\b'
      else FRegex.Expression := APattern;
      FRegex.Compile;
    except
      FreeAndNil(FRegex);
      raise;
    end;
  end;
end;

destructor TLineMatcher.Destroy;
begin
  FRegex.Free;
  inherited Destroy;
end;

function TLineMatcher.Find(const Line: string; out MatchPos, MatchLen: Integer): Boolean;
var
  Hay: string;
  P, From: Integer;
  OkLeft, OkRight: Boolean;
begin
  Result := False;
  MatchPos := 0;
  MatchLen := 0;
  if FPattern = '' then Exit;
  if FRegex <> nil then
  begin
    if FRegex.Exec(Line) then
    begin
      MatchPos := FRegex.MatchPos[0];
      MatchLen := FRegex.MatchLen[0];
      Result := MatchLen > 0;
    end;
    Exit;
  end;
  if FMatchCase then Hay := Line else Hay := LowerCase(Line);
  From := 1;
  while From <= Length(Hay) do
  begin
    if FMatchCase then P := Pos(FPattern, Hay, From) else P := Pos(FLowerPattern, Hay, From);
    if P = 0 then Exit;
    if FWholeWord then
    begin
      OkLeft := (P = 1) or not IsWordChar(Line[P - 1]);
      OkRight := (P + Length(FPattern) > Length(Line)) or not IsWordChar(Line[P + Length(FPattern)]);
      if not (OkLeft and OkRight) then
      begin
        From := P + 1;
        Continue;
      end;
    end;
    MatchPos := P;
    MatchLen := Length(FPattern);
    Exit(True);
  end;
end;

function GlobMatch(const Pattern, Text: string): Boolean;
var
  P, T, StarP, StarT: Integer;
  PL, TL: string;
begin
  PL := LowerCase(Pattern);
  TL := LowerCase(Text);
  P := 1; T := 1; StarP := 0; StarT := 0;
  while T <= Length(TL) do
  begin
    if (P <= Length(PL)) and ((PL[P] = '?') or (PL[P] = TL[T])) then
    begin
      Inc(P); Inc(T);
    end
    else if (P <= Length(PL)) and (PL[P] = '*') then
    begin
      StarP := P; StarT := T; Inc(P);
    end
    else if StarP > 0 then
    begin
      P := StarP + 1; Inc(StarT); T := StarT;
    end
    else
      Exit(False);
  end;
  while (P <= Length(PL)) and (PL[P] = '*') do Inc(P);
  Result := P > Length(PL);
end;

function MatchesFileMasks(const FileName, Masks: string): Boolean;
var
  L: TStringList;
  I: Integer;
  M: string;
begin
  if Trim(Masks) = '' then Exit(True);
  L := TStringList.Create;
  try
    L.Delimiter := ';';
    L.StrictDelimiter := True;
    L.DelimitedText := StringReplace(Masks, ',', ';', [rfReplaceAll]);
    for I := 0 to L.Count - 1 do
    begin
      M := Trim(L[I]);
      if (M <> '') and GlobMatch(M, FileName) then Exit(True);
    end;
  finally
    L.Free;
  end;
  Result := False;
end;

end.
