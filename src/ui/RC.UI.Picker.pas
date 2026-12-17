unit RC.UI.Picker;
{ A small modal "type to filter" list: the engine behind Quick Open (Ctrl+P),
  the Command Palette (Ctrl+Shift+P), language / encoding pickers, etc. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, Forms, StdCtrls, Graphics, LCLType, ExtCtrls,
  RC.Text.Fuzzy;

{ Items[i] is what is shown/matched; Details[i] (optional) is the grey right-hand text.
  Returns the ORIGINAL index of the picked item. InitialFilter may pre-fill the box. }
function PickFromList(const ACaption, APrompt: string; Items, Details: TStrings;
  out PickedIndex: Integer; const InitialFilter: string = ''): Boolean;

implementation

const
  MAX_SHOWN = 300;

type
  PMatch = ^TMatch;
  TMatch = record
    Index: Integer;
    Score: Integer;
  end;

  TPickerForm = class(TForm)
  private
    FEdit: TEdit;
    FList: TListBox;
    FItems, FDetails: TStrings;
    FMap: array of Integer;    { list row -> original index }
    FPrompt: TLabel;
    procedure Refilter;
    procedure EditChange(Sender: TObject);
    procedure EditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ListDblClick(Sender: TObject);
    procedure ListDrawItem(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
    procedure Accept;
  public
    constructor CreatePicker(const ACaption, APrompt: string; AItems, ADetails: TStrings;
      const AInitial: string);
    function PickedOriginalIndex: Integer;
  end;

function CmpMatch(Item1, Item2: Pointer): Integer;
begin
  Result := PMatch(Item2)^.Score - PMatch(Item1)^.Score;
  if Result = 0 then Result := PMatch(Item1)^.Index - PMatch(Item2)^.Index;
end;

constructor TPickerForm.CreatePicker(const ACaption, APrompt: string;
  AItems, ADetails: TStrings; const AInitial: string);
begin
  inherited CreateNew(Application);
  FItems := AItems;
  FDetails := ADetails;
  Caption := ACaption;
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  ClientWidth := 560;
  ClientHeight := 340;
  KeyPreview := True;

  FPrompt := TLabel.Create(Self);
  FPrompt.Parent := Self;
  FPrompt.SetBounds(8, 8, 544, 16);
  FPrompt.Caption := APrompt;

  FEdit := TEdit.Create(Self);
  FEdit.Parent := Self;
  FEdit.SetBounds(8, 28, 544, 24);
  FEdit.OnChange := @EditChange;
  FEdit.OnKeyDown := @EditKeyDown;
  FEdit.Text := AInitial;

  FList := TListBox.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(8, 60, 544, 272);
  FList.Style := lbOwnerDrawFixed;
  FList.ItemHeight := 18;
  FList.OnDblClick := @ListDblClick;
  FList.OnDrawItem := @ListDrawItem;
  FList.TabStop := False;

  ActiveControl := FEdit;
  FEdit.SelectAll;
  Refilter;
end;

procedure TPickerForm.Refilter;
var
  I, S: Integer;
  Matches: TFPList;
  M: PMatch;
  Pat: string;
begin
  Pat := Trim(FEdit.Text);
  Matches := TFPList.Create;
  try
    for I := 0 to FItems.Count - 1 do
    begin
      S := FuzzyScore(Pat, FItems[I]);
      if S >= 0 then
      begin
        New(M);
        M^.Index := I;
        M^.Score := S;
        Matches.Add(M);
      end;
    end;
    if Pat <> '' then Matches.Sort(@CmpMatch);
    FList.Items.BeginUpdate;
    try
      FList.Items.Clear;
      SetLength(FMap, 0);
      for I := 0 to Matches.Count - 1 do
      begin
        if I >= MAX_SHOWN then Break;
        M := PMatch(Matches[I]);
        SetLength(FMap, Length(FMap) + 1);
        FMap[High(FMap)] := M^.Index;
        FList.Items.Add(FItems[M^.Index]);
      end;
    finally
      FList.Items.EndUpdate;
    end;
    if FList.Items.Count > 0 then FList.ItemIndex := 0;
  finally
    for I := 0 to Matches.Count - 1 do Dispose(PMatch(Matches[I]));
    Matches.Free;
  end;
end;

procedure TPickerForm.EditChange(Sender: TObject);
begin
  Refilter;
end;

procedure TPickerForm.EditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  N: Integer;
begin
  case Key of
    VK_DOWN, VK_UP, VK_NEXT, VK_PRIOR:
      begin
        N := FList.ItemIndex;
        case Key of
          VK_DOWN: Inc(N);
          VK_UP: Dec(N);
          VK_NEXT: Inc(N, 10);
          VK_PRIOR: Dec(N, 10);
        end;
        if N < 0 then N := 0;
        if N > FList.Items.Count - 1 then N := FList.Items.Count - 1;
        FList.ItemIndex := N;
        Key := 0;
      end;
    VK_RETURN:
      begin
        Accept;
        Key := 0;
      end;
    VK_ESCAPE:
      begin
        ModalResult := mrCancel;
        Key := 0;
      end;
  end;
end;

procedure TPickerForm.ListDblClick(Sender: TObject);
begin
  Accept;
end;

procedure TPickerForm.Accept;
begin
  if FList.ItemIndex >= 0 then ModalResult := mrOk;
end;

procedure TPickerForm.ListDrawItem(Control: TWinControl; Index: Integer; ARect: TRect;
  State: TOwnerDrawState);
var
  C: TCanvas;
  Detail: string;
  W: Integer;
begin
  C := FList.Canvas;
  if odSelected in State then
  begin
    C.Brush.Color := clHighlight;
    C.Font.Color := clHighlightText;
  end
  else
  begin
    C.Brush.Color := clWindow;
    C.Font.Color := clWindowText;
  end;
  C.FillRect(ARect);
  C.TextOut(ARect.Left + 4, ARect.Top + 2, FList.Items[Index]);
  if (FDetails <> nil) and (Index < Length(FMap)) and (FMap[Index] < FDetails.Count) then
  begin
    Detail := FDetails[FMap[Index]];
    if Detail <> '' then
    begin
      if not (odSelected in State) then C.Font.Color := clGrayText;
      W := C.TextWidth(Detail);
      C.TextOut(ARect.Right - W - 6, ARect.Top + 2, Detail);
    end;
  end;
end;

function TPickerForm.PickedOriginalIndex: Integer;
begin
  if (FList.ItemIndex >= 0) and (FList.ItemIndex < Length(FMap)) then
    Result := FMap[FList.ItemIndex]
  else
    Result := -1;
end;

function PickFromList(const ACaption, APrompt: string; Items, Details: TStrings;
  out PickedIndex: Integer; const InitialFilter: string): Boolean;
var
  F: TPickerForm;
begin
  PickedIndex := -1;
  F := TPickerForm.CreatePicker(ACaption, APrompt, Items, Details, InitialFilter);
  try
    Result := (F.ShowModal = mrOk);
    if Result then PickedIndex := F.PickedOriginalIndex;
    Result := Result and (PickedIndex >= 0);
  finally
    F.Free;
  end;
end;

end.
