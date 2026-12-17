unit RC.Documents.AutoSave;
{ Auto save policy. Rules that keep it safe:
   * only documents that already have a file name are saved (untitled work is
     protected by the recovery snapshots instead);
   * a document whose file changed on disk is never overwritten silently;
   * after a failure we do not retry until the user edits again (no error loops);
   * trailing-whitespace trimming is skipped: it would fight the typist. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, RC.Core.Types, RC.Core.Interfaces;

type
  TAutoSaver = class
  private
    FDocs: IDocumentManager;
    FSettings: ISettings;
    FBus: IEventBus;
    FLog: ILogger;
    FFailedAt: TStringList;      { doc id -> LastEditTick that failed }
    FLastActiveId: string;
    FTokens: array[0..1] of Integer;
    procedure Say(const Msg: string);
    function Mode: string;
    procedure TrySave(const Doc: IDocument);
    procedure SaveAllWithPath;
    procedure OnFocusLost(const Topic: string; Data: TObject);
    procedure OnActivated(const Topic: string; Data: TObject);
  public
    constructor Create(const ADocs: IDocumentManager; const ASettings: ISettings;
      const ABus: IEventBus; const ALog: ILogger);
    destructor Destroy; override;
    procedure Tick;     { call every ~250 ms }
  end;

implementation

constructor TAutoSaver.Create(const ADocs: IDocumentManager; const ASettings: ISettings;
  const ABus: IEventBus; const ALog: ILogger);
begin
  inherited Create;
  FDocs := ADocs;
  FSettings := ASettings;
  FBus := ABus;
  FLog := ALog;
  FFailedAt := TStringList.Create;
  FTokens[0] := FBus.Subscribe(EV_APP_FOCUS_LOST, @OnFocusLost);
  FTokens[1] := FBus.Subscribe(EV_DOC_ACTIVATED, @OnActivated);
end;

destructor TAutoSaver.Destroy;
begin
  FBus.Unsubscribe(FTokens[0]);
  FBus.Unsubscribe(FTokens[1]);
  FFailedAt.Free;
  inherited Destroy;
end;

procedure TAutoSaver.Say(const Msg: string);
var
  D: TStatusEventData;
begin
  D := TStatusEventData.Create;
  try
    D.Text := Msg;
    FBus.Publish(EV_STATUS_MESSAGE, D);
  finally
    D.Free;
  end;
end;

function TAutoSaver.Mode: string;
begin
  Result := FSettings.GetStr('files.autoSave');
end;

procedure TAutoSaver.TrySave(const Doc: IDocument);
var
  Err: string;
begin
  if (Doc = nil) or (Doc.FilePath = '') or (not Doc.Modified) or Doc.ReadOnly then Exit;
  if FFailedAt.Values[Doc.Id] = IntToStr(Doc.LastEditTick) then Exit;
  if FDocs.SaveQuiet(Doc, Err) then
  begin
    FFailedAt.Values[Doc.Id] := '';
    Say('Auto saved ' + Doc.Title);
  end
  else
  begin
    FFailedAt.Values[Doc.Id] := IntToStr(Doc.LastEditTick);
    if Err = ERR_SAVE_CONFLICT then
      Say('Auto save skipped: "' + Doc.Title + '" changed on disk')
    else
      Say('Auto save failed: ' + Err);
    FLog.Warn('Auto save failed for ' + Doc.FilePath + ': ' + Err);
  end;
end;

procedure TAutoSaver.SaveAllWithPath;
var
  I: Integer;
begin
  for I := 0 to FDocs.Count - 1 do TrySave(FDocs.Items(I));
end;

procedure TAutoSaver.Tick;
var
  I: Integer;
  D: IDocument;
  Delay: QWord;
begin
  if Mode <> 'After delay' then Exit;
  Delay := QWord(FSettings.GetInt('files.autoSaveDelay'));
  for I := 0 to FDocs.Count - 1 do
  begin
    D := FDocs.Items(I);
    if D.Modified and (D.FilePath <> '') and (GetTickCount64 - D.LastEditTick >= Delay) then
      TrySave(D);
  end;
end;

procedure TAutoSaver.OnFocusLost(const Topic: string; Data: TObject);
begin
  if Mode = 'On focus change' then SaveAllWithPath;
end;

procedure TAutoSaver.OnActivated(const Topic: string; Data: TObject);
var
  I: Integer;
  Prev: IDocument;
  Cur: IDocument;
begin
  Cur := FDocs.Active;
  if (Mode = 'On focus change') and (FLastActiveId <> '') then
    for I := 0 to FDocs.Count - 1 do
    begin
      Prev := FDocs.Items(I);
      if Prev.Id = FLastActiveId then
      begin
        TrySave(Prev);
        Break;
      end;
    end;
  if Cur <> nil then FLastActiveId := Cur.Id else FLastActiveId := '';
end;

end.
