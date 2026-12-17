unit RC.Core.EventBus;
{ Synchronous publish/subscribe. A faulty handler can never break its peers. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, RC.Core.Interfaces;

type
  TEventBus = class(TInterfacedObject, IEventBus)
  private
    type
      TSub = record
        Token: Integer;
        Topic: string;
        Handler: TEventHandler;
        Dead: Boolean;
      end;
  private
    FSubs: array of TSub;
    FNextToken: Integer;
    FDepth: Integer;
    FLog: ILogger;
    procedure Compact;
  public
    constructor Create(const ALog: ILogger);
    function Subscribe(const Topic: string; Handler: TEventHandler): Integer;
    procedure Unsubscribe(Token: Integer);
    procedure UnsubscribeAll(Owner: TObject);
    procedure Publish(const Topic: string; Data: TObject = nil);
  end;

implementation

constructor TEventBus.Create(const ALog: ILogger);
begin
  inherited Create;
  FLog := ALog;
  FNextToken := 1;
end;

function TEventBus.Subscribe(const Topic: string; Handler: TEventHandler): Integer;
var
  N: Integer;
begin
  N := Length(FSubs);
  SetLength(FSubs, N + 1);   { appending while publishing is safe: Publish snapshots the count }
  FSubs[N].Token := FNextToken;
  FSubs[N].Topic := Topic;
  FSubs[N].Handler := Handler;
  FSubs[N].Dead := False;
  Result := FNextToken;
  Inc(FNextToken);
end;

procedure TEventBus.Unsubscribe(Token: Integer);
var
  I: Integer;
begin
  for I := 0 to High(FSubs) do
    if FSubs[I].Token = Token then
      FSubs[I].Dead := True;
  if FDepth = 0 then Compact;
end;

procedure TEventBus.UnsubscribeAll(Owner: TObject);
var
  I: Integer;
begin
  for I := 0 to High(FSubs) do
    if TMethod(FSubs[I].Handler).Data = Pointer(Owner) then
      FSubs[I].Dead := True;
  if FDepth = 0 then Compact;
end;

procedure TEventBus.Compact;
var
  I, J: Integer;
begin
  J := 0;
  for I := 0 to High(FSubs) do
    if not FSubs[I].Dead then
    begin
      if I <> J then FSubs[J] := FSubs[I];
      Inc(J);
    end;
  SetLength(FSubs, J);
end;

procedure TEventBus.Publish(const Topic: string; Data: TObject);
var
  I, Count: Integer;
  H: TEventHandler;
begin
  Inc(FDepth);
  try
    Count := Length(FSubs);
    for I := 0 to Count - 1 do
    begin
      if FSubs[I].Dead then Continue;
      if (FSubs[I].Topic <> Topic) and (FSubs[I].Topic <> '*') then Continue;
      H := FSubs[I].Handler;
      try
        H(Topic, Data);
      except
        on E: Exception do
          if FLog <> nil then
            FLog.Error('Event handler for "' + Topic + '" failed: ' + E.ClassName + ': ' + E.Message);
      end;
    end;
  finally
    Dec(FDepth);
    if FDepth = 0 then Compact;
  end;
end;

end.
