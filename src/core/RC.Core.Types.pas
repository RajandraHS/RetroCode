unit RC.Core.Types;
{ Shared value types and constants. No dependencies on any other RetroCode unit. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils;

const
  APP_NAME    = 'RetroCode';
  APP_VERSION = '0.1.0';

type
  TEolStyle     = (eolLF, eolCRLF, eolCR);
  TTextEncoding = (teUTF8, teUTF8BOM, teUTF16LE, teUTF16BE, teLatin1);
  TLogLevel     = (llDebug, llInfo, llWarn, llError);

  ERetroError       = class(Exception);
  EFileSystemError  = class(ERetroError);
  EServiceNotFound  = class(ERetroError);
  EModuleError      = class(ERetroError);

  { Identity of a file on disk at a given moment; used to detect external edits. }
  TFileStamp = record
    Exists: Boolean;
    Size: Int64;
    Time: Int64;   { platform file time, only compared for equality }
  end;

const
  EolText: array[TEolStyle] of string = (#10, #13#10, #13);
  EolName: array[TEolStyle] of string = ('LF', 'CRLF', 'CR');
  EncodingName: array[TTextEncoding] of string =
    ('UTF-8', 'UTF-8 with BOM', 'UTF-16 LE', 'UTF-16 BE', 'Western (ISO 8859-1)');

function PlatformDefaultEol: TEolStyle;
function StampsEqual(const A, B: TFileStamp): Boolean;
function EmptyStamp: TFileStamp;

implementation

function PlatformDefaultEol: TEolStyle;
begin
  {$IFDEF WINDOWS}
  Result := eolCRLF;
  {$ELSE}
  Result := eolLF;
  {$ENDIF}
end;

function EmptyStamp: TFileStamp;
begin
  Result.Exists := False;
  Result.Size := 0;
  Result.Time := 0;
end;

function StampsEqual(const A, B: TFileStamp): Boolean;
begin
  Result := (A.Exists = B.Exists) and (A.Size = B.Size) and (A.Time = B.Time);
end;

end.
