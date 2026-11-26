unit Test.Abby.ApiCase;

{
  The base of the resource tests: a TAbbyApi over the simulated transport,
  and helpers to read what it sent. The payloads follow the schemas of the
  published spec, with invented values.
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
  Abby.Http, Abby.Http.Simulated, Abby.Client, Abby.Api;

type
  TApiTestCase = class(TTestCase)
  protected
    FSimulated: TAbbySimulatedTransport;
    FTransport: IAbbyHttpTransport;
    FApi: TAbbyApi;
    procedure SetUp; override;
    procedure TearDown; override;
    /// <summary>cAbbyBaseURL + APath.</summary>
    function Url(const APath: string): string;
    function Request(AIndex: Integer): TAbbyReceivedRequest;
    function RequestCount: Integer;
    /// <summary>Compares the JSON body of request AIndex, ignoring member order.</summary>
    procedure CheckBody(AIndex: Integer; const AExpected: string);
    /// <summary>Request AIndex has no body and no Content-Type.</summary>
    procedure CheckNoBody(AIndex: Integer);
  end;

const
  cContactJson = '{"id":"ct-1","emails":["jean.dupont@example.test"],'
    + '"organization":{"id":"org-1","name":"Atelier Dupont","archivedAt":null},'
    + '"defaultContact":true,"createdAt":1763424000,"archivedAt":null,"hasBillings":false,'
    + '"test":true,"phone":"+33100000000","firstname":"Jean","lastname":"Dupont",'
    + '"billingAddress":{"address":"1 rue de la Paix","complement":null,"city":"Paris",'
    + '"zipCode":"75002","country":"FR"},"deliveryAddress":null,"jobTitle":"Manager",'
    + '"bankInformations":{"iban":"FR7600000000000000000000000","bic":"TESTFRPP","holder":"Jean Dupont"},'
    + '"hasTiersPrestation":false,"notes":"Calls in the morning","language":"fr","currency":"EUR",'
    + '"paymentMethods":["transfer","cheque"]}';

/// <summary>
///   A ReadInvoiceDto: one line of 1.5 days at 500.00 with a 10 % discount
///   and 20 % VAT, so 810.00 with tax. A draft that is not finalizable
///   lists one requirement.
/// </summary>
function InvoiceJson(const AState: string; AFinalizable: Boolean;
  ARemainingWithTax: Int64 = 81000; const ANumber: string = ''): string;

implementation

uses
  Abby.Types, Test.Abby.Support;

function InvoiceJson(const AState: string; AFinalizable: Boolean;
  ARemainingWithTax: Int64; const ANumber: string): string;
const
  cBool: array[Boolean] of string = ('false', 'true');
var
  LNumber, LRequirements: string;
begin
  if ANumber = '' then
    LNumber := 'null'
  else
    LNumber := '"' + ANumber + '"';
  if AFinalizable then
    LRequirements := '[]'
  else
    LRequirements := '[{"name":"hasValidLines","message":"The document needs a valid line"}]';
  Result := '{"id":"inv-1","number":' + LNumber + ',"title":"Website","type":"invoice",'
    + '"state":"' + AState + '",'
    + '"customer":{"id":"cus-1","legacyId":"L-1","contactId":"ct-1","firstname":"Jean",'
    + '"lastname":"Dupont","name":"Jean Dupont","emails":["jean.dupont@example.test"],'
    + '"billingAddress":{"line1":"1 rue de la Paix","line2":null,"city":"Paris","zipCode":"75002",'
    + '"country":"FR"},"deliveryAddressIsSame":true,"token":"tok-1","isDefault":true,"test":true},'
    + '"locale":"fr","emittedAt":1763424000,"archivedAt":null,"locked":false,'
    + '"finalizable":' + cBool[AFinalizable] + ',"test":true,"isEditable":true,'
    + '"currencyCode":"EUR","currency":{"code":"EUR"},"attachments":[],'
    + '"finalizeRequirements":' + LRequirements + ','
    + '"warnings":[{"title":"No delivery date","message":"The delivery date is missing"}],'
    + '"emitter":{},"billingLegals":{},"createdAt":1763424000,"updatedAt":1763427600,'
    + '"deliveryDate":1763337600,"isDeletable":true,"displayDeliveryAddress":false,'
    + '"finalizedAt":null,"paymentDelay":"thirty_days","dueAt":1766016000,"paidAt":null,'
    + '"isReminderActivated":false,"isOnlinePaymentActivated":false,"isFinalInvoice":false,'
    + '"lines":[{"id":"line-1","unitPrice":50000,"unitPriceHT":50000,"quantity":1.5,'
    + '"quantityUnit":"day","designation":"Consulting","reference":"CONS",'
    + '"description":"Two half days","isDeliveryOfGoods":false,"type":"service_delivery",'
    + '"vatCode":"FR_2000","priceWithoutTaxBeforeDiscount":75000,"discountAmount":7500,'
    + '"discount":{"mode":"PERCENTAGE","amount":1000},"priceWithoutTaxAfterDiscount":67500,'
    + '"vatAmount":13500,"priceTotalTax":81000,"isTaxIncluded":false}],'
    + '"total":{"amountWithoutTaxBeforeDiscount":75000,"amountWithoutTaxAfterDiscount":67500,'
    + '"amountWithTaxAfterDiscount":81000,"remainingAmountWithoutTax":67500,'
    + '"remainingAmountWithTax":' + IntToStr(ARemainingWithTax) + ','
    + '"remainingReconciliateAmount":' + IntToStr(ARemainingWithTax) + ',"discountAmount":7500,'
    + '"vatDetails":[{"vatCode":"FR_2000","amount":13500,"vatRate":20}]},'
    + '"discount":null,"advanceNumbers":["AC-2026-001"],"hasAssociatedTransaction":false}';
end;

{ TApiTestCase }

procedure TApiTestCase.SetUp;
begin
  inherited;
  FSimulated := TAbbySimulatedTransport.Create;
  FTransport := FSimulated;
  FApi := TAbbyApi.Create('suk_test', FTransport);
  // No waiting between retries.
  FApi.Clock := TFakeClock.Create;
end;

procedure TApiTestCase.TearDown;
begin
  FApi.Free;
  FTransport := nil;
  inherited;
end;

function TApiTestCase.Url(const APath: string): string;
begin
  Result := cAbbyBaseURL + APath;
end;

function TApiTestCase.Request(AIndex: Integer): TAbbyReceivedRequest;
var
  LReceived: TAbbyReceivedRequestArray;
begin
  LReceived := FSimulated.Received;
  if (AIndex < 0) or (AIndex > High(LReceived)) then
    Fail(Format('No request %d: %d received', [AIndex, Length(LReceived)]));
  Result := LReceived[AIndex];
end;

function TApiTestCase.RequestCount: Integer;
begin
  Result := Length(FSimulated.Received);
end;

procedure TApiTestCase.CheckBody(AIndex: Integer; const AExpected: string);
var
  LRequest: TAbbyReceivedRequest;
begin
  LRequest := Request(AIndex);
  CheckEquals('application/json', LRequest.Header('Content-Type'), 'Content-Type');
  CheckEquals(CanonicalJson(AExpected), CanonicalJson(LRequest.BodyText), 'Body of request '
    + IntToStr(AIndex));
end;

procedure TApiTestCase.CheckNoBody(AIndex: Integer);
var
  LRequest: TAbbyReceivedRequest;
begin
  LRequest := Request(AIndex);
  CheckEquals(0, Length(LRequest.Body), 'No body');
  CheckEquals('', LRequest.Header('Content-Type'), 'No Content-Type without a body');
end;

end.
