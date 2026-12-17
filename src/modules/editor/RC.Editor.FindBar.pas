unit RC.Editor.FindBar;
{ Inline Find / Replace bar (Ctrl+F / Ctrl+H), shown above the editor. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, ExtCtrls, StdCtrls, Graphics, Forms, LCLType,
  SynEdit, SynEditTypes,
  RC.Core.Interfaces, RC.UI.Util, RC.Editor.Document;

type
  TFindBar = class(TPanel)
  private
    FDocs: IDocumentManager;
    FRowFind, FRowReplace: TPanel;
    FFindEdit, FReplaceEdit: TEdit;
    FCase, FWord, FRegex: TCheckBox;
    FStatus: TLabel;
    FBtnPrev, FBtnNext, FBtnClose, FBtnReplace, FBtnReplaceAll: TButton;
    FInternalChange: Boolean;
    function ActiveDoc: TSynDocument;
    function Options: TSynSearchOptions;
    procedure FindChanged(Sender: TObject);
    procedure OptionChanged(Sender: TObject);
    procedure EditKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure NextClick(Sender: TObject);
    procedure PrevClick(Sender: TObject);
    procedure CloseClick(Sender: TObject);
    procedure ReplaceClick(Sender: TObject);
    procedure ReplaceAllClick(Sender: TObject);
    procedure SetStatus(const Msg: string; IsError: Boolean = False);
    procedure UpdateHighlight;
    function Locate(Backwards: Boolean; FromSelectionStart: Boolean): Boolean;
  public
    constructor Create(AOwner: TComponent; const ADocs: IDocumentManager); reintroduce;
    procedure OpenBar(AReplace: Boolean);
    procedure CloseBar;
    procedure FindNext;
    procedure FindPrevious;
  end;

implementation

function MakeButton(AOwner: TWinControl; const ACaption: string; AWidth: Integer;
  AHandler: TNotifyEvent): TButton;
begin
  Result := TButton.Create(AOwner);
  Result.Parent := AOwner;
  Result.Caption := ACaption;
  Result.Width := AWidth;
  Result.OnClick := AHandler;
  Result.TabStop := True;
end;

function MakeRow(AOwner: TWinControl): TPanel;
begin
  Result := TPanel.Create(AOwner);
  Result.Parent := AOwner;
  Result.Align := alTop;
  Result.Height := 26;
  Result.BevelOuter := bvNone;
  Result.Caption := '';
end;

function MakeLabel(AOwner: TWinControl; const ACaption: string; AWidth: Integer): TLabel;
begin
  Result := TLabel.Create(AOwner);
  Result.Parent := AOwner;
  Result.Width := AWidth;
  Result.Caption := ACaption;
  Result.Layout := tlCenter;
  Result.AutoSize := False;
end;

constructor TFindBar.Create(AOwner: TComponent; const ADocs: IDocumentManager);
var
  LblFind, LblRep: TLabel;
begin
  inherited Create(AOwner);
  FDocs := ADocs;
  BevelOuter := bvRaised;
  Caption := '';
  Height := 56;
  Visible := False;

  FRowReplace := MakeRow(Self);
  FRowFind := MakeRow(Self);
  FRowFind.Top := 0;

  { --- find row --- }
  LblFind := MakeLabel(FRowFind, 'Find:', 52);
  FFindEdit := TEdit.Create(FRowFind);
  FFindEdit.Parent := FRowFind;
  FFindEdit.Width := 240;
  FFindEdit.OnChange := @FindChanged;
  FFindEdit.OnKeyDown := @EditKey;
  FBtnPrev := MakeButton(FRowFind, '<  Prev', 58, @PrevClick);
  FBtnNext := MakeButton(FRowFind, 'Next  >', 58, @NextClick);

  FCase := TCheckBox.Create(FRowFind);
  FCase.Parent := FRowFind;
  FCase.Caption := 'Match case';
  FCase.Width := 84;
  FCase.OnChange := @OptionChanged;

  FWord := TCheckBox.Create(FRowFind);
  FWord.Parent := FRowFind;
  FWord.Caption := 'Whole word';
  FWord.Width := 88;
  FWord.OnChange := @OptionChanged;

  FRegex := TCheckBox.Create(FRowFind);
  FRegex.Parent := FRowFind;
  FRegex.Caption := 'Regex';
  FRegex.Width := 60;
  FRegex.Hint := 'Regular expression. In the replacement use $1, $2 ... for groups.';
  FRegex.ShowHint := True;
  FRegex.OnChange := @OptionChanged;

  FBtnClose := TButton.Create(FRowFind);
  FBtnClose.Parent := FRowFind;
  FBtnClose.Caption := 'X';
  FBtnClose.Width := 24;
  FBtnClose.OnClick := @CloseClick;
  FBtnClose.Hint := 'Close (Esc)';
  FBtnClose.ShowHint := True;

  FStatus := TLabel.Create(FRowFind);
  FStatus.Parent := FRowFind;
  FStatus.Layout := tlCenter;
  FStatus.Caption := '';

  { --- replace row --- }
  LblRep := MakeLabel(FRowReplace, 'Replace:', 52);
  FReplaceEdit := TEdit.Create(FRowReplace);
  FReplaceEdit.Parent := FRowReplace;
  FReplaceEdit.Width := 240;
  FReplaceEdit.OnKeyDown := @EditKey;
  FBtnReplace := MakeButton(FRowReplace, 'Replace', 58, @ReplaceClick);
  FBtnReplaceAll := MakeButton(FRowReplace, 'Replace All', 76, @ReplaceAllClick);
  ArrangeRow(FRowFind, [LblFind, FFindEdit, FBtnPrev, FBtnNext, FCase, FWord, FRegex],
    [FBtnClose], FStatus, 4);
  ArrangeRow(FRowReplace, [LblRep, FReplaceEdit, FBtnReplace, FBtnReplaceAll], [], nil, 4);
  FRowReplace.Visible := False;
end;

function TFindBar.ActiveDoc: TSynDocument;
var
  D: IDocument;
begin
  Result := nil;
  D := FDocs.Active;
  if D <> nil then Result := D as TSynDocument;
end;

function TFindBar.Options: TSynSearchOptions;
begin
  Result := [];
  if FCase.Checked then Include(Result, ssoMatchCase);
  if FWord.Checked then Include(Result, ssoWholeWord);
  if FRegex.Checked then Include(Result, ssoRegExpr);
end;

procedure TFindBar.SetStatus(const Msg: string; IsError: Boolean);
begin
  FStatus.Caption := Msg;
  if IsError then FStatus.Font.Color := clMaroon else FStatus.Font.Color := clWindowText;
end;

procedure TFindBar.UpdateHighlight;
var
  D: TSynDocument;
begin
  D := ActiveDoc;
  if D = nil then Exit;
  if Visible and (FFindEdit.Text <> '') then
    D.SetSearchHighlight(FFindEdit.Text, Options)
  else
    D.SetSearchHighlight('', []);
end;

procedure TFindBar.OpenBar(AReplace: Boolean);
var
  D: TSynDocument;
  Sel: string;
begin
  D := ActiveDoc;
  if D = nil then Exit;
  Sel := D.Editor.SelText;
  if (Sel <> '') and (Pos(#10, Sel) = 0) and (Pos(#13, Sel) = 0) and (Length(Sel) < 200) then
  begin
    FInternalChange := True;
    FFindEdit.Text := Sel;
    FInternalChange := False;
  end;
  Visible := True;
  FRowReplace.Visible := AReplace;
  if AReplace then Height := 56 else Height := 30;
  SetStatus('');
  UpdateHighlight;
  if AReplace and (FFindEdit.Text <> '') then SafeSetFocus(FReplaceEdit) else SafeSetFocus(FFindEdit);
  if not (AReplace and (FFindEdit.Text <> '')) then FFindEdit.SelectAll;
end;

procedure TFindBar.CloseBar;
var
  D: TSynDocument;
begin
  D := ActiveDoc;
  Visible := False;
  if D <> nil then
  begin
    D.SetSearchHighlight('', []);
    D.FocusView;
  end;
end;

function TFindBar.Locate(Backwards: Boolean; FromSelectionStart: Boolean): Boolean;
var
  D: TSynDocument;
  Opts: TSynSearchOptions;
  E: TSynEdit;
begin
  Result := False;
  D := ActiveDoc;
  if (D = nil) or (FFindEdit.Text = '') then Exit;
  E := D.Editor;
  Opts := Options;
  if Backwards then Include(Opts, ssoBackwards);
  if FromSelectionStart and E.SelAvail then E.CaretXY := E.BlockBegin;
  try
    Result := E.SearchReplace(FFindEdit.Text, '', Opts) > 0;
    if not Result then
    begin
      { wrap around once }
      Include(Opts, ssoEntireScope);
      Result := E.SearchReplace(FFindEdit.Text, '', Opts) > 0;
      if Result then SetStatus('Search wrapped around') ;
    end
    else
      SetStatus('');
  except
    on Exception do
    begin
      SetStatus('Invalid regular expression', True);
      Exit(False);
    end;
  end;
  if not Result then SetStatus('No results', True);
end;

procedure TFindBar.FindNext;
begin
  if not Visible then OpenBar(False) else Locate(False, False);
end;

procedure TFindBar.FindPrevious;
begin
  if not Visible then OpenBar(False) else Locate(True, False);
end;

procedure TFindBar.FindChanged(Sender: TObject);
begin
  if FInternalChange then Exit;
  UpdateHighlight;
  if FFindEdit.Text = '' then SetStatus('') else Locate(False, True);   { incremental search }
end;

procedure TFindBar.OptionChanged(Sender: TObject);
begin
  UpdateHighlight;
  if FFindEdit.Text <> '' then Locate(False, True);
end;

procedure TFindBar.EditKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  case Key of
    VK_RETURN:
      begin
        if Sender = FReplaceEdit then ReplaceClick(nil)
        else Locate(ssShift in Shift, False);
        Key := 0;
      end;
    VK_ESCAPE:
      begin
        CloseBar;
        Key := 0;
      end;
  end;
end;

procedure TFindBar.NextClick(Sender: TObject); begin Locate(False, False); end;
procedure TFindBar.PrevClick(Sender: TObject); begin Locate(True, False); end;
procedure TFindBar.CloseClick(Sender: TObject); begin CloseBar; end;

procedure TFindBar.ReplaceClick(Sender: TObject);
var
  D: TSynDocument;
  E: TSynEdit;
  B, En: TPoint;
begin
  D := ActiveDoc;
  if (D = nil) or (FFindEdit.Text = '') or D.Editor.ReadOnly then Exit;
  E := D.Editor;
  try
    if E.SelAvail then
    begin
      B := E.BlockBegin;
      En := E.BlockEnd;
      E.CaretXY := B;
      { Is the current selection really a match? Then replace it, like VS Code. }
      if (E.SearchReplace(FFindEdit.Text, '', Options) > 0) and
         (E.BlockBegin.X = B.X) and (E.BlockBegin.Y = B.Y) and
         (E.BlockEnd.X = En.X) and (E.BlockEnd.Y = En.Y) then
      begin
        E.CaretXY := B;
        E.SearchReplace(FFindEdit.Text, FReplaceEdit.Text, Options + [ssoReplace]);
      end;
    end;
    Locate(False, False);
  except
    on Exception do SetStatus('Invalid regular expression', True);
  end;
end;

procedure TFindBar.ReplaceAllClick(Sender: TObject);
var
  D: TSynDocument;
  N: Integer;
begin
  D := ActiveDoc;
  if (D = nil) or (FFindEdit.Text = '') or D.Editor.ReadOnly then Exit;
  try
    N := D.Editor.SearchReplace(FFindEdit.Text, FReplaceEdit.Text,
      Options + [ssoReplaceAll, ssoEntireScope]);
    if N = 0 then SetStatus('No results', True)
    else SetStatus(IntToStr(N) + ' replaced');
  except
    on Exception do SetStatus('Invalid regular expression', True);
  end;
end;

end.
