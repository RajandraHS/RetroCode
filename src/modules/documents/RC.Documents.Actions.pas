unit RC.Documents.Actions;
{ Dialog based flows around documents: save prompts, open/save dialogs,
  external-change questions. Keeps RC.Documents.Manager dialog-free. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Dialogs, Controls, Forms, Clipbrd,
  RC.Core.Types, RC.Core.Interfaces;

type
  TDocumentActions = class(TInterfacedObject, IDocumentActions)
  private
    FCtx: IAppContext;
    FDocs: IDocumentManager;
    FInExternalPrompt: Boolean;
    FToken: Integer;
    function HasActive: Boolean;
    function HasActiveWithPath: Boolean;
    function HasAny: Boolean;
    procedure Say(const Msg: string);
    procedure Fail(const Title, Msg: string);
    function SaveDocument(const Doc: IDocument): Boolean;
    function SaveDocumentAs(const Doc: IDocument): Boolean;
    function ConfirmClose(const Doc: IDocument): Boolean;
    function InitialDir: string;
    procedure ExternalChange(const Topic: string; Data: TObject);
    procedure CmdNew; procedure CmdOpen; procedure CmdSave; procedure CmdSaveAs;
    procedure CmdSaveAll; procedure CmdClose; procedure CmdCloseAll; procedure CmdRevert;
    procedure CmdCopyPath;
  public
    constructor Create(const ACtx: IAppContext; const ADocs: IDocumentManager);
    destructor Destroy; override;
    procedure RegisterCommands;
    function CloseDocument(const Doc: IDocument): Boolean;
    function CloseAllDocuments: Boolean;
    procedure OpenPaths(Paths: TStrings);
    function PrepareShutdown: Boolean;
  end;

implementation

constructor TDocumentActions.Create(const ACtx: IAppContext; const ADocs: IDocumentManager);
begin
  inherited Create;
  FCtx := ACtx;
  FDocs := ADocs;
  FToken := FCtx.Events.Subscribe(EV_DOC_EXTERNAL, @ExternalChange);
end;

destructor TDocumentActions.Destroy;
begin
  if FCtx <> nil then FCtx.Events.Unsubscribe(FToken);
  inherited Destroy;
end;

procedure TDocumentActions.RegisterCommands;
var
  C: ICommandRegistry;
begin
  C := FCtx.Commands;
  C.Add('file.new',     'New File',            'File', 'Ctrl+N',       @CmdNew);
  C.Add('file.open',    'Open File...',        'File', 'Ctrl+O',       @CmdOpen);
  C.Add('file.save',    'Save',                'File', 'Ctrl+S',       @CmdSave, @HasActive);
  C.Add('file.saveAs',  'Save As...',          'File', 'Ctrl+Shift+S', @CmdSaveAs, @HasActive);
  C.Add('file.saveAll', 'Save All',            'File', 'Ctrl+Alt+S',   @CmdSaveAll, @HasAny);
  C.Add('file.close',   'Close Editor',        'File', 'Ctrl+W',       @CmdClose, @HasActive);
  C.Add('file.closeAll','Close All Editors',   'File', 'Ctrl+Shift+W', @CmdCloseAll, @HasAny);
  C.Add('file.revert',  'Revert File (reload from disk)', 'File', '',  @CmdRevert, @HasActiveWithPath);
  C.Add('file.copyPath','Copy Path of Active File', 'File', '',        @CmdCopyPath, @HasActiveWithPath);
end;

function TDocumentActions.HasActive: Boolean; begin Result := FDocs.Active <> nil; end;
function TDocumentActions.HasAny: Boolean; begin Result := FDocs.Count > 0; end;
function TDocumentActions.HasActiveWithPath: Boolean;
begin
  Result := (FDocs.Active <> nil) and (FDocs.Active.FilePath <> '');
end;

procedure TDocumentActions.Say(const Msg: string);
var
  D: TStatusEventData;
begin
  D := TStatusEventData.Create;
  try
    D.Text := Msg;
    FCtx.Events.Publish(EV_STATUS_MESSAGE, D);
  finally
    D.Free;
  end;
end;

procedure TDocumentActions.Fail(const Title, Msg: string);
begin
  MessageDlg(Title, Msg, mtError, [mbOK], 0);
end;

function TDocumentActions.InitialDir: string;
var
  WS: IInterface;
  Dir: string;
begin
  Dir := FCtx.Settings.GetStr('session.lastDir');
  if FCtx.Services.TryGet(IWorkspace, WS) and ((WS as IWorkspace).Root <> '') then
    Dir := (WS as IWorkspace).Root;
  if (Dir <> '') and DirectoryExists(Dir) then Result := Dir else Result := GetUserDir;
end;

function TDocumentActions.SaveDocumentAs(const Doc: IDocument): Boolean;
var
  Dlg: TSaveDialog;
  Err: string;
begin
  Result := False;
  Dlg := TSaveDialog.Create(nil);
  try
    Dlg.Title := 'Save As';
    Dlg.Options := Dlg.Options + [ofOverwritePrompt, ofPathMustExist];
    Dlg.Filter := 'All files|*|Text files|*.txt';
    if Doc.FilePath <> '' then
    begin
      Dlg.InitialDir := ExtractFilePath(Doc.FilePath);
      Dlg.FileName := ExtractFileName(Doc.FilePath);
    end
    else
    begin
      Dlg.InitialDir := InitialDir;
      Dlg.FileName := Doc.Title;
    end;
    if not Dlg.Execute then Exit;
    if FDocs.SaveAs(Doc, Dlg.FileName, Err) then
    begin
      FCtx.Settings.SetStr('session.lastDir', ExtractFilePath(Dlg.FileName));
      Result := True;
    end
    else
      Fail('Cannot save', Err);
  finally
    Dlg.Free;
  end;
end;

function TDocumentActions.SaveDocument(const Doc: IDocument): Boolean;
var
  Err: string;
  Answer: TModalResult;
begin
  if Doc.FilePath = '' then Exit(SaveDocumentAs(Doc));
  Result := FDocs.Save(Doc, Err);
  if Result then Exit;
  if Err = ERR_SAVE_CONFLICT then
  begin
    Answer := MessageDlg('File changed on disk',
      '"' + Doc.Title + '" was modified by another program since you opened it.' + LineEnding + LineEnding +
      'Yes = overwrite the file with your version' + LineEnding +
      'No = save under a different name' + LineEnding +
      'Cancel = do nothing',
      mtWarning, [mbYes, mbNo, mbCancel], 0);
    case Answer of
      mrYes:
        begin
          Result := FDocs.SaveForced(Doc, Err);
          if not Result then Fail('Cannot save', Err);
        end;
      mrNo: Result := SaveDocumentAs(Doc);
    end;
  end
  else
    Fail('Cannot save', Err);
end;

function TDocumentActions.ConfirmClose(const Doc: IDocument): Boolean;
begin
  if not Doc.Modified then Exit(True);
  FDocs.Active := Doc;    { let the user see what we are asking about }
  case MessageDlg('Unsaved changes', 'Save changes to "' + Doc.Title + '" before closing?',
    mtConfirmation, [mbYes, mbNo, mbCancel], 0) of
    mrYes: Result := SaveDocument(Doc);
    mrNo: Result := True;
  else
    Result := False;
  end;
end;

function TDocumentActions.CloseDocument(const Doc: IDocument): Boolean;
begin
  Result := ConfirmClose(Doc);
  if Result then FDocs.Close(Doc);
end;

function TDocumentActions.CloseAllDocuments: Boolean;
var
  I: Integer;
begin
  Result := True;
  for I := FDocs.Count - 1 downto 0 do
    if not CloseDocument(FDocs.Items(I)) then Exit(False);
end;

procedure TDocumentActions.OpenPaths(Paths: TStrings);
var
  I: Integer;
  Doc: IDocument;
  Err, Errors: string;
begin
  Errors := '';
  for I := 0 to Paths.Count - 1 do
    if DirectoryExists(Paths[I]) then
      Continue
    else if not FDocs.OpenFile(Paths[I], Doc, Err) then
      Errors := Errors + Err + LineEnding;
  if Errors <> '' then Fail('Cannot open', Trim(Errors));
  if Paths.Count > 0 then
    FCtx.Settings.SetStr('session.lastDir', ExtractFilePath(ExpandFileName(Paths[0])));
end;

function TDocumentActions.PrepareShutdown: Boolean;
var
  I: Integer;
  D: IDocument;
begin
  Result := True;
  if FCtx.Settings.GetBool('files.hotExit') then
  begin
    FDocs.FlushRecovery;       { unsaved work survives; restored on next start }
    Exit;
  end;
  for I := 0 to FDocs.Count - 1 do
  begin
    D := FDocs.Items(I);
    if not ConfirmClose(D) then Exit(False);
    if D.Modified then FDocs.DiscardRecovery(D);
  end;
end;

procedure TDocumentActions.ExternalChange(const Topic: string; Data: TObject);
var
  Doc: IDocument;
  Err: string;
begin
  if (not (Data is TDocumentEventData)) or FInExternalPrompt then Exit;
  Doc := TDocumentEventData(Data).Doc;
  if Doc = nil then Exit;
  FInExternalPrompt := True;
  try
    if not FCtx.FileSystem.FileExists(Doc.FilePath) then
    begin
      FDocs.AcknowledgeDiskState(Doc);
      Say('"' + Doc.Title + '" was deleted from disk. Your copy stays open; save to recreate it.');
      Exit;
    end;
    if MessageDlg('File changed on disk',
      '"' + Doc.Title + '" was changed by another program, and you also have unsaved edits.' +
      LineEnding + LineEnding + 'Reload from disk and lose your edits?' + LineEnding +
      '(No keeps your version; saving will then overwrite the disk copy.)',
      mtWarning, [mbYes, mbNo], 0) = mrYes then
    begin
      if not FDocs.Reload(Doc, Err) then Fail('Cannot reload', Err);
    end
    else
      FDocs.AcknowledgeDiskState(Doc);
  finally
    FInExternalPrompt := False;
  end;
end;

procedure TDocumentActions.CmdNew;
begin
  FDocs.NewDocument;
end;

procedure TDocumentActions.CmdOpen;
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(nil);
  try
    Dlg.Title := 'Open File';
    Dlg.Options := Dlg.Options + [ofAllowMultiSelect, ofFileMustExist];
    Dlg.Filter := 'All files|*|Text files|*.txt;*.md;*.log|Pascal|*.pas;*.pp;*.lpr;*.inc';
    Dlg.InitialDir := InitialDir;
    if Dlg.Execute then OpenPaths(Dlg.Files);
  finally
    Dlg.Free;
  end;
end;

procedure TDocumentActions.CmdSave;
begin
  if FDocs.Active <> nil then SaveDocument(FDocs.Active);
end;

procedure TDocumentActions.CmdSaveAs;
begin
  if FDocs.Active <> nil then SaveDocumentAs(FDocs.Active);
end;

procedure TDocumentActions.CmdSaveAll;
var
  I: Integer;
  D: IDocument;
begin
  for I := 0 to FDocs.Count - 1 do
  begin
    D := FDocs.Items(I);
    if D.Modified and not SaveDocument(D) then Break;
  end;
end;

procedure TDocumentActions.CmdClose;
begin
  if FDocs.Active <> nil then CloseDocument(FDocs.Active);
end;

procedure TDocumentActions.CmdCloseAll;
begin
  CloseAllDocuments;
end;

procedure TDocumentActions.CmdRevert;
var
  D: IDocument;
  Err: string;
begin
  D := FDocs.Active;
  if D = nil then Exit;
  if D.Modified and (MessageDlg('Revert file',
    'Discard your changes to "' + D.Title + '" and reload it from disk?',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then Exit;
  if not FDocs.Reload(D, Err) then Fail('Cannot reload', Err);
end;

procedure TDocumentActions.CmdCopyPath;
begin
  if FDocs.Active <> nil then Clipboard.AsText := FDocs.Active.FilePath;
end;

end.
