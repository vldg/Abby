unit Test.Abby.Http;

{
  The transport contract's types, the registry and the simulated transport.
  No network: the contract of the real transports is in
  Test.Abby.Transport.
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
  Abby.Types, Abby.Http, Abby.Http.Simulated;

type
  TestSimulatedTransport = class(TTestCase)
  private
    FSimulated: TAbbySimulatedTransport;
    FTransport: IAbbyHttpTransport;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestResponsesInOrder;
    procedure TestUrlPrefix;
    procedure TestRequestCopied;
    procedure TestPlannedFailure;
    procedure TestNothingPlanned;
    procedure TestResponseHeaders;
  end;

  TestHttpTypes = class(TTestCase)
  published
    procedure TestEncodeForm;
    procedure TestSetHeaderReplaces;
    procedure TestRegistry;
    procedure TestContentDispositionFileName;
  end;

implementation

uses
  {$IFNDEF FPC}
  Abby.Http.Delphi,
  {$ENDIF}
  Test.Abby.Support;

function NewTestTransport: IAbbyHttpTransport;
begin
  Result := TAbbySimulatedTransport.Create;
end;

{ TestSimulatedTransport }

procedure TestSimulatedTransport.SetUp;
begin
  inherited;
  FSimulated := TAbbySimulatedTransport.Create;
  FTransport := FSimulated;
end;

procedure TestSimulatedTransport.TearDown;
begin
  FSimulated := nil;
  FTransport := nil;
  inherited;
end;

procedure TestSimulatedTransport.TestResponsesInOrder;
begin
  FSimulated.Plan('GET', 'https://test/me', 429);
  FSimulated.Plan('GET', 'https://test/me', 200);
  CheckEquals(429, FTransport.Execute(TAbbyHttpRequest.Create('GET', 'https://test/me')).Status);
  CheckEquals(200, FTransport.Execute(TAbbyHttpRequest.Create('GET', 'https://test/me')).Status);
  CheckEquals(0, FSimulated.Remaining, 'Each planned response serves once');
  CheckEquals(2, Length(FSimulated.Received));
end;

procedure TestSimulatedTransport.TestUrlPrefix;
begin
  FSimulated.Plan('get', 'https://test/customers*', 200, '{"items":[]}');
  CheckEquals('{"items":[]}', FTransport.Execute(
    TAbbyHttpRequest.Create('GET', 'https://test/customers?limit=5')).BodyText);
end;

procedure TestSimulatedTransport.TestRequestCopied;
var
  LRequest: TAbbyHttpRequest;
  LBody, LFile: TBytesStream;
  LReceived: TAbbyReceivedRequest;
  LJson: string;
begin
  FSimulated.Plan('POST', 'https://test/file_attachments', 201);
  FSimulated.Plan('POST', 'https://test/raw', 200);
  LFile := TBytesStream.Create(BytesOf([1, 2, 3]));
  try
    LRequest := TAbbyHttpRequest.Create('POST', 'https://test/file_attachments');
    LRequest.AddHeader('Authorization', 'Bearer t');
    LRequest.AddPart(TAbbyHttpPart.Field('filename', 'invoice.pdf'));
    LRequest.AddPart(TAbbyHttpPart.FilePart('file', 'invoice.pdf', 'application/pdf', LFile));
    FTransport.Execute(LRequest);
    CheckEquals(Int64(0), LFile.Position, 'The file stream stays where it was');
    LFile.Clear;
  finally
    LFile.Free;
  end;
  LReceived := FSimulated.Received[0];
  CheckEquals('Bearer t', LReceived.Header('authorization'));
  CheckEquals(2, Length(LReceived.Parts));
  CheckEquals('invoice.pdf', AbbyUtf8Decode(LReceived.Parts[0].Content));
  CheckEquals('application/pdf', LReceived.Parts[1].ContentType);
  CheckEquals(3, Length(LReceived.Parts[1].Content), 'Copied before the stream changed');

  LJson := '{"label":"' + Utf8Text([$C3, $A9]) + '"}';
  LBody := TBytesStream.Create(AbbyUtf8Encode(LJson));
  try
    LRequest := TAbbyHttpRequest.Create('POST', 'https://test/raw');
    LRequest.Body := LBody;
    FTransport.Execute(LRequest);
  finally
    LBody.Free;
  end;
  CheckEquals(LJson, FSimulated.Received[1].BodyText);
end;

procedure TestSimulatedTransport.TestPlannedFailure;
begin
  FSimulated.PlanFailure('POST', 'https://test/customer_invoices', 'connection reset');
  try
    FTransport.Execute(TAbbyHttpRequest.Create('POST', 'https://test/customer_invoices'));
    Fail('A planned failure must raise EAbbyTransport');
  except
    on E: EAbbyTransport do
    begin
      CheckTrue(TextContains(E.Message, 'connection reset'), E.Message);
      CheckEquals('simulation', E.Cause);
    end;
  end;
end;

procedure TestSimulatedTransport.TestNothingPlanned;
begin
  try
    FTransport.Execute(TAbbyHttpRequest.Create('GET', 'https://test/unknown'));
    Fail('A request with nothing planned is the test''s fault');
  except
    on E: EAbbyTransport do
      Fail('It must not pass for a network failure');
    on E: EAbbySimulation do
      CheckTrue(TextContains(E.Message, 'https://test/unknown'), E.Message);
  end;
end;

procedure TestSimulatedTransport.TestResponseHeaders;
var
  LResponse: IAbbyHttpResponse;
begin
  FSimulated.Plan('GET', 'https://test/x', 200, '', AbbyHeaders([
    'ratelimit-remaining', '24', 'Set-Cookie', 'a=1', 'set-cookie', 'b=2']));
  LResponse := FTransport.Execute(TAbbyHttpRequest.Create('GET', 'https://test/x'));
  CheckEquals('24', LResponse.Header('RateLimit-Remaining'), 'Ignoring case');
  CheckEquals('a=1, b=2', LResponse.Header('Set-Cookie'), 'Repeated values joined');
  CheckEquals('', LResponse.Header('Absent'));
  CheckEquals(3, Length(LResponse.Headers));
end;

{ TestHttpTypes }

procedure TestHttpTypes.TestEncodeForm;
var
  LFields: TAbbyHttpHeaderArray;
begin
  LFields := AbbyHeaders(['grant_type', 'authorization_code', 'redirect_uri',
    'https://app.test/cb?x=1', 'code', 'a b+' + Utf8Text([$C3, $A9])]);
  CheckEquals('grant_type=authorization_code&redirect_uri=https%3A%2F%2Fapp.test%2Fcb%3Fx%3D1'
    + '&code=a%20b%2B%C3%A9', AbbyEncodeForm(LFields));
  CheckEquals('', AbbyEncodeForm(nil));
end;

procedure TestHttpTypes.TestSetHeaderReplaces;
var
  LRequest: TAbbyHttpRequest;
begin
  LRequest := TAbbyHttpRequest.Create('GET', 'https://test');
  LRequest.AddHeader('Accept', 'text/plain');
  LRequest.AddHeader('X-Other', '1');
  LRequest.AddHeader('accept', 'text/html');
  LRequest.SetHeader('ACCEPT', 'application/json');
  CheckEquals(2, Length(LRequest.Headers), 'Every header of that name is replaced');
  CheckEquals('application/json', LRequest.Header('Accept'));
  CheckEquals('1', LRequest.Header('x-other'));
end;

procedure TestHttpTypes.TestContentDispositionFileName;
begin
  CheckEquals('F-2026-001.pdf', AbbyContentDispositionFileName('attachment; filename="F-2026-001.pdf"'));
  CheckEquals('plain.pdf', AbbyContentDispositionFileName('attachment;filename=plain.pdf'));
  CheckEquals('a;b "c".pdf', AbbyContentDispositionFileName('attachment; filename="a;b \"c\".pdf"'),
    'A quoted name keeps its ";" and its escaped quotes');
  CheckEquals('a"; b.pdf', AbbyContentDispositionFileName('attachment; filename="a\"; b.pdf"; size=3'),
    'An escaped quote does not end the quoted string');
  CheckEquals('Facture ' + Utf8Text([$C3, $A9]) + '.pdf', AbbyContentDispositionFileName(
    'attachment; filename="fallback.pdf"; filename*=UTF-8''''Facture%20%C3%A9.pdf'),
    'filename* wins over filename');
  CheckEquals('passwd', AbbyContentDispositionFileName('attachment; filename="../../etc/passwd"'),
    'No directory part');
  CheckEquals('x.pdf', AbbyContentDispositionFileName('attachment; filename=C:\temp\x.pdf'));
  CheckEquals('x.pdf', AbbyContentDispositionFileName('attachment; filename="C:\\temp\\x.pdf"'),
    'In a quoted string, a backslash is escaped');
  CheckEquals('', AbbyContentDispositionFileName('attachment; filename=".."'));
  CheckEquals('', AbbyContentDispositionFileName('inline'));
  CheckEquals('', AbbyContentDispositionFileName(''));
end;

procedure TestHttpTypes.TestRegistry;
begin
  TAbbyHttpTransports.RegisterTransport('test-simulated', NewTestTransport);
  CheckTrue(TAbbyHttpTransports.IsAvailable('TEST-simulated'), 'Names ignore case');
  CheckTrue(Assigned(TAbbyHttpTransports.CreateTransport('test-simulated')));
  {$IFNDEF FPC}
  CheckTrue(TAbbyHttpTransports.CreateTransport('test-simulated') is TAbbySimulatedTransport,
    'The factory registered under that name builds it');
  CheckTrue(TAbbyHttpTransports.IsAvailable(cAbbyTransportDelphi),
    'Linking Abby.Http.Delphi registers it');
  CheckTrue(TAbbyHttpTransports.CreateDefault is TAbbyDelphiTransport,
    'The native transport is the default when linked');
  {$ENDIF}
  try
    TAbbyHttpTransports.CreateTransport('not-linked');
    Fail('A transport that is not linked must be refused clearly');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'not-linked'), E.Message);
  end;
end;

initialization
  RegisterAbbyTest('Http', TestSimulatedTransport);
  RegisterAbbyTest('Http', TestHttpTypes);

end.
