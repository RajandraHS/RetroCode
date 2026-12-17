unit RC.Terminal.Buffer;
{ Text model of the terminal output. Pure logic, unit-tested.

  This is a LINE terminal, not a full VT100 emulator: it understands
  LF, CR (progress bars), backspace, tab, and silently discards ANSI colour /
  cursor escape sequences. Full-screen programs (vim, htop) are out of scope. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes;

type
  TTermBuffer = class
  private
    FLines: TStringList;     { always >= 1 line: the last one is the line being written }
    FCursor: Integer;        { 0-based byte column in the last line }
    FMaxLines: Integer;
    FDirtyFrom: Integer;     { first line changed since Ack, -1 = none }
    FRemovedFront: Integer;  { lines dropped from the top since Ack }
    FState: Integer;         { 0 normal, 1 ESC, 2 CSI, 3 OSC, 4 OSC+ESC }
    FCsiParams: string;
    procedure MarkDirty(Index: Integer);
    procedure PutChar(C: Char);
    procedure NewLine;
    procedure EraseToEndOfLine;
    procedure Trim;
  public
    constructor Create(AMaxLines: Integer = 5000);
    destructor Destroy; override;
    procedure Feed(const S: string);
    procedure Clear;
    { The view calls Ack after it synchronised itself with DirtyFrom/RemovedFront. }
    procedure Ack;
    property Lines: TStringList read FLines;
    property DirtyFrom: Integer read FDirtyFrom;
    property RemovedFront: Integer read FRemovedFront;
    property MaxLines: Integer read FMaxLines write FMaxLines;
  end;

implementation

constructor TTermBuffer.Create(AMaxLines: Integer);
begin
  inherited Create;
  FLines := TStringList.Create;
  FMaxLines := AMaxLines;
  FLines.Add('');
  FDirtyFrom := 0;
end;

destructor TTermBuffer.Destroy;
begin
  FLines.Free;
  inherited Destroy;
end;

procedure TTermBuffer.MarkDirty(Index: Integer);
begin
  if (FDirtyFrom < 0) or (Index < FDirtyFrom) then FDirtyFrom := Index;
end;

procedure TTermBuffer.Ack;
begin
  FDirtyFrom := -1;
  FRemovedFront := 0;
end;

procedure TTermBuffer.Clear;
begin
  FLines.Clear;
  FLines.Add('');
  FCursor := 0;
  FState := 0;
  FRemovedFront := 0;
  FDirtyFrom := 0;
  { the view must notice a full reset: mark everything removed }
  FRemovedFront := MaxInt div 2;
end;

procedure TTermBuffer.Trim;
var
  Extra: Integer;
begin
  if FLines.Count <= FMaxLines then Exit;
  Extra := FLines.Count - FMaxLines;
  while Extra > 0 do
  begin
    FLines.Delete(0);
    Inc(FRemovedFront);
    Dec(Extra);
  end;
  if FDirtyFrom >= 0 then
  begin
    Dec(FDirtyFrom, FRemovedFront);
    if FDirtyFrom < 0 then FDirtyFrom := 0;
  end;
end;

procedure TTermBuffer.NewLine;
begin
  FLines.Add('');
  FCursor := 0;
  MarkDirty(FLines.Count - 1);
  Trim;
end;

procedure TTermBuffer.PutChar(C: Char);
var
  L: string;
  Last: Integer;
begin
  Last := FLines.Count - 1;
  L := FLines[Last];
  if FCursor >= Length(L) then
  begin
    while Length(L) < FCursor do L := L + ' ';
    L := L + C;
  end
  else
    L[FCursor + 1] := C;
  FLines[Last] := L;
  Inc(FCursor);
  MarkDirty(Last);
end;

procedure TTermBuffer.EraseToEndOfLine;
var
  Last: Integer;
begin
  Last := FLines.Count - 1;
  FLines[Last] := Copy(FLines[Last], 1, FCursor);
  MarkDirty(Last);
end;

procedure TTermBuffer.Feed(const S: string);
var
  I: Integer;
  C: Char;
begin
  for I := 1 to Length(S) do
  begin
    C := S[I];
    case FState of
      1: { after ESC }
        begin
          if C = '[' then begin FState := 2; FCsiParams := ''; end
          else if C = ']' then FState := 3
          else FState := 0;        { two byte sequence: drop it }
        end;
      2: { CSI: parameters until a final byte }
        begin
          if (C >= #$40) and (C <= #$7E) then
          begin
            if C = 'K' then EraseToEndOfLine;    { erase in line }
            FState := 0;
          end
          else
            FCsiParams := FCsiParams + C;
        end;
      3: { OSC: until BEL or ESC \ }
        begin
          if C = #7 then FState := 0
          else if C = #27 then FState := 4;
        end;
      4:
        FState := 0;
    else
      case C of
        #27: FState := 1;
        #10: NewLine;
        #13: FCursor := 0;
        #8: if FCursor > 0 then Dec(FCursor);
        #9:
          repeat
            PutChar(' ');
          until (FCursor mod 8) = 0;
        #0..#7, #11, #12, #14..#26, #28..#31: ;     { other control characters: ignore }
      else
        PutChar(C);
      end;
    end;
  end;
end;

end.
