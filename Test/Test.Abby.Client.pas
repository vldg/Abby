unit Test.Abby.Client;

{
  The request pipeline of TAbbyClient, on the simulated transport with a
  fake clock: headers, error decoding, retries, the optional throttle,
  rewinding, logging, the API-host rule for credentials, and the rule that
  no secret reaches a message.

  The error bodies follow the shapes the Abby docs describe (Concepts >
  Errors): statusCode, timestamp and path, with message, type, data, and
  errors[] for a validation failure.
}

{$I Abby.inc}

interface

uses
  SysUtils, Classes,
  {$IFDEF FPC}
  fpcunit, testregistry,
  {$ELSE}
  TestFramework,
  {$ENDIF}
  Abby.Types, Abby.Json, Abby.Http, Abby.Http.Simulated, Abby.Auth,
  Abby.Client, Test.Abby.Support;

type
  /// <summary>An authentication whose Refresh succeeds a given number of times.</summary>
  TRefreshingAuth = class(TInterfacedObject, IAbbyAuth)
  private
    FRefreshes: Integer;
    FGeneration: Integer;
    FRefreshCalls: Integer;
  public
    constructor Create(ARefreshes: Integer);
    procedure Authorize(var ARequest: TAbbyHttpRequest);
    function Refresh: Boolean;
    property RefreshCalls: Integer read FRefreshCalls;
  end;

  TestClient = class(TTestCase)
  private
    FSimulated: TAbbySimulatedTransport;
    FTransport: IAbbyHttpTransport;
    FFakeClock: TFakeClock;
    FClock: IAbbyClock;
    FClient: TAbbyClient;
    FLog: TStringList;
    FKeyAsked: Integer;
    procedure CollectLog(Sender: TObject; const ALine: string);
    procedure GiveKey(Sender: TObject; var AApiKey: string);
    function Url(const APath: string): string;
    function CatchApi(const AMethod, APath: string; const ABody: IAbbyJson = nil): EAbbyApi;
    procedure CheckNoSecret(const AText: string);
    function ErrorBody(AStatus: Integer; const APath, AMembers: string): string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestDefaultHeaders;
    procedure TestUrlFor;
    procedure TestApiHost;
    procedure TestJsonBody;
    procedure TestNoBodyNoContentType;
    procedure TestEmptyBody;
    procedure TestUnauthorizedShape;
    procedure TestValidationShape;
    procedure TestManyValidationErrors;
    procedure TestPaymentRequiredShape;
    procedure TestInsufficientScope;
    procedure TestBusinessErrorShape;
    procedure TestErrorKinds;
    procedure TestPlainTextError;
    procedure TestUnreadableSuccess;
    procedure Test429RetryAfter;
    procedure Test429Exhausted;
    procedure Test429WaitTooLong;
    procedure Test429Backoff;
    procedure Test429RetriesPostAndPatch;
    procedure Test503RetryAfterInBody;
    procedure TestServerErrorRetriedWhenIdempotent;
    procedure TestServerErrorNotRetriedForPostOrPatch;
    procedure Test503ReportsTheWait;
    procedure TestThrottleOffByDefault;
    procedure TestClientWindow;
    procedure TestTransportFailure;
    procedure TestBodyRewoundBeforeRetry;
    procedure TestLogLines;
    procedure TestNoKeyNothingSent;
    procedure TestKeyAskedAtEachAttempt;
    procedure TestRefreshOnceAfter401;
    procedure TestNoCredentialsForOtherHosts;
    procedure TestNoSecretInMessages;
  end;

implementation

const
  cApiKey = 'suk_test_0123456789abcdef';

{ TRefreshingAuth }

constructor TRefreshingAuth.Create(ARefreshes: Integer);
begin
  inherited Create;
  FRefreshes := ARefreshes;
end;

procedure TRefreshingAuth.Authorize(var ARequest: TAbbyHttpRequest);
begin
  ARequest.SetHeader('Authorization', 'Bearer generation-' + IntToStr(FGeneration));
end;

function TRefreshingAuth.Refresh: Boolean;
begin
  Inc(FRefreshCalls);
  Result := FRefreshes > 0;
  if Result then
  begin
    Dec(FRefreshes);
    Inc(FGeneration);
  end;
end;

{ TestClient }

procedure TestClient.SetUp;
begin
  inherited;
  FSimulated := TAbbySimulatedTransport.Create;
  FTransport := FSimulated;
  FFakeClock := TFakeClock.Create;
  FClock := FFakeClock;
  FLog := TStringList.Create;
  FClient := TAbbyClient.Create(TAbbyApiKeyAuth.Create(cApiKey), FTransport);
  FClient.Clock := FClock;
  FClient.OnLog := CollectLog;
end;

procedure TestClient.TearDown;
begin
  FClient.Free;
  FLog.Free;
  FClock := nil;
  FTransport := nil;
  inherited;
end;

procedure TestClient.CollectLog(Sender: TObject; const ALine: string);
begin
  FLog.Add(ALine);
end;

procedure TestClient.GiveKey(Sender: TObject; var AApiKey: string);
begin
  Inc(FKeyAsked);
  AApiKey := cApiKey;
end;

function TestClient.Url(const APath: string): string;
begin
  Result := cAbbyBaseURL + APath;
end;

function TestClient.ErrorBody(AStatus: Integer; const APath, AMembers: string): string;
begin
  Result := Format('{"statusCode":%d,"timestamp":"2026-11-26T10:00:00.000Z","path":"%s"',
    [AStatus, APath]);
  if AMembers <> '' then
    Result := Result + ',' + AMembers;
  Result := Result + '}';
end;

function TestClient.CatchApi(const AMethod, APath: string; const ABody: IAbbyJson): EAbbyApi;
begin
  Result := nil;
  try
    FClient.SendJson(AMethod, APath, '', ABody);
  except
    on E: EAbbyApi do
    begin
      // Keep the exception alive past the handler; the caller frees it.
      Result := EAbbyApi(AcquireExceptionObject);
      Exit;
    end;
  end;
  Fail(AMethod + ' ' + APath + ' should have raised EAbbyApi');
end;

procedure TestClient.CheckNoSecret(const AText: string);
begin
  CheckFalse(TextContains(AText, cApiKey), 'The API key must never appear: ' + AText);
end;

procedure TestClient.TestDefaultHeaders;
var
  LReceived: TAbbyReceivedRequest;
begin
  FSimulated.Plan('GET', Url('/v2/company/me'), 200, '{}');
  FClient.Get('/v2/company/me');
  LReceived := FSimulated.Received[0];
  CheckEquals('Bearer ' + cApiKey, LReceived.Header('Authorization'));
  CheckEquals('application/json', LReceived.Header('Accept'));
  CheckEquals(cAbbyUserAgent, LReceived.Header('User-Agent'));
  CheckEquals('', LReceived.Header('Content-Type'), 'No body, no Content-Type');
  CheckEquals(30000, LReceived.TimeoutMs, 'The default deadline');
  CheckEquals(0, Length(LReceived.Body));
end;

procedure TestClient.TestUrlFor;
begin
  CheckEquals('https://api.abby.fr', cAbbyBaseURL);
  CheckEquals(cAbbyBaseURL + '/v2/company/me', FClient.UrlFor('/v2/company/me'));
  CheckEquals(cAbbyBaseURL + '/contacts', FClient.UrlFor('contacts'));
  CheckEquals(cAbbyBaseURL + '/contacts?page=1&limit=5', FClient.UrlFor('/contacts', 'page=1&limit=5'));
  FClient.BaseURL := 'https://api.test//';
  CheckEquals('https://api.test/v2/company/me', FClient.UrlFor('/v2/company/me'), 'Trailing slashes dropped');
end;

procedure TestClient.TestApiHost;
begin
  CheckTrue(FClient.IsApiUrl('https://api.abby.fr/v2/company/me'));
  CheckTrue(FClient.IsApiUrl('https://API.ABBY.FR/contacts?page=1'), 'The host ignores case');
  CheckTrue(FClient.IsApiUrl('https://api.abby.fr'));
  CheckFalse(FClient.IsApiUrl('https://api.abby.fr.example.test/v2/company/me'),
    'A longer host is another host');
  CheckFalse(FClient.IsApiUrl('https://api.abby.frx/v2'));
  CheckFalse(FClient.IsApiUrl('http://api.abby.fr/v2/company/me'), 'Plain HTTP is not the API');
  CheckFalse(FClient.IsApiUrl('https://abby-uploads.s3.eu-west-3.amazonaws.com/logo.png'));
end;

procedure TestClient.TestJsonBody;
var
  LBody, LAnswer: IAbbyJson;
begin
  LBody := TAbbyJson.NewObject.PutString('designation', 'Consulting')
    .PutDecimal('quantity', TAbbyDecimal.FromString('1.50'))
    .PutInt64('unitPrice', 50000);
  FSimulated.Plan('POST', Url('/v2/catalog/product'), 201, '{"id":"p-1"}');
  LAnswer := FClient.SendJson('post', '/v2/catalog/product', '', LBody);
  CheckEquals('p-1', LAnswer.GetString('id'));
  CheckEquals('POST', FSimulated.Received[0].Method, 'Method upper-cased');
  CheckEquals('application/json', FSimulated.Received[0].Header('Content-Type'));
  CheckEquals('{"designation":"Consulting","quantity":1.5,"unitPrice":50000}',
    FSimulated.Received[0].BodyText, 'Numbers go as JSON numbers');
end;

procedure TestClient.TestNoBodyNoContentType;
var
  LReceived: TAbbyReceivedRequest;
begin
  // The docs ask routes without a body (finalize, sign, archive...) to be
  // called without a Content-Type.
  FSimulated.Plan('PATCH', Url('/v2/billing/b-1/finalize'), 200, '{"id":"b-1"}');
  FClient.SendJson('PATCH', '/v2/billing/b-1/finalize');
  LReceived := FSimulated.Received[0];
  CheckEquals('', LReceived.Header('Content-Type'));
  CheckEquals(0, Length(LReceived.Body));
end;

procedure TestClient.TestEmptyBody;
begin
  FSimulated.Plan('DELETE', Url('/v2/billing/b-7'), 204);
  CheckTrue(FClient.SendJson('DELETE', '/v2/billing/b-7') = nil, '204: no document');
end;

procedure TestClient.TestUnauthorizedShape;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('GET', Url('/v2/company/me'), 401,
    ErrorBody(401, '/v2/company/me', '"message":"Unauthorized"'));
  E := CatchApi('GET', '/v2/company/me');
  try
    CheckTrue(E.Kind = aekAuthentication);
    CheckEquals(401, E.Status);
    CheckEquals('Unauthorized', E.ApiMessage);
    CheckEquals('Unauthorized', E.Code, 'A one-word message reads as a code too');
    CheckEquals('2026-11-26T10:00:00.000Z', E.Timestamp);
    CheckEquals('GET', E.Method);
    CheckEquals('/v2/company/me', E.Path);
    CheckEquals('GET /v2/company/me failed: HTTP 401: Unauthorized', E.Message);
  finally
    E.Free;
  end;
end;

procedure TestClient.TestValidationShape;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('POST', Url('/contact'), 400, ErrorBody(400, '/contact',
    '"message":"Validation failed","errors":['
    + '{"property":"emails","value":["not-an-email"],"constraints":'
    + '{"isEmail":"each value in emails must be an email"}},'
    + '{"property":"nickname","value":"Bob","constraints":'
    + '{"whitelistValidation":"property nickname should not exist"}}]'));
  E := CatchApi('POST', '/contact', TAbbyJson.NewObject);
  try
    CheckTrue(E.Kind = aekValidation);
    CheckEquals('Validation failed', E.ApiMessage);
    CheckEquals('', E.Code, 'A sentence is not a code');
    CheckEquals(2, Length(E.ValidationErrors));
    CheckEquals('emails', E.ValidationErrors[0].Prop);
    CheckEquals('["not-an-email"]', E.ValidationErrors[0].Value);
    CheckEquals('isEmail', E.ValidationErrors[0].Rules[0]);
    CheckEquals('each value in emails must be an email', E.ValidationErrors[0].Messages[0]);
    CheckEquals('whitelistValidation', E.ValidationErrors[1].Rules[0],
      'The server refuses any property its schema lacks');
    CheckEquals('POST /contact failed: HTTP 400: Validation failed (emails: each value in emails '
      + 'must be an email; nickname: property nickname should not exist)', E.Message);
    CheckFalse(TextContains(E.Message, 'not-an-email'), 'Rejected values stay out of the message');
  finally
    E.Free;
  end;
end;

procedure TestClient.TestManyValidationErrors;
var
  E: EAbbyApi;
  LErrors: string;
  I: Integer;
begin
  LErrors := '';
  for I := 1 to 5 do
  begin
    if I > 1 then
      LErrors := LErrors + ',';
    LErrors := LErrors + Format('{"property":"p%d","constraints":{"isDefined":"p%d is required"}}', [I, I]);
  end;
  FSimulated.Plan('POST', Url('/contact'), 400, ErrorBody(400, '/contact',
    '"message":"Validation failed","errors":[' + LErrors + ']'));
  E := CatchApi('POST', '/contact', TAbbyJson.NewObject);
  try
    CheckEquals(5, Length(E.ValidationErrors));
    CheckEquals('', E.ValidationErrors[0].Value, 'No value member, no value');
    CheckTrue(TextContains(E.Message, 'p3: p3 is required; and 2 more'), E.Message);
    CheckFalse(TextContains(E.Message, 'p4'), 'Three entries at most in the message');
  finally
    E.Free;
  end;
end;

procedure TestClient.TestPaymentRequiredShape;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('GET', Url('/v2/company/me'), 402, ErrorBody(402, '/v2/company/me',
    '"data":{"code":"PLAN_UPGRADE_REQUIRED","message":"Votre abonnement ne permet pas l''API",'
    + '"agentMessage":"The plan of this company does not include API access",'
    + '"upgradeUrl":"https://app.abby.fr/settings/plans"}'));
  E := CatchApi('GET', '/v2/company/me');
  try
    CheckTrue(E.Kind = aekPayment);
    CheckEquals('PLAN_UPGRADE_REQUIRED', E.Code);
    CheckEquals('Votre abonnement ne permet pas l''API', E.ApiMessage, 'The French message');
    CheckEquals('The plan of this company does not include API access', E.AgentMessage);
    CheckEquals('https://app.abby.fr/settings/plans', E.UpgradeUrl);
    CheckTrue(TextContains(E.Data, '"upgradeUrl"'), 'Data keeps the whole data member');
    CheckEquals('GET /v2/company/me failed: HTTP 402 PLAN_UPGRADE_REQUIRED: '
      + 'The plan of this company does not include API access', E.Message,
      'The English explanation goes in the message');
  finally
    E.Free;
  end;
end;

procedure TestClient.TestInsufficientScope;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('POST', Url('/v2/catalog/product'), 403,
    ErrorBody(403, '/v2/catalog/product', '"message":"insufficient_scope"'));
  E := CatchApi('POST', '/v2/catalog/product', TAbbyJson.NewObject);
  try
    CheckTrue(E.Kind = aekPermission);
    CheckEquals('insufficient_scope', E.Code);
    CheckEquals('POST /v2/catalog/product failed: HTTP 403: insufficient_scope', E.Message,
      'The code is not repeated');
  finally
    E.Free;
  end;
end;

procedure TestClient.TestBusinessErrorShape;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('POST', Url('/v2/billing/b-1/send-by-email'), 400,
    ErrorBody(400, '/v2/billing/b-1/send-by-email',
    '"type":"rsc_error","message":"Too many emails for this document",'
    + '"data":{"code":"billing.email.too_many","limit":15}'));
  E := CatchApi('POST', '/v2/billing/b-1/send-by-email', TAbbyJson.NewObject);
  try
    CheckTrue(E.Kind = aekValidation);
    CheckEquals('rsc_error', E.ErrorType);
    CheckEquals('billing.email.too_many', E.Code);
    CheckEquals('Too many emails for this document', E.ApiMessage);
    CheckEquals('{"code":"billing.email.too_many","limit":15}', E.Data);
  finally
    E.Free;
  end;
end;

procedure TestClient.TestErrorKinds;
begin
  CheckTrue(AbbyErrorKindOfStatus(400) = aekValidation);
  CheckTrue(AbbyErrorKindOfStatus(422) = aekValidation);
  CheckTrue(AbbyErrorKindOfStatus(401) = aekAuthentication);
  CheckTrue(AbbyErrorKindOfStatus(402) = aekPayment);
  CheckTrue(AbbyErrorKindOfStatus(403) = aekPermission);
  CheckTrue(AbbyErrorKindOfStatus(404) = aekNotFound);
  CheckTrue(AbbyErrorKindOfStatus(409) = aekConflict);
  CheckTrue(AbbyErrorKindOfStatus(410) = aekGone);
  CheckTrue(AbbyErrorKindOfStatus(429) = aekRateLimited);
  CheckTrue(AbbyErrorKindOfStatus(502) = aekServer);
  CheckTrue(AbbyErrorKindOfStatus(504) = aekServer);
  CheckTrue(AbbyErrorKindOfStatus(418) = aekUnexpected);
end;

procedure TestClient.TestPlainTextError;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('GET', Url('/contact/9'), 404, 'Not Found');
  E := CatchApi('GET', '/contact/9');
  try
    CheckTrue(E.Kind = aekNotFound);
    CheckEquals('Not Found', E.ApiMessage);
  finally
    E.Free;
  end;
end;

procedure TestClient.TestUnreadableSuccess;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('GET', Url('/v2/company/me'), 200, '<html>maintenance</html>');
  E := CatchApi('GET', '/v2/company/me');
  try
    CheckTrue(E.Kind = aekUnexpected);
    CheckEquals(200, E.Status);
    CheckTrue(TextContains(E.Message, 'unreadable'), E.Message);
  finally
    E.Free;
  end;
end;

procedure TestClient.Test429RetryAfter;
begin
  FSimulated.Plan('GET', Url('/contacts'), 429, ErrorBody(429, '/contacts', ''),
    AbbyHeaders(['Retry-After', '2']));
  FSimulated.Plan('GET', Url('/contacts'), 200, '{}');
  FClient.Get('/contacts');
  CheckEquals(2, Length(FSimulated.Received));
  CheckEquals('2000', SleepsText(FFakeClock.Sleeps));
end;

procedure TestClient.Test429Exhausted;
var
  I: Integer;
  E: EAbbyApi;
begin
  for I := 1 to 4 do
    FSimulated.Plan('GET', Url('/contacts'), 429, '', AbbyHeaders(['retry-after', '1']));
  E := CatchApi('GET', '/contacts');
  try
    CheckTrue(E.Kind = aekRateLimited);
    CheckEquals(1000, E.RetryAfterMs);
  finally
    E.Free;
  end;
  CheckEquals(4, Length(FSimulated.Received), 'One attempt and MaxRetries (3) retries');
  CheckEquals('1000,1000,1000', SleepsText(FFakeClock.Sleeps));
end;

procedure TestClient.Test429WaitTooLong;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('GET', Url('/contacts'), 429, '', AbbyHeaders(['retry-after', '60']));
  E := CatchApi('GET', '/contacts');
  try
    CheckTrue(E.Kind = aekRateLimited);
    CheckEquals(60000, E.RetryAfterMs, 'The caller learns how long to wait');
  finally
    E.Free;
  end;
  CheckEquals(1, Length(FSimulated.Received));
  CheckEquals('', SleepsText(FFakeClock.Sleeps), 'Beyond MaxWaitMs, no wait at all');
end;

procedure TestClient.Test429Backoff;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('GET', Url('/contacts'), 429);
  FSimulated.Plan('GET', Url('/contacts'), 429);
  FSimulated.Plan('GET', Url('/contacts'), 200, '{}');
  FClient.Get('/contacts');
  CheckEquals('1000,2000', SleepsText(FFakeClock.Sleeps), 'Without a hint: 1, 2, 4 s');

  FClient.MaxRetries := 0;
  FSimulated.Plan('GET', Url('/contacts'), 429);
  E := CatchApi('GET', '/contacts');
  try
    CheckEquals(0, E.RetryAfterMs, 'The server named no wait');
  finally
    E.Free;
  end;
end;

procedure TestClient.Test429RetriesPostAndPatch;
begin
  FSimulated.Plan('POST', Url('/contact'), 429, '', AbbyHeaders(['retry-after', '1']));
  FSimulated.Plan('POST', Url('/contact'), 201, '{"id":"c-1"}');
  FClient.SendJson('POST', '/contact', '', TAbbyJson.NewObject);
  FSimulated.Plan('PATCH', Url('/v2/billing/b-1/finalize'), 429, '', AbbyHeaders(['retry-after', '1']));
  FSimulated.Plan('PATCH', Url('/v2/billing/b-1/finalize'), 200, '{}');
  FClient.SendJson('PATCH', '/v2/billing/b-1/finalize');
  CheckEquals(4, Length(FSimulated.Received), 'A 429 was refused before anything happened');
end;

procedure TestClient.Test503RetryAfterInBody;
begin
  FSimulated.Plan('GET', Url('/v2/billings'), 503,
    ErrorBody(503, '/v2/billings', '"message":"Service unavailable","retryAfterSeconds":3'));
  FSimulated.Plan('GET', Url('/v2/billings'), 200, '{}');
  FClient.Get('/v2/billings');
  CheckEquals('3000', SleepsText(FFakeClock.Sleeps), 'The body gives the wait');

  FSimulated.Plan('GET', Url('/v2/billings'), 503, '{"retryAfterSeconds":5}',
    AbbyHeaders(['Retry-After', '2']));
  FSimulated.Plan('GET', Url('/v2/billings'), 200, '{}');
  FClient.Get('/v2/billings');
  CheckEquals('3000,2000', SleepsText(FFakeClock.Sleeps), 'The header wins over the body');
end;

procedure TestClient.TestServerErrorRetriedWhenIdempotent;
const
  cMethods: array[0..2] of string = ('GET', 'PUT', 'DELETE');
  cStatuses: array[0..3] of Integer = (500, 502, 503, 504);
var
  LMethod: string;
  LStatus: Integer;
begin
  for LMethod in cMethods do
    for LStatus in cStatuses do
    begin
      FSimulated.Plan(LMethod, Url('/contact/c-1'), LStatus);
      FSimulated.Plan(LMethod, Url('/contact/c-1'), 200, '{}');
      FClient.SendJson(LMethod, '/contact/c-1');
    end;
  CheckEquals(24, Length(FSimulated.Received));
  CheckEquals(0, FSimulated.Remaining);
end;

procedure TestClient.TestServerErrorNotRetriedForPostOrPatch;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('POST', Url('/v2/billing/invoice/c-1'), 500,
    ErrorBody(500, '/v2/billing/invoice/c-1', '"type":"api_error","message":"Internal server error"'));
  E := CatchApi('POST', '/v2/billing/invoice/c-1');
  try
    CheckTrue(E.Kind = aekServer);
    CheckEquals('api_error', E.ErrorType);
  finally
    E.Free;
  end;
  FSimulated.Plan('PATCH', Url('/v2/billing/b-1/finalize'), 502);
  E := CatchApi('PATCH', '/v2/billing/b-1/finalize');
  E.Free;
  CheckEquals(2, Length(FSimulated.Received),
    'Neither a POST nor a PATCH is resent after a server error');
  CheckEquals('', SleepsText(FFakeClock.Sleeps));
end;

procedure TestClient.Test503ReportsTheWait;
var
  E: EAbbyApi;
begin
  FSimulated.Plan('POST', Url('/contact'), 503, '', AbbyHeaders(['Retry-After', '30']));
  E := CatchApi('POST', '/contact', TAbbyJson.NewObject);
  try
    CheckTrue(E.Kind = aekServer);
    CheckEquals(30000, E.RetryAfterMs, 'Not retried, but the wait is known');
  finally
    E.Free;
  end;
end;

procedure TestClient.TestThrottleOffByDefault;
var
  I: Integer;
begin
  CheckEquals(0, FClient.RateLimitRequests, 'Abby publishes no quota');
  for I := 1 to 30 do
    FSimulated.Plan('GET', Url('/contacts'), 200, '{}');
  for I := 1 to 30 do
    FClient.Get('/contacts');
  CheckEquals('', SleepsText(FFakeClock.Sleeps));
end;

procedure TestClient.TestClientWindow;
var
  I: Integer;
begin
  FClient.RateLimitRequests := 5;
  FClient.RateLimitWindowMs := 1000;
  for I := 1 to 7 do
    FSimulated.Plan('GET', Url('/contacts'), 200, '{}');
  for I := 1 to 5 do
    FClient.Get('/contacts');
  CheckEquals('', SleepsText(FFakeClock.Sleeps), '5 requests in the window');
  FClient.Get('/contacts');
  CheckEquals('1000', SleepsText(FFakeClock.Sleeps), 'The 6th waits for the first to leave it');
  FFakeClock.Advance(100);
  FClient.Get('/contacts');
  CheckEquals('1000', SleepsText(FFakeClock.Sleeps), 'The window has room again');
end;

procedure TestClient.TestTransportFailure;
begin
  FSimulated.PlanFailure('POST', Url('/v2/billing/invoice/c-1'), 'connection reset');
  try
    FClient.SendJson('POST', '/v2/billing/invoice/c-1');
    Fail('A transport failure must raise');
  except
    on E: EAbbyTransport do
      CheckTrue(E.OutcomeUnknown, 'The draft may have been created');
  end;
  FSimulated.PlanFailure('PATCH', Url('/v2/billing/b-1/finalize'), 'connection reset');
  try
    FClient.SendJson('PATCH', '/v2/billing/b-1/finalize');
    Fail('A transport failure must raise');
  except
    on E: EAbbyTransport do
      CheckTrue(E.OutcomeUnknown, 'The invoice may have been finalized');
  end;
  FSimulated.PlanFailure('GET', Url('/v2/company/me'), 'connection reset');
  try
    FClient.Get('/v2/company/me');
    Fail('A transport failure must raise');
  except
    on E: EAbbyTransport do
      CheckFalse(E.OutcomeUnknown, 'A GET changes nothing');
  end;
  CheckEquals(3, Length(FSimulated.Received), 'None is retried');
  CheckEquals(0, FSimulated.Remaining);
end;

procedure TestClient.TestBodyRewoundBeforeRetry;
var
  LClient: TAbbyClient;
  LBody: string;
begin
  LClient := TAbbyClient.Create(TAbbyApiKeyAuth.Create(cApiKey),
    TConsumingTransport.Create(FTransport));
  try
    LClient.Clock := FClock;
    FSimulated.Plan('POST', Url('/contact'), 429, '', AbbyHeaders(['retry-after', '1']));
    FSimulated.Plan('POST', Url('/contact'), 201, '{"id":"c-1"}');
    LClient.SendJson('POST', '/contact', '', TAbbyJson.NewObject.PutString('firstname', 'Jean'));
  finally
    LClient.Free;
  end;
  LBody := '{"firstname":"Jean"}';
  CheckEquals(LBody, FSimulated.Received[0].BodyText);
  CheckEquals(LBody, FSimulated.Received[1].BodyText, 'The retry sends the whole body again');
end;

procedure TestClient.TestLogLines;
var
  I: Integer;
begin
  FSimulated.Plan('GET', Url('/contacts?page=1&limit=10&search=secret-name'), 200, '{}');
  FClient.Get('/contacts', 'page=1&limit=10&search=secret-name');
  CheckEquals(1, FLog.Count);
  CheckEquals('GET /contacts 200 0 ms', FLog[0]);
  FSimulated.Plan('GET', Url('/v2/company/me'), 503);
  FSimulated.Plan('GET', Url('/v2/company/me'), 200, '{}');
  FClient.Get('/v2/company/me');
  CheckEquals('GET /v2/company/me 503 0 ms', FLog[1]);
  CheckEquals('GET /v2/company/me 200 0 ms, retry 1', FLog[2]);
  for I := 0 to FLog.Count - 1 do
  begin
    CheckFalse(TextContains(FLog[I], 'secret-name'), 'The query stays out of the log');
    CheckNoSecret(FLog[I]);
  end;
end;

procedure TestClient.TestNoKeyNothingSent;
var
  LClient: TAbbyClient;
begin
  LClient := TAbbyClient.Create(TAbbyApiKeyAuth.Create('  '), FTransport);
  try
    try
      LClient.Get('/v2/company/me');
      Fail('An empty key must stop the request');
    except
      on E: EAbbyApi do
        Fail('Nothing must have been sent');
      on E: EAbby do
        CheckTrue(TextContains(E.Message, 'API key'), E.Message);
    end;
  finally
    LClient.Free;
  end;
  CheckEquals(0, Length(FSimulated.Received));
end;

procedure TestClient.TestKeyAskedAtEachAttempt;
var
  LClient: TAbbyClient;
begin
  LClient := TAbbyClient.Create(TAbbyApiKeyAuth.Create(GiveKey), FTransport);
  try
    LClient.Clock := FClock;
    FSimulated.Plan('GET', Url('/v2/company/me'), 429, '', AbbyHeaders(['retry-after', '1']));
    FSimulated.Plan('GET', Url('/v2/company/me'), 200, '{}');
    LClient.Get('/v2/company/me');
  finally
    LClient.Free;
  end;
  CheckEquals(2, FKeyAsked, 'Asked before each attempt, kept nowhere');
  CheckEquals('Bearer ' + cApiKey, FSimulated.Received[1].Header('Authorization'));
end;

procedure TestClient.TestRefreshOnceAfter401;
var
  LClient: TAbbyClient;
  E: EAbbyApi;
begin
  LClient := TAbbyClient.Create(TRefreshingAuth.Create(5), FTransport);
  try
    LClient.Clock := FClock;
    FSimulated.Plan('GET', Url('/v2/company/me'), 401);
    FSimulated.Plan('GET', Url('/v2/company/me'), 200, '{}');
    LClient.Get('/v2/company/me');
    CheckEquals('Bearer generation-1', FSimulated.Received[1].Header('Authorization'),
      'The retry carries the refreshed credentials');

    FSimulated.Plan('GET', Url('/v2/company/me'), 401);
    FSimulated.Plan('GET', Url('/v2/company/me'), 401);
    E := nil;
    try
      LClient.Get('/v2/company/me');
    except
      on X: EAbbyApi do
        E := EAbbyApi(AcquireExceptionObject);
    end;
    try
      CheckTrue(Assigned(E), 'A second 401 raises');
      CheckTrue(E.Kind = aekAuthentication);
    finally
      E.Free;
    end;
    CheckEquals(4, Length(FSimulated.Received), 'One refresh per request, no loop');
  finally
    LClient.Free;
  end;
end;

procedure TestClient.TestNoCredentialsForOtherHosts;
const
  cSignedUrl = 'https://abby-uploads.s3.eu-west-3.amazonaws.com/logo.png?X-Amz-Signature=abc';
var
  LAuth: TRefreshingAuth;
  LKeep: IAbbyAuth;
  LClient: TAbbyClient;
  LRequest: TAbbyHttpRequest;
  LReceived: TAbbyReceivedRequest;
  LBody: TBytesStream;
begin
  LAuth := TRefreshingAuth.Create(5);
  LKeep := LAuth;
  LClient := TAbbyClient.Create(LKeep, FTransport);
  LBody := TBytesStream.Create(BytesOf([1, 2, 3]));
  try
    LClient.Clock := FClock;
    FSimulated.Plan('PUT', cSignedUrl, 200);
    LRequest := TAbbyHttpRequest.Create('PUT', cSignedUrl);
    LRequest.Body := LBody;
    LRequest.SetHeader('Content-Type', 'image/png');
    LClient.Execute(LRequest);
    LReceived := FSimulated.Received[0];
    CheckEquals('', LReceived.Header('Authorization'), 'The API key never leaves the API host');
    CheckEquals('', LReceived.Header('Accept'), 'No JSON Accept for another host');
    CheckEquals(cAbbyUserAgent, LReceived.Header('User-Agent'));
    CheckEquals(3, Length(LReceived.Body));

    FSimulated.Plan('PUT', cSignedUrl, 401);
    LBody.Position := 0;
    try
      LClient.Execute(LRequest);
      Fail('A 401 from another host raises');
    except
      on E: EAbbyApi do
        CheckEquals('/logo.png', E.Path, 'The signed query stays out of the path');
    end;
    CheckEquals(0, LAuth.RefreshCalls, 'A 401 from another host refreshes nothing');
  finally
    LBody.Free;
    LClient.Free;
  end;
end;

procedure TestClient.TestNoSecretInMessages;
const
  cStatuses: array[0..10] of Integer = (400, 401, 402, 403, 404, 409, 410, 422, 429, 500, 503);
var
  LStatus: Integer;
  E: EAbbyApi;
begin
  FClient.MaxRetries := 0;
  for LStatus in cStatuses do
  begin
    FSimulated.Plan('POST', Url('/contact'), LStatus,
      ErrorBody(LStatus, '/contact', '"type":"rsc_error","message":"refused"'));
    E := CatchApi('POST', '/contact', TAbbyJson.NewObject);
    try
      CheckNoSecret(E.Message);
    finally
      E.Free;
    end;
  end;
  FSimulated.PlanFailure('GET', Url('/v2/company/me'), 'unreachable');
  try
    FClient.Get('/v2/company/me');
  except
    on X: EAbbyTransport do
      CheckNoSecret(X.Message);
  end;
  for LStatus := 0 to FLog.Count - 1 do
    CheckNoSecret(FLog[LStatus]);
end;

initialization
  RegisterAbbyTest('Client', TestClient);

end.
