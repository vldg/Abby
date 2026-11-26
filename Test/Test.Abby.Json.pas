unit Test.Abby.Json;

{
  The JSON document: parser, writer, readers and builders.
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
  Abby.Types, Abby.Json;

type
  TestJson = class(TTestCase)
  published
    procedure TestScalars;
    procedure TestNumbersKeepTheirText;
    procedure TestNested;
    procedure TestEscapes;
    procedure TestUnicodeEscapes;
    procedure TestRawUtf8;
    procedure TestInvalidDocuments;
    procedure TestDepthLimit;
    procedure TestWriteEscaping;
    procedure TestRoundTrip;
    procedure TestBuilders;
    procedure TestReaders;
    procedure TestWrongKinds;
    procedure TestDuplicateMember;
    procedure TestByteOrderMark;
    procedure TestNumberText;
  end;

implementation

uses
  Test.Abby.Support;

procedure TestJson.TestScalars;
begin
  CheckTrue(TAbbyJson.Parse('null').IsNull);
  CheckTrue(TAbbyJson.Parse('true').AsBoolean);
  CheckFalse(TAbbyJson.Parse(' false ').AsBoolean, 'Whitespace around the value');
  CheckEquals('x', TAbbyJson.Parse('"x"').AsString);
  CheckEquals('', TAbbyJson.Parse('""').AsString);
  CheckTrue(TAbbyJson.Parse('0').Kind = ajkNumber);
  CheckEquals(Int64(-42), TAbbyJson.Parse('-42').AsInt64);
  CheckEquals('true', TAbbyJson.Parse('true').AsString);
  CheckEquals('', TAbbyJson.Parse('null').AsString, 'Null reads as empty');
end;

procedure TestJson.TestNumbersKeepTheirText;
begin
  CheckEquals('-12.50', TAbbyJson.Parse('-12.50').AsString, 'Trailing zero kept');
  CheckEquals('12345678901234567890', TAbbyJson.Parse('12345678901234567890').AsString,
    'Beyond Int64, still whole');
  CheckEquals('1.5E+10', TAbbyJson.Parse('1.5E+10').AsString);
  CheckEquals('-12.50', TAbbyJson.Parse('-12.50').AsDecimal.ToString);
  CheckEquals('[0.1,-0,1e-7]', TAbbyJson.Parse('[0.1, -0, 1e-7]').ToJson);
end;

procedure TestJson.TestNested;
var
  LJson, LItems: IAbbyJson;
begin
  LJson := TAbbyJson.Parse(
    '{"items":[{"id":1},{"id":2}],"has_more":true,"next_cursor":null,"total":{}}');
  CheckTrue(LJson.IsObject);
  CheckEquals(4, LJson.Count);
  CheckEquals('items', LJson.Name(0));
  CheckEquals('next_cursor', LJson.Name(2));
  LItems := LJson.GetArray('items');
  CheckTrue(Assigned(LItems));
  CheckEquals(2, LItems.Count);
  CheckEquals(Int64(2), LItems.Item(1).GetInt64('id'));
  CheckTrue(LJson.GetBoolean('has_more'));
  CheckTrue(LJson.Has('next_cursor'), 'A null member is present');
  CheckTrue(LJson.Find('next_cursor').IsNull);
  CheckFalse(LJson.Has('absent'));
  CheckTrue(LJson.Find('absent') = nil);
  CheckEquals(0, LJson.GetObject('total').Count);
  try
    LJson.Get('absent');
    Fail('Get must refuse an absent member');
  except
    on E: EAbbyJson do
      CheckTrue(TextContains(E.Message, 'absent'), E.Message);
  end;
  try
    LItems.Item(2);
    Fail('Index out of range');
  except
    on EAbbyJson do
      ;
  end;
end;

procedure TestJson.TestEscapes;
begin
  CheckEquals('a"b\c/d'#8#12#10#13#9'e',
    TAbbyJson.Parse('"a\"b\\c\/d\b\f\n\r\te"').AsString);
end;

procedure TestJson.TestUnicodeEscapes;
begin
  // e acute, euro sign, then a grinning face written as a surrogate pair.
  CheckEquals(Utf8Text([$C3, $A9, $E2, $82, $AC, $F0, $9F, $98, $80]),
    TAbbyJson.Parse('"\u00e9\u20AC\ud83d\ude00"').AsString);
  CheckEquals('A', TAbbyJson.Parse('"\u0041"').AsString);
end;

procedure TestJson.TestRawUtf8;
var
  LBytes: TBytes;
begin
  // {"name":"Societe e"} with a raw e acute, read from bytes.
  LBytes := BytesOf([Ord('{'), Ord('"'), Ord('n'), Ord('"'), Ord(':'), Ord('"'), Ord('S'),
    $C3, $A9, Ord('"'), Ord('}')]);
  CheckEquals(Utf8Text([Ord('S'), $C3, $A9]), TAbbyJson.ParseUtf8(LBytes).GetString('n'));
  CheckEquals(Length(LBytes), Length(TAbbyJson.ParseUtf8(LBytes).ToUtf8),
    'Written back as raw UTF-8, not escaped');
end;

procedure TestJson.TestInvalidDocuments;
const
  cInvalid: array[0..27] of string = ('', ' ', '{', '[1,]', '{"a":1,}', '{a:1}', '''x''',
    '"abc', '"a'#10'b"', '01', '1.', '-', '.5', '1e', 'tru', 'nul', '[1 2]', '{"a" 1}', '"\x"',
    '"\ud800"', '"\udc00"', '"\ud800\u0041"', '1 2', 'NaN', '[', ']', '{"a":}', '"\u12"');
var
  LText: string;
begin
  for LText in cInvalid do
    try
      TAbbyJson.Parse(LText);
      Fail('Must be refused: ' + LText);
    except
      on E: EAbbyJson do
        CheckTrue(TextContains(E.Message, 'offset'), 'The message gives the offset: ' + E.Message);
    end;
end;

procedure TestJson.TestDepthLimit;
var
  LDeep: string;
begin
  LDeep := StringOfChar('[', 512) + StringOfChar(']', 512);
  CheckTrue(TAbbyJson.Parse(LDeep).IsArray, '512 levels are accepted');
  LDeep := StringOfChar('[', 513) + StringOfChar(']', 513);
  try
    TAbbyJson.Parse(LDeep);
    Fail('513 levels must be refused');
  except
    on E: EAbbyJson do
      CheckTrue(TextContains(E.Message, '512'), E.Message);
  end;
end;

procedure TestJson.TestWriteEscaping;
begin
  CheckEquals('"a\"b\\c\n\u0001\u001f/' + Utf8Text([$C3, $A9]) + '"',
    TAbbyJson.NewString('a"b\c'#10#1#31'/' + Utf8Text([$C3, $A9])).ToJson,
    'Only quote, backslash and control characters are escaped');
  CheckEquals('"\b\f\r\t"', TAbbyJson.NewString(#8#12#13#9).ToJson);
end;

procedure TestJson.TestRoundTrip;
const
  cText = '{"b":[1,true,null,"x",{}],"a":{"c":-0.5e+10,"d":[]},"e":""}';
begin
  CheckEquals(cText, TAbbyJson.Parse(cText).ToJson, 'Compact, members in their order');
  CheckEquals(cText, TAbbyJson.Parse(
    ' { "b" : [ 1 , true , null , "x" , { } ] ,'#13#10#9'"a":{"c":-0.5e+10,"d":[ ]},"e":""} ').ToJson);
end;

procedure TestJson.TestBuilders;
var
  LJson: IAbbyJson;
begin
  LJson := TAbbyJson.NewObject
    .PutString('a', 'x')
    .PutInt64('n', 42)
    .PutBoolean('t', True)
    .PutNull('z')
    .PutDecimal('quantity', TAbbyDecimal.FromString('001.50'))
    .PutDecimal('none', TAbbyDecimal.Null)
    .Put('list', TAbbyJson.NewArray.AddString('s').AddInt64(-1).Add(nil));
  // Abby takes numbers as JSON numbers: a decimal is written as one, normalized.
  CheckEquals('{"a":"x","n":42,"t":true,"z":null,"quantity":1.5,"none":null,"list":["s",-1,null]}',
    LJson.ToJson);
  LJson.PutString('a', 'y');
  CheckEquals('a', LJson.Name(0), 'Replacing a member keeps its place');
  CheckEquals('y', LJson.GetString('a'));
  CheckTrue(LJson.Remove('n'));
  CheckFalse(LJson.Remove('n'));
  CheckEquals(6, LJson.Count);
  CheckEquals('t', LJson.Name(1));
  CheckEquals('12.5', TAbbyJson.NewNumber('12.5').ToJson);
  try
    TAbbyJson.NewNumber('12,5');
    Fail('NewNumber must refuse what is not a JSON number');
  except
    on EAbbyJson do
      ;
  end;
end;

procedure TestJson.TestReaders;
var
  LJson: IAbbyJson;
  LStrings: TAbbyStringArray;
begin
  LJson := TAbbyJson.Parse('{"num":12.5,"int":"42","bad":"4.2","flag":"true","nil":null,'
    + '"price":"33.333334","qty":3,"scopes":["a","b",1],"big":3000000000}');
  CheckEquals('12.5', LJson.GetString('num'), 'A number read as a string gives its text');
  CheckEquals(Int64(42), LJson.GetInt64('int'), 'A string holding an integer');
  CheckTrue(LJson.GetBoolean('flag'), 'A string holding a boolean');
  CheckEquals('dflt', LJson.GetString('absent', 'dflt'));
  CheckEquals('dflt', LJson.GetString('nil', 'dflt'), 'Null gives the default');
  CheckEquals(Int64(7), LJson.GetInt64('nil', 7));
  CheckTrue(LJson.GetObject('nil') = nil);
  CheckTrue(LJson.GetArray('absent') = nil);
  CheckEquals('33.333334', LJson.GetDecimal('price').ToString);
  CheckEquals('3', LJson.GetDecimal('qty').ToString, 'A number read as a decimal');
  CheckTrue(LJson.GetDecimal('nil').IsNull);
  CheckTrue(LJson.GetDecimal('absent').IsNull);
  CheckEquals(Int64(3000000000), LJson.GetInt64('big'));
  LStrings := LJson.GetStrings('scopes');
  CheckEquals(3, Length(LStrings));
  CheckEquals('1', LStrings[2]);
  CheckEquals(0, Length(LJson.GetStrings('absent')));
  try
    LJson.GetInt64('bad');
    Fail('4.2 is not an integer');
  except
    on E: EAbbyJson do
      CheckTrue(TextContains(E.Message, '4.2'), E.Message);
  end;
  try
    LJson.GetInteger('big');
    Fail('3 000 000 000 does not fit an Integer');
  except
    on EAbbyJson do
      ;
  end;
end;

procedure TestJson.TestWrongKinds;
var
  LJson: IAbbyJson;
begin
  LJson := TAbbyJson.Parse('{"s":"x","a":[1],"o":{}}');
  try
    LJson.GetObject('s');
    Fail('A string is not an object');
  except
    on E: EAbbyJson do
      CheckTrue(TextContains(E.Message, '"s"'), E.Message);
  end;
  try
    LJson.GetArray('o');
    Fail('An object is not an array');
  except
    on EAbbyJson do
      ;
  end;
  try
    LJson.GetString('a');
    Fail('An array has no string value');
  except
    on EAbbyJson do
      ;
  end;
  try
    LJson.GetArray('a').Find('x');
    Fail('Find needs an object');
  except
    on EAbbyJson do
      ;
  end;
  try
    LJson.GetBoolean('s');
    Fail('"x" is not a boolean');
  except
    on EAbbyJson do
      ;
  end;
  try
    LJson.GetDecimal('s');
    Fail('"x" is not a decimal');
  except
    on EAbbyJson do
      ;
  end;
end;

procedure TestJson.TestDuplicateMember;
var
  LJson: IAbbyJson;
begin
  LJson := TAbbyJson.Parse('{"a":1,"b":2,"a":3}');
  CheckEquals(2, LJson.Count);
  CheckEquals(Int64(3), LJson.GetInt64('a'), 'The last value wins');
end;

procedure TestJson.TestByteOrderMark;
begin
  CheckTrue(TAbbyJson.ParseUtf8(BytesOf([$EF, $BB, $BF, Ord('{'), Ord('}')])).IsObject);
end;

procedure TestJson.TestNumberText;
const
  cValid: array[0..6] of string = ('0', '-0', '12', '-12.50', '1e5', '1E-5', '0.5e+3');
  cInvalid: array[0..7] of string = ('', '01', '+1', '1.', '.1', '1e', '0x10', '1 ');
var
  LText: string;
begin
  for LText in cValid do
    CheckTrue(TAbbyJson.IsNumberText(LText), 'Valid: ' + LText);
  for LText in cInvalid do
    CheckFalse(TAbbyJson.IsNumberText(LText), 'Invalid: "' + LText + '"');
end;

initialization
  RegisterAbbyTest('Json', TestJson);

end.
