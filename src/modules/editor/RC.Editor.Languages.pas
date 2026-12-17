unit RC.Editor.Languages;
{ Language table (extension -> language -> highlighter + comment token). }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, SynEditHighlighter,
  SynHighlighterPas, SynHighlighterLFM, SynHighlighterCpp, SynHighlighterJava,
  SynHighlighterJScript, SynHighlighterHTML, SynHighlighterXML, SynHighlighterCss,
  SynHighlighterPython, SynHighlighterSQL, SynHighlighterPHP, SynHighlighterPerl,
  SynHighlighterUNIXShellScript, SynHighlighterBat, SynHighlighterDiff,
  SynHighlighterIni, SynHighlighterTeX, SynHighlighterVB;

const
  LANG_PLAIN = 'plaintext';

type
  TLanguageInfo = record
    Id: string;
    Name: string;
    Extensions: string;   { ';' separated, lower case, no dot }
    LineComment: string;  { '' = none }
    Filenames: string;    { ';' separated exact file names (Makefile, ...) }
  end;

function LanguageCount: Integer;
function LanguageAt(Index: Integer): TLanguageInfo;
function FindLanguage(const Id: string): TLanguageInfo;
function LanguageIdForFile(const FileName: string): string;
{ Creates a NEW highlighter (nil for plain text). The caller owns it. }
function CreateHighlighterFor(const LanguageId: string; AOwner: TComponent): TSynCustomHighlighter;

implementation

const
  Langs: array[0..18] of TLanguageInfo = (
    (Id: LANG_PLAIN;    Name: 'Plain Text';   Extensions: 'txt;text;log;md;markdown;yml;yaml;toml;csv'; LineComment: ''; Filenames: 'readme;license;changelog'),
    (Id: 'pascal';      Name: 'Pascal';       Extensions: 'pas;pp;lpr;dpr;inc;p;lpi_;dpk';  LineComment: '//'; Filenames: ''),
    (Id: 'lfm';         Name: 'Lazarus Form'; Extensions: 'lfm;dfm;fmx';                    LineComment: '';   Filenames: ''),
    (Id: 'cpp';         Name: 'C / C++';      Extensions: 'c;h;cpp;hpp;cc;cxx;hh;hxx;ino;cs;go;rs;swift;kt;m'; LineComment: '//'; Filenames: ''),
    (Id: 'java';        Name: 'Java';         Extensions: 'java';                           LineComment: '//'; Filenames: ''),
    (Id: 'javascript';  Name: 'JavaScript / JSON'; Extensions: 'js;mjs;cjs;jsx;ts;tsx;json;jsonc;webmanifest'; LineComment: '//'; Filenames: ''),
    (Id: 'html';        Name: 'HTML';         Extensions: 'html;htm;xhtml;vue;svelte';      LineComment: '';   Filenames: ''),
    (Id: 'xml';         Name: 'XML';          Extensions: 'xml;svg;xsl;xslt;xsd;lpi;lpk;lps;xaml;csproj;plist;rss;atom'; LineComment: ''; Filenames: ''),
    (Id: 'css';         Name: 'CSS';          Extensions: 'css;scss;less';                  LineComment: '';   Filenames: ''),
    (Id: 'python';      Name: 'Python';       Extensions: 'py;pyw;pyi;rpy';                 LineComment: '#';  Filenames: ''),
    (Id: 'sql';         Name: 'SQL';          Extensions: 'sql;ddl;dml';                    LineComment: '--'; Filenames: ''),
    (Id: 'php';         Name: 'PHP';          Extensions: 'php;phtml;php3;php4;php5';       LineComment: '//'; Filenames: ''),
    (Id: 'perl';        Name: 'Perl';         Extensions: 'pl;pm;t;pod';                    LineComment: '#';  Filenames: ''),
    (Id: 'shell';       Name: 'Shell Script'; Extensions: 'sh;bash;zsh;ksh;profile;bashrc;env'; LineComment: '#'; Filenames: '.bashrc;.profile;.zshrc'),
    (Id: 'batch';       Name: 'Batch';        Extensions: 'bat;cmd';                        LineComment: 'REM '; Filenames: ''),
    (Id: 'diff';        Name: 'Diff / Patch'; Extensions: 'diff;patch';                     LineComment: '';   Filenames: ''),
    (Id: 'ini';         Name: 'INI / Config'; Extensions: 'ini;cfg;conf;desktop;properties;editorconfig;gitconfig'; LineComment: ';'; Filenames: '.gitignore;.editorconfig'),
    (Id: 'tex';         Name: 'TeX / LaTeX';  Extensions: 'tex;sty;cls;bib';                LineComment: '%';  Filenames: ''),
    (Id: 'vb';          Name: 'Visual Basic'; Extensions: 'vb;vbs;bas;frm;cls_';            LineComment: '''';  Filenames: '')
  );

function LanguageCount: Integer;
begin
  Result := Length(Langs);
end;

function LanguageAt(Index: Integer): TLanguageInfo;
begin
  Result := Langs[Index];
end;

function FindLanguage(const Id: string): TLanguageInfo;
var
  I: Integer;
begin
  for I := 0 to High(Langs) do
    if SameText(Langs[I].Id, Id) then Exit(Langs[I]);
  Result := Langs[0];
end;

function InList(const List, Item: string): Boolean;
begin
  Result := (Item <> '') and (Pos(';' + Item + ';', ';' + List + ';') > 0);
end;

function LanguageIdForFile(const FileName: string): string;
var
  Base, Ext: string;
  I: Integer;
begin
  Base := LowerCase(ExtractFileName(FileName));
  Ext := LowerCase(ExtractFileExt(Base));
  if (Ext <> '') and (Ext[1] = '.') then Delete(Ext, 1, 1);
  if Base = 'makefile' then Exit('shell');
  for I := 0 to High(Langs) do
    if InList(Langs[I].Filenames, Base) then Exit(Langs[I].Id);
  for I := 0 to High(Langs) do
    if InList(Langs[I].Extensions, Ext) then Exit(Langs[I].Id);
  Result := LANG_PLAIN;
end;

function CreateHighlighterFor(const LanguageId: string; AOwner: TComponent): TSynCustomHighlighter;
begin
  Result := nil;
  if LanguageId = 'pascal' then Result := TSynPasSyn.Create(AOwner)
  else if LanguageId = 'lfm' then Result := TSynLFMSyn.Create(AOwner)
  else if LanguageId = 'cpp' then Result := TSynCppSyn.Create(AOwner)
  else if LanguageId = 'java' then Result := TSynJavaSyn.Create(AOwner)
  else if LanguageId = 'javascript' then Result := TSynJScriptSyn.Create(AOwner)
  else if LanguageId = 'html' then Result := TSynHTMLSyn.Create(AOwner)
  else if LanguageId = 'xml' then Result := TSynXMLSyn.Create(AOwner)
  else if LanguageId = 'css' then Result := TSynCssSyn.Create(AOwner)
  else if LanguageId = 'python' then Result := TSynPythonSyn.Create(AOwner)
  else if LanguageId = 'sql' then Result := TSynSQLSyn.Create(AOwner)
  else if LanguageId = 'php' then Result := TSynPHPSyn.Create(AOwner)
  else if LanguageId = 'perl' then Result := TSynPerlSyn.Create(AOwner)
  else if LanguageId = 'shell' then Result := TSynUNIXShellScriptSyn.Create(AOwner)
  else if LanguageId = 'batch' then Result := TSynBatSyn.Create(AOwner)
  else if LanguageId = 'diff' then Result := TSynDiffSyn.Create(AOwner)
  else if LanguageId = 'ini' then Result := TSynIniSyn.Create(AOwner)
  else if LanguageId = 'tex' then Result := TSynTeXSyn.Create(AOwner)
  else if LanguageId = 'vb' then Result := TSynVBSyn.Create(AOwner);
end;

end.
