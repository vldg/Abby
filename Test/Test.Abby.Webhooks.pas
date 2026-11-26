unit Test.Abby.Webhooks;

{
  Webhook deliveries: the envelope, and the Standard Webhooks signature
  that Abby.Webhooks checks (not confirmed against Abby yet). The vector
  of TestStandardWebhooksVector is the example of the Standard Webhooks
  specification. Also the base64 helpers of Abby.Types, which the
  secrets need.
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
  Abby.Types, Abby.Json, Abby.Http, Abby.Webhooks;

type
  TestBase64 = class(TTestCase)
  published
    procedure TestEncode;
    procedure TestDecode;
    procedure TestRefused;
  end;

  TestWebhooks = class(TTestCase)
  published
    procedure TestStandardWebhooksVector;
    procedure TestAbbySecret;
    procedure TestWrongBodyOrSecret;
    procedure TestTolerance;
    procedure TestSeveralSignatures;
    procedure TestBadSecretNotShown;
    procedure TestVerifyRequest;
    procedure TestParseObject;
    procedure TestParseDeletion;
    procedure TestParseRefused;
  end;

implementation

uses
  Abby.Http.Simulated, Abby.Models.Opportunities, Abby.Models.Tasks, Abby.Models.Webhooks,
  Test.Abby.Support;

const
  // The example of https://www.standardwebhooks.com (the specification's README).
  cVectorSecret = 'whsec_MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw';
  cVectorId = 'msg_p5jXN8AQM9LWM0D4loKWxJek';
  cVectorTimestamp = 1614265330;
  cVectorBody = '{"test": 2432232314}';
  cVectorSignature = 'v1,g0hM9SsE+OTPJTGt/tmIKtSyZlE3uFJELVlNIOLJ1OE=';

{ TestBase64 }

procedure TestBase64.TestEncode;
begin
  // RFC 4648, section 10.
  CheckEquals('', AbbyBase64Encode(nil));
  CheckEquals('Zg==', AbbyBase64Encode(AbbyUtf8Encode('f')));
  CheckEquals('Zm8=', AbbyBase64Encode(AbbyUtf8Encode('fo')));
  CheckEquals('Zm9v', AbbyBase64Encode(AbbyUtf8Encode('foo')));
  CheckEquals('Zm9vYg==', AbbyBase64Encode(AbbyUtf8Encode('foob')));
  CheckEquals('Zm9vYmE=', AbbyBase64Encode(AbbyUtf8Encode('fooba')));
  CheckEquals('Zm9vYmFy', AbbyBase64Encode(AbbyUtf8Encode('foobar')));
  CheckEquals('+/8=', AbbyBase64Encode(BytesOf([$FB, $FF])));
  CheckEquals('-_8', AbbyBase64UrlEncode(BytesOf([$FB, $FF])), 'URL alphabet, no padding');
end;

procedure TestBase64.TestDecode;
begin
  CheckEquals('foobar', AbbyUtf8Decode(AbbyBase64Decode('Zm9vYmFy')));
  CheckEquals('foob', AbbyUtf8Decode(AbbyBase64Decode('Zm9vYg==')));
  CheckEquals('foob', AbbyUtf8Decode(AbbyBase64Decode('Zm9vYg')), 'Padding is optional');
  CheckEquals(2, Length(AbbyBase64Decode('-_8')));
  CheckEquals($FB, AbbyBase64Decode('+/8=')[0]);
  CheckEquals($FF, AbbyBase64Decode('-_8')[1], 'Either alphabet');
  CheckEquals(0, Length(AbbyBase64Decode('')));
end;

procedure TestBase64.TestRefused;
var
  LBytes: TBytes;
begin
  CheckFalse(AbbyTryBase64Decode('Zm9v!', LBytes), 'Another character');
  CheckFalse(AbbyTryBase64Decode('Z', LBytes), 'A length no encoding gives');
  CheckFalse(AbbyTryBase64Decode('Zg===', LBytes), 'Three pads');
  CheckFalse(AbbyTryBase64Decode('Zm9vYg=', LBytes), 'Padding that does not complete a group');
  CheckFalse(AbbyTryBase64Decode('Zm 9v', LBytes), 'No whitespace');
  try
    AbbyBase64Decode('*');
    Fail('Not base64');
  except
    on EAbby do
      ;
  end;
end;

{ TestWebhooks }

procedure TestWebhooks.TestStandardWebhooksVector;
var
  LBody: TBytes;
begin
  LBody := AbbyUtf8Encode(cVectorBody);
  CheckEquals(cVectorSignature, TAbbyWebhooks.Sign(LBody, cVectorId, cVectorTimestamp, cVectorSecret));
  TAbbyWebhooks.Verify(LBody, cVectorId, IntToStr(cVectorTimestamp), cVectorSignature, cVectorSecret,
    cVectorTimestamp);
  TAbbyWebhooks.Verify(cVectorBody, cVectorId, IntToStr(cVectorTimestamp), cVectorSignature, cVectorSecret,
    cVectorTimestamp + 10);
end;

procedure TestWebhooks.TestAbbySecret;
var
  LKey, LBody: TBytes;
  LSecret, LStandard, LSignature: string;
  I: Integer;
begin
  // whsec_ and 32 bytes in base64url, as Abby writes them.
  LKey := nil;
  SetLength(LKey, 32);
  for I := 0 to 31 do
    LKey[I] := 255 - I * 3;
  LSecret := 'whsec_' + AbbyBase64UrlEncode(LKey);
  CheckEquals(6 + 43, Length(LSecret));
  CheckTrue((Pos('+', LSecret) = 0) and (Pos('/', LSecret) = 0) and (Pos('=', LSecret) = 0), LSecret);
  LBody := AbbyUtf8Encode('{"type":"invoice.paid","data":{"id":"inv-1"}}');
  LSignature := TAbbyWebhooks.Sign(LBody, 'msg_1', 1767225600, LSecret);
  TAbbyWebhooks.Verify(LBody, 'msg_1', '1767225600', LSignature, LSecret, 1767225600);
  LStandard := 'whsec_' + AbbyBase64Encode(LKey);
  CheckEquals(LSignature, TAbbyWebhooks.Sign(LBody, 'msg_1', 1767225600, LStandard),
    'The same key in either alphabet');
end;

procedure TestWebhooks.TestWrongBodyOrSecret;
var
  LTime: string;
begin
  LTime := IntToStr(cVectorTimestamp);
  CheckFalse(TAbbyWebhooks.IsValid(AbbyUtf8Encode('{"test": 2432232315}'), cVectorId, LTime,
    cVectorSignature, cVectorSecret, cVectorTimestamp), 'Another body');
  CheckFalse(TAbbyWebhooks.IsValid(AbbyUtf8Encode(cVectorBody), 'msg_other', LTime,
    cVectorSignature, cVectorSecret, cVectorTimestamp), 'Another id');
  CheckFalse(TAbbyWebhooks.IsValid(AbbyUtf8Encode(cVectorBody), cVectorId, LTime,
    cVectorSignature, 'whsec_' + AbbyBase64Encode(BytesOf([1, 2, 3])), cVectorTimestamp), 'Another secret');
  CheckFalse(TAbbyWebhooks.IsValid(AbbyUtf8Encode(cVectorBody), cVectorId, LTime,
    'v1,' + Copy(cVectorSignature, 5, MaxInt), cVectorSecret, cVectorTimestamp), 'A damaged signature');
end;

procedure TestWebhooks.TestTolerance;
var
  LBody: TBytes;
  LTime: string;
begin
  LBody := AbbyUtf8Encode(cVectorBody);
  LTime := IntToStr(cVectorTimestamp);
  CheckTrue(TAbbyWebhooks.IsValid(LBody, cVectorId, LTime, cVectorSignature, cVectorSecret,
    cVectorTimestamp + cAbbyWebhookToleranceSeconds));
  CheckTrue(TAbbyWebhooks.IsValid(LBody, cVectorId, LTime, cVectorSignature, cVectorSecret,
    cVectorTimestamp - cAbbyWebhookToleranceSeconds));
  CheckFalse(TAbbyWebhooks.IsValid(LBody, cVectorId, LTime, cVectorSignature, cVectorSecret,
    cVectorTimestamp + cAbbyWebhookToleranceSeconds + 1), 'A replay');
  CheckFalse(TAbbyWebhooks.IsValid(LBody, cVectorId, LTime, cVectorSignature, cVectorSecret,
    cVectorTimestamp - cAbbyWebhookToleranceSeconds - 1), 'From the future');
  CheckFalse(TAbbyWebhooks.IsValid(LBody, cVectorId, 'soon', cVectorSignature, cVectorSecret,
    cVectorTimestamp), 'Not a number');
end;

procedure TestWebhooks.TestSeveralSignatures;
var
  LBody: TBytes;
  LTime: string;
begin
  LBody := AbbyUtf8Encode(cVectorBody);
  LTime := IntToStr(cVectorTimestamp);
  CheckTrue(TAbbyWebhooks.IsValid(LBody, cVectorId, LTime, 'v1,AAAA ' + cVectorSignature, cVectorSecret,
    cVectorTimestamp), 'Any v1 entry may match, as during a secret rotation');
  CheckTrue(TAbbyWebhooks.IsValid(LBody, cVectorId, LTime, 'v1,AAAA, ' + cVectorSignature, cVectorSecret,
    cVectorTimestamp), 'A header sent twice, joined by a comma');
  CheckFalse(TAbbyWebhooks.IsValid(LBody, cVectorId, LTime, 'v2,' + Copy(cVectorSignature, 4, MaxInt),
    cVectorSecret, cVectorTimestamp), 'Only v1 is checked');
  CheckFalse(TAbbyWebhooks.IsValid(LBody, cVectorId, LTime, '', cVectorSecret, cVectorTimestamp));
end;

procedure TestWebhooks.TestBadSecretNotShown;
begin
  try
    TAbbyWebhooks.Verify(cVectorBody, cVectorId, IntToStr(cVectorTimestamp), cVectorSignature,
      'MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw', cVectorTimestamp);
    Fail('A secret without its prefix');
  except
    on E: EAbbyWebhookSignature do
      CheckFalse(TextContains(E.Message, 'MfKQ9r8G'), 'The secret stays out of the message');
  end;
  try
    TAbbyWebhooks.Sign(nil, 'msg', 1, 'whsec_***');
    Fail('Not base64');
  except
    on E: EAbbyWebhookSignature do
      CheckFalse(TextContains(E.Message, '***'), E.Message);
  end;
end;

procedure TestWebhooks.TestVerifyRequest;
var
  LBody: TBytes;
  LHeaders: TAbbyHttpHeaderArray;
  LClock: TFakeClock;
  LKeep: IAbbyClock;
begin
  LBody := AbbyUtf8Encode(cVectorBody);
  LHeaders := AbbyHeaders(['Webhook-Id', cVectorId, 'WEBHOOK-TIMESTAMP', IntToStr(cVectorTimestamp),
    'webhook-signature', cVectorSignature, 'Content-Type', 'application/json']);
  LClock := TFakeClock.Create;
  LKeep := LClock;
  LClock.Advance((Int64(cVectorTimestamp) + 60) * 1000 - LClock.UnixTimeMs);
  TAbbyWebhooks.VerifyRequest(LBody, LHeaders, cVectorSecret, LKeep);
  LHeaders := AbbyHeaders(['webhook-timestamp', IntToStr(cVectorTimestamp), 'webhook-signature',
    cVectorSignature]);
  try
    TAbbyWebhooks.VerifyRequest(LBody, LHeaders, cVectorSecret, LKeep);
    Fail('No webhook-id');
  except
    on E: EAbbyWebhookSignature do
      CheckTrue(TextContains(E.Message, 'webhook-id'), E.Message);
  end;
end;

procedure TestWebhooks.TestParseObject;
var
  LEvent: TAbbyWebhookEvent;
  LOpportunity: TAbbyOpportunity;
begin
  LEvent := TAbbyWebhooks.ParseEvent('{"type":"opportunity.created","data":{"id":"op-1",'
    + '"createdAt":1700000000,"name":"Website","amount":150000,"rank":1}}');
  CheckEquals(cAbbyWebhookEventOpportunityCreated, LEvent.&Type);
  CheckEquals('op-1', LEvent.ResourceId);
  CheckFalse(LEvent.IsDeletion);
  LOpportunity := LEvent.Opportunity;
  CheckEquals('Website', LOpportunity.Name);
  CheckEquals(Int64(150000), LOpportunity.Amount);
  CheckEquals('Plan', TAbbyWebhooks.ParseEvent(AbbyUtf8Encode('{"type":"task.updated","data":{"id":"t-1",'
    + '"name":"Plan"}}')).Task.Name, 'From the raw bytes');
  LEvent := TAbbyWebhooks.ParseEvent('{"type":"webhook.test"}');
  CheckEquals(cAbbyWebhookEventTest, LEvent.&Type);
  CheckFalse(Assigned(LEvent.Data));
  CheckEquals('', LEvent.ResourceId);
end;

procedure TestWebhooks.TestParseDeletion;
var
  LEvent: TAbbyWebhookEvent;
begin
  LEvent := TAbbyWebhooks.ParseEvent('{"type":"task.deleted","data":"t-9"}');
  CheckTrue(LEvent.IsDeletion);
  CheckEquals('t-9', LEvent.ResourceId, 'The data is the ID');
  try
    LEvent.Task;
    Fail('A deletion carries no task');
  except
    on EAbbyJson do
      ;
  end;
end;

procedure TestWebhooks.TestParseRefused;
begin
  try
    TAbbyWebhooks.ParseEvent('[1]');
    Fail('Not an object');
  except
    on EAbbyJson do
      ;
  end;
  try
    TAbbyWebhooks.ParseEvent('{"data":{}}');
    Fail('No type');
  except
    on E: EAbbyJson do
      CheckTrue(TextContains(E.Message, 'type'), E.Message);
  end;
end;

initialization
  RegisterAbbyTest('Webhooks', TestBase64);
  RegisterAbbyTest('Webhooks', TestWebhooks);

end.
