unit RC.UI.Schemes;
{ Colour schemes for the text area. The window chrome intentionally stays
  classic grey; schemes only affect the editor and the terminal. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Graphics, SynEdit, SynEditHighlighter, SynGutterLineNumber;

type
  TEditorScheme = record
    Name: string;
    Back, Fore: TColor;
    Comment, Keyword, Str, Num, Sym, Pre: TColor;
    SelBack, SelFore: TColor;
    LineHL, GutterBack, GutterFore, Margin, Bracket: TColor;
    CommentItalic, KeywordBold: Boolean;
  end;

function SchemeCount: Integer;
function SchemeAt(Index: Integer): TEditorScheme;
function SchemeByName(const AName: string): TEditorScheme;
function SchemeNames: string;   { comma separated, for the settings enum }

procedure ApplySchemeToHighlighter(const S: TEditorScheme; H: TSynCustomHighlighter);
procedure ApplySchemeToEditor(const S: TEditorScheme; E: TSynEdit);

implementation

const
  Schemes: array[0..2] of TEditorScheme = (
    (Name: 'Classic Light';
     Back: $00FFFFFF; Fore: $00000000;
     Comment: $00808080; Keyword: $00800000; Str: $00000080; Num: $00008000; Sym: $00000000; Pre: $00800080;
     SelBack: $00800000; SelFore: $00FFFFFF;
     LineHL: $00F0F0F0; GutterBack: $00C0C0C0; GutterFore: $00404040; Margin: $00C0C0C0; Bracket: $00A0E0FF;
     CommentItalic: True; KeywordBold: True),
    (Name: 'Turbo Blue';     { homage to the Borland IDEs }
     Back: $00A80000; Fore: $0000FFFF;
     Comment: $00FFFF55; Keyword: $00FFFFFF; Str: $0055FF55; Num: $00FF55FF; Sym: $00FFFFFF; Pre: $0055FFFF;
     SelBack: $00A8A800; SelFore: $00000000;
     LineHL: $00B81010; GutterBack: $00A8A8A8; GutterFore: $00000000; Margin: $00A85400; Bracket: $0000A8A8;
     CommentItalic: False; KeywordBold: True),
    (Name: 'Terminal Dark';
     Back: $00101010; Fore: $00C0C0C0;
     Comment: $00808080; Keyword: $0000FFFF; Str: $0000C000; Num: $00FFA000; Sym: $00FFFFFF; Pre: $00FF80FF;
     SelBack: $00C0C0C0; SelFore: $00000000;
     LineHL: $00202020; GutterBack: $00303030; GutterFore: $00909090; Margin: $00404040; Bracket: $00006080;
     CommentItalic: True; KeywordBold: False)
  );

function SchemeCount: Integer;
begin
  Result := Length(Schemes);
end;

function SchemeAt(Index: Integer): TEditorScheme;
begin
  Result := Schemes[Index];
end;

function SchemeByName(const AName: string): TEditorScheme;
var
  I: Integer;
begin
  for I := 0 to High(Schemes) do
    if SameText(Schemes[I].Name, AName) then Exit(Schemes[I]);
  Result := Schemes[0];
end;

function SchemeNames: string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Schemes) do
  begin
    if I > 0 then Result := Result + ',';
    Result := Result + '"' + Schemes[I].Name + '"';
  end;
end;

procedure ApplySchemeToHighlighter(const S: TEditorScheme; H: TSynCustomHighlighter);
var
  I: Integer;
  A: TSynHighlighterAttributes;
  N: string;
begin
  if H = nil then Exit;
  for I := 0 to H.AttrCount - 1 do
  begin
    A := H.Attribute[I];
    N := LowerCase(A.StoredName + ' ' + A.Caption^);
    A.Background := clNone;
    A.Foreground := S.Fore;
    A.Style := [];
    if Pos('comment', N) > 0 then
    begin
      A.Foreground := S.Comment;
      if S.CommentItalic then A.Style := [fsItalic];
    end
    else if (Pos('string', N) > 0) or (Pos('quote', N) > 0) or (Pos('char', N) > 0) then
      A.Foreground := S.Str
    else if (Pos('number', N) > 0) or (Pos('float', N) > 0) or (Pos('hex', N) > 0) or (Pos('octal', N) > 0) then
      A.Foreground := S.Num
    else if (Pos('directive', N) > 0) or (Pos('preproc', N) > 0) or (Pos('asm', N) > 0) or
            (Pos('processing', N) > 0) or (Pos('doctype', N) > 0) then
      A.Foreground := S.Pre
    else if (Pos('key', N) > 0) or (Pos('reserved', N) > 0) or (Pos('tag', N) > 0) or
            (Pos('section', N) > 0) or (Pos('type', N) > 0) or (Pos('function', N) > 0) then
    begin
      A.Foreground := S.Keyword;
      if S.KeywordBold then A.Style := [fsBold];
    end
    else if (Pos('symbol', N) > 0) or (Pos('operator', N) > 0) then
      A.Foreground := S.Sym;
  end;
end;

procedure ApplySchemeToEditor(const S: TEditorScheme; E: TSynEdit);
begin
  E.Color := S.Back;
  E.Font.Color := S.Fore;
  E.SelectedColor.Background := S.SelBack;
  E.SelectedColor.Foreground := S.SelFore;
  E.LineHighlightColor.Background := S.LineHL;
  E.LineHighlightColor.Foreground := clNone;
  E.RightEdgeColor := S.Margin;
  E.Gutter.Color := S.GutterBack;
  E.BracketMatchColor.Background := S.Bracket;
  E.BracketMatchColor.Foreground := clNone;
  E.BracketMatchColor.Style := [fsBold];
  E.BracketMatchColor.StyleMask := [];
  E.Gutter.Parts.ByClass[TSynGutterLineNumber, 0].MarkupInfo.Background := S.GutterBack;
  E.Gutter.Parts.ByClass[TSynGutterLineNumber, 0].MarkupInfo.Foreground := S.GutterFore;
end;

end.
