unit Test.Abby.Models;

{
  The readers and writers of Abby.Models.Base: Unix-seconds dates, ISO
  timestamps, plain dates, cents, and the page envelope of the lists.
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
  Abby.Types, Abby.Json, Abby.Models.Base;

type
  TestModels = class(TTestCase)
  published
    procedure TestUnixTime;
    procedure TestTimestampAndDate;
    procedure TestCents;
    procedure TestCentsRefuseFractions;
    procedure TestPageInfo;
    procedure TestRequire;
    procedure TestWriters;
  end;

implementation

uses
  Test.Abby.Support;

procedure TestModels.TestUnixTime;
var
  LJson: IAbbyJson;
begin
  LJson := TAbbyJson.Parse('{"createdAt":1763424000,"paidAt":null,"withFraction":1763424000.75,'
    + '"asText":"1763424000","bad":"soon","nested":{}}');
  CheckEquals('2025-11-18T00:00:00.000Z', AbbyTimestampToStr(AbbyJsonUnixTime(LJson, 'createdAt')));
  CheckTrue(AbbyJsonUnixTime(LJson, 'paidAt') = 0, 'null reads as 0');
  CheckTrue(AbbyJsonUnixTime(LJson, 'absent') = 0, 'absent reads as 0');
  CheckEquals('2025-11-18T00:00:00.000Z', AbbyTimestampToStr(AbbyJsonUnixTime(LJson, 'withFraction')),
    'A fraction of a second is dropped');
  CheckEquals('2025-11-18T00:00:00.000Z', AbbyTimestampToStr(AbbyJsonUnixTime(LJson, 'asText')),
    'A number sent as a string still reads');
  CheckTrue(AbbyJsonUnixTime(LJson, 'bad') = 0, 'Unreadable reads as 0');
  CheckTrue(AbbyJsonUnixTime(LJson, 'nested') = 0);
end;

procedure TestModels.TestTimestampAndDate;
var
  LJson: IAbbyJson;
begin
  LJson := TAbbyJson.Parse('{"receivedAt":"2026-11-18T00:00:00.000Z","local":"2026-11-18T01:00:00+01:00",'
    + '"day":"2026-11-18","dayTime":"2026-11-18T10:00:00.000Z","none":null,"number":5}');
  CheckEquals('2026-11-18T00:00:00.000Z', AbbyTimestampToStr(AbbyJsonTimestamp(LJson, 'receivedAt')));
  CheckEquals('2026-11-18T00:00:00.000Z', AbbyTimestampToStr(AbbyJsonTimestamp(LJson, 'local')),
    'An offset is folded into UTC');
  CheckTrue(AbbyJsonTimestamp(LJson, 'none') = 0);
  CheckTrue(AbbyJsonTimestamp(LJson, 'number') = 0, 'A number is not an ISO timestamp');
  CheckTrue(AbbyJsonDate(LJson, 'day') = EncodeDate(2026, 11, 18));
  CheckTrue(AbbyJsonDate(LJson, 'dayTime') = EncodeDate(2026, 11, 18), 'The date part of a timestamp');
  CheckTrue(AbbyJsonDate(LJson, 'absent') = 0);
end;

procedure TestModels.TestCents;
var
  LJson: IAbbyJson;
begin
  LJson := TAbbyJson.Parse('{"amountInCents":1999,"negative":-500,"zeroFraction":1999.00,'
    + '"asText":"250","none":null,"big":92233720368547758}');
  CheckEquals(Int64(1999), AbbyJsonCents(LJson, 'amountInCents'));
  CheckEquals(Int64(-500), AbbyJsonCents(LJson, 'negative'));
  CheckEquals(Int64(1999), AbbyJsonCents(LJson, 'zeroFraction'), '1999.00 is a whole number');
  CheckEquals(Int64(250), AbbyJsonCents(LJson, 'asText'));
  CheckEquals(Int64(0), AbbyJsonCents(LJson, 'none'));
  CheckEquals(Int64(0), AbbyJsonCents(LJson, 'absent'));
  CheckEquals(Int64(92233720368547758), AbbyJsonCents(LJson, 'big'), 'No float in between');
end;

procedure TestModels.TestCentsRefuseFractions;
const
  cBad: array[0..3] of string = ('19.99', '"12,5"', 'true', '{}');
var
  LText: string;
begin
  for LText in cBad do
    try
      AbbyJsonCents(TAbbyJson.Parse('{"amount":' + LText + '}'), 'amount');
      Fail('Not cents: ' + LText);
    except
      on E: EAbbyJson do
        CheckTrue(TextContains(E.Message, 'amount'), E.Message);
    end;
end;

procedure TestModels.TestPageInfo;
var
  LJson: IAbbyJson;
  LInfo: TAbbyPageInfo;
begin
  LJson := TAbbyJson.Parse('{"docs":[{"id":"a"},{"id":"b"}],"totalDocs":12,"limit":2,"page":3,'
    + '"totalPages":6,"hasNextPage":true,"hasPrevPage":true,"nextPage":4,"prevPage":2,'
    + '"countWithoutFilters":40}');
  LInfo := TAbbyPageInfo.FromJson(LJson);
  CheckEquals(3, LInfo.Page);
  CheckEquals(2, LInfo.Limit);
  CheckEquals(Int64(12), LInfo.TotalDocs);
  CheckEquals(6, LInfo.TotalPages);
  CheckTrue(LInfo.HasNextPage);
  CheckTrue(LInfo.HasPrevPage);
  CheckEquals(Int64(40), LInfo.CountWithoutFilters);
  CheckEquals(2, AbbyRequireDocs(LJson, 'Test').Count);

  LInfo := TAbbyPageInfo.FromJson(TAbbyJson.Parse('{"docs":[],"totalDocs":0,"limit":10,"page":1,'
    + '"totalPages":0,"hasNextPage":false,"hasPrevPage":false,"nextPage":null,"prevPage":null,'
    + '"countWithoutFilters":0}'));
  CheckFalse(LInfo.HasNextPage, 'The last page, with a null nextPage');
end;

procedure TestModels.TestRequire;
begin
  try
    AbbyRequireDocs(TAbbyJson.Parse('{"items":[]}'), 'TAbbyContactPage');
    Fail('A page without docs');
  except
    on E: EAbbyJson do
      CheckTrue(TextContains(E.Message, 'TAbbyContactPage'), E.Message);
  end;
  try
    AbbyRequireArray(TAbbyJson.Parse('{}'), 'TAbbyProviderArray');
    Fail('Not an array');
  except
    on EAbbyJson do
      ;
  end;
  try
    AbbyRequireObject(nil, 'TAbbyMe');
    Fail('nil is not an object');
  except
    on EAbbyJson do
      ;
  end;
  CheckEquals(0, AbbyRequireArray(TAbbyJson.Parse('[]'), 'X').Count);
end;

procedure TestModels.TestWriters;
begin
  CheckEquals('1763424000', AbbyJsonUnixTimeValue(AbbyUnixToDateTime(1763424000)).ToJson);
  CheckEquals('null', AbbyJsonUnixTimeValue(0).ToJson);
  CheckEquals('"2025-11-18T00:00:00.000Z"', AbbyJsonTimestampValue(AbbyUnixToDateTime(1763424000)).ToJson);
  CheckEquals('null', AbbyJsonTimestampValue(0).ToJson);
  CheckEquals('"2026-01-31"', AbbyJsonDateValue(EncodeDate(2026, 1, 31)).ToJson);
  CheckEquals('null', AbbyJsonDateValue(0).ToJson);
  CheckEquals('["draft","paid"]', AbbyJsonStringsValue(StringsOf(['draft', 'paid'])).ToJson);
  CheckEquals('null', AbbyJsonOrNull(nil).ToJson);
end;

initialization
  RegisterAbbyTest('Models', TestModels);

end.
