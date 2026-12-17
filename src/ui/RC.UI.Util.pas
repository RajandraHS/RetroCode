unit RC.UI.Util;
{ Small UI helpers shared by all modules. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, Forms;

{ Moves focus when (and only when) that is possible right now. Programmatic
  focus changes during start-up, while a window is hidden, or when a dialog is
  open raise exceptions in the LCL; a lost focus is never worth a crash. }
procedure SafeSetFocus(C: TWinControl);

{ Lays out a horizontal row of controls deterministically with anchors.
  LeftToRight: controls in visual order starting at the left edge.
  RightToLeft: controls in visual order starting at the RIGHT edge
               (first entry = right-most).
  Fill: optional control stretching between the two groups (may be nil).
  Align must not be used on these controls: LCL stacks alLeft/alRight
  siblings in an order that is not reliable. }
procedure ArrangeRow(Row: TWinControl; const LeftToRight, RightToLeft: array of TControl;
  Fill: TControl; Gap: Integer = 2);

implementation

procedure SafeSetFocus(C: TWinControl);
var
  F: TCustomForm;
begin
  if (C = nil) or (csDestroying in C.ComponentState) then Exit;
  try
    F := GetParentForm(C);
    if (F = nil) or (not F.Visible) or (not F.Enabled) then Exit;
    if C.CanFocus then C.SetFocus;
  except
    on Exception do ;     { focus is best effort }
  end;
end;


procedure PinVertical(Row: TWinControl; C: TControl);
begin
  C.Align := alNone;
  C.AnchorSide[akTop].Control := Row;
  C.AnchorSide[akTop].Side := asrTop;
  C.AnchorSide[akBottom].Control := Row;
  C.AnchorSide[akBottom].Side := asrBottom;
  C.BorderSpacing.Top := 1;
  C.BorderSpacing.Bottom := 1;
end;

procedure ArrangeRow(Row: TWinControl; const LeftToRight, RightToLeft: array of TControl;
  Fill: TControl; Gap: Integer);
var
  I: Integer;
  Prev: TControl;
begin
  Prev := nil;
  for I := 0 to High(LeftToRight) do
  begin
    PinVertical(Row, LeftToRight[I]);
    LeftToRight[I].Anchors := [akTop, akLeft, akBottom];
    if Prev = nil then
    begin
      LeftToRight[I].AnchorSide[akLeft].Control := Row;
      LeftToRight[I].AnchorSide[akLeft].Side := asrLeft;
    end
    else
    begin
      LeftToRight[I].AnchorSide[akLeft].Control := Prev;
      LeftToRight[I].AnchorSide[akLeft].Side := asrRight;
    end;
    LeftToRight[I].BorderSpacing.Left := Gap;
    Prev := LeftToRight[I];
  end;
  Prev := nil;
  for I := 0 to High(RightToLeft) do
  begin
    PinVertical(Row, RightToLeft[I]);
    RightToLeft[I].Anchors := [akTop, akRight, akBottom];
    if Prev = nil then
    begin
      RightToLeft[I].AnchorSide[akRight].Control := Row;
      RightToLeft[I].AnchorSide[akRight].Side := asrRight;
    end
    else
    begin
      RightToLeft[I].AnchorSide[akRight].Control := Prev;
      RightToLeft[I].AnchorSide[akRight].Side := asrLeft;
    end;
    RightToLeft[I].BorderSpacing.Right := Gap;
    Prev := RightToLeft[I];
  end;
  if Fill <> nil then
  begin
    PinVertical(Row, Fill);
    Fill.Anchors := [akTop, akLeft, akRight, akBottom];
    if Length(LeftToRight) > 0 then
    begin
      Fill.AnchorSide[akLeft].Control := LeftToRight[High(LeftToRight)];
      Fill.AnchorSide[akLeft].Side := asrRight;
    end
    else
    begin
      Fill.AnchorSide[akLeft].Control := Row;
      Fill.AnchorSide[akLeft].Side := asrLeft;
    end;
    Fill.BorderSpacing.Left := Gap;
    if Length(RightToLeft) > 0 then
    begin
      Fill.AnchorSide[akRight].Control := RightToLeft[High(RightToLeft)];
      Fill.AnchorSide[akRight].Side := asrLeft;
    end
    else
    begin
      Fill.AnchorSide[akRight].Control := Row;
      Fill.AnchorSide[akRight].Side := asrRight;
    end;
    Fill.BorderSpacing.Right := Gap;
  end;
end;

end.
