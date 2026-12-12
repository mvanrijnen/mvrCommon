unit mvr.Core.CallbackGuard;

{ Guard for callbacks that arrive later through TThread.Queue/ForceQueue: after Invalidate they do nothing, for
  example because the form or object that started the background work is gone. Cross-platform (RTL only).

  Origin: RDCManagerX (IRdcCallbackGuard in RdcmX.Tailscale) and DesktopIconKeeper (TTrayForm.TCallbackGuard).

  Usage:
    FGuard := NewCallbackGuard;                       // in the constructor
    FGuard.Invalidate;                                // first thing in the destructor
    lGuard := FGuard;                                 // capture the interface, never Self's field, in the thread
    TThread.Queue(nil, procedure begin if lGuard.IsValid then Done(...); end);

  The captured interface keeps the guard alive after the owner is freed; IsValid is atomic, so it may be read on any
  thread. }

interface

type
  /// <summary>Valid until Invalidate; then queued callbacks must skip their work.</summary>
  ICallbackGuard = interface
    ['{6E0B1A44-3D57-4C1E-9F2A-7B8C5D4E3F21}']
    /// <summary>True until Invalidate was called.</summary>
    function IsValid: Boolean;
    /// <summary>Marks the guard invalid (call from the owner's destructor).</summary>
    procedure Invalidate;
  end;

/// <summary>A new, valid guard.</summary>
function NewCallbackGuard: ICallbackGuard;

implementation

type
  TCallbackGuard = class(TInterfacedObject, ICallbackGuard)
  private
    FValid: Integer;
  public
    constructor Create;
    function IsValid: Boolean;
    procedure Invalidate;
  end;

constructor TCallbackGuard.Create;
begin
  inherited Create;
  FValid := 1;
end;

function TCallbackGuard.IsValid: Boolean;
begin
  Result := AtomicCmpExchange(FValid, 1, 1) = 1;
end;

procedure TCallbackGuard.Invalidate;
begin
  AtomicExchange(FValid, 0);
end;

function NewCallbackGuard: ICallbackGuard;
begin
  Result := TCallbackGuard.Create;
end;

end.
