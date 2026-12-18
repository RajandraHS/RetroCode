unit RC.Text.Codec;
{ Pure text/bytes conversion. No GUI, no file access: fully unit-testable.
  Internal text representation is always UTF-8 in a Pascal string. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, RC.Core.Types;

{ Looks at BOMs first, then validates UTF-8 strictly, otherwise assumes Latin-1. }
function DetectEncoding(const B: TBytes; out BomLen: Integer): TTextEncoding;
{ True if the content looks like a binary file (NUL bytes, not UTF-16). }
function LooksBinary(const B: TBytes): Boolean;
function DecodeBytes(const B: TBytes; Enc: TTextEncoding): string;
function EncodeText(const S: string; Enc: TTextEncoding): TBytes;

{ Dominant line ending; ADefault when the text has no line break at all. }
function DetectEol(const S: string; ADefault: TEolStyle): TEolStyle;
function EndsWithLineBreak(const S: string): Boolean;
{ Joins lines with the given EOL; optionally terminates the last line. }
function JoinLines(Lines: TStrings; Eol: TEolStyle; FinalNewline: Boolean): string;
function TrimRightSpaces(const S: string): string;
{ False when encoding S would lose characters (only possible for Latin-1). }
function CanEncode(const S: string; Enc: TTextEncoding): Boolean;
function IsValidUtf8(const B: TBytes; Start: Integer): Boolean;

implementation

function IsValidUtf8(const B: TBytes; Start: Integer): Boolean;
var
  I, N, Need: Integer;
  C: Byte;
begin
  I := Start;
  N := Length(B);
  while I < N do
  begin
    C := B[I];
    if C < $80 then Need := 0
    else if (C >= $C2) and (C <= $DF) then Need := 1
    else if (C >= $E0) and (C <= $EF) then Need := 2
    else if (C >= $F0) and (C <= $F4) then Need := 3
    else Exit(False);
    Inc(I);
    while Need > 0 do
    begin
      if (I >= N) or ((B[I] and $C0) <> $80) then Exit(False);
      Inc(I);
      Dec(Need);
    end;
  end;
  Result := True;
end;

function DetectEncoding(const B: TBytes; out BomLen: Integer): TTextEncoding;
begin
  BomLen := 0;
  if (Length(B) >= 3) and (B[0] = $EF) and (B[1] = $BB) and (B[2] = $BF) then
  begin
    BomLen := 3;
    Exit(teUTF8BOM);
  end;
  if (Length(B) >= 2) and (B[0] = $FF) and (B[1] = $FE) then
  begin
    BomLen := 2;
    Exit(teUTF16LE);
  end;
  if (Length(B) >= 2) and (B[0] = $FE) and (B[1] = $FF) then
  begin
    BomLen := 2;
    Exit(teUTF16BE);
  end;
  if IsValidUtf8(B, 0) then Result := teUTF8 else Result := teLatin1;
end;

function LooksBinary(const B: TBytes): Boolean;
var
  I, N, Dummy: Integer;
begin
  if DetectEncoding(B, Dummy) in [teUTF16LE, teUTF16BE] then Exit(False);
  N := Length(B);
  if N > 8000 then N := 8000;
  for I := 0 to N - 1 do
    if B[I] = 0 then Exit(True);
  Result := False;
end;

{ Copies raw bytes into a plain string, keeping the bytes untouched.
  UTF8Encode returns a string tagged with code page CP_UTF8, while the rest of
  the code base keeps UTF-8 bytes in plain strings (tagged with the system code
  page). Where the system code page is not UTF-8 (Windows: CP1252) comparing or
  concatenating the two kinds makes the RTL convert through UTF-16 and read the
  plain one as CP1252, which garbles every non-ASCII character. Copying the
  bytes gives the result the same tag as every other internal string. }
function RawBytesToString(const R: RawByteString): string;
begin
  Result := '';
  SetLength(Result, Length(R));
  if Length(R) > 0 then Move(R[1], Result[1], Length(R));
end;

function Utf16ToUtf8(const B: TBytes; Start: Integer; BigEndian: Boolean): string;
var
  U: UnicodeString;
  I, Count: Integer;
  Lo, Hi: Byte;
begin
  Count := (Length(B) - Start) div 2;
  SetLength(U, Count);
  for I := 0 to Count - 1 do
  begin
    Lo := B[Start + I * 2];
    Hi := B[Start + I * 2 + 1];
    if BigEndian then
      U[I + 1] := WideChar((Word(Lo) shl 8) or Hi)
    else
      U[I + 1] := WideChar((Word(Hi) shl 8) or Lo);
  end;
  Result := RawBytesToString(UTF8Encode(U));
end;

function DecodeBytes(const B: TBytes; Enc: TTextEncoding): string;
var
  Bom, I, J: Integer;
  Detected: TTextEncoding;
  Start: Integer;
begin
  Detected := DetectEncoding(B, Bom);
  { Only skip a BOM that belongs to the requested encoding. }
  Start := 0;
  if (Enc = Detected) and (Enc in [teUTF8BOM, teUTF16LE, teUTF16BE]) then Start := Bom
  else if (Enc = teUTF8) and (Detected = teUTF8BOM) then Start := Bom;
  case Enc of
    teUTF8, teUTF8BOM:
      begin
        SetLength(Result, Length(B) - Start);
        if Length(Result) > 0 then Move(B[Start], Result[1], Length(Result));
      end;
    teUTF16LE: Result := Utf16ToUtf8(B, Start, False);
    teUTF16BE: Result := Utf16ToUtf8(B, Start, True);
    teLatin1:
      begin
        SetLength(Result, (Length(B) - Start) * 2);
        J := 0;
        for I := Start to High(B) do
          if B[I] < $80 then
          begin
            Inc(J);
            Result[J] := Chr(B[I]);
          end
          else
          begin
            Inc(J); Result[J] := Chr($C0 or (B[I] shr 6));
            Inc(J); Result[J] := Chr($80 or (B[I] and $3F));
          end;
        SetLength(Result, J);
      end;
  end;
end;

function EncodeText(const S: string; Enc: TTextEncoding): TBytes;
var
  U: UnicodeString;
  I, J, N, P: Integer;
  W: Word;
  C: Byte;
  Cp: Cardinal;
begin
  Result := nil;
  case Enc of
    teUTF8:
      begin
        SetLength(Result, Length(S));
        if Length(S) > 0 then Move(S[1], Result[0], Length(S));
      end;
    teUTF8BOM:
      begin
        SetLength(Result, Length(S) + 3);
        Result[0] := $EF; Result[1] := $BB; Result[2] := $BF;
        if Length(S) > 0 then Move(S[1], Result[3], Length(S));
      end;
    teUTF16LE, teUTF16BE:
      begin
        U := UTF8Decode(S);
        SetLength(Result, 2 + Length(U) * 2);
        if Enc = teUTF16LE then begin Result[0] := $FF; Result[1] := $FE; end
        else begin Result[0] := $FE; Result[1] := $FF; end;
        for I := 1 to Length(U) do
        begin
          W := Word(U[I]);
          if Enc = teUTF16LE then
          begin
            Result[2 + (I - 1) * 2] := W and $FF;
            Result[3 + (I - 1) * 2] := W shr 8;
          end
          else
          begin
            Result[2 + (I - 1) * 2] := W shr 8;
            Result[3 + (I - 1) * 2] := W and $FF;
          end;
        end;
      end;
    teLatin1:
      begin
        { Characters outside Latin-1 become '?', as every editor does. }
        SetLength(Result, Length(S));
        J := 0;
        P := 1;
        N := Length(S);
        while P <= N do
        begin
          C := Ord(S[P]);
          if C < $80 then begin Cp := C; Inc(P); end
          else if (C and $E0) = $C0 then
          begin
            if P + 1 > N then begin Cp := $3F; Inc(P); end
            else begin Cp := ((C and $1F) shl 6) or (Ord(S[P + 1]) and $3F); Inc(P, 2); end;
          end
          else if (C and $F0) = $E0 then begin Cp := $100; Inc(P, 3); end
          else if (C and $F8) = $F0 then begin Cp := $100; Inc(P, 4); end
          else begin Cp := $3F; Inc(P); end;
          if Cp > $FF then Cp := $3F;
          Result[J] := Byte(Cp);
          Inc(J);
        end;
        SetLength(Result, J);
      end;
  end;
end;

function DetectEol(const S: string; ADefault: TEolStyle): TEolStyle;
var
  I, N: Integer;
  Lf, Crlf, Cr: Integer;
begin
  Lf := 0; Crlf := 0; Cr := 0;
  N := Length(S);
  I := 1;
  while I <= N do
  begin
    case S[I] of
      #10: Inc(Lf);
      #13:
        if (I < N) and (S[I + 1] = #10) then begin Inc(Crlf); Inc(I); end
        else Inc(Cr);
    end;
    Inc(I);
  end;
  if (Lf = 0) and (Crlf = 0) and (Cr = 0) then Exit(ADefault);
  if (Crlf >= Lf) and (Crlf >= Cr) then Result := eolCRLF
  else if Lf >= Cr then Result := eolLF
  else Result := eolCR;
end;

function EndsWithLineBreak(const S: string): Boolean;
begin
  Result := (Length(S) > 0) and (S[Length(S)] in [#10, #13]);
end;

function JoinLines(Lines: TStrings; Eol: TEolStyle; FinalNewline: Boolean): string;
var
  I: Integer;
  SB: TStringStream;
  E: string;
begin
  E := EolText[Eol];
  SB := TStringStream.Create('');
  try
    for I := 0 to Lines.Count - 1 do
    begin
      SB.WriteString(Lines[I]);
      if (I < Lines.Count - 1) or FinalNewline then SB.WriteString(E);
    end;
    Result := SB.DataString;
  finally
    SB.Free;
  end;
end;

function CanEncode(const S: string; Enc: TTextEncoding): Boolean;
var
  I, N: Integer;
  C: Byte;
begin
  if Enc <> teLatin1 then Exit(True);
  N := Length(S);
  I := 1;
  while I <= N do
  begin
    C := Ord(S[I]);
    if C < $80 then Inc(I)
    else if ((C and $E0) = $C0) and (C <= $C3) then Inc(I, 2)   { U+0080..U+00FF }
    else Exit(False);
  end;
  Result := True;
end;

function TrimRightSpaces(const S: string): string;
var
  N: Integer;
begin
  N := Length(S);
  while (N > 0) and (S[N] in [' ', #9]) do Dec(N);
  Result := Copy(S, 1, N);
end;

end.
