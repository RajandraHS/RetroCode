unit RC.Terminal.Panel;
{ The terminal widget: read-only output view + input line + toolbar.
  It can live inside the main window (resizable via the grip) or inside a
  floating window; the module reparents it without touching the session. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, ExtCtrls, StdCtrls, Forms, Graphics, LCLType, Clipbrd,
  SynEdit, SynEditTypes,
  RC.Core.Types, RC.Core.Interfaces,
  RC.UI.Util, RC.UI.Schemes, RC.Terminal.Buffer, RC.Terminal.Session;

type
  TTerminalPanel = class(TPanel)
  private
    FCtx: IAppContext;
    FBuffer: TTermBuffer;
    FSession: TTerminalSession;
    FView: TSynEdit;
    FInput: TEdit;
    FPrompt: TLabel;
    FTimer: TTimer;
    FGrip, FHeader, FInputRow: TPanel;
    FTitle: TLabel;
    FBtnDetach: TButton;
    FHistory: TStringList;
    FHistIdx: Integer;
    FDocked: Boolean;
    FDragStartY, FDragStartH: Integer;
    FDragging: Boolean;
    FOnDetachToggle, FOnHide, FOnResized: TNotifyEvent;
    procedure Poll(Sender: TObject);
    procedure SyncView;
    procedure InputKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure GripDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure GripMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure GripUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure BtnInterrupt(Sender: TObject);
    procedure BtnClear(Sender: TObject);
    procedure BtnRestart(Sender: TObject);
    procedure BtnDetach(Sender: TObject);
    procedure BtnHideClick(Sender: TObject);
    function WorkDir: string;
    procedure Note(const Msg: string);
    function MakeButton(const ACaption, AHint: string; AWidth: Integer; AHandler: TNotifyEvent): TButton;
  public
    constructor Create(AOwner: TComponent; const ACtx: IAppContext); reintroduce;
    destructor Destroy; override;
    procedure ApplySettings;
    procedure StartSession;
    procedure Restart;
    procedure SendLine(const CommandLine: string);
    procedure ClearOutput;
    procedure Interrupt;
    procedure FocusInput;
    procedure SetDocked(Value: Boolean);
    function SessionRunning: Boolean;
    property OnDetachToggle: TNotifyEvent read FOnDetachToggle write FOnDetachToggle;
    property OnHideRequest: TNotifyEvent read FOnHide write FOnHide;
    property OnResized: TNotifyEvent read FOnResized write FOnResized;
  end;

implementation

constructor TTerminalPanel.Create(AOwner: TComponent; const ACtx: IAppContext);
var
  BtnHide, BtnRestartCtl, BtnClearCtl, BtnIntCtl: TButton;
begin
  inherited Create(AOwner);
  FCtx := ACtx;
  BevelOuter := bvNone;
  Caption := '';
  FHistory := TStringList.Create;
  FHistIdx := 0;
  FDocked := True;
  FBuffer := TTermBuffer.Create(ACtx.Settings.GetInt('terminal.scrollback'));
  FSession := TTerminalSession.Create;

  FGrip := TPanel.Create(Self);
  FGrip.Parent := Self;
  FGrip.Align := alTop;
  FGrip.Height := 5;
  FGrip.BevelOuter := bvRaised;
  FGrip.Cursor := crSizeNS;
  FGrip.Caption := '';
  FGrip.OnMouseDown := @GripDown;
  FGrip.OnMouseMove := @GripMove;
  FGrip.OnMouseUp := @GripUp;

  FHeader := TPanel.Create(Self);
  FHeader.Parent := Self;
  FHeader.Align := alTop;
  FHeader.Height := 24;
  FHeader.BevelOuter := bvNone;
  FHeader.Caption := '';
  FHeader.Top := 6;

  BtnHide := MakeButton('X', 'Hide terminal panel', 24, @BtnHideClick);
  FBtnDetach := MakeButton('Detach', 'Move the terminal into its own window', 60, @BtnDetach);
  BtnRestartCtl := MakeButton('Restart', 'Start a fresh shell session', 60, @BtnRestart);
  BtnClearCtl := MakeButton('Clear', 'Clear the output (Ctrl+L in the input line)', 50, @BtnClear);
  BtnIntCtl := MakeButton('Interrupt', 'Stop the running command (Ctrl+C in the input line)', 70, @BtnInterrupt);
  FTitle := TLabel.Create(FHeader);
  FTitle.Parent := FHeader;
  FTitle.Layout := tlCenter;
  FTitle.Font.Style := [fsBold];
  FTitle.Caption := 'TERMINAL';
  ArrangeRow(FHeader, [], [BtnHide, FBtnDetach, BtnRestartCtl, BtnClearCtl, BtnIntCtl], FTitle, 2);
  FTitle.BorderSpacing.Left := 6;

  FInputRow := TPanel.Create(Self);
  FInputRow.Parent := Self;
  FInputRow.Align := alBottom;
  FInputRow.Height := 26;
  FInputRow.BevelOuter := bvNone;
  FInputRow.Caption := '';
  FPrompt := TLabel.Create(FInputRow);
  FPrompt.Parent := FInputRow;
  FPrompt.Width := 22;
  FPrompt.Layout := tlCenter;
  FPrompt.Alignment := taCenter;
  FPrompt.Caption := '>';
  FInput := TEdit.Create(FInputRow);
  FInput.Parent := FInputRow;
  FInput.OnKeyDown := @InputKeyDown;
  ArrangeRow(FInputRow, [FPrompt], [], FInput, 2);

  FView := TSynEdit.Create(Self);
  FView.Parent := Self;
  FView.Align := alClient;
  FView.ReadOnly := True;
  FView.Gutter.Visible := False;
  FView.RightEdge := 0;
  FView.Options := FView.Options + [eoNoCaret, eoScrollPastEol];
  FView.Options := FView.Options - [eoScrollPastEof];
  FView.ScrollBars := ssAutoBoth;

  FTimer := TTimer.Create(Self);
  FTimer.Interval := 40;
  FTimer.OnTimer := @Poll;
  FTimer.Enabled := True;

  ApplySettings;
end;

destructor TTerminalPanel.Destroy;
begin
  FTimer.Enabled := False;
  FSession.Free;
  FBuffer.Free;
  FHistory.Free;
  inherited Destroy;
end;

function TTerminalPanel.MakeButton(const ACaption, AHint: string; AWidth: Integer;
  AHandler: TNotifyEvent): TButton;
begin
  Result := TButton.Create(FHeader);
  Result.Parent := FHeader;
  Result.Caption := ACaption;
  Result.Hint := AHint;
  Result.ShowHint := True;
  Result.Width := AWidth;
  Result.OnClick := AHandler;
  Result.TabStop := False;
end;

procedure TTerminalPanel.ApplySettings;
var
  S: ISettings;
  Sch: TEditorScheme;
  FName: string;
begin
  S := FCtx.Settings;
  Sch := SchemeByName(S.GetStr('editor.colorScheme'));
  FName := S.GetStr('terminal.fontName');
  if FName = '' then FName := S.GetStr('editor.fontName');
  FView.Font.Name := FName;
  FView.Font.Size := S.GetInt('terminal.fontSize');
  FView.Font.Color := Sch.Fore;
  FView.Font.Quality := fqNonAntialiased;
  FView.Color := Sch.Back;
  FInput.Font.Name := FName;
  FInput.Font.Size := S.GetInt('terminal.fontSize');
  FBuffer.MaxLines := S.GetInt('terminal.scrollback');
end;

procedure TTerminalPanel.SetDocked(Value: Boolean);
begin
  FDocked := Value;
  FGrip.Visible := Value;
  if Value then FBtnDetach.Caption := 'Detach' else FBtnDetach.Caption := 'Dock';
end;

function TTerminalPanel.SessionRunning: Boolean;
begin
  Result := FSession.IsRunning;
end;

procedure TTerminalPanel.FocusInput;
begin
  SafeSetFocus(FInput);
end;

function TTerminalPanel.WorkDir: string;
var
  WS: IInterface;
begin
  Result := '';
  if FCtx.Settings.GetBool('terminal.startInWorkspace') and
     FCtx.Services.TryGet(IWorkspace, WS) then
    Result := (WS as IWorkspace).Root;
  if (Result = '') or not DirectoryExists(Result) then Result := GetUserDir;
end;

procedure TTerminalPanel.Note(const Msg: string);
begin
  if (FBuffer.Lines[FBuffer.Lines.Count - 1] <> '') then FBuffer.Feed(#10);
  FBuffer.Feed('[' + Msg + ']' + #10);
  SyncView;
end;

procedure TTerminalPanel.StartSession;
begin
  if FSession.IsRunning then Exit;
  if FSession.Start(FCtx.Settings.GetStr('terminal.shell'), WorkDir) then
    Note('Shell started in ' + WorkDir)
  else
    Note(FSession.StartError);
end;

procedure TTerminalPanel.Restart;
begin
  FSession.Stop;
  Note('Restarting shell');
  StartSession;
end;

procedure TTerminalPanel.SendLine(const CommandLine: string);
begin
  if not FSession.IsRunning then StartSession;
  if FBuffer.Lines[FBuffer.Lines.Count - 1] <> '' then FBuffer.Feed(#10);
  FBuffer.Feed('> ' + CommandLine + #10);
  SyncView;
  if not FSession.SendLine(CommandLine) then
    Note('The shell is not accepting input. Use Restart.');
end;

procedure TTerminalPanel.ClearOutput;
begin
  FBuffer.Clear;
  SyncView;
end;

procedure TTerminalPanel.Interrupt;
begin
  {$IFDEF UNIX}
  FSession.Interrupt;
  {$ELSE}
  Note('Interrupt is not available on Windows: use Restart to stop a command.');
  {$ENDIF}
end;

procedure TTerminalPanel.SyncView;
var
  Removed, From, I: Integer;
  Lines: TStrings;
  Follow: Boolean;
begin
  if FBuffer.DirtyFrom < 0 then Exit;
  Lines := FView.Lines;
  Follow := FView.TopLine + FView.LinesInWindow >= Lines.Count - 1;
  FView.BeginUpdate;
  try
    Removed := FBuffer.RemovedFront;
    if Removed >= Lines.Count then
    begin
      Lines.Clear;
      From := 0;
    end
    else
    begin
      for I := 1 to Removed do Lines.Delete(0);
      From := FBuffer.DirtyFrom;
      if From > Lines.Count then From := Lines.Count;
    end;
    for I := From to FBuffer.Lines.Count - 1 do
      if I < Lines.Count then Lines[I] := FBuffer.Lines[I]
      else Lines.Add(FBuffer.Lines[I]);
    while Lines.Count > FBuffer.Lines.Count do Lines.Delete(Lines.Count - 1);
    FView.ClearUndo;
  finally
    FView.EndUpdate;
  end;
  FBuffer.Ack;
  if Follow then
  begin
    FView.CaretY := Lines.Count;
    FView.CaretX := 1;
  end;
end;

procedure TTerminalPanel.Poll(Sender: TObject);
var
  Data: string;
  Code, Rounds: Integer;
begin
  try
    Rounds := 0;
    repeat
      Data := FSession.ReadAvailable;
      if Data <> '' then FBuffer.Feed(Data);
      Inc(Rounds);
    until (Data = '') or (Rounds >= 8);
    if FSession.JustExited(Code) then
    begin
      Data := FSession.ReadAvailable;
      if Data <> '' then FBuffer.Feed(Data);
      Note('Shell exited with code ' + IntToStr(Code) + '. Type a command to start a new one.');
    end;
    SyncView;
  except
    on E: Exception do FCtx.Log.Error('Terminal poll: ' + E.Message);
  end;
end;

procedure TTerminalPanel.InputKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  case Key of
    VK_RETURN:
      begin
        if (FInput.Text <> '') and ((FHistory.Count = 0) or (FHistory[FHistory.Count - 1] <> FInput.Text)) then
          FHistory.Add(FInput.Text);
        if FHistory.Count > 500 then FHistory.Delete(0);
        FHistIdx := FHistory.Count;
        SendLine(FInput.Text);
        FInput.Text := '';
        Key := 0;
      end;
    VK_UP:
      begin
        if FHistIdx > 0 then Dec(FHistIdx);
        if FHistIdx < FHistory.Count then FInput.Text := FHistory[FHistIdx];
        FInput.SelStart := Length(FInput.Text);
        Key := 0;
      end;
    VK_DOWN:
      begin
        if FHistIdx < FHistory.Count then Inc(FHistIdx);
        if FHistIdx < FHistory.Count then FInput.Text := FHistory[FHistIdx] else FInput.Text := '';
        FInput.SelStart := Length(FInput.Text);
        Key := 0;
      end;
    VK_C:
      if (ssCtrl in Shift) and (FInput.SelLength = 0) then
      begin
        Interrupt;
        Key := 0;
      end;
    VK_L:
      if ssCtrl in Shift then
      begin
        ClearOutput;
        Key := 0;
      end;
    VK_ESCAPE:
      begin
        FInput.Text := '';
        Key := 0;
      end;
  end;
end;

procedure TTerminalPanel.GripDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if (Button <> mbLeft) or (Parent = nil) then Exit;
  FDragging := True;
  FDragStartY := Mouse.CursorPos.Y;
  FDragStartH := Parent.Height;
end;

procedure TTerminalPanel.GripMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  NewH, MaxH: Integer;
begin
  if (not FDragging) or (Parent = nil) then Exit;
  NewH := FDragStartH + (FDragStartY - Mouse.CursorPos.Y);
  MaxH := Parent.Parent.ClientHeight - 140;
  if NewH > MaxH then NewH := MaxH;
  if NewH < 80 then NewH := 80;
  Parent.Height := NewH;
end;

procedure TTerminalPanel.GripUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if not FDragging then Exit;
  FDragging := False;
  if Assigned(FOnResized) then FOnResized(Self);
end;

procedure TTerminalPanel.BtnInterrupt(Sender: TObject); begin Interrupt; FocusInput; end;
procedure TTerminalPanel.BtnClear(Sender: TObject); begin ClearOutput; FocusInput; end;
procedure TTerminalPanel.BtnRestart(Sender: TObject); begin Restart; FocusInput; end;
procedure TTerminalPanel.BtnDetach(Sender: TObject); begin if Assigned(FOnDetachToggle) then FOnDetachToggle(Self); end;
procedure TTerminalPanel.BtnHideClick(Sender: TObject); begin if Assigned(FOnHide) then FOnHide(Self); end;

end.
