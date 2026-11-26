unit Abby.Types;

{
  Shared types of the Abby SDK.
  -----------------------------
  The base exception, string arrays, UTF-8 and URL encoding, amounts in
  cents, the decimal type that carries quantities and rates, ISO 8601 dates,
  Unix timestamps, and the clock the client waits with.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils;

type
  /// <summary>Base class of every exception the SDK raises.</summary>
  EAbby = class(Exception);

  TAbbyStringArray = array of string;

  /// <summary>
  ///   An amount in cents, as Abby sends most amounts: 1999 is 19.99 EUR.
  ///   AbbyCentsToCurrency and AbbyCurrencyToCents convert it exactly.
  /// </summary>
  TAbbyCents = Int64;

  /// <summary>
  ///   A decimal number kept as its text, such as a quantity ("1.5"), a rate
  ///   or an amount in euros. It never goes through a float, so no digit is
  ///   lost, whatever the number of decimals.
  /// </summary>
  TAbbyDecimal = record
  private
    FText: string;
  public
    /// <summary>The absent value, as read from a JSON null.</summary>
    class function Null: TAbbyDecimal; static;
    /// <summary>Accepts "-?digits(.digits)?", with "." as separator.</summary>
    /// <exception cref="EAbby">The text is not a decimal number.</exception>
    class function FromString(const AText: string): TAbbyDecimal; static;
    class function TryFromString(const AText: string; out AValue: TAbbyDecimal): Boolean; static;
    /// <summary>
    ///   Writes AValue with ADecimals digits after the point (0 to 10),
    ///   rounding half away from zero below four.
    /// </summary>
    class function FromCurrency(AValue: Currency; ADecimals: Integer = 2): TAbbyDecimal; static;
    class function FromInt64(AValue: Int64): TAbbyDecimal; static;
    function IsNull: Boolean;
    /// <summary>The text as received or built; empty when null.</summary>
    function ToString: string;
    /// <summary>False when null, out of range, or when it would lose a digit.</summary>
    function TryToCurrency(out AValue: Currency): Boolean;
    /// <exception cref="EAbby">Null, out of range, or more than four significant decimals.</exception>
    function ToCurrency: Currency;
    /// <summary>Numeric equality: "1.5" equals "1.50"; null equals null only.</summary>
    function Equals(const AOther: TAbbyDecimal): Boolean;
    /// <summary>
    ///   The value without leading zeros or trailing fractional zeros
    ///   ("007.50" gives "7.5"), a valid JSON number; empty when null.
    /// </summary>
    function Normalized: string;
  end;

  /// <summary>
  ///   Time as the client sees it. Tests inject a clock that records the
  ///   waits instead of sleeping.
  /// </summary>
  IAbbyClock = interface
    ['{5C3EDAD4-F84F-4E04-82A3-8DB76FF7E765}']
    /// <summary>Monotonic milliseconds, for intervals only.</summary>
    function TickMs: Int64;
    /// <summary>Wall clock: milliseconds since 1970-01-01 UTC.</summary>
    function UnixTimeMs: Int64;
    procedure SleepMs(AMilliseconds: Integer);
  end;

  TAbbySystemClock = class(TInterfacedObject, IAbbyClock)
  public
    function TickMs: Int64;
    function UnixTimeMs: Int64;
    procedure SleepMs(AMilliseconds: Integer);
  end;

/// <summary>An amount in cents as a Currency: 1999 gives 19.99. Exact.</summary>
/// <exception cref="EAbby">Out of Currency's range.</exception>
function AbbyCentsToCurrency(ACents: TAbbyCents): Currency;
/// <summary>False when AValue has a third or fourth decimal that is not 0.</summary>
function AbbyTryCurrencyToCents(AValue: Currency; out ACents: TAbbyCents): Boolean;
/// <summary>A Currency as cents: 19.99 gives 1999. Exact.</summary>
/// <exception cref="EAbby">AValue has more than two decimals.</exception>
function AbbyCurrencyToCents(AValue: Currency): TAbbyCents;

/// <summary>
///   A Unix timestamp in seconds, as the API writes billing dates
///   (createdAt, emittedAt, dueAt...), as a UTC TDateTime.
/// </summary>
function AbbyUnixToDateTime(ASeconds: Int64): TDateTime;
/// <summary>A UTC TDateTime as Unix seconds, rounded to the nearest second.</summary>
function AbbyDateTimeToUnix(AUtc: TDateTime): Int64;

/// <summary>The UTF-8 bytes of a string, without a BOM.</summary>
function AbbyUtf8Encode(const AText: string): TBytes;
function AbbyUtf8Decode(const ABytes: TBytes): string; overload;
function AbbyUtf8Decode(const ABytes: TBytes; AStart, ACount: Integer): string; overload;

/// <summary>
///   Percent-encodes the UTF-8 bytes of AText: every byte outside A-Z, a-z,
///   0-9 and "-._~" becomes %XX, space included (RFC 3986).
/// </summary>
function AbbyUrlEncode(const AText: string): string;
/// <summary>
///   Decodes %XX escapes as UTF-8; "+" stays "+". A malformed escape is
///   kept as it is.
/// </summary>
function AbbyUrlDecode(const AText: string): string;
/// <summary>
///   One segment of a request path: AValue percent-encoded. An empty value
///   would call another route (DELETE /contact/ instead of /contact/(id)),
///   so it is refused before anything is sent.
/// </summary>
/// <exception cref="EAbby">AValue is empty; AName says which parameter.</exception>
function AbbyPathSegment(const AValue, AName: string): string;
/// <summary>A Pascal open array as a TAbbyStringArray: AbbyStrings(['a', 'b']).</summary>
function AbbyStrings(const AValues: array of string): TAbbyStringArray;

/// <summary>Base64 (RFC 4648, section 4), padded.</summary>
function AbbyBase64Encode(const ABytes: TBytes): string;
/// <summary>Base64url (RFC 4648, section 5), unpadded, as PKCE and webhook secrets use it.</summary>
function AbbyBase64UrlEncode(const ABytes: TBytes): string;
/// <summary>
///   Decodes either alphabet, with or without padding. False for any other
///   character, a length no encoding gives, or misplaced padding.
/// </summary>
function AbbyTryBase64Decode(const AText: string; out ABytes: TBytes): Boolean;
/// <exception cref="EAbby">Not base64 or base64url.</exception>
function AbbyBase64Decode(const AText: string): TBytes;

/// <summary>"YYYY-MM-DD", the format of the dates in queries (range) and some bodies.</summary>
function AbbyDateToStr(ADate: TDateTime): string;
function AbbyTryStrToDate(const AText: string; out ADate: TDateTime): Boolean;
/// <exception cref="EAbby">Not a "YYYY-MM-DD" date.</exception>
function AbbyStrToDate(const AText: string): TDateTime;

/// <summary>"YYYY-MM-DDTHH:NN:SS.ZZZZ" in UTC, from a UTC TDateTime.</summary>
function AbbyTimestampToStr(AUtc: TDateTime): string;
/// <summary>
///   Reads an ISO 8601 timestamp such as "2023-08-30T10:08:08.146343Z" or
///   "2023-08-30T12:08:08+02:00" and returns it in UTC. Without an offset,
///   the time is taken as UTC. Digits beyond the millisecond are dropped.
/// </summary>
function AbbyTryStrToTimestamp(const AText: string; out AUtc: TDateTime): Boolean;
/// <exception cref="EAbby">Not an ISO 8601 timestamp.</exception>
function AbbyStrToTimestamp(const AText: string): TDateTime;

implementation

uses
  {$IFDEF FPC}
  DateUtils;
  {$ELSE}
  DateUtils, Diagnostics;
  {$ENDIF}

const
  cHexDigits = '0123456789ABCDEF';

{ UTF-8 }

function AbbyUtf8Encode(const AText: string): TBytes;
var
  LUtf8: UTF8String;
begin
  // UTF8String converts from the string's own encoding: UTF-16 in Delphi,
  // the system code page in FreePascal (UTF-8 under Lazarus).
  LUtf8 := UTF8String(AText);
  Result := nil;
  SetLength(Result, Length(LUtf8));
  if Length(LUtf8) > 0 then
    Move(LUtf8[1], Result[0], Length(LUtf8));
end;

function AbbyUtf8Decode(const ABytes: TBytes): string;
begin
  Result := AbbyUtf8Decode(ABytes, 0, Length(ABytes));
end;

function AbbyUtf8Decode(const ABytes: TBytes; AStart, ACount: Integer): string;
var
  LUtf8: UTF8String;
begin
  if (AStart < 0) or (ACount < 0) or (AStart + ACount > Length(ABytes)) then
    raise EAbby.Create('AbbyUtf8Decode: range out of bounds');
  SetLength(LUtf8, ACount);
  if ACount > 0 then
    Move(ABytes[AStart], LUtf8[1], ACount);
  Result := string(LUtf8);
end;

function AbbyUrlEncode(const AText: string): string;
var
  LBytes: TBytes;
  LByte: Byte;
begin
  Result := '';
  LBytes := AbbyUtf8Encode(AText);
  for LByte in LBytes do
    if LByte in [Ord('A')..Ord('Z'), Ord('a')..Ord('z'), Ord('0')..Ord('9'),
      Ord('-'), Ord('.'), Ord('_'), Ord('~')] then
      Result := Result + Char(LByte)
    else
      Result := Result + '%' + cHexDigits[(LByte shr 4) + 1] + cHexDigits[(LByte and 15) + 1];
end;

function HexValue(AChar: Char): Integer;
begin
  case AChar of
    '0'..'9': Result := Ord(AChar) - Ord('0');
    'A'..'F': Result := Ord(AChar) - Ord('A') + 10;
    'a'..'f': Result := Ord(AChar) - Ord('a') + 10;
  else
    Result := -1;
  end;
end;

function AbbyPathSegment(const AValue, AName: string): string;
begin
  if AValue = '' then
    raise EAbby.CreateFmt('The path parameter "%s" is empty', [AName]);
  Result := AbbyUrlEncode(AValue);
end;

function AbbyStrings(const AValues: array of string): TAbbyStringArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(AValues));
  for I := 0 to High(AValues) do
    Result[I] := AValues[I];
end;

const
  cBase64Digits = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  cBase64UrlDigits = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

function Base64With(const ABytes: TBytes; const ADigits: string; APad: Boolean): string;
var
  I, LOut, LValue, LRest: Integer;
begin
  Result := '';
  SetLength(Result, ((Length(ABytes) + 2) div 3) * 4);
  LOut := 0;
  I := 0;
  while I + 2 < Length(ABytes) do
  begin
    LValue := (ABytes[I] shl 16) or (ABytes[I + 1] shl 8) or ABytes[I + 2];
    Result[LOut + 1] := ADigits[((LValue shr 18) and 63) + 1];
    Result[LOut + 2] := ADigits[((LValue shr 12) and 63) + 1];
    Result[LOut + 3] := ADigits[((LValue shr 6) and 63) + 1];
    Result[LOut + 4] := ADigits[(LValue and 63) + 1];
    Inc(LOut, 4);
    Inc(I, 3);
  end;
  LRest := Length(ABytes) - I;
  if LRest > 0 then
  begin
    LValue := ABytes[I] shl 16;
    if LRest = 2 then
      LValue := LValue or (ABytes[I + 1] shl 8);
    Result[LOut + 1] := ADigits[((LValue shr 18) and 63) + 1];
    Result[LOut + 2] := ADigits[((LValue shr 12) and 63) + 1];
    Inc(LOut, 2);
    if LRest = 2 then
    begin
      Result[LOut + 1] := ADigits[((LValue shr 6) and 63) + 1];
      Inc(LOut);
    end;
    if APad then
      while LOut mod 4 <> 0 do
      begin
        Result[LOut + 1] := '=';
        Inc(LOut);
      end;
  end;
  SetLength(Result, LOut);
end;

function AbbyBase64Encode(const ABytes: TBytes): string;
begin
  Result := Base64With(ABytes, cBase64Digits, True);
end;

function AbbyBase64UrlEncode(const ABytes: TBytes): string;
begin
  Result := Base64With(ABytes, cBase64UrlDigits, False);
end;

function Base64Digit(AChar: Char): Integer;
begin
  case AChar of
    'A'..'Z': Result := Ord(AChar) - Ord('A');
    'a'..'z': Result := Ord(AChar) - Ord('a') + 26;
    '0'..'9': Result := Ord(AChar) - Ord('0') + 52;
    '+', '-': Result := 62;
    '/', '_': Result := 63;
  else
    Result := -1;
  end;
end;

function AbbyTryBase64Decode(const AText: string; out ABytes: TBytes): Boolean;
var
  LLength, LCount, LValue, LBits, LDigit, I: Integer;
begin
  ABytes := nil;
  Result := False;
  LLength := Length(AText);
  while (LLength > 0) and (AText[LLength] = '=') do
    Dec(LLength);
  // At most two pads, and only to complete a group of four.
  if (Length(AText) - LLength > 2) or (LLength mod 4 = 1) then
    Exit;
  if (LLength < Length(AText)) and (Length(AText) mod 4 <> 0) then
    Exit;
  SetLength(ABytes, (LLength * 3) div 4);
  LCount := 0;
  LValue := 0;
  LBits := 0;
  for I := 1 to LLength do
  begin
    LDigit := Base64Digit(AText[I]);
    if LDigit < 0 then
    begin
      ABytes := nil;
      Exit;
    end;
    LValue := ((LValue shl 6) or LDigit) and $FFFFFF;
    Inc(LBits, 6);
    if LBits >= 8 then
    begin
      Dec(LBits, 8);
      ABytes[LCount] := Byte(LValue shr LBits);
      Inc(LCount);
    end;
  end;
  SetLength(ABytes, LCount);
  Result := True;
end;

function AbbyBase64Decode(const AText: string): TBytes;
begin
  if not AbbyTryBase64Decode(AText, Result) then
    raise EAbby.Create('The text is not base64 or base64url');
end;

function AbbyUrlDecode(const AText: string): string;
var
  LSource, LBytes: TBytes;
  I, LCount, LHigh, LLow: Integer;
begin
  LSource := AbbyUtf8Encode(AText);
  LBytes := nil;
  SetLength(LBytes, Length(LSource));
  LCount := 0;
  I := 0;
  while I < Length(LSource) do
  begin
    LHigh := -1;
    LLow := -1;
    if (LSource[I] = Ord('%')) and (I + 2 < Length(LSource)) then
    begin
      LHigh := HexValue(Char(LSource[I + 1]));
      LLow := HexValue(Char(LSource[I + 2]));
    end;
    if (LHigh >= 0) and (LLow >= 0) then
    begin
      LBytes[LCount] := Byte(LHigh * 16 + LLow);
      Inc(I, 3);
    end
    else
    begin
      LBytes[LCount] := LSource[I];
      Inc(I);
    end;
    Inc(LCount);
  end;
  Result := AbbyUtf8Decode(LBytes, 0, LCount);
end;

{ Decimal }

function IsDigit(AChar: Char): Boolean;
begin
  Result := (AChar >= '0') and (AChar <= '9');
end;

function IsDecimalText(const AText: string): Boolean;
var
  I, LLength: Integer;
  LDigits: Boolean;
begin
  Result := False;
  LLength := Length(AText);
  I := 1;
  if (I <= LLength) and (AText[I] = '-') then
    Inc(I);
  LDigits := False;
  while (I <= LLength) and IsDigit(AText[I]) do
  begin
    Inc(I);
    LDigits := True;
  end;
  if not LDigits then
    Exit;
  if I <= LLength then
  begin
    if AText[I] <> '.' then
      Exit;
    Inc(I);
    LDigits := False;
    while (I <= LLength) and IsDigit(AText[I]) do
    begin
      Inc(I);
      LDigits := True;
    end;
    if not LDigits then
      Exit;
  end;
  Result := I > LLength;
end;

/// <summary>Splits a valid decimal text into its sign, integer and fraction digits.</summary>
procedure SplitDecimal(const AText: string; out ANegative: Boolean;
  out AInteger, AFraction: string);
var
  LText: string;
  LPoint: Integer;
begin
  LText := AText;
  ANegative := (LText <> '') and (LText[1] = '-');
  if ANegative then
    Delete(LText, 1, 1);
  LPoint := Pos('.', LText);
  if LPoint > 0 then
  begin
    AInteger := Copy(LText, 1, LPoint - 1);
    AFraction := Copy(LText, LPoint + 1, MaxInt);
  end
  else
  begin
    AInteger := LText;
    AFraction := '';
  end;
end;

/// <summary>Digits without leading zeros, so that equal values compare equal.</summary>
function NormalizedDecimal(const AText: string): string;
var
  LNegative: Boolean;
  LInteger, LFraction: string;
begin
  SplitDecimal(AText, LNegative, LInteger, LFraction);
  while (Length(LInteger) > 1) and (LInteger[1] = '0') do
    Delete(LInteger, 1, 1);
  while (LFraction <> '') and (LFraction[Length(LFraction)] = '0') do
    Delete(LFraction, Length(LFraction), 1);
  Result := LInteger;
  if LFraction <> '' then
    Result := Result + '.' + LFraction;
  if LNegative and (Result <> '0') then
    Result := '-' + Result;
end;

function UInt64ToDigits(AValue: UInt64): string;
begin
  Result := '';
  repeat
    Result := Char(Ord('0') + Integer(AValue mod 10)) + Result;
    AValue := AValue div 10;
  until AValue = 0;
end;

class function TAbbyDecimal.Null: TAbbyDecimal;
begin
  Result.FText := '';
end;

class function TAbbyDecimal.TryFromString(const AText: string;
  out AValue: TAbbyDecimal): Boolean;
begin
  Result := IsDecimalText(AText);
  if Result then
    AValue.FText := AText
  else
    AValue.FText := '';
end;

class function TAbbyDecimal.FromString(const AText: string): TAbbyDecimal;
begin
  if not TryFromString(AText, Result) then
    raise EAbby.CreateFmt('"%s" is not a decimal number', [AText]);
end;

class function TAbbyDecimal.FromCurrency(AValue: Currency; ADecimals: Integer): TAbbyDecimal;
var
  LRaw: Int64;
  LAbsolute, LDivisor, LRemainder: UInt64;
  LNegative: Boolean;
  LScale, I: Integer;
  LDigits, LText: string;
begin
  if (ADecimals < 0) or (ADecimals > 10) then
    raise EAbby.CreateFmt('TAbbyDecimal.FromCurrency: %d decimals, expected 0 to 10',
      [ADecimals]);
  // Currency is a 64-bit integer scaled by 10 000, in Delphi and FreePascal:
  // reading it as such keeps every digit, where a float would not.
  Move(AValue, LRaw, SizeOf(LRaw));
  LNegative := LRaw < 0;
  if LNegative then
    LAbsolute := UInt64(-(LRaw + 1)) + 1
  else
    LAbsolute := UInt64(LRaw);
  LScale := 4;
  if ADecimals < 4 then
  begin
    LDivisor := 1;
    for I := 1 to 4 - ADecimals do
      LDivisor := LDivisor * 10;
    LRemainder := LAbsolute mod LDivisor;
    LAbsolute := LAbsolute div LDivisor;
    if LRemainder * 2 >= LDivisor then
      Inc(LAbsolute);
    LScale := ADecimals;
  end;
  LDigits := UInt64ToDigits(LAbsolute);
  while Length(LDigits) <= LScale do
    LDigits := '0' + LDigits;
  LText := Copy(LDigits, 1, Length(LDigits) - LScale);
  if ADecimals > 0 then
  begin
    LText := LText + '.' + Copy(LDigits, Length(LDigits) - LScale + 1, LScale);
    if ADecimals > 4 then
      LText := LText + StringOfChar('0', ADecimals - 4);
  end;
  if LNegative and (LAbsolute <> 0) then
    LText := '-' + LText;
  Result.FText := LText;
end;

class function TAbbyDecimal.FromInt64(AValue: Int64): TAbbyDecimal;
begin
  Result.FText := IntToStr(AValue);
end;

function TAbbyDecimal.IsNull: Boolean;
begin
  Result := FText = '';
end;

function TAbbyDecimal.ToString: string;
begin
  Result := FText;
end;

function TAbbyDecimal.TryToCurrency(out AValue: Currency): Boolean;
const
  cMaxInteger = (High(Int64) - 9999) div 10000;
var
  LNegative: Boolean;
  LInteger, LFraction: string;
  LRaw: Int64;
  I, LDigit: Integer;
begin
  Result := False;
  AValue := 0;
  if IsNull then
    Exit;
  SplitDecimal(FText, LNegative, LInteger, LFraction);
  // Currency keeps four decimals: beyond them, only zeros may be dropped.
  for I := 5 to Length(LFraction) do
    if LFraction[I] <> '0' then
      Exit;
  LFraction := Copy(LFraction + '0000', 1, 4);
  LRaw := 0;
  for I := 1 to Length(LInteger) do
  begin
    LDigit := Ord(LInteger[I]) - Ord('0');
    if LRaw > (cMaxInteger - LDigit) div 10 then
      Exit;
    LRaw := LRaw * 10 + LDigit;
  end;
  LRaw := LRaw * 10000 + StrToInt(LFraction);
  if LNegative then
    LRaw := -LRaw;
  Move(LRaw, AValue, SizeOf(AValue));
  Result := True;
end;

function TAbbyDecimal.ToCurrency: Currency;
begin
  if not TryToCurrency(Result) then
    if IsNull then
      raise EAbby.Create('A null decimal has no Currency value')
    else
      raise EAbby.CreateFmt('"%s" does not fit a Currency without losing digits', [FText]);
end;

function TAbbyDecimal.Equals(const AOther: TAbbyDecimal): Boolean;
begin
  if IsNull or AOther.IsNull then
    Result := IsNull and AOther.IsNull
  else
    Result := NormalizedDecimal(FText) = NormalizedDecimal(AOther.FText);
end;

function TAbbyDecimal.Normalized: string;
begin
  if IsNull then
    Result := ''
  else
    Result := NormalizedDecimal(FText);
end;

{ Cents }

function AbbyCentsToCurrency(ACents: TAbbyCents): Currency;
const
  cMaxCents = High(Int64) div 100;
var
  LRaw: Int64;
begin
  if (ACents > cMaxCents) or (ACents < -cMaxCents) then
    raise EAbby.CreateFmt('%d cents do not fit a Currency', [ACents]);
  // Currency is a 64-bit integer scaled by 10 000, in Delphi and FreePascal:
  // one cent is 100 of its units, with no float in between.
  LRaw := ACents * 100;
  Move(LRaw, Result, SizeOf(Result));
end;

function AbbyTryCurrencyToCents(AValue: Currency; out ACents: TAbbyCents): Boolean;
var
  LRaw: Int64;
begin
  Move(AValue, LRaw, SizeOf(LRaw));
  Result := LRaw mod 100 = 0;
  if Result then
    ACents := LRaw div 100
  else
    ACents := 0;
end;

function AbbyCurrencyToCents(AValue: Currency): TAbbyCents;
begin
  if not AbbyTryCurrencyToCents(AValue, Result) then
    raise EAbby.CreateFmt('%s has more than two decimals: it is not a whole number of cents',
      [CurrToStr(AValue)]);
end;

{ Unix time }

function AbbyUnixToDateTime(ASeconds: Int64): TDateTime;
begin
  Result := UnixDateDelta + ASeconds / SecsPerDay;
end;

function AbbyDateTimeToUnix(AUtc: TDateTime): Int64;
begin
  Result := Round((AUtc - UnixDateDelta) * SecsPerDay);
end;

{ Dates }

function TryDigits(const AText: string; AStart, ACount: Integer; out AValue: Integer): Boolean;
var
  I: Integer;
begin
  AValue := 0;
  Result := AStart + ACount - 1 <= Length(AText);
  if not Result then
    Exit;
  for I := AStart to AStart + ACount - 1 do
  begin
    if not IsDigit(AText[I]) then
      Exit(False);
    AValue := AValue * 10 + Ord(AText[I]) - Ord('0');
  end;
end;

function TryDatePart(const AText: string; out ADate: TDateTime): Boolean;
var
  LYear, LMonth, LDay: Integer;
begin
  Result := (Length(AText) >= 10) and (AText[5] = '-') and (AText[8] = '-')
    and TryDigits(AText, 1, 4, LYear) and TryDigits(AText, 6, 2, LMonth)
    and TryDigits(AText, 9, 2, LDay)
    and TryEncodeDate(LYear, LMonth, LDay, ADate);
end;

function AbbyDateToStr(ADate: TDateTime): string;
var
  LYear, LMonth, LDay: Word;
begin
  DecodeDate(ADate, LYear, LMonth, LDay);
  Result := Format('%.4d-%.2d-%.2d', [LYear, LMonth, LDay]);
end;

function AbbyTryStrToDate(const AText: string; out ADate: TDateTime): Boolean;
begin
  Result := (Length(AText) = 10) and TryDatePart(AText, ADate);
end;

function AbbyStrToDate(const AText: string): TDateTime;
begin
  if not AbbyTryStrToDate(AText, Result) then
    raise EAbby.CreateFmt('"%s" is not a YYYY-MM-DD date', [AText]);
end;

function AbbyTimestampToStr(AUtc: TDateTime): string;
var
  LYear, LMonth, LDay, LHour, LMinute, LSecond, LMillisecond: Word;
begin
  DecodeDate(AUtc, LYear, LMonth, LDay);
  DecodeTime(AUtc, LHour, LMinute, LSecond, LMillisecond);
  Result := Format('%.4d-%.2d-%.2dT%.2d:%.2d:%.2d.%.3dZ',
    [LYear, LMonth, LDay, LHour, LMinute, LSecond, LMillisecond]);
end;

function AbbyTryStrToTimestamp(const AText: string; out AUtc: TDateTime): Boolean;
var
  LDate, LTime: TDateTime;
  LHour, LMinute, LSecond, LMillisecond, LOffsetHour, LOffsetMinute, LDigits, I: Integer;
  LSign: Integer;
begin
  Result := False;
  AUtc := 0;
  if (Length(AText) < 19) or not TryDatePart(AText, LDate) then
    Exit;
  if not ((AText[11] = 'T') or (AText[11] = 't') or (AText[11] = ' ')) then
    Exit;
  if (AText[14] <> ':') or (AText[17] <> ':') or not TryDigits(AText, 12, 2, LHour)
    or not TryDigits(AText, 15, 2, LMinute) or not TryDigits(AText, 18, 2, LSecond) then
    Exit;
  I := 20;
  LMillisecond := 0;
  if (I <= Length(AText)) and (AText[I] = '.') then
  begin
    Inc(I);
    LDigits := 0;
    while (I <= Length(AText)) and IsDigit(AText[I]) do
    begin
      if LDigits < 3 then
        LMillisecond := LMillisecond * 10 + Ord(AText[I]) - Ord('0');
      Inc(LDigits);
      Inc(I);
    end;
    if LDigits = 0 then
      Exit;
    while LDigits < 3 do
    begin
      LMillisecond := LMillisecond * 10;
      Inc(LDigits);
    end;
  end;
  LSign := 0;
  LOffsetHour := 0;
  LOffsetMinute := 0;
  if I <= Length(AText) then
    case AText[I] of
      'Z', 'z':
        Inc(I);
      '+', '-':
        begin
          if AText[I] = '+' then
            LSign := 1
          else
            LSign := -1;
          if not TryDigits(AText, I + 1, 2, LOffsetHour) then
            Exit;
          Inc(I, 3);
          if (I <= Length(AText)) and (AText[I] = ':') then
            Inc(I);
          if not TryDigits(AText, I, 2, LOffsetMinute) then
            Exit;
          Inc(I, 2);
          if (LOffsetHour > 23) or (LOffsetMinute > 59) then
            Exit;
        end;
    else
      Exit;
    end;
  if I <= Length(AText) then
    Exit;
  if not TryEncodeTime(LHour, LMinute, LSecond, LMillisecond, LTime) then
    Exit;
  AUtc := LDate + LTime - LSign * (LOffsetHour * 60 + LOffsetMinute) / MinsPerDay;
  Result := True;
end;

function AbbyStrToTimestamp(const AText: string): TDateTime;
begin
  if not AbbyTryStrToTimestamp(AText, Result) then
    raise EAbby.CreateFmt('"%s" is not an ISO 8601 timestamp', [AText]);
end;

{ TAbbySystemClock }

function TAbbySystemClock.TickMs: Int64;
begin
  {$IFDEF FPC}
  Result := Int64(GetTickCount64);
  {$ELSE}
  Result := TStopwatch.GetTimeStamp div (TStopwatch.Frequency div 1000);
  {$ENDIF}
end;

function TAbbySystemClock.UnixTimeMs: Int64;
var
  LUtc: TDateTime;
begin
  {$IFDEF FPC}
  LUtc := LocalTimeToUniversal(Now);
  {$ELSE}
  LUtc := TTimeZone.Local.ToUniversalTime(Now);
  {$ENDIF}
  Result := Round((LUtc - UnixDateDelta) * MSecsPerDay);
end;

procedure TAbbySystemClock.SleepMs(AMilliseconds: Integer);
begin
  if AMilliseconds > 0 then
    Sleep(AMilliseconds);
end;

end.
