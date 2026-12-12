unit mvr.Core.Backoff;

{ Exponential backoff for loops that must survive errors (log, back off, retry). Cross-platform (RTL only).

  Origin: CoinTrader (NextBackoff in CoinTrader.Exchange.Worker, BackoffInitialMs/BackoffMaxMs) and IPTVGateway
  (backoff on 429/503 in IPTV.Source.Http).

  Usage:
    lBackoff := TBackoff.Create(1000, 60000);
    repeat
      if DoWork then lBackoff.Reset else Sleep(lBackoff.NextDelayMs);
    until Terminated;

  A server's Retry-After wins over the computed delay (NextDelayMs(ARetryAfterMs)). Jitter (up to 20 %) keeps
  several clients from retrying in step. }

interface

type
  /// <summary>Doubling delay between retries, capped, with optional jitter.</summary>
  TBackoff = record
  private
    FInitialMs: Cardinal;
    FMaxMs: Cardinal;
    FCurrentMs: Cardinal;
    FUseJitter: Boolean;
    FAttempts: Integer;
  public
    const
      cDefaultInitialMs = 1000;
      cDefaultMaxMs = 60000;
      cJitterPercent = 20;
    /// <summary>A backoff that starts at AInitialMs and doubles up to AMaxMs.</summary>
    class function Create(const AInitialMs: Cardinal = cDefaultInitialMs; const AMaxMs: Cardinal = cDefaultMaxMs;
      const AUseJitter: Boolean = True): TBackoff; static;
    /// <summary>The delay before the next attempt; doubles the following one. ARetryAfterMs &gt; 0 (from a
    /// Retry-After header) is used instead when it is longer.</summary>
    function NextDelayMs(const ARetryAfterMs: Cardinal = 0): Cardinal;
    /// <summary>After a success: the next failure starts at the initial delay again.</summary>
    procedure Reset;
    /// <summary>Failures since the last Reset.</summary>
    property Attempts: Integer read FAttempts;
  end;

implementation

uses
  System.Math;

class function TBackoff.Create(const AInitialMs, AMaxMs: Cardinal; const AUseJitter: Boolean): TBackoff;
begin
  Result.FInitialMs := Max(AInitialMs, 1);
  Result.FMaxMs := Max(AMaxMs, Result.FInitialMs);
  Result.FUseJitter := AUseJitter;
  Result.Reset;
end;

function TBackoff.NextDelayMs(const ARetryAfterMs: Cardinal): Cardinal;
var
  lJitter: Cardinal;
begin
  Result := FCurrentMs;
  if FUseJitter then
  begin
    lJitter := Result * cJitterPercent div 100;
    if lJitter > 0 then
    begin
      Result := Result - lJitter + Cardinal(Random(Integer(2 * lJitter) + 1));
    end;
  end;
  if ARetryAfterMs > Result then
  begin
    Result := ARetryAfterMs;
  end;
  Inc(FAttempts);
  if FCurrentMs >= FMaxMs div 2 then
  begin
    FCurrentMs := FMaxMs;
  end
  else
  begin
    FCurrentMs := FCurrentMs * 2;
  end;
end;

procedure TBackoff.Reset;
begin
  FCurrentMs := FInitialMs;
  FAttempts := 0;
end;

end.
