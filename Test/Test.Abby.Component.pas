unit Test.Abby.Component;

{
  The TAbby component on the simulated transport: the API key asked at
  each request, the settings carried to the client and a change that
  rebuilds it, the transport picked by name, the log lines, and RunAsync
  reporting through OnError.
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
  Abby.Types, Abby.Http, Abby.Http.Simulated, Abby.Client, Abby.Component;

type
  TestComponent = class(TTestCase)
  private
    FSimulated: TAbbySimulatedTransport;
    FAbby: TAbby;
    FApiKey: string;
    FKeyAsked: Integer;
    FLog: TStringList;
    FLastErrorMessage: string;
    FErrorCount: Integer;
    FAsyncFinished: Integer;
    procedure GiveKey(Sender: TObject; var AApiKey: string);
    procedure CollectLog(Sender: TObject; const ALine: string);
    procedure TakeError(Sender: TObject; const AError: EAbby);
    procedure WorkFails;
    procedure WorkEnds;
    procedure Pump(var ACounter: Integer; const AWhat: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestApiKeyRoundTrip;
    procedure TestKeyAskedAtEachRequest;
    procedure TestNoKeyNothingSent;
    procedure TestSettingsCarried;
    procedure TestSettingChangeRebuilds;
    procedure TestTransportByName;
    procedure TestLogLines;
    procedure TestRunAsyncReportsError;
    procedure TestRunAsyncQuietWhenFine;
  end;

implementation

uses
  Test.Abby.Support;

const
  cMePath = '/v2/company/me';
  cMe = '{"company":{"id":"c-1","commercialName":"Atelier Dupont","isInTestMode":true},'
    + '"user":{"id":"u-1"},"preferences":{},"eInvoicing":{}}';
  cSimName = 'component-sim';

var
  // At unit level, so that the plain-function factory of the registry can
  // hand back the current simulation.
  GTestSim: IAbbyHttpTransport;

function CreateTestSim: IAbbyHttpTransport;
begin
  Result := GTestSim;
end;

procedure TestComponent.SetUp;
begin
  inherited;
  FSimulated := TAbbySimulatedTransport.Create;
  GTestSim := FSimulated;
  TAbbyHttpTransports.RegisterTransport(cSimName, CreateTestSim);
  FAbby := TAbby.Create(nil);
  FApiKey := 'suk_component_test';
  FKeyAsked := 0;
  FLastErrorMessage := '';
  FErrorCount := 0;
  FAsyncFinished := 0;
  FLog := TStringList.Create;
  FAbby.Transport := FSimulated;
  FAbby.OnGetApiKey := GiveKey;
  FAbby.OnLog := CollectLog;
  FAbby.OnError := TakeError;
end;

procedure TestComponent.TearDown;
begin
  FreeAndNil(FAbby);
  FreeAndNil(FLog);
  GTestSim := nil;
  inherited;
end;

procedure TestComponent.GiveKey(Sender: TObject; var AApiKey: string);
begin
  Inc(FKeyAsked);
  CheckTrue(Sender = FAbby, 'The event comes from the component');
  AApiKey := FApiKey;
end;

procedure TestComponent.CollectLog(Sender: TObject; const ALine: string);
begin
  FLog.Add(ALine);
end;

procedure TestComponent.TakeError(Sender: TObject; const AError: EAbby);
begin
  Inc(FErrorCount);
  FLastErrorMessage := AError.Message;
end;

procedure TestComponent.WorkFails;
begin
  raise EAbby.Create('the async work failed');
end;

procedure TestComponent.WorkEnds;
begin
  Inc(FAsyncFinished);
end;

procedure TestComponent.Pump(var ACounter: Integer; const AWhat: string);
var
  LDeadline: Int64;
begin
  LDeadline := UptimeMs + 5000;
  while (ACounter < 1) and (UptimeMs < LDeadline) do
  begin
    {$IFDEF FPC}
    CheckSynchronize(25);
    {$ELSE}
    CheckSynchronize;
    Sleep(25);
    {$ENDIF}
  end;
  if ACounter < 1 then
    Fail(AWhat);
end;

procedure TestComponent.TestApiKeyRoundTrip;
begin
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200, cMe);
  CheckEquals('Atelier Dupont', FAbby.Api.Company.GetMe.Company.CommercialName);
  CheckEquals('Bearer ' + FApiKey, FSimulated.Received[0].Header('Authorization'));
end;

procedure TestComponent.TestKeyAskedAtEachRequest;
begin
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200, cMe);
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200, cMe);
  FAbby.Api.Company.GetMe;
  FApiKey := 'suk_rotated';
  FAbby.Api.Company.GetMe;
  CheckEquals(2, FKeyAsked, 'The key is asked at each request');
  CheckEquals('Bearer suk_rotated', FSimulated.Received[1].Header('Authorization'));
end;

procedure TestComponent.TestNoKeyNothingSent;
begin
  FAbby.OnGetApiKey := nil;
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200, cMe);
  try
    FAbby.Api.Company.GetMe;
    Fail('Without a key, the request must not go out');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'API key'), E.Message);
  end;
  CheckEquals(0, Length(FSimulated.Received), 'Nothing was sent');
end;

procedure TestComponent.TestSettingsCarried;
const
  cBase = 'https://api.example.test';
begin
  FAbby.BaseURL := cBase;
  FAbby.TimeoutMs := 5000;
  FAbby.MaxRetries := 1;
  FSimulated.Plan('GET', cBase + cMePath, 503, '');
  FSimulated.Plan('GET', cBase + cMePath, 503, '');
  FAbby.Api.Clock := TFakeClock.Create;
  try
    FAbby.Api.Company.GetMe;
    Fail('Two 503 with one retry');
  except
    on E: EAbbyApi do
      CheckEquals(503, E.Status);
  end;
  CheckEquals(2, Length(FSimulated.Received), 'One retry, as MaxRetries says');
  CheckEquals(cBase + cMePath, FSimulated.Received[0].URL);
  CheckEquals(5000, FSimulated.Received[0].TimeoutMs);
  CheckTrue(FAbby.Client = FAbby.Api, 'One API only');
end;

procedure TestComponent.TestSettingChangeRebuilds;
begin
  CheckTrue(FAbby.Client = nil, 'Nothing built before use');
  CheckTrue(FAbby.Api <> nil);
  FAbby.TimeoutMs := 1000;
  CheckTrue(FAbby.Client = nil, 'A setting change scraps the API');
  FAbby.TimeoutMs := 1000;
  CheckTrue(FAbby.Api <> nil);
  FAbby.TimeoutMs := 1000;
  CheckTrue(FAbby.Client <> nil, 'The same value changes nothing');
end;

procedure TestComponent.TestTransportByName;
begin
  // The injected transport hides the registry: drop it, then ask by name.
  FAbby.Transport := nil;
  FAbby.TransportName := cSimName;
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200, cMe);
  FAbby.Api.Company.GetMe;
  CheckEquals(1, Length(FSimulated.Received), 'Through the named transport');
  FAbby.TransportName := 'not-linked';
  try
    FAbby.Api;
    Fail('A transport that is not linked');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'not-linked'), E.Message);
  end;
end;

procedure TestComponent.TestLogLines;
begin
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200, cMe);
  FAbby.Api.Company.GetMe;
  CheckEquals(1, FLog.Count);
  CheckTrue(TextContains(FLog[0], 'GET ' + cMePath + ' 200'), FLog[0]);
  CheckFalse(TextContains(FLog.Text, FApiKey), 'No key in the log');
end;

procedure TestComponent.TestRunAsyncReportsError;
begin
  FAbby.RunAsync(WorkFails);
  Pump(FErrorCount, 'The async work never reported through OnError');
  CheckEquals('the async work failed', FLastErrorMessage);
end;

procedure TestComponent.TestRunAsyncQuietWhenFine;
begin
  FAbby.RunAsync(WorkEnds);
  Pump(FAsyncFinished, 'The async work never finished');
  // The delivery runs after the work: pump until the call is cleaned up.
  CheckSynchronize;
  CheckEquals(0, FErrorCount, 'No error was reported');
end;

initialization
  RegisterAbbyTest('Component', TestComponent);

end.
