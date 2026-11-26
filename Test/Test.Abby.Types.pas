unit Test.Abby.Types;

{
  UTF-8 and URL encoding, decimals, cents, ISO 8601 dates, Unix timestamps
  and the system clock.
}

{$I Abby.inc}

interface

uses
  SysUtils,
  {$IFDEF FPC}
  fpcunit, testregistry,
  {$ELSE}
  TestFramework,
  {$ENDIF}
  Abby.Types;

type
  TestTypes = class(TTestCase)
  published
    procedure TestUtf8RoundTrip;
    procedure TestUrlEncode;
    procedure TestUrlDecode;
    procedure TestDecimalParse;
    procedure TestDecimalToCurrency;
    procedure TestDecimalFromCurrency;
    procedure TestDecimalEquals;
    procedure TestCents;
    procedure TestUnixTime;
    procedure TestDates;
    procedure TestTimestamps;
    procedure TestSystemClock;
  end;

implementation

uses
  Test.Abby.Support;

procedure TestTypes.TestUtf8RoundTrip;
var
  LText: string;
  LBytes: TBytes;
begin
  // e acute (2 bytes), euro sign (3 bytes), grinning face (4 bytes).
  LBytes := BytesOf([Ord('a'), $C3, $A9, $E2, $82, $AC, $F0, $9F, $98, $80]);
  LText := AbbyUtf8Decode(LBytes);
  CheckEquals(Length(LBytes), Length(AbbyUtf8Encode(LText)));
  CheckTrue(BytesContain(AbbyUtf8Encode(LText), LBytes), 'Every byte comes back');
  CheckEquals('', AbbyUtf8Decode(nil));
  CheckEquals(0, Length(AbbyUtf8Encode('')));
  CheckEquals('bc', AbbyUtf8Decode(BytesOf([Ord('a'), Ord('b'), Ord('c')]), 1, 2));
end;

procedure TestTypes.TestUrlEncode;
begin
  CheckEquals('a%20b%26c%3Dd%2F%C3%A9~-._', AbbyUrlEncode('a b&c=d/' + Utf8Text([$C3, $A9]) + '~-._'));
  CheckEquals('%5B%7B%22field%22%3A%22id%22%7D%5D', AbbyUrlEncode('[{"field":"id"}]'));
  CheckEquals('', AbbyUrlEncode(''));
end;

procedure TestTypes.TestUrlDecode;
begin
  CheckEquals('a b&c=d/' + Utf8Text([$C3, $A9]) + '~', AbbyUrlDecode('a%20b%26c%3Dd%2F%C3%A9~'));
  CheckEquals('a+b', AbbyUrlDecode('a+b'), '"+" is not a space here');
  CheckEquals('100%', AbbyUrlDecode('100%'), 'A truncated escape stays');
  CheckEquals('%zz%4', AbbyUrlDecode('%zz%4'));
  CheckEquals('%2f/', AbbyUrlDecode('%252f%2F'), 'Decoded once');
  CheckEquals('', AbbyUrlDecode(''));
end;

procedure TestTypes.TestDecimalParse;
const
  cValid: array[0..5] of string = ('0', '-1', '120.00', '33.333334', '007', '-0.5');
  cInvalid: array[0..10] of string = ('', '1.', '.5', '+1', '1e3', '1,5', ' 1', '1 ', '--1', '-', 'abc');
var
  LText: string;
  LValue: TAbbyDecimal;
begin
  for LText in cValid do
  begin
    CheckTrue(TAbbyDecimal.TryFromString(LText, LValue), 'Valid: ' + LText);
    CheckEquals(LText, LValue.ToString, 'The text is kept as it is');
  end;
  for LText in cInvalid do
    CheckFalse(TAbbyDecimal.TryFromString(LText, LValue), 'Invalid: "' + LText + '"');
  try
    TAbbyDecimal.FromString('1,5');
    Fail('FromString must refuse a comma');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, '1,5'), E.Message);
  end;
  CheckTrue(TAbbyDecimal.Null.IsNull);
  CheckEquals('', TAbbyDecimal.Null.ToString);
  CheckEquals('-42', TAbbyDecimal.FromInt64(-42).ToString);
end;

/// <summary>Compares as Currency, a scaled integer: no float rounding.</summary>
function SameCurrency(AExpected, AActual: Currency): Boolean;
begin
  Result := AExpected = AActual;
end;

procedure TestTypes.TestDecimalToCurrency;
var
  LValue: Currency;
begin
  CheckTrue(SameCurrency(120, TAbbyDecimal.FromString('120.00').ToCurrency));
  CheckTrue(SameCurrency(-0.0001, TAbbyDecimal.FromString('-0.0001').ToCurrency));
  CheckTrue(SameCurrency(33.3333, TAbbyDecimal.FromString('33.333300').ToCurrency),
    'Zeros beyond the fourth decimal are not digits lost');
  CheckFalse(TAbbyDecimal.FromString('33.333334').TryToCurrency(LValue),
    'Six significant decimals do not fit a Currency');
  CheckTrue(TAbbyDecimal.FromString('922337203685476.9999').TryToCurrency(LValue),
    'Largest value accepted');
  CheckFalse(TAbbyDecimal.FromString('922337203685478').TryToCurrency(LValue), 'Overflow');
  CheckFalse(TAbbyDecimal.Null.TryToCurrency(LValue), 'Null');
  try
    TAbbyDecimal.FromString('0.00001').ToCurrency;
    Fail('ToCurrency must refuse to lose a digit');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, '0.00001'), E.Message);
  end;
end;

procedure TestTypes.TestDecimalFromCurrency;
begin
  CheckEquals('120.00', TAbbyDecimal.FromCurrency(120).ToString);
  CheckEquals('0.01', TAbbyDecimal.FromCurrency(0.005).ToString, 'Half away from zero');
  CheckEquals('-0.01', TAbbyDecimal.FromCurrency(-0.005).ToString, 'Half away from zero');
  CheckEquals('0.00', TAbbyDecimal.FromCurrency(0.0049).ToString);
  CheckEquals('0.00', TAbbyDecimal.FromCurrency(-0.0001).ToString, 'No negative zero');
  CheckEquals('33.333300', TAbbyDecimal.FromCurrency(33.3333, 6).ToString);
  CheckEquals('13', TAbbyDecimal.FromCurrency(12.5, 0).ToString);
  CheckEquals('-1234.5678', TAbbyDecimal.FromCurrency(-1234.5678, 4).ToString);
  CheckEquals('922337203685476.9999', TAbbyDecimal.FromCurrency(
    TAbbyDecimal.FromString('922337203685476.9999').ToCurrency, 4).ToString,
    'Every digit of a large value survives the round trip');
  try
    TAbbyDecimal.FromCurrency(1, 11);
    Fail('More than 10 decimals must be refused');
  except
    on EAbby do
      ;
  end;
end;

procedure TestTypes.TestDecimalEquals;
begin
  CheckTrue(TAbbyDecimal.FromString('1.5').Equals(TAbbyDecimal.FromString('1.50')));
  CheckTrue(TAbbyDecimal.FromString('-0').Equals(TAbbyDecimal.FromString('0.00')));
  CheckTrue(TAbbyDecimal.FromString('007').Equals(TAbbyDecimal.FromString('7')));
  CheckFalse(TAbbyDecimal.FromString('1.5').Equals(TAbbyDecimal.FromString('-1.5')));
  CheckTrue(TAbbyDecimal.Null.Equals(TAbbyDecimal.Null));
  CheckFalse(TAbbyDecimal.Null.Equals(TAbbyDecimal.FromString('0')));
end;

procedure TestTypes.TestDates;
var
  LDate: TDateTime;
begin
  CheckEquals('2023-08-30', AbbyDateToStr(EncodeDate(2023, 8, 30)));
  CheckEquals('0999-01-02', AbbyDateToStr(EncodeDate(999, 1, 2)));
  CheckTrue(AbbyTryStrToDate('2024-02-29', LDate));
  CheckEquals('2024-02-29', AbbyDateToStr(LDate));
  CheckFalse(AbbyTryStrToDate('2023-02-29', LDate), 'Not a leap year');
  CheckFalse(AbbyTryStrToDate('2023-8-30', LDate));
  CheckFalse(AbbyTryStrToDate('2023-08-30T00:00:00Z', LDate), 'A timestamp is not a date');
  CheckFalse(AbbyTryStrToDate('30/08/2023', LDate));
  try
    AbbyStrToDate('2023-13-01');
    Fail('Month 13 must be refused');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, '2023-13-01'), E.Message);
  end;
end;

procedure TestTypes.TestTimestamps;
const
  cInvalid: array[0..6] of string = ('2023-08-30T25:00:00Z', '2023-08-30T10:08Z',
    '2023-08-30T10:08:08.Z', '2023-08-30T10:08:08Zjunk', '2023-08-30T10:08:08+2', '2023-08-30',
    '2023-08-30X10:08:08Z');
var
  LExpected, LValue: TDateTime;
  LText: string;
begin
  LExpected := EncodeDate(2023, 8, 30) + EncodeTime(10, 8, 8, 146);
  CheckTrue(AbbyTryStrToTimestamp('2023-08-30T10:08:08.146343Z', LValue));
  CheckEquals(AbbyTimestampToStr(LExpected), AbbyTimestampToStr(LValue),
    'Digits beyond the millisecond are dropped');
  CheckEquals('2023-08-30T10:08:08.146Z', AbbyTimestampToStr(LValue));

  LExpected := EncodeDate(2023, 8, 30) + EncodeTime(10, 8, 8, 0);
  CheckEquals(AbbyTimestampToStr(LExpected),
    AbbyTimestampToStr(AbbyStrToTimestamp('2023-08-30T12:08:08+02:00')), 'Offset +02:00');
  CheckEquals(AbbyTimestampToStr(LExpected),
    AbbyTimestampToStr(AbbyStrToTimestamp('2023-08-30T08:08:08-0200')), 'Offset -0200');
  CheckEquals(AbbyTimestampToStr(LExpected),
    AbbyTimestampToStr(AbbyStrToTimestamp('2023-08-30T10:08:08')), 'No offset: UTC');
  CheckEquals(AbbyTimestampToStr(EncodeDate(2023, 8, 29) + EncodeTime(23, 30, 0, 0)),
    AbbyTimestampToStr(AbbyStrToTimestamp('2023-08-30T01:30:00+02:00')),
    'The offset can change the day');
  CheckEquals('2023-08-30T10:08:08.500Z',
    AbbyTimestampToStr(AbbyStrToTimestamp('2023-08-30T10:08:08.5Z')));

  for LText in cInvalid do
    CheckFalse(AbbyTryStrToTimestamp(LText, LValue), 'Invalid: ' + LText);
end;

procedure TestTypes.TestCents;
var
  LCents: TAbbyCents;
begin
  CheckTrue(AbbyCentsToCurrency(1999) = 19.99, '1999 cents are 19.99');
  CheckTrue(AbbyCentsToCurrency(-5) = -0.05, 'Negative cents');
  CheckTrue(AbbyCentsToCurrency(0) = 0);
  CheckEquals(Int64(1999), AbbyCurrencyToCents(19.99));
  CheckEquals(Int64(-1050), AbbyCurrencyToCents(-10.5));
  CheckEquals(Int64(92233720368547), AbbyCurrencyToCents(922337203685.47), 'Near the top of Currency');
  CheckFalse(AbbyTryCurrencyToCents(0.001, LCents), 'A tenth of a cent is not a cent');
  CheckEquals(Int64(0), LCents);
  try
    AbbyCurrencyToCents(1.995);
    Fail('A third decimal must refuse, not round');
  except
    on EAbby do
      ;
  end;
  try
    AbbyCentsToCurrency(High(Int64));
    Fail('Out of Currency range');
  except
    on EAbby do
      ;
  end;
end;

procedure TestTypes.TestUnixTime;
var
  LUtc: TDateTime;
begin
  CheckEquals('1970-01-01T00:00:00.000Z', AbbyTimestampToStr(AbbyUnixToDateTime(0)));
  // 1763424000: 2025-11-18T00:00:00Z.
  LUtc := AbbyUnixToDateTime(1763424000);
  CheckEquals('2025-11-18T00:00:00.000Z', AbbyTimestampToStr(LUtc));
  CheckEquals(Int64(1763424000), AbbyDateTimeToUnix(LUtc));
  CheckEquals(Int64(1763424061), AbbyDateTimeToUnix(AbbyUnixToDateTime(1763424061)),
    'Seconds survive the round trip');
  CheckEquals(Int64(-86400), AbbyDateTimeToUnix(EncodeDate(1969, 12, 31)));
end;

procedure TestTypes.TestSystemClock;
var
  LClock: IAbbyClock;
  LFirst: Int64;
begin
  LClock := TAbbySystemClock.Create;
  LFirst := LClock.TickMs;
  LClock.SleepMs(20);
  CheckTrue(LClock.TickMs - LFirst >= 15, 'The tick advances while sleeping');
  CheckTrue(LClock.UnixTimeMs > 1767225600000, 'Unix time after 2026-01-01');
  CheckTrue(Abs(LClock.UnixTimeMs - Round((Now - UnixDateDelta) * MSecsPerDay)) < 15 * 3600000,
    'Unix time within the time zone offset of local time');
end;

initialization
  RegisterAbbyTest('Types', TestTypes);

end.
