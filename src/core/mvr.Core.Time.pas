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
/// <summary>Parses a date as in RSS, mail and HTTP ('Wed, 30 Dec 2026 12:34:56 +0100') into UTC. False on invalid
/// input.</summary>
function TryRfc822ToUtc(const AText: string; out AUtc: TDateTime): Boolean;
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

function TryZoneMinutes(const AZone: string; out AMinutes: Integer): Boolean;
const
  cMaxHours = 14;
  cZones: array [0 .. 10] of string = ('GMT', 'UT', 'UTC', 'Z', 'EST', 'EDT', 'CST', 'CDT', 'MST', 'MDT', 'PST');
  cHours: array [0 .. 10] of Integer = (0, 0, 0, 0, -5, -4, -6, -5, -7, -6, -8);
var
  i: Integer;
  lNumber: Integer;
begin
  AMinutes := 0;
  if (AZone.Length = 5) and CharInSet(AZone[1], ['+', '-']) and TryStrToInt(AZone.Substring(1), lNumber) then
  begin
    AMinutes := (lNumber div 100) * MinsPerHour + lNumber mod 100;
    Result := (lNumber >= 0) and (lNumber div 100 <= cMaxHours) and (lNumber mod 100 < MinsPerHour);
    if AZone[1] = '-' then
    begin
      AMinutes := -AMinutes;
    end;
    exit;
  end;
  if SameText(AZone, 'PDT') then
  begin
    AMinutes := -7 * MinsPerHour;
    exit(True);
  end;
  for i := 0 to High(cZones) do
  begin
    if SameText(AZone, cZones[i]) then
    begin
      AMinutes := cHours[i] * MinsPerHour;
      exit(True);
    end;
  end;
  Result := False;
end;

function TryRfc822ToUtc(const AText: string; out AUtc: TDateTime): Boolean;
const
  scMonths = 'JANFEBMARAPRMAYJUNJULAUGSEPOCTNOVDEC';
  cPartCount = 5;
var
  lParts: TArray<string>;
  lTime: TArray<string>;
  lDay: Integer;
  lMonth: Integer;
  lYear: Integer;
  lHour: Integer;
  lMinute: Integer;
  lSecond: Integer;
  lOffset: Integer;
begin
  AUtc := 0;
  Result := False;
  // The name of the day is optional and adds nothing.
  lParts := AText.Substring(AText.IndexOf(',') + 1).Split([' '], TStringSplitOptions.ExcludeEmpty);
  if (Length(lParts) <> cPartCount) or (lParts[1].Length <> 3) then
    exit;
  lMonth := scMonths.IndexOf(lParts[1].ToUpper);
  if (lMonth < 0) or (lMonth mod 3 <> 0) or not TryStrToInt(lParts[0], lDay) or not TryStrToInt(lParts[2], lYear) or
    not TryZoneMinutes(lParts[4], lOffset) then
    exit;
  if lParts[2].Length = 2 then
  begin
    Inc(lYear, 2000);
  end;
  lTime := lParts[3].Split([':']);
  if Length(lTime) = 2 then
  begin
    lTime := lTime + ['0'];
  end;
  if (Length(lTime) <> 3) or not TryStrToInt(lTime[0], lHour) or not TryStrToInt(lTime[1], lMinute) or
    not TryStrToInt(lTime[2], lSecond) then
    exit;
  // A leap second counts as the second before it.
  if lSecond = SecsPerMin then
  begin
    lSecond := SecsPerMin - 1;
  end;
  // TryEncodeDateTime takes words: a negative number would turn into another one.
  if (lDay < 1) or (lYear < 1) or (lYear > 9999) or (lHour < 0) or (lMinute < 0) or (lSecond < 0) or
    (lHour >= HoursPerDay) or (lMinute >= MinsPerHour) or (lSecond >= SecsPerMin) or (lDay > 31) then
    exit;
  Result := TryEncodeDateTime(lYear, lMonth div 3 + 1, lDay, lHour, lMinute, lSecond, 0, AUtc);
  if Result then
  begin
    AUtc := IncMinute(AUtc, -lOffset);
  end;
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
