unit mvr.Core.LogRing;

{ Thread-safe in-memory ring of the most recent log lines, for a log view that polls ("give me everything after
  sequence number N"). Cross-platform (RTL only).

  Origin: IPTVGateway (TLogRing in IPTV.App.Context) and CoinTrader (the "Recent" buffer of CoinTrader.Core.Log).

  Typical use: TLogger.OnLine := procedure(const ALevel: TLogLevel; const ALine: string) begin
  lRing.Add(ALevel, ALine); end; and a REST endpoint or a VCL timer calls Since(lLastSeq).

  The numbers start at 1 again after a restart. Since then gives all lines to a client that still asks with a higher
  number, so the client must take over the Seq of the last line it got, also when that is lower than its own. }

interface

uses
  System.SyncObjs,
  mvr.Core.Log;

type
  /// <summary>One line in the ring.</summary>
  TLogRingLine = record
    /// <summary>Increasing sequence number, starting at 1; never reused.</summary>
    Seq: Int64;
    /// <summary>Time the line was added, UTC.</summary>
    TimeUtc: TDateTime;
    /// <summary>Level of the line.</summary>
    Level: TLogLevel;
    /// <summary>The text as logged.</summary>
    Text: string;
  end;

  /// <summary>Keeps the last Capacity lines.</summary>
  TLogRing = class
  public
    const
      cDefaultCapacity = 2000;
  private
    FLock: TCriticalSection;
    FLines: TArray<TLogRingLine>;
    FNextSeq: Int64;
    FCount: Integer;
  public
    /// <summary>Creates a ring for ACapacity lines (at least 1).</summary>
    constructor Create(const ACapacity: Integer = cDefaultCapacity);
    /// <summary>Frees the ring.</summary>
    destructor Destroy; override;
    /// <summary>Adds a line; the oldest drops out when the ring is full.</summary>
    procedure Add(const ALevel: TLogLevel; const AText: string);
    /// <summary>All kept lines with Seq &gt; ASinceSeq and Level &gt;= AMinLevel, oldest first, at most AMax (0 = all).
    /// All kept lines when ASinceSeq is above LastSeq: it is from before a restart.</summary>
    function Since(const ASinceSeq: Int64; const AMinLevel: TLogLevel = TLogLevel.Debug; const AMax: Integer = 0): TArray<TLogRingLine>;
    /// <summary>Sequence number of the newest line (0 = none yet).</summary>
    function LastSeq: Int64;
    /// <summary>Removes all lines (sequence numbers keep increasing).</summary>
    procedure Clear;
  end;

implementation

uses
  System.Math,
  System.SysUtils,
  mvr.Core.Time;

constructor TLogRing.Create(const ACapacity: Integer);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  SetLength(FLines, Max(ACapacity, 1));
  FNextSeq := 1;
end;

destructor TLogRing.Destroy;
begin
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TLogRing.Add(const ALevel: TLogLevel; const AText: string);
var
  lLine: TLogRingLine;
begin
  lLine.TimeUtc := NowUtc;
  lLine.Level := ALevel;
  lLine.Text := AText;
  FLock.Enter;
  try
    lLine.Seq := FNextSeq;
    Inc(FNextSeq);
    FLines[(lLine.Seq - 1) mod Length(FLines)] := lLine;
    if FCount < Length(FLines) then
    begin
      Inc(FCount);
    end;
  finally
    FLock.Leave;
  end;
end;

function TLogRing.Since(const ASinceSeq: Int64; const AMinLevel: TLogLevel; const AMax: Integer): TArray<TLogRingLine>;
var
  lSinceSeq: Int64;
  lFirstSeq: Int64;
  lSeq: Int64;
  lLine: TLogRingLine;
  lCount: Integer;
begin
  Result := nil;
  FLock.Enter;
  try
    lSinceSeq := ASinceSeq;
    if lSinceSeq >= FNextSeq then
    begin
      lSinceSeq := 0;
    end;
    lFirstSeq := Max(FNextSeq - FCount, lSinceSeq + 1);
    SetLength(Result, Max(0, FNextSeq - lFirstSeq));
    lCount := 0;
    lSeq := lFirstSeq;
    while lSeq < FNextSeq do
    begin
      lLine := FLines[(lSeq - 1) mod Length(FLines)];
      if lLine.Level >= AMinLevel then
      begin
        Result[lCount] := lLine;
        Inc(lCount);
      end;
      Inc(lSeq);
    end;
  finally
    FLock.Leave;
  end;
  SetLength(Result, lCount);
  // At most AMax: the newest ones, so a slow poller catches up with the present.
  if (AMax > 0) and (lCount > AMax) then
  begin
    Result := Copy(Result, lCount - AMax, AMax);
  end;
end;

function TLogRing.LastSeq: Int64;
begin
  FLock.Enter;
  try
    Result := FNextSeq - 1;
  finally
    FLock.Leave;
  end;
end;

procedure TLogRing.Clear;
begin
  FLock.Enter;
  try
    FCount := 0;
  finally
    FLock.Leave;
  end;
end;

end.
