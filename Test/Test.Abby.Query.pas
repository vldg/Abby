unit Test.Abby.Query;

{
  Page queries: page and limit, repeated keys, date ranges, encoding.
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
  Abby.Types, Abby.Query;

type
  TestQuery = class(TTestCase)
  published
    procedure TestPageAndLimit;
    procedure TestEmptyQuery;
    procedure TestNext;
    procedure TestRepeatedKeys;
    procedure TestTypedValues;
    procedure TestRange;
    procedure TestSetAndRemove;
    procedure TestEncoding;
    procedure TestCopiesAreIndependent;
    procedure TestNegativeValues;
  end;

implementation

uses
  Test.Abby.Support;

procedure TestQuery.TestPageAndLimit;
var
  LQuery: TAbbyPageQuery;
begin
  LQuery := TAbbyPageQuery.Make(2, 50);
  CheckEquals('page=2&limit=50', LQuery.ToQueryString);
  LQuery.AddParam('search', 'Dupont');
  CheckEquals('page=2&limit=50&search=Dupont', LQuery.ToQueryString,
    'Page and limit first, then the parameters in order');
  CheckEquals('page=1&limit=100', TAbbyPageQuery.First(100).ToQueryString);
end;

procedure TestQuery.TestEmptyQuery;
var
  LQuery: TAbbyPageQuery;
begin
  LQuery := TAbbyPageQuery.Empty;
  CheckEquals('', LQuery.ToQueryString, 'No page, no limit, no parameter');
  CheckEquals(0, Length(LQuery.Params));
  LQuery.AddParam('locale', 'en');
  CheckEquals('locale=en', LQuery.ToQueryString);
  LQuery.AddParam('search', '');
  CheckEquals('locale=en&search=', LQuery.ToQueryString, 'An empty value is still sent');
end;

procedure TestQuery.TestNext;
var
  LQuery, LNext: TAbbyPageQuery;
begin
  LQuery := TAbbyPageQuery.First(10);
  LQuery.AddValues('state', ['draft']);
  LNext := LQuery.Next;
  CheckEquals(2, LNext.Page);
  CheckEquals(1, LQuery.Page, 'Next returns a copy');
  CheckEquals('page=2&limit=10&state=draft', LNext.ToQueryString, 'The filters follow');
  CheckEquals(2, TAbbyPageQuery.Empty.Next.Page, 'From no page, the next one is 2');
end;

procedure TestQuery.TestRepeatedKeys;
var
  LQuery: TAbbyPageQuery;
begin
  LQuery := TAbbyPageQuery.First(20);
  LQuery.AddValues('state', ['draft', 'finalized']);
  LQuery.AddValues('type', ['invoice']);
  LQuery.AddValues('nothing', []);
  CheckEquals('page=1&limit=20&state=draft&state=finalized&type=invoice', LQuery.ToQueryString);
  CheckEquals('draft', LQuery.Param('state'), 'Param gives the first value');
  CheckTrue(LQuery.HasParam('type'));
  CheckFalse(LQuery.HasParam('nothing'));
end;

procedure TestQuery.TestTypedValues;
var
  LQuery: TAbbyPageQuery;
begin
  LQuery := TAbbyPageQuery.Empty;
  LQuery.AddBoolean('test', False);
  LQuery.AddBoolean('archived', True);
  LQuery.AddInt64('lastTask', 12);
  LQuery.AddDate('from', EncodeDate(2026, 1, 31) + 0.75);
  CheckEquals('test=false&archived=true&lastTask=12&from=2026-01-31', LQuery.ToQueryString);
  try
    LQuery.AddParam('', 'x');
    Fail('A parameter needs a name');
  except
    on EAbby do
      ;
  end;
end;

procedure TestQuery.TestRange;
var
  LQuery: TAbbyPageQuery;
begin
  LQuery := TAbbyPageQuery.First(50);
  LQuery.SetRange('paidAt', EncodeDate(2026, 1, 1), EncodeDate(2026, 3, 31));
  CheckEquals('page=1&limit=50&range=2026-01-01&range=2026-03-31&rangeType=paidAt',
    LQuery.ToQueryString);
  LQuery.SetRange('emittedAt', EncodeDate(2026, 4, 1), EncodeDate(2026, 4, 1));
  CheckEquals('page=1&limit=50&range=2026-04-01&range=2026-04-01&rangeType=emittedAt',
    LQuery.ToQueryString, 'A new range replaces the old one; one day is a valid range');
  try
    LQuery.SetRange('paidAt', EncodeDate(2026, 2, 1), EncodeDate(2026, 1, 1));
    Fail('A range that ends before it starts');
  except
    on EAbby do
      ;
  end;
end;

procedure TestQuery.TestSetAndRemove;
var
  LQuery: TAbbyPageQuery;
begin
  LQuery := TAbbyPageQuery.Empty;
  LQuery.AddValues('state', ['draft', 'paid']);
  LQuery.AddParam('search', 'a');
  LQuery.SetParam('state', 'signed');
  CheckEquals('search=a&state=signed', LQuery.ToQueryString, 'SetParam replaces every value');
  LQuery.RemoveParam('search');
  LQuery.RemoveParam('absent');
  CheckEquals('state=signed', LQuery.ToQueryString);
end;

procedure TestQuery.TestEncoding;
var
  LQuery: TAbbyPageQuery;
begin
  LQuery := TAbbyPageQuery.Empty;
  LQuery.AddParam('search', 'Dupont & Fils');
  LQuery.AddParam('sortDesc[]', 'a=b');
  LQuery.AddParam('q', Utf8Text([$C3, $A9]));
  CheckEquals('search=Dupont%20%26%20Fils&sortDesc%5B%5D=a%3Db&q=%C3%A9', LQuery.ToQueryString);
end;

procedure TestQuery.TestCopiesAreIndependent;
var
  LFirst, LSecond: TAbbyPageQuery;
begin
  LFirst := TAbbyPageQuery.First(10);
  LFirst.AddParam('a', '1');
  LSecond := LFirst;
  LSecond.AddParam('b', '2');
  LSecond.Page := 3;
  CheckEquals('page=1&limit=10&a=1', LFirst.ToQueryString, 'The copy has its own parameters');
  CheckEquals('page=3&limit=10&a=1&b=2', LSecond.ToQueryString);
  LSecond.RemoveParam('a');
  CheckEquals('page=1&limit=10&a=1', LFirst.ToQueryString);
end;

procedure TestQuery.TestNegativeValues;
var
  LQuery: TAbbyPageQuery;
begin
  LQuery := TAbbyPageQuery.Make(-1, 10);
  try
    LQuery.ToQueryString;
    Fail('A negative page must raise');
  except
    on EAbby do
      ;
  end;
  LQuery := TAbbyPageQuery.Make(1, -10);
  try
    LQuery.ToQueryString;
    Fail('A negative limit must raise');
  except
    on EAbby do
      ;
  end;
end;

initialization
  RegisterAbbyTest('Query', TestQuery);

end.
