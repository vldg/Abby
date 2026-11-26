unit Test.Abby.Company;

{
  GET /v2/company/me, its model, and the TAbbyApi facade.
  The payload follows the ReadMeDto schema of the published spec, with
  invented values.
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
  Abby.Types, Abby.Json, Abby.Http, Abby.Http.Simulated, Abby.Auth,
  Abby.Client, Abby.Models.Company, Abby.Api.Company, Abby.Api;

type
  TestCompany = class(TTestCase)
  private
    FSimulated: TAbbySimulatedTransport;
    FTransport: IAbbyHttpTransport;
    FApi: TAbbyApi;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestGetMe;
    procedure TestNullsRead;
    procedure TestUnknownFieldsKept;
    procedure TestRefusedKey;
    procedure TestPlanWithoutApi;
    procedure TestNotAnObject;
    procedure TestGroupWithoutFacade;
    procedure TestFacadeDefaultTransport;
  end;

implementation

uses
  {$IFNDEF FPC}
  Abby.Http.Delphi,
  {$ENDIF}
  Test.Abby.Support;

const
  cMePath = '/v2/company/me';
  cMe = '{"company":{"id":"6650a1f0c2b9a1e5d4f3a2b1","commercialName":"Atelier Dupont",'
    + '"siret":"12345678900012","legalStatut":1,"address":"1 rue de la Paix",'
    + '"additionalAddress":null,"zipCode":"75002","city":"Paris","country":"France",'
    + '"countryCode":"FR","isInTestMode":true},'
    + '"user":{"id":"u-42","email":"jean.dupont@example.test","firstname":"Jean",'
    + '"lastname":"Dupont","fullname":"Jean Dupont","firebaseToken":"ft-not-for-logs"},'
    + '"preferences":{"dismiss":{},"notification":{"push":{}},'
    + '"rentability":{"defaultOverheadCosts":0,"defaultProductMargin":30}},'
    + '"eInvoicing":{"hasDirectoryLine":true,"directoryLineStatus":"ACTIVE",'
    + '"registrationStatus":"SUBMITTED","mandatStatus":"signed","isLegacyMandate":false,'
    + '"addressingIdentifier":"123456789_0001","missingFields":["siren","city"],'
    + '"dateFrom":null,"platformTransfer":null,"revokedAt":"2026-09-01T08:30:00.000Z"}}';

procedure TestCompany.SetUp;
begin
  inherited;
  FSimulated := TAbbySimulatedTransport.Create;
  FTransport := FSimulated;
  FApi := TAbbyApi.Create('suk_test', FTransport);
end;

procedure TestCompany.TearDown;
begin
  FApi.Free;
  FTransport := nil;
  inherited;
end;

procedure TestCompany.TestGetMe;
var
  LMe: TAbbyMe;
begin
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200, cMe);
  LMe := FApi.Company.GetMe;
  CheckEquals('GET', FSimulated.Received[0].Method);
  CheckEquals('Bearer suk_test', FSimulated.Received[0].Header('Authorization'));

  CheckEquals('6650a1f0c2b9a1e5d4f3a2b1', LMe.Company.Id);
  CheckEquals('Atelier Dupont', LMe.Company.CommercialName);
  CheckEquals('12345678900012', LMe.Company.Siret);
  CheckEquals(1, LMe.Company.LegalStatus);
  CheckEquals('1 rue de la Paix', LMe.Company.Address);
  CheckEquals('', LMe.Company.AdditionalAddress, 'null reads as empty');
  CheckEquals('75002', LMe.Company.ZipCode);
  CheckEquals('Paris', LMe.Company.City);
  CheckEquals('France', LMe.Company.Country);
  CheckEquals('FR', LMe.Company.CountryCode);
  CheckTrue(LMe.Company.IsInTestMode);

  CheckEquals('u-42', LMe.User.Id);
  CheckEquals('jean.dupont@example.test', LMe.User.Email);
  CheckEquals('Jean', LMe.User.FirstName);
  CheckEquals('Dupont', LMe.User.LastName);
  CheckEquals('Jean Dupont', LMe.User.FullName);

  CheckTrue(LMe.EInvoicing.HasDirectoryLine);
  CheckEquals(cAbbyDirectoryLineStatusActive, LMe.EInvoicing.DirectoryLineStatus);
  CheckEquals(cAbbyRegistrationStatusSubmitted, LMe.EInvoicing.RegistrationStatus);
  CheckEquals(cAbbyMandateStatusSigned, LMe.EInvoicing.MandateStatus);
  CheckFalse(LMe.EInvoicing.IsLegacyMandate);
  CheckEquals('123456789_0001', LMe.EInvoicing.AddressingIdentifier);
  CheckEquals(2, Length(LMe.EInvoicing.MissingFields));
  CheckEquals(cAbbyCompanyProfileFieldSiren, LMe.EInvoicing.MissingFields[0]);
  CheckEquals('2026-09-01T08:30:00.000Z', AbbyTimestampToStr(LMe.EInvoicing.RevokedAt));

  CheckEquals(30, LMe.Json.GetObject('preferences').GetObject('rentability')
    .GetInteger('defaultProductMargin'), 'The preferences stay readable in Json');
end;

procedure TestCompany.TestNullsRead;
var
  LMe: TAbbyMe;
begin
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200,
    '{"company":{"id":"c","commercialName":"","siret":"","legalStatut":2,"address":"",'
    + '"additionalAddress":null,"zipCode":"","city":"","country":"","countryCode":"",'
    + '"isInTestMode":false},"user":{"id":"u","email":"","firstname":"","lastname":"",'
    + '"fullname":"","firebaseToken":""},"preferences":{},'
    + '"eInvoicing":{"hasDirectoryLine":false,"directoryLineStatus":null,'
    + '"registrationStatus":null,"mandatStatus":null,"isLegacyMandate":true,'
    + '"addressingIdentifier":null,"missingFields":[],"revokedAt":null}}');
  LMe := FApi.Company.GetMe;
  CheckFalse(LMe.Company.IsInTestMode);
  CheckEquals('', LMe.EInvoicing.DirectoryLineStatus);
  CheckEquals('', LMe.EInvoicing.MandateStatus);
  CheckTrue(LMe.EInvoicing.IsLegacyMandate);
  CheckEquals(0, Length(LMe.EInvoicing.MissingFields));
  CheckTrue(LMe.EInvoicing.RevokedAt = 0, 'A null date reads as 0');
end;

procedure TestCompany.TestUnknownFieldsKept;
var
  LMe: TAbbyMe;
begin
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200,
    '{"company":{"id":"c","plan":"pro"},"user":{"id":"u"},"eInvoicing":{},"addedLater":true}');
  LMe := FApi.Company.GetMe;
  CheckEquals('pro', LMe.Company.Json.GetString('plan'),
    'A field the record does not carry is still readable');
  CheckTrue(LMe.Json.GetBoolean('addedLater'));
  CheckEquals('', LMe.User.Email, 'An absent field reads as empty');
end;

procedure TestCompany.TestRefusedKey;
begin
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 401,
    '{"statusCode":401,"timestamp":"2026-11-26T10:00:00.000Z","path":"/v2/company/me",'
    + '"message":"Unauthorized"}');
  try
    FApi.Company.GetMe;
    Fail('A refused key must raise');
  except
    on E: EAbbyApi do
      CheckTrue(E.Kind = aekAuthentication);
  end;
end;

procedure TestCompany.TestPlanWithoutApi;
begin
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 402,
    '{"statusCode":402,"data":{"code":"TRIAL_ENDED","agentMessage":"The trial has ended"}}');
  try
    FApi.Company.GetMe;
    Fail('A plan without API access must raise');
  except
    on E: EAbbyApi do
    begin
      CheckTrue(E.Kind = aekPayment);
      CheckEquals('TRIAL_ENDED', E.Code);
    end;
  end;
end;

procedure TestCompany.TestNotAnObject;
begin
  FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200, '[]');
  try
    FApi.Company.GetMe;
    Fail('An array is not a ReadMeDto');
  except
    on EAbbyJson do
      ;
  end;
end;

procedure TestCompany.TestGroupWithoutFacade;
var
  LClient: TAbbyClient;
  LCompany: TAbbyCompanyApi;
begin
  LClient := TAbbyClient.Create(TAbbyApiKeyAuth.Create('suk_test'), FTransport);
  LCompany := TAbbyCompanyApi.Create(LClient);
  try
    FSimulated.Plan('GET', cAbbyBaseURL + cMePath, 200, cMe);
    CheckEquals('Atelier Dupont', LCompany.GetMe.Company.CommercialName);
  finally
    LCompany.Free;
    LClient.Free;
  end;
end;

procedure TestCompany.TestFacadeDefaultTransport;
{$IFNDEF FPC}
var
  LApi: TAbbyApi;
{$ENDIF}
begin
  {$IFDEF FPC}
  CheckTrue(TAbbyHttpTransports.IsAvailable(cAbbyTransportFpc),
    'Abby.Api links the native transport');
  {$ELSE}
  LApi := TAbbyApi.Create('suk_test');
  try
    CheckTrue(LApi.Transport is TAbbyDelphiTransport,
      'Abby.Api links the native transport');
  finally
    LApi.Free;
  end;
  {$ENDIF}
end;

initialization
  RegisterAbbyTest('Company', TestCompany);

end.
