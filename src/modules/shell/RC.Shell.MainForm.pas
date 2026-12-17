unit RC.Shell.MainForm;
{ The main window. It owns layout only: every feature lives in a module and is
  reached through an interface or a command id. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, Forms, Menus, ComCtrls, ExtCtrls, StdCtrls, Buttons,
  Graphics, LCLType, LCLProc, LMessages, Dialogs, Clipbrd, StrUtils,
  RC.Core.Types, RC.Core.Interfaces, RC.UI.Picker;

type
  TMainForm = class(TForm)
  private
    FCtx: IAppContext;
    FDocs: IDocumentManager;
    FActions: IDocumentActions;
    FWorkspace: IWorkspace;
    FTerminal: ITerminalService;
    FMenu: TMainMenu;
    FToolbar: TPanel;
    FPages: TPageControl;
    FWelcome: TPanel;
    FStatus: TStatusBar;
    FExplorer: TWinControl;
    FExplorerSplit: TSplitter;
    FEditorArea: TPanel;
    FFindBar: TWinControl;
    FTermHost: TPanel;
    FTabMenu: TPopupMenu;
    FTimer: TTimer;
    FMenuCmds: TStringList;
    FToolCmds: TStringList;
    FToolButtons: TFPList;
    FKeyCodes: array of TShortCut;
    FKeyCmds: array of string;
    FTokens: array of Integer;
    FPopupTab: Integer;
    FInSync: Boolean;
    FStatusClearAt: QWord;
    FSavedBounds: TRect;
    FFullScreen: Boolean;
    procedure Subscribe(const Topic: string; Handler: TEventHandler);
    { construction }
    procedure BuildLayout;
    procedure BuildMenus;
    procedure BuildToolbar;
    procedure BuildWelcome;
    procedure BuildShortcutTable;
    function AddTop(const ACaption: string): TMenuItem;
    function AddSub(AParent: TMenuItem; const ACaption: string): TMenuItem;
    procedure AddCmd(AParent: TMenuItem; const CmdId: string);
    procedure AddCmds(AParent: TMenuItem; const Ids: array of string);
    procedure AddSep(AParent: TMenuItem);
    procedure MenuItemClick(Sender: TObject);
    procedure MenuOpening(Sender: TObject);
    procedure RefreshMenuState(Item: TMenuItem);
    function IsChecked(const CmdId: string): Boolean;
    procedure ToolClick(Sender: TObject);
    { documents <-> tabs }
    function SheetFor(const DocId: string): TTabSheet;
    function DocForSheet(Sheet: TTabSheet): IDocument;
    function TabCaption(const Doc: IDocument): string;
    procedure DocOpened(const Topic: string; Data: TObject);
    procedure DocClosed(const Topic: string; Data: TObject);
    procedure DocActivated(const Topic: string; Data: TObject);
    procedure DocChanged(const Topic: string; Data: TObject);
    procedure PagesChange(Sender: TObject);
    procedure PagesMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure PagesMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure TabMenuPopup(Sender: TObject);
    procedure TabClose(Sender: TObject);
    procedure TabCloseOthers(Sender: TObject);
    procedure TabCloseAll(Sender: TObject);
    procedure TabCopyPath(Sender: TObject);
    { status / title }
    procedure UpdateStatus;
    procedure UpdateTitle;
    procedure UpdateWelcome;
    procedure StatusMessage(const Topic: string; Data: TObject);
    procedure StatusMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure SettingChanged(const Topic: string; Data: TObject);
    procedure TimerTick(Sender: TObject);
    procedure WorkspaceChanged(const Topic: string; Data: TObject);
    { form events }
    procedure DoShortCut(var Msg: TLMKey; var Handled: Boolean);
    procedure DoDropFiles(Sender: TObject; const FileNames: array of String);
    procedure DoCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormClosing(Sender: TObject; var CloseAction: TCloseAction);
    procedure AppActivate(Sender: TObject);
    procedure AppDeactivate(Sender: TObject);
    procedure PickAndRun(const ACaption: string; const Labels, CmdIds: array of string);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Attach(const ACtx: IAppContext);
    procedure SaveGeometry;
    procedure RestoreGeometry;
    procedure ToggleExplorer;
    function ExplorerVisible: Boolean;
    procedure CycleTab(Delta: Integer);
    procedure ToggleFullScreen;
    procedure SaveSession;
  end;

implementation

const
  PANEL_MSG = 0;
  PANEL_POS = 1;
  PANEL_EOL = 2;
  PANEL_ENC = 3;
  PANEL_LANG = 4;
  PANEL_SAVE = 5;

constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);     { no .lfm: the whole UI is built in code }
end;

destructor TMainForm.Destroy;
begin
  FMenuCmds.Free;
  FToolCmds.Free;
  FToolButtons.Free;
  inherited Destroy;
end;

procedure TMainForm.Subscribe(const Topic: string; Handler: TEventHandler);
begin
  SetLength(FTokens, Length(FTokens) + 1);
  FTokens[High(FTokens)] := FCtx.Events.Subscribe(Topic, Handler);
end;

procedure TMainForm.Attach(const ACtx: IAppContext);
begin
  FCtx := ACtx;
  FDocs := ACtx.Services.Need(IDocumentManager) as IDocumentManager;
  FActions := ACtx.Services.Need(IDocumentActions) as IDocumentActions;
  FWorkspace := ACtx.Services.Need(IWorkspace) as IWorkspace;
  FTerminal := ACtx.Services.Need(ITerminalService) as ITerminalService;
  FMenuCmds := TStringList.Create;
  FToolCmds := TStringList.Create;
  FToolButtons := TFPList.Create;

  Caption := APP_NAME;
  KeyPreview := False;
  AllowDropFiles := True;
  Width := 1000;
  Height := 700;
  Position := poScreenCenter;
  OnShortCut := @DoShortCut;
  OnDropFiles := @DoDropFiles;
  OnCloseQuery := @DoCloseQuery;
  OnClose := @FormClosing;

  BuildLayout;
  BuildMenus;
  BuildToolbar;
  BuildWelcome;
  BuildShortcutTable;
  RestoreGeometry;

  Subscribe(EV_DOC_OPENED, @DocOpened);
  Subscribe(EV_DOC_CLOSED, @DocClosed);
  Subscribe(EV_DOC_ACTIVATED, @DocActivated);
  Subscribe(EV_DOC_MODIFIED, @DocChanged);
  Subscribe(EV_DOC_SAVED, @DocChanged);
  Subscribe(EV_DOC_RENAMED, @DocChanged);
  Subscribe(EV_DOC_CARET, @DocChanged);
  Subscribe(EV_STATUS_MESSAGE, @StatusMessage);
  Subscribe(EV_SETTINGS_CHANGED, @SettingChanged);
  Subscribe(EV_WORKSPACE_CHANGED, @WorkspaceChanged);

  Application.OnActivate := @AppActivate;
  Application.OnDeactivate := @AppDeactivate;

  FTimer := TTimer.Create(Self);
  FTimer.Interval := 500;
  FTimer.OnTimer := @TimerTick;
  FTimer.Enabled := True;

  UpdateWelcome;
  UpdateStatus;
  UpdateTitle;
end;

{ ------------------------------------------------------------------ layout }

procedure TMainForm.BuildLayout;
var
  I: Integer;
  P: TStatusPanel;
  Item: TMenuItem;
  Ed: IEditorUI;
  Ws: IWorkspaceUI;
  Widths: array[0..5] of Integer = (300, 120, 60, 130, 130, 150);
begin
  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.SimplePanel := False;
  for I := 0 to 5 do
  begin
    P := FStatus.Panels.Add;
    P.Width := Widths[I];
    P.Bevel := pbLowered;
  end;
  FStatus.Panels[PANEL_MSG].Width := 360;
  FStatus.OnMouseUp := @StatusMouseUp;

  FToolbar := TPanel.Create(Self);
  FToolbar.Parent := Self;
  FToolbar.Align := alTop;
  FToolbar.Height := 30;
  FToolbar.BevelOuter := bvRaised;
  FToolbar.Caption := '';

  Ws := FCtx.Services.Need(IWorkspaceUI) as IWorkspaceUI;
  FExplorer := Ws.CreateExplorer(Self) as TWinControl;
  FExplorer.Parent := Self;
  FExplorer.Align := alLeft;
  FExplorer.Width := FCtx.Settings.GetInt('ui.explorerWidth');

  FExplorerSplit := TSplitter.Create(Self);
  FExplorerSplit.Parent := Self;
  FExplorerSplit.Align := alLeft;
  FExplorerSplit.Left := FExplorer.Width + 1;
  FExplorerSplit.Width := 5;
  FExplorerSplit.MinSize := 120;
  FExplorer.Visible := FCtx.Settings.GetBool('ui.explorerVisible');
  FExplorerSplit.Visible := FExplorer.Visible;

  FEditorArea := TPanel.Create(Self);
  FEditorArea.Parent := Self;
  FEditorArea.Align := alClient;
  FEditorArea.BevelOuter := bvNone;
  FEditorArea.Caption := '';

  { The terminal docks under the editor column only (like VS Code). }
  FTermHost := TPanel.Create(Self);
  FTermHost.Parent := FEditorArea;
  FTermHost.Align := alBottom;
  FTermHost.BevelOuter := bvNone;
  FTermHost.Caption := '';
  FTermHost.Height := 220;
  FTermHost.Visible := False;

  Ed := FCtx.Services.Need(IEditorUI) as IEditorUI;
  FFindBar := Ed.CreateFindBar(FEditorArea) as TWinControl;
  FFindBar.Parent := FEditorArea;
  FFindBar.Align := alTop;

  FWelcome := TPanel.Create(Self);
  FWelcome.Parent := FEditorArea;
  FWelcome.Align := alClient;
  FWelcome.BevelOuter := bvLowered;
  FWelcome.Caption := '';

  FPages := TPageControl.Create(Self);
  FPages.Parent := FEditorArea;
  FPages.Align := alClient;
  FPages.OnChange := @PagesChange;
  FPages.OnMouseUp := @PagesMouseUp;
  FPages.OnMouseDown := @PagesMouseDown;

  FTabMenu := TPopupMenu.Create(Self);
  FTabMenu.OnPopup := @TabMenuPopup;
  Item := TMenuItem.Create(FTabMenu); Item.Caption := 'Close'; Item.OnClick := @TabClose; FTabMenu.Items.Add(Item);
  Item := TMenuItem.Create(FTabMenu); Item.Caption := 'Close Others'; Item.OnClick := @TabCloseOthers; FTabMenu.Items.Add(Item);
  Item := TMenuItem.Create(FTabMenu); Item.Caption := 'Close All'; Item.OnClick := @TabCloseAll; FTabMenu.Items.Add(Item);
  Item := TMenuItem.Create(FTabMenu); Item.Caption := '-'; FTabMenu.Items.Add(Item);
  Item := TMenuItem.Create(FTabMenu); Item.Caption := 'Copy Path'; Item.OnClick := @TabCopyPath; FTabMenu.Items.Add(Item);

  FTerminal.SetDockHost(FTermHost);
end;

procedure TMainForm.BuildWelcome;
var
  Title, Info: TLabel;
  Lines: TStringList;
  I: Integer;
  C: TCommandInfo;
  Ids: array[0..6] of string = ('file.new', 'file.open', 'workspace.openFolder', 'go.quickOpen',
    'palette.commands', 'terminal.toggle', 'settings.open');
begin
  Title := TLabel.Create(FWelcome);
  Title.Parent := FWelcome;
  Title.Left := 40;
  Title.Top := 36;
  Title.Font.Size := 20;
  Title.Font.Style := [fsBold];
  Title.Caption := APP_NAME;
  Lines := TStringList.Create;
  try
    Lines.Add('A small, fast, offline code editor with a classic look.');
    Lines.Add('');
    for I := 0 to High(Ids) do
      if FCtx.Commands.Find(Ids[I], C) then
        Lines.Add(Format('%-26s %s', [C.Title, C.Shortcut]));
    Info := TLabel.Create(FWelcome);
    Info.Parent := FWelcome;
    Info.Left := 44;
    Info.Top := 84;
    Info.Font.Name := 'Monospace';
    Info.Caption := Lines.Text;
  finally
    Lines.Free;
  end;
end;

procedure TMainForm.UpdateWelcome;
begin
  FWelcome.Visible := FPages.PageCount = 0;
  FPages.Visible := FPages.PageCount > 0;
end;

{ ------------------------------------------------------------------ menus }

function TMainForm.AddTop(const ACaption: string): TMenuItem;
begin
  Result := TMenuItem.Create(FMenu);
  Result.Caption := ACaption;
  Result.OnClick := @MenuOpening;
  FMenu.Items.Add(Result);
end;

function TMainForm.AddSub(AParent: TMenuItem; const ACaption: string): TMenuItem;
begin
  Result := TMenuItem.Create(AParent);
  Result.Caption := ACaption;
  Result.OnClick := @MenuOpening;
  AParent.Add(Result);
end;

procedure TMainForm.AddCmds(AParent: TMenuItem; const Ids: array of string);
var
  I: Integer;
begin
  for I := 0 to High(Ids) do AddCmd(AParent, Ids[I]);
end;

procedure TMainForm.AddSep(AParent: TMenuItem);
var
  Item: TMenuItem;
begin
  Item := TMenuItem.Create(AParent);
  Item.Caption := '-';
  AParent.Add(Item);
end;

procedure TMainForm.AddCmd(AParent: TMenuItem; const CmdId: string);
var
  Item: TMenuItem;
  C: TCommandInfo;
begin
  if not FCtx.Commands.Find(CmdId, C) then
  begin
    FCtx.Log.Warn('Menu references unknown command: ' + CmdId);
    Exit;
  end;
  Item := TMenuItem.Create(AParent);
  Item.Caption := C.Title;
  if C.Shortcut <> '' then Item.ShortCut := TextToShortCut(C.Shortcut);
  Item.Tag := FMenuCmds.Add(CmdId);
  Item.OnClick := @MenuItemClick;
  AParent.Add(Item);
end;

procedure TMainForm.BuildMenus;
var
  M, Sub: TMenuItem;
begin
  FMenu := TMainMenu.Create(Self);
  Menu := FMenu;

  M := AddTop('&File');
  AddCmds(M, ['file.new', 'file.open', 'file.openRecent', 'workspace.openFolder', 'workspace.closeFolder']);
  AddSep(M);
  AddCmds(M, ['file.save', 'file.saveAs', 'file.saveAll']);
  AddSep(M);
  AddCmds(M, ['file.revert', 'file.close', 'file.closeAll', 'file.copyPath']);
  AddSep(M);
  AddCmd(M, 'settings.open');
  AddCmd(M, 'settings.openJson');
  AddSep(M);
  AddCmd(M, 'app.exit');

  M := AddTop('&Edit');
  AddCmds(M, ['edit.undo', 'edit.redo', 'edit.cut', 'edit.copy', 'edit.paste', 'edit.selectAll', 'edit.selectLine']);
  AddSep(M);
  AddCmds(M, ['find.open', 'find.replace', 'find.next', 'find.previous', 'search.findInFiles']);
  AddSep(M);
  Sub := AddSub(M, 'Lines');
  AddCmds(Sub, ['edit.duplicateLine', 'edit.moveLineUp', 'edit.moveLineDown', 'edit.deleteLine', 'edit.insertLineBelow', 'edit.insertLineAbove', 'edit.joinLines', 'edit.sortAsc', 'edit.sortDesc', 'edit.indent', 'edit.outdent', 'edit.toggleComment', 'edit.trimTrailing']);
  Sub := AddSub(M, 'Selection and Cursors');
  AddCmds(Sub, ['edit.selectNextOccurrence', 'edit.addCursorAbove', 'edit.addCursorBelow', 'edit.upperCase']);
  AddCmd(Sub, 'edit.lowerCase');

  M := AddTop('&View');
  AddCmds(M, ['palette.commands', 'go.quickOpen', 'view.toggleExplorer']);
  AddCmd(M, 'terminal.toggle');
  AddSep(M);
  AddCmds(M, ['view.wordWrap', 'view.lineNumbers', 'view.whitespace']);
  AddSep(M);
  AddCmds(M, ['view.zoomIn', 'view.zoomOut', 'view.zoomReset']);
  AddSep(M);
  AddCmd(M, 'view.foldAll');
  AddCmd(M, 'view.unfoldAll');
  AddSep(M);
  AddCmd(M, 'view.fullscreen');

  M := AddTop('&Go');
  AddCmds(M, ['go.quickOpen', 'go.line', 'tabs.next', 'tabs.prev', 'editor.changeLanguage']);

  M := AddTop('&Terminal');
  AddCmds(M, ['terminal.toggle', 'terminal.new', 'terminal.detach', 'terminal.dock', 'terminal.clear', 'terminal.interrupt']);

  M := AddTop('&Format');
  AddCmds(M, ['editor.eolLF', 'editor.eolCRLF', 'editor.eolCR']);
  AddSep(M);
  AddCmds(M, ['editor.encUtf8', 'editor.encUtf8Bom', 'editor.encUtf16LE', 'editor.encUtf16BE', 'editor.encLatin1']);

  M := AddTop('&Help');
  AddCmds(M, ['help.shortcuts', 'help.openLog', 'help.about', 'palette.commands']);
end;

procedure TMainForm.MenuItemClick(Sender: TObject);
var
  Id: string;
begin
  Id := FMenuCmds[(Sender as TMenuItem).Tag];
  try
    FCtx.Commands.Execute(Id);
  except
    on E: Exception do
      MessageDlg('Error', 'The command failed: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

function TMainForm.IsChecked(const CmdId: string): Boolean;
begin
  Result := False;
  if CmdId = 'view.wordWrap' then Result := FCtx.Settings.GetBool('editor.wordWrap')
  else if CmdId = 'view.lineNumbers' then Result := FCtx.Settings.GetBool('editor.lineNumbers')
  else if CmdId = 'view.whitespace' then Result := FCtx.Settings.GetBool('editor.showWhitespace')
  else if CmdId = 'view.toggleExplorer' then Result := ExplorerVisible
  else if CmdId = 'terminal.toggle' then Result := FTerminal.IsVisible
  else if CmdId = 'view.fullscreen' then Result := FFullScreen;
end;

procedure TMainForm.RefreshMenuState(Item: TMenuItem);
var
  I: Integer;
  C: TMenuItem;
  Id: string;
begin
  for I := 0 to Item.Count - 1 do
  begin
    C := Item[I];
    if C.Count > 0 then RefreshMenuState(C)
    else if (C.Caption <> '-') and (C.OnClick = @MenuItemClick) then
    begin
      Id := FMenuCmds[C.Tag];
      C.Enabled := FCtx.Commands.IsEnabled(Id);
      C.Checked := IsChecked(Id);
    end;
  end;
end;

procedure TMainForm.MenuOpening(Sender: TObject);
begin
  RefreshMenuState(Sender as TMenuItem);
end;

{ ------------------------------------------------------------------ toolbar }

procedure TMainForm.BuildToolbar;
const
  Caps: array[0..8] of string = ('New', 'Open', 'Save', '|', 'Find', 'Go to File', 'Terminal', '|', 'Settings');
  Cmds: array[0..8] of string = ('file.new', 'file.open', 'file.save', '', 'find.open', 'go.quickOpen', 'terminal.toggle', '', 'settings.open');
var
  I, X, W: Integer;
  B: TSpeedButton;
  C: TCommandInfo;
begin
  X := 4;
  for I := 0 to High(Caps) do
  begin
    if Cmds[I] = '' then
    begin
      Inc(X, 10);       { gap between groups }
      Continue;
    end;
    W := Canvas.TextWidth(Caps[I]) + 24;
    B := TSpeedButton.Create(FToolbar);
    B.Parent := FToolbar;
    B.Flat := True;
    B.Caption := Caps[I];
    B.SetBounds(X, 3, W, 24);
    Inc(X, W + 2);
    B.Tag := FToolCmds.Add(Cmds[I]);
    B.OnClick := @ToolClick;
    if FCtx.Commands.Find(Cmds[I], C) then
    begin
      B.Hint := C.Title + IfThen(C.Shortcut <> '', ' (' + C.Shortcut + ')', '');
      B.ShowHint := True;
    end;
    FToolButtons.Add(B);
  end;
end;

procedure TMainForm.ToolClick(Sender: TObject);
begin
  FCtx.Commands.Execute(FToolCmds[(Sender as TComponent).Tag]);
end;

{ ------------------------------------------------------------------ shortcuts }

procedure TMainForm.BuildShortcutTable;
var
  I, N: Integer;
  C: TCommandInfo;
  SC: TShortCut;
begin
  N := 0;
  SetLength(FKeyCodes, FCtx.Commands.Count);
  SetLength(FKeyCmds, FCtx.Commands.Count);
  for I := 0 to FCtx.Commands.Count - 1 do
  begin
    C := FCtx.Commands.InfoAt(I);
    if C.Shortcut = '' then Continue;
    SC := TextToShortCut(C.Shortcut);
    if SC = 0 then
    begin
      FCtx.Log.Warn('Unparseable shortcut "' + C.Shortcut + '" for ' + C.Id);
      Continue;
    end;
    FKeyCodes[N] := SC;
    FKeyCmds[N] := C.Id;
    Inc(N);
  end;
  SetLength(FKeyCodes, N);
  SetLength(FKeyCmds, N);
end;

procedure TMainForm.DoShortCut(var Msg: TLMKey; var Handled: Boolean);
var
  SC: TShortCut;
  I: Integer;
begin
  SC := ShortCut(Msg.CharCode, KeyDataToShiftState(Msg.KeyData));
  for I := 0 to High(FKeyCodes) do
    if FKeyCodes[I] = SC then
    begin
      if FCtx.Commands.IsEnabled(FKeyCmds[I]) then
      begin
        try
          FCtx.Commands.Execute(FKeyCmds[I]);
        except
          on E: Exception do
            MessageDlg('Error', 'The command failed: ' + E.Message, mtError, [mbOK], 0);
        end;
        Handled := True;
      end;
      Exit;
    end;
end;

procedure TMainForm.PickAndRun(const ACaption: string; const Labels, CmdIds: array of string);
var
  L: TStringList;
  I, Picked: Integer;
begin
  L := TStringList.Create;
  try
    for I := 0 to High(Labels) do L.Add(Labels[I]);
    if PickFromList(ACaption, 'Choose:', L, nil, Picked) then FCtx.Commands.Execute(CmdIds[Picked]);
  finally
    L.Free;
  end;
end;

{ ------------------------------------------------------------------ tabs }

function TMainForm.SheetFor(const DocId: string): TTabSheet;
var
  I: Integer;
begin
  for I := 0 to FPages.PageCount - 1 do
    if FPages.Pages[I].HelpKeyword = DocId then Exit(FPages.Pages[I]);
  Result := nil;
end;

function TMainForm.DocForSheet(Sheet: TTabSheet): IDocument;
var
  I: Integer;
begin
  Result := nil;
  if Sheet = nil then Exit;
  for I := 0 to FDocs.Count - 1 do
    if FDocs.Items(I).Id = Sheet.HelpKeyword then Exit(FDocs.Items(I));
end;

function TMainForm.TabCaption(const Doc: IDocument): string;
begin
  Result := Doc.Title;
  if Doc.Modified then Result := Result + ' *';
end;

procedure TMainForm.DocOpened(const Topic: string; Data: TObject);
var
  Doc: IDocument;
  Sheet: TTabSheet;
  V: TWinControl;
begin
  Doc := (Data as TDocumentEventData).Doc;
  Sheet := TTabSheet.Create(FPages);
  Sheet.PageControl := FPages;
  Sheet.HelpKeyword := Doc.Id;
  Sheet.Caption := TabCaption(Doc);
  V := Doc.View as TWinControl;
  V.Parent := Sheet;
  V.Align := alClient;
  V.Visible := True;
  UpdateWelcome;
end;

procedure TMainForm.DocClosed(const Topic: string; Data: TObject);
var
  Doc: IDocument;
  Sheet: TTabSheet;
  V: TWinControl;
begin
  Doc := (Data as TDocumentEventData).Doc;
  Sheet := SheetFor(Doc.Id);
  if Sheet <> nil then
  begin
    FInSync := True;
    try
      V := Doc.View as TWinControl;
      if V <> nil then V.Parent := nil;     { detach before the sheet dies }
      Sheet.Free;
    finally
      FInSync := False;
    end;
    { choose the neighbour the page control moved to }
    if FPages.PageCount > 0 then
      FDocs.Active := DocForSheet(FPages.ActivePage);
  end;
  UpdateWelcome;
  UpdateStatus;
  UpdateTitle;
end;

procedure TMainForm.DocActivated(const Topic: string; Data: TObject);
var
  Doc: IDocument;
  Sheet: TTabSheet;
begin
  Doc := (Data as TDocumentEventData).Doc;
  if Doc <> nil then
  begin
    Sheet := SheetFor(Doc.Id);
    if (Sheet <> nil) and (FPages.ActivePage <> Sheet) then
    begin
      FInSync := True;
      try
        FPages.ActivePage := Sheet;
      finally
        FInSync := False;
      end;
    end;
    if Visible then Doc.FocusView;
  end;
  UpdateStatus;
  UpdateTitle;
end;

procedure TMainForm.DocChanged(const Topic: string; Data: TObject);
var
  Doc: IDocument;
  Sheet: TTabSheet;
begin
  if not (Data is TDocumentEventData) then Exit;
  Doc := TDocumentEventData(Data).Doc;
  if Doc = nil then Exit;
  if Topic <> EV_DOC_CARET then
  begin
    Sheet := SheetFor(Doc.Id);
    if (Sheet <> nil) and (Sheet.Caption <> TabCaption(Doc)) then Sheet.Caption := TabCaption(Doc);
  end;
  if (FDocs.Active <> nil) and (FDocs.Active.Id = Doc.Id) then
  begin
    UpdateStatus;
    if Topic <> EV_DOC_CARET then UpdateTitle;
  end;
end;

procedure TMainForm.PagesChange(Sender: TObject);
begin
  if FInSync then Exit;
  FDocs.Active := DocForSheet(FPages.ActivePage);
end;

procedure TMainForm.PagesMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if Button = mbRight then
  begin
    FPopupTab := FPages.IndexOfTabAt(X, Y);
    if FPopupTab >= 0 then
      FTabMenu.PopUp(Mouse.CursorPos.X, Mouse.CursorPos.Y);
  end;
end;

procedure TMainForm.PagesMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
  D: IDocument;
begin
  if Button = mbMiddle then
  begin
    Idx := FPages.IndexOfTabAt(X, Y);
    if Idx >= 0 then
    begin
      D := DocForSheet(FPages.Pages[Idx]);
      if D <> nil then FActions.CloseDocument(D);
    end;
  end;
end;

procedure TMainForm.TabMenuPopup(Sender: TObject);
begin
  FTabMenu.Items[4].Enabled := (FPopupTab >= 0) and (DocForSheet(FPages.Pages[FPopupTab]) <> nil) and
    (DocForSheet(FPages.Pages[FPopupTab]).FilePath <> '');
end;

procedure TMainForm.TabClose(Sender: TObject);
var D: IDocument;
begin
  if (FPopupTab < 0) or (FPopupTab >= FPages.PageCount) then Exit;
  D := DocForSheet(FPages.Pages[FPopupTab]);
  if D <> nil then FActions.CloseDocument(D);
end;

procedure TMainForm.TabCloseOthers(Sender: TObject);
var
  Keep: IDocument;
  I: Integer;
  D: IDocument;
begin
  if (FPopupTab < 0) or (FPopupTab >= FPages.PageCount) then Exit;
  Keep := DocForSheet(FPages.Pages[FPopupTab]);
  for I := FDocs.Count - 1 downto 0 do
  begin
    D := FDocs.Items(I);
    if (Keep = nil) or (D.Id <> Keep.Id) then
      if not FActions.CloseDocument(D) then Break;
  end;
end;

procedure TMainForm.TabCloseAll(Sender: TObject);
begin
  FActions.CloseAllDocuments;
end;

procedure TMainForm.TabCopyPath(Sender: TObject);
var D: IDocument;
begin
  if (FPopupTab < 0) or (FPopupTab >= FPages.PageCount) then Exit;
  D := DocForSheet(FPages.Pages[FPopupTab]);
  if (D <> nil) and (D.FilePath <> '') then
  begin
    Clipboard.AsText := D.FilePath;
  end;
end;

procedure TMainForm.CycleTab(Delta: Integer);
var
  N: Integer;
begin
  if FPages.PageCount < 2 then Exit;
  N := (FPages.PageIndex + Delta + FPages.PageCount) mod FPages.PageCount;
  FDocs.Active := DocForSheet(FPages.Pages[N]);
end;

{ ------------------------------------------------------------------ status }

procedure TMainForm.UpdateStatus;
var
  D: IDocument;
  Factory: IInterface;
  LangName: string;
begin
  D := FDocs.Active;
  if D = nil then
  begin
    FStatus.Panels[PANEL_POS].Text := '';
    FStatus.Panels[PANEL_EOL].Text := '';
    FStatus.Panels[PANEL_ENC].Text := '';
    FStatus.Panels[PANEL_LANG].Text := '';
  end
  else
  begin
    FStatus.Panels[PANEL_POS].Text := Format('Ln %d, Col %d', [D.CaretLine, D.CaretCol]);
    FStatus.Panels[PANEL_EOL].Text := EolName[D.Eol];
    FStatus.Panels[PANEL_ENC].Text := EncodingName[D.Encoding];
    LangName := D.LanguageId;
    if FCtx.Services.TryGet(IDocumentFactory, Factory) then
      LangName := (Factory as IDocumentFactory).LanguageName(D.LanguageId);
    FStatus.Panels[PANEL_LANG].Text := LangName;
  end;
  FStatus.Panels[PANEL_SAVE].Text := 'Auto Save: ' + FCtx.Settings.GetStr('files.autoSave');
end;

procedure TMainForm.UpdateTitle;
var
  D: IDocument;
  T: string;
begin
  D := FDocs.Active;
  if D = nil then T := APP_NAME
  else
  begin
    T := TabCaption(D);
    if D.FilePath <> '' then T := T + '  -  ' + ExtractFilePath(D.FilePath);
    T := T + '  -  ' + APP_NAME;
  end;
  if FWorkspace.Root <> '' then T := T + '  [' + ExtractFileName(FWorkspace.Root) + ']';
  Caption := T;
end;

procedure TMainForm.StatusMessage(const Topic: string; Data: TObject);
begin
  if Data is TStatusEventData then
  begin
    FStatus.Panels[PANEL_MSG].Text := TStatusEventData(Data).Text;
    FStatusClearAt := GetTickCount64 + 6000;
  end;
end;

procedure TMainForm.StatusMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I, Edge, Idx: Integer;
begin
  if Button <> mbLeft then Exit;
  Edge := 0;
  Idx := -1;
  for I := 0 to FStatus.Panels.Count - 1 do
  begin
    if (X >= Edge) and (X < Edge + FStatus.Panels[I].Width) then begin Idx := I; Break; end;
    Inc(Edge, FStatus.Panels[I].Width);
  end;
  case Idx of
    PANEL_POS: FCtx.Commands.Execute('go.line');
    PANEL_EOL: PickAndRun('Line Ending', ['LF (Unix)', 'CRLF (Windows)', 'CR (classic Mac)'],
                 ['editor.eolLF', 'editor.eolCRLF', 'editor.eolCR']);
    PANEL_ENC: PickAndRun('Save with Encoding', ['UTF-8', 'UTF-8 with BOM', 'UTF-16 LE', 'UTF-16 BE', 'Western (ISO 8859-1)'],
                 ['editor.encUtf8', 'editor.encUtf8Bom', 'editor.encUtf16LE', 'editor.encUtf16BE', 'editor.encLatin1']);
    PANEL_LANG: FCtx.Commands.Execute('editor.changeLanguage');
    PANEL_SAVE: FCtx.Commands.Execute('settings.open');
  end;
end;

procedure TMainForm.SettingChanged(const Topic: string; Data: TObject);
begin
  UpdateStatus;
end;

procedure TMainForm.WorkspaceChanged(const Topic: string; Data: TObject);
begin
  UpdateTitle;
end;

procedure TMainForm.TimerTick(Sender: TObject);
var
  I: Integer;
  B: TSpeedButton;
begin
  if (FStatusClearAt <> 0) and (GetTickCount64 > FStatusClearAt) then
  begin
    FStatus.Panels[PANEL_MSG].Text := '';
    FStatusClearAt := 0;
  end;
  for I := 0 to FToolButtons.Count - 1 do
  begin
    B := TSpeedButton(FToolButtons[I]);
    B.Enabled := FCtx.Commands.IsEnabled(FToolCmds[B.Tag]);
  end;
  try
    if Application.Active then FDocs.CheckExternalChanges;
    FCtx.Settings.Save;     { cheap no-op when nothing changed }
  except
    on E: Exception do FCtx.Log.Error('Shell timer: ' + E.Message);
  end;
end;

{ ------------------------------------------------------------------ misc }

procedure TMainForm.AppActivate(Sender: TObject);
begin
  FCtx.Events.Publish(EV_APP_FOCUS_GAINED);
  FDocs.CheckExternalChanges;
end;

procedure TMainForm.AppDeactivate(Sender: TObject);
begin
  FCtx.Events.Publish(EV_APP_FOCUS_LOST);
end;

procedure TMainForm.DoDropFiles(Sender: TObject; const FileNames: array of String);
var
  L: TStringList;
  I: Integer;
begin
  L := TStringList.Create;
  try
    for I := 0 to High(FileNames) do L.Add(FileNames[I]);
    FActions.OpenPaths(L);
  finally
    L.Free;
  end;
end;

procedure TMainForm.DoCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := FActions.PrepareShutdown;
end;

procedure TMainForm.SaveSession;
var
  I: Integer;
  Paths: string;
begin
  Paths := '';
  for I := 0 to FPages.PageCount - 1 do
    if (DocForSheet(FPages.Pages[I]) <> nil) and (DocForSheet(FPages.Pages[I]).FilePath <> '') then
      Paths := Paths + DocForSheet(FPages.Pages[I]).FilePath + #10;
  FCtx.Settings.SetStr('session.files', Paths);
  if (FDocs.Active <> nil) then FCtx.Settings.SetStr('session.active', FDocs.Active.FilePath)
  else FCtx.Settings.SetStr('session.active', '');
end;

procedure TMainForm.FormClosing(Sender: TObject; var CloseAction: TCloseAction);
begin
  SaveSession;
  SaveGeometry;
  FTimer.Enabled := False;
  FCtx.Events.Publish(EV_APP_SHUTDOWN);
  FTerminal.PersistState;
  FDocs.ShutdownKeepRecovery;      { unsaved work stays in the recovery store }
  FCtx.Settings.Save;
  CloseAction := caFree;
end;

procedure TMainForm.SaveGeometry;
begin
  if FFullScreen then ToggleFullScreen;
  FCtx.Settings.SetBool('window.maximized', WindowState = wsMaximized);
  if WindowState = wsNormal then
    FCtx.Settings.SetStr('window.rect', Format('%d,%d,%d,%d', [Left, Top, Width, Height]));
  if FExplorer.Visible then FCtx.Settings.SetInt('ui.explorerWidth', FExplorer.Width);
  FCtx.Settings.SetBool('ui.explorerVisible', FExplorer.Visible);
end;

procedure TMainForm.RestoreGeometry;
var
  R: TStringList;
  L, T, W, H: Integer;
begin
  R := TStringList.Create;
  try
    R.CommaText := FCtx.Settings.GetStr('window.rect');
    if R.Count = 4 then
    begin
      L := StrToIntDef(R[0], 0); T := StrToIntDef(R[1], 0);
      W := StrToIntDef(R[2], 1000); H := StrToIntDef(R[3], 700);
      { never restore a window that would be off screen (monitor unplugged) }
      if (W >= 400) and (H >= 300) and (L > -W + 80) and (T >= 0) and
         (L < Screen.DesktopWidth - 80) and (T < Screen.DesktopHeight - 80) then
      begin
        Position := poDesigned;
        SetBounds(L, T, W, H);
      end;
    end;
  finally
    R.Free;
  end;
  if FCtx.Settings.GetBool('window.maximized') then WindowState := wsMaximized;
end;

procedure TMainForm.ToggleExplorer;
begin
  FExplorer.Visible := not FExplorer.Visible;
  FExplorerSplit.Visible := FExplorer.Visible;
  if FExplorer.Visible then
    FExplorerSplit.Left := FExplorer.Left + FExplorer.Width + 1;
end;

function TMainForm.ExplorerVisible: Boolean;
begin
  Result := FExplorer.Visible;
end;

procedure TMainForm.ToggleFullScreen;
begin
  if not FFullScreen then
  begin
    FSavedBounds := BoundsRect;
    FFullScreen := True;
    BorderStyle := bsNone;
    WindowState := wsFullScreen;
  end
  else
  begin
    FFullScreen := False;
    WindowState := wsNormal;
    BorderStyle := bsSizeable;
    BoundsRect := FSavedBounds;
  end;
end;

end.
