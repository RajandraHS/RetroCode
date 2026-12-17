unit RC.Core.Services;
{ Minimal service locator used by the composition root and by module Start. }
{$mode objfpc}{$H+}

interface

uses
  SysUtils, RC.Core.Types, RC.Core.Interfaces;

type
  TServiceRegistry = class(TInterfacedObject, IServiceRegistry)
  private
    type
      TEntry = record
        IID: TGUID;
        Service: IInterface;
      end;
  private
    FEntries: array of TEntry;
    function IndexOfIID(const IID: TGUID): Integer;
  public
    procedure Provide(const IID: TGUID; const Service: IInterface);
    function TryGet(const IID: TGUID; out Service: IInterface): Boolean;
    function Need(const IID: TGUID): IInterface;
    procedure Clear;
  end;

implementation

function TServiceRegistry.IndexOfIID(const IID: TGUID): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FEntries) do
    if IsEqualGUID(FEntries[I].IID, IID) then Exit(I);
  Result := -1;
end;

procedure TServiceRegistry.Provide(const IID: TGUID; const Service: IInterface);
var
  I: Integer;
begin
  I := IndexOfIID(IID);
  if I < 0 then
  begin
    I := Length(FEntries);
    SetLength(FEntries, I + 1);
    FEntries[I].IID := IID;
  end;
  FEntries[I].Service := Service;
end;

function TServiceRegistry.TryGet(const IID: TGUID; out Service: IInterface): Boolean;
var
  I: Integer;
begin
  I := IndexOfIID(IID);
  Result := I >= 0;
  if Result then Service := FEntries[I].Service else Service := nil;
end;

function TServiceRegistry.Need(const IID: TGUID): IInterface;
begin
  if not TryGet(IID, Result) then
    raise EServiceNotFound.Create('Required service is not available: ' + GUIDToString(IID));
end;

procedure TServiceRegistry.Clear;
begin
  SetLength(FEntries, 0);
end;

end.
