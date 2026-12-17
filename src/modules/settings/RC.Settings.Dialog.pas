unit RC.Settings.Dialog;
{ Settings window generated entirely from the registered definitions.
  Changes apply immediately (live preview); there is no OK/Cancel to get wrong. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, Forms, StdCtrls, ExtCtrls, ComCtrls, Spin, Dialogs, Graphics,
  RC.Core.Interfaces;

type
  TSettingsForm = class(TForm)
  private
    FSettings: ISettings;
    FTree: TTreeView;
    FSearch: TEdit;
    FScroll: TScrollBox;
    FHeader: TLabel;
    FResetButtons: TFPList;
    FCurrentPath: string;
    FBuilding: Boolean;
    procedure BuildTree;
    function NodePath(N: TTreeNode): string;
    procedure TreeChange(Sender: TObject; Node: TTreeNode);
    procedure SearchChange(Sender: TObject);
    procedure ClearRows;
    procedure ShowDefinitions(const AHeader: string; const Path, Query: string);
    procedure AddRow(var Y: Integer; DefIndex: Integer);
    procedure BoolChange(Sender: TObject);
    procedure IntChange(Sender: TObject);
    procedure StrChange(Sender: TObject);
    procedure ComboChange(Sender: TObject);
    procedure ResetClick(Sender: TObject);
    procedure ResetAllClick(Sender: TObject);
    procedure CloseClick(Sender: TObject);
    procedure RefreshReset(DefIndex: Integer);
    function DefOf(Sender: TObject): TSettingDef;
    procedure FormClosed(Sender: TObject; var CloseAction: TCloseAction);
  public
    constructor CreateDialog(const ASettings: ISettings);
    destructor Destroy; override;
  end;

procedure ShowSettingsDialog(const ASettings: ISettings; const FocusPath: string = '');

implementation

var
  GForm: TSettingsForm = nil;

procedure ShowSettingsDialog(const ASettings: ISettings; const FocusPath: string);
begin
  if GForm = nil then GForm := TSettingsForm.CreateDialog(ASettings);
  GForm.Show;
  GForm.BringToFront;
end;

constructor TSettingsForm.CreateDialog(const ASettings: ISettings);
var
  Bottom: TPanel;
  B: TButton;
begin
  inherited CreateNew(Application);
  FSettings := ASettings;
  FResetButtons := TFPList.Create;
  Caption := 'Settings';
  Position := poMainFormCenter;
  Width := 820;
  Height := 560;
  BorderStyle := bsSizeable;
  OnClose := @FormClosed;

  Bottom := TPanel.Create(Self);
  Bottom.Parent := Self;
  Bottom.Align := alBottom;
  Bottom.Height := 38;
  Bottom.BevelOuter := bvNone;
  B := TButton.Create(Bottom);
  B.Parent := Bottom;
  B.Caption := 'Close';
  B.Width := 90;
  B.Align := alRight;
  B.BorderSpacing.Around := 6;
  B.Default := True;
  B.OnClick := @CloseClick;
  B := TButton.Create(Bottom);
  B.Parent := Bottom;
  B.Caption := 'Reset All...';
  B.Width := 100;
  B.Align := alLeft;
  B.BorderSpacing.Around := 6;
  B.OnClick := @ResetAllClick;

  FSearch := TEdit.Create(Self);
  FTree := TTreeView.Create(Self);
  FTree.Parent := Self;
  FTree.Align := alLeft;
  FTree.Width := 200;
  FTree.ReadOnly := True;
  FTree.HideSelection := False;
  FTree.ShowRoot := False;
  FTree.ShowButtons := True;
  FTree.OnChange := @TreeChange;

  with TSplitter.Create(Self) do
  begin
    Parent := Self;
    Align := alLeft;
    Left := 201;
  end;

  FSearch.Parent := Self;
  FSearch.Align := alTop;
  FSearch.BorderSpacing.Around := 6;
  FSearch.TextHint := 'Search settings...';
  FSearch.OnChange := @SearchChange;

  FHeader := TLabel.Create(Self);
  FHeader.Parent := Self;
  FHeader.Align := alTop;
  FHeader.Font.Style := [fsBold];
  FHeader.Font.Size := 11;
  FHeader.BorderSpacing.Around := 6;

  FScroll := TScrollBox.Create(Self);
  FScroll.Parent := Self;
  FScroll.Align := alClient;
  FScroll.BorderStyle := bsNone;
  FScroll.VertScrollBar.Tracking := True;

  BuildTree;
  if FTree.Items.Count > 0 then FTree.Items[0].Selected := True;
end;

destructor TSettingsForm.Destroy;
begin
  FResetButtons.Free;
  if GForm = Self then GForm := nil;
  inherited Destroy;
end;

procedure TSettingsForm.FormClosed(Sender: TObject; var CloseAction: TCloseAction);
begin
  FSettings.Save;
  CloseAction := caFree;
end;

procedure TSettingsForm.CloseClick(Sender: TObject);
begin
  Close;
end;

function TSettingsForm.NodePath(N: TTreeNode): string;
begin
  Result := '';
  while N <> nil do
  begin
    if Result = '' then Result := N.Text else Result := N.Text + '/' + Result;
    N := N.Parent;
  end;
end;

procedure TSettingsForm.BuildTree;
var
  I, P: Integer;
  Cat, Part: string;
  ParentNode, Found, N: TTreeNode;
  Def: TSettingDef;
begin
  FTree.Items.BeginUpdate;
  try
    FTree.Items.Clear;
    for I := 0 to FSettings.DefinitionCount - 1 do
    begin
      Def := FSettings.DefinitionAt(I);
      if Def.Hidden or (Def.Category = '') then Continue;
      Cat := Def.Category;
      ParentNode := nil;
      while Cat <> '' do
      begin
        P := Pos('/', Cat);
        if P > 0 then begin Part := Copy(Cat, 1, P - 1); Delete(Cat, 1, P); end
        else begin Part := Cat; Cat := ''; end;
        Found := nil;
        if ParentNode = nil then N := FTree.Items.GetFirstNode else N := ParentNode.GetFirstChild;
        while N <> nil do
        begin
          if N.Text = Part then begin Found := N; Break; end;
          N := N.GetNextSibling;
        end;
        if Found = nil then Found := FTree.Items.AddChild(ParentNode, Part);
        ParentNode := Found;
      end;
    end;
    FTree.FullExpand;
  finally
    FTree.Items.EndUpdate;
  end;
end;

procedure TSettingsForm.TreeChange(Sender: TObject; Node: TTreeNode);
begin
  if (Node = nil) or FBuilding then Exit;
  FSearch.OnChange := nil;
  FSearch.Text := '';
  FSearch.OnChange := @SearchChange;
  FCurrentPath := NodePath(Node);
  ShowDefinitions(StringReplace(FCurrentPath, '/', ' > ', [rfReplaceAll]), FCurrentPath, '');
end;

procedure TSettingsForm.SearchChange(Sender: TObject);
begin
  if Trim(FSearch.Text) = '' then
  begin
    if FTree.Selected <> nil then TreeChange(FTree, FTree.Selected);
    Exit;
  end;
  ShowDefinitions('Search results', '', LowerCase(Trim(FSearch.Text)));
end;

procedure TSettingsForm.ClearRows;
var
  I: Integer;
begin
  FResetButtons.Clear;
  for I := FScroll.ControlCount - 1 downto 0 do
    FScroll.Controls[I].Free;
end;

procedure TSettingsForm.ShowDefinitions(const AHeader: string; const Path, Query: string);
var
  I, Y: Integer;
  Def: TSettingDef;
  Match: Boolean;
begin
  FBuilding := True;
  Screen.Cursor := crHourGlass;
  FScroll.DisableAlign;
  try
    ClearRows;
    FHeader.Caption := AHeader;
    Y := 8;
    for I := 0 to FSettings.DefinitionCount - 1 do
    begin
      Def := FSettings.DefinitionAt(I);
      if Def.Hidden or (Def.Category = '') then Continue;
      if Query <> '' then
        Match := (Pos(Query, LowerCase(Def.Title)) > 0) or (Pos(Query, LowerCase(Def.Hint)) > 0) or
                 (Pos(Query, LowerCase(Def.Key)) > 0)
      else
        Match := (Def.Category = Path) or (Copy(Def.Category, 1, Length(Path) + 1) = Path + '/');
      if Match then AddRow(Y, I);
    end;
    FScroll.VertScrollBar.Position := 0;
  finally
    FScroll.EnableAlign;
    Screen.Cursor := crDefault;
    FBuilding := False;
  end;
end;

procedure TSettingsForm.AddRow(var Y: Integer; DefIndex: Integer);
var
  Def: TSettingDef;
  TitleLbl, HintLbl: TLabel;
  Chk: TCheckBox;
  SpinEd: TSpinEdit;
  Ed: TEdit;
  Cb: TComboBox;
  Btn: TButton;
  Choices: TStringList;
  I: Integer;
  W: Integer;
begin
  Def := FSettings.DefinitionAt(DefIndex);
  W := FScroll.ClientWidth - 80;
  if W > 520 then W := 520;      { comfortable reading width; avoids clipping }
  if W < 280 then W := 280;

  if Def.Kind = skBool then
  begin
    Chk := TCheckBox.Create(FScroll);
    Chk.Parent := FScroll;
    Chk.SetBounds(16, Y, W, 22);
    Chk.Caption := Def.Title;
    Chk.Tag := DefIndex;
    Chk.Checked := FSettings.GetBool(Def.Key);
    Chk.OnChange := @BoolChange;
    Inc(Y, 24);
  end
  else
  begin
    TitleLbl := TLabel.Create(FScroll);
    TitleLbl.Parent := FScroll;
    TitleLbl.SetBounds(16, Y, W, 16);
    TitleLbl.Caption := Def.Title;
    Inc(Y, 18);
    case Def.Kind of
      skInt:
        begin
          SpinEd := TSpinEdit.Create(FScroll);
          SpinEd.Parent := FScroll;
          SpinEd.SetBounds(16, Y, 100, 24);
          SpinEd.MinValue := Def.MinVal;
          SpinEd.MaxValue := Def.MaxVal;
          SpinEd.Value := FSettings.GetInt(Def.Key);
          SpinEd.Tag := DefIndex;
          SpinEd.OnChange := @IntChange;
        end;
      skString:
        begin
          Ed := TEdit.Create(FScroll);
          Ed.Parent := FScroll;
          Ed.SetBounds(16, Y, 360, 24);
          Ed.Text := FSettings.GetStr(Def.Key);
          Ed.Tag := DefIndex;
          Ed.OnChange := @StrChange;
        end;
      skEnum, skFont:
        begin
          Cb := TComboBox.Create(FScroll);
          Cb.Parent := FScroll;
          Cb.SetBounds(16, Y, 260, 24);
          if Def.Kind = skEnum then
          begin
            Cb.Style := csDropDownList;
            Choices := TStringList.Create;
            try
              Choices.CommaText := Def.Choices;
              Cb.Items.AddStrings(Choices);
            finally
              Choices.Free;
            end;
            Cb.ItemIndex := Cb.Items.IndexOf(FSettings.GetStr(Def.Key));
          end
          else
          begin
            Cb.Style := csDropDown;
            Cb.Items.AddStrings(Screen.Fonts);
            Cb.Text := FSettings.GetStr(Def.Key);
          end;
          Cb.Tag := DefIndex;
          Cb.OnChange := @ComboChange;
        end;
    end;
    Inc(Y, 28);
  end;

  Btn := TButton.Create(FScroll);
  Btn.Parent := FScroll;
  Btn.Caption := 'Reset';
  Btn.Tag := DefIndex;
  Btn.SetBounds(400, Y - 26, 60, 22);
  Btn.OnClick := @ResetClick;
  Btn.Visible := not FSettings.IsDefault(Def.Key);
  FResetButtons.Add(Btn);

  if Def.Hint <> '' then
  begin
    HintLbl := TLabel.Create(FScroll);
    HintLbl.Parent := FScroll;
    HintLbl.Font.Color := clGrayText;
    HintLbl.WordWrap := True;
    HintLbl.AutoSize := True;
    HintLbl.Left := 16;
    HintLbl.Top := Y;
    HintLbl.Width := W;
    HintLbl.Caption := Def.Hint;
    Inc(Y, HintLbl.Height + 2);
  end;
  Inc(Y, 12);
end;

function TSettingsForm.DefOf(Sender: TObject): TSettingDef;
begin
  Result := FSettings.DefinitionAt((Sender as TComponent).Tag);
end;

procedure TSettingsForm.RefreshReset(DefIndex: Integer);
var
  I: Integer;
  B: TButton;
begin
  for I := 0 to FResetButtons.Count - 1 do
  begin
    B := TButton(FResetButtons[I]);
    if B.Tag = DefIndex then
      B.Visible := not FSettings.IsDefault(FSettings.DefinitionAt(DefIndex).Key);
  end;
end;

procedure TSettingsForm.BoolChange(Sender: TObject);
begin
  if FBuilding then Exit;
  FSettings.SetBool(DefOf(Sender).Key, (Sender as TCheckBox).Checked);
  RefreshReset((Sender as TComponent).Tag);
end;

procedure TSettingsForm.IntChange(Sender: TObject);
begin
  if FBuilding then Exit;
  FSettings.SetInt(DefOf(Sender).Key, (Sender as TSpinEdit).Value);
  RefreshReset((Sender as TComponent).Tag);
end;

procedure TSettingsForm.StrChange(Sender: TObject);
begin
  if FBuilding then Exit;
  FSettings.SetStr(DefOf(Sender).Key, (Sender as TEdit).Text);
  RefreshReset((Sender as TComponent).Tag);
end;

procedure TSettingsForm.ComboChange(Sender: TObject);
var
  Cb: TComboBox;
begin
  if FBuilding then Exit;
  Cb := Sender as TComboBox;
  if Cb.Text <> '' then FSettings.SetStr(DefOf(Sender).Key, Cb.Text);
  RefreshReset(Cb.Tag);
end;

procedure TSettingsForm.ResetClick(Sender: TObject);
begin
  FSettings.ResetToDefault(DefOf(Sender).Key);
  if Trim(FSearch.Text) <> '' then SearchChange(nil)
  else if FTree.Selected <> nil then TreeChange(FTree, FTree.Selected);
end;

procedure TSettingsForm.ResetAllClick(Sender: TObject);
var
  I: Integer;
begin
  if MessageDlg('Reset all settings', 'Restore every setting to its default value?',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  for I := 0 to FSettings.DefinitionCount - 1 do
    if not FSettings.DefinitionAt(I).Hidden then
      FSettings.ResetToDefault(FSettings.DefinitionAt(I).Key);
  if FTree.Selected <> nil then TreeChange(FTree, FTree.Selected);
end;

end.
