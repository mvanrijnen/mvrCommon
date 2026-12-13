unit mvr.Core.Time;

{ UTC time helpers. The house rule: times are UTC in storage and over the wire; convert only at the UI edge.
  Cross-platform (RTL only).

  Origin: CoinTrader (CoinTrader.Core.Time, the Unix-ms helpers of CoinTrader.Exchange.Bitvavo) and IPTVGateway
  (DateTimeToIsoUtc/IsoUtcToDateTime/NowUtc in IPTV.Core.Utils). }

interface

type
  /// <summary>A clock that returns the current time in UTC; inject one in tests.</summary>
  TClockFunc = reference to function: TDateTime;

/// <summary>The current time in UTC, read from the UTC clock (not converted from local time).</summary>
function NowUtc: TDateTime;
/// <summary>The system clock as a TClockFunc (the default for code that takes an injectable clock).</summary>
function SystemClock: TClockFunc;
/// <summary>ISO 8601 in UTC with milliseconds and a Z: 2026-12-12T19:15:44.123Z.</summary>
function ToIso8601Utc(const AUtc: TDateTime): string;
/// <summary>Parses ISO 8601 (with Z or an offset) into UTC. False on invalid input.</summary>
function TryIso8601ToUtc(const AText: string; out AUtc: TDateTime): Boolean;
/// <summary>Milliseconds since 1970-01-01 UTC to a UTC TDateTime.</summary>
function UnixMsToUtc(const AUnixMs: Int64): TDateTime;
/// <summary>A UTC TDateTime to milliseconds since 1970-01-01 UTC.</summary>
function UtcToUnixMs(const AUtc: TDateTime): Int64;
/// <summary>UTC to local time (only at the UI edge).</summary>
function UtcToLocal(const AUtc: TDateTime): TDateTime;
/// <summary>Monotonic milliseconds (never jumps with clock or DST changes); for timeouts and lockouts.</summary>
function MonotonicMs: UInt64;

implementation

uses
{$IFDEF MSWINDOWS}
  Winapi.Windows,
{$ENDIF}
{$IFDEF POSIX}
  Posix.Time,
{$ENDIF}
  System.Classes,
  System.DateUtils,
  System.SysUtils;

const
  scIsoFormat = 'yyyy-mm-dd"T"hh:nn:ss.zzz"Z"';

function NowUtc: TDateTime;
{$IFDEF MSWINDOWS}
var
  lSystemTime: TSystemTime;
begin
  // Read the UTC clock itself: converting local time is ambiguous in the hour that repeats when DST ends.
  GetSystemTime(lSystemTime);
  Result := SystemTimeToDateTime(lSystemTime);
end;
{$ENDIF}
{$IFDEF POSIX}
var
  lSpec: timespec;
begin
  clock_gettime(CLOCK_REALTIME, @lSpec);
  Result := IncMilliSecond(UnixToDateTime(lSpec.tv_sec, True), lSpec.tv_nsec div 1000000);
end;
{$ENDIF}

function SystemClock: TClockFunc;
begin
  Result :=
    function: TDateTime
    begin
      Result := NowUtc;
    end;
end;

function ToIso8601Utc(const AUtc: TDateTime): string;
begin
  // Invariant settings: FormatDateTime replaces ':' with the locale's time separator.
  Result := FormatDateTime(scIsoFormat, AUtc, TFormatSettings.Invariant);
end;

function TryIso8601ToUtc(const AText: string; out AUtc: TDateTime): Boolean;
begin
  // ISO8601ToDate with AReturnUTC = True converts an offset to UTC; a missing zone counts as UTC.
  Result := TryISO8601ToDate(AText, AUtc, True);
end;

function UnixMsToUtc(const AUnixMs: Int64): TDateTime;
begin
  // Through the RTL's integer time stamps: the nearest TDateTime to the exact millisecond. The floating-point sum
  // UnixDateDelta + ms / msPerDay rounds twice and could land on a neighbouring value.
  Result := IncMilliSecond(UnixToDateTime(AUnixMs div 1000, True), AUnixMs mod 1000);
end;

function UtcToUnixMs(const AUtc: TDateTime): Int64;
begin
  Result := DateTimeToMilliseconds(AUtc) - DateTimeToMilliseconds(UnixDateDelta);
end;

function UtcToLocal(const AUtc: TDateTime): TDateTime;
begin
  Result := TTimeZone.Local.ToLocalTime(AUtc);
end;

function MonotonicMs: UInt64;
begin
  Result := TThread.GetTickCount64;
end;

end.
