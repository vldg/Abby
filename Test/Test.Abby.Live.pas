unit Test.Abby.Live;

{
  Live tests, against the real API. They are registered only when the
  runner gets one of these options, and never otherwise:

    --live        read-only: every group's lists and reads, with the key of
                  ABBY_API_KEY. A 402 or 403 (a plan or a scope without the
                  feature) is accepted; anything else that fails is a fault.
    --live-write  also the writes: a whole invoice lifecycle (a contact, a
                  draft, a line, finalize, PDF, payment, archive), refused
                  unless the company of the key is in test mode; and, when
                  ABBY_WEBHOOK_URL and ABBY_WEBHOOK_PORT are set (Delphi only),
                  a real test delivery of a webhook received on 127.0.0.1.

  The lifecycle checks what the docs leave open: that amounts are cents
  (one hour at 1000 with 20 % VAT is 1200 with tax) and that a payment's
  receivedAt reads back. It leaves a test contact and an archived test
  invoice in the company.

  The webhook test needs a public https URL that forwards to the local
  port, such as a tunnel (cloudflared tunnel --url http://127.0.0.1:8787).
  It makes a webhook to ABBY_WEBHOOK_URL, sends its test event, checks the
  signature of what arrives with TAbbyWebhooks.VerifyRequest, and deletes
  the webhook. On failure it names the headers that came, never their
  values or the secret.
}

{$I Abby.inc}

interface

uses
  SysUtils, Classes, SyncObjs,
  {$IFDEF FPC}
  fpcunit, testregistry,
  {$ELSE}
  TestFramework, IdContext, IdCustomHTTPServer, IdHTTPServer,
  {$ENDIF}
  Abby.Types, Abby.Json, Abby.Http, Abby.Query, Abby.Client, Abby.Api, Abby.Webhooks,
  Abby.Models.Common, Abby.Models.Company, Abby.Models.Contacts, Abby.Models.Organizations,
  Abby.Models.Billings, Abby.Models.Payments, Abby.Models.Catalog, Abby.Models.Themes,
  Abby.Models.ThemeAssets, Abby.Models.Webhooks;

type
  TLiveCase = class(TTestCase)
  protected
    FApi: TAbbyApi;
    procedure SetUp; override;
    procedure TearDown; override;
    /// <summary>True for a refusal the plan or the key's scopes explain.</summary>
    function Tolerated(E: EAbbyApi): Boolean;
  end;

  TestLiveRead = class(TLiveCase)
  published
    procedure TestCompany;
    procedure TestContacts;
    procedure TestOrganizations;
    procedure TestBillings;
    procedure TestCatalog;
    procedure TestThemes;
    procedure TestWebhooks;
    procedure TestCustomers;
    procedure TestAccounting;
    procedure TestOpportunitiesAndTasks;
    procedure TestEInvoicing;
  end;

  TestLiveWrite = class(TLiveCase)
  published
    procedure TestInvoiceLifecycle;
    procedure TestWebhookDelivery;
  end;

/// <summary>True when the command line holds AOption.</summary>
function HasLiveOption(const AOption: string): Boolean;

implementation

uses
  Test.Abby.Support;

/// <summary>The current Unix time, from the system clock (UTC).</summary>
function NowUnix: Int64;
var
  LClock: IAbbyClock;
begin
  LClock := TAbbySystemClock.Create;
  Result := LClock.UnixTimeMs div 1000;
end;

function HasLiveOption(const AOption: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), AOption) then
      Exit(True);
end;

{ TLiveCase }

procedure TLiveCase.SetUp;
var
  LKey: string;
begin
  inherited;
  LKey := GetEnvironmentVariable('ABBY_API_KEY');
  if LKey = '' then
    Fail('The live tests need an API key in ABBY_API_KEY');
  FApi := TAbbyApi.Create(LKey);
end;

procedure TLiveCase.TearDown;
begin
  FreeAndNil(FApi);
  inherited;
end;

function TLiveCase.Tolerated(E: EAbbyApi): Boolean;
begin
  Result := (E.Status = 402) or (E.Status = 403);
end;

{ TestLiveRead }

procedure TestLiveRead.TestCompany;
var
  LMe: TAbbyMe;
begin
  LMe := FApi.Company.GetMe;
  CheckTrue(LMe.HasCompany, 'GET /v2/company/me names the company');
  CheckTrue(LMe.Company.Id <> '', 'The company has an ID');
end;

procedure TestLiveRead.TestContacts;
var
  LPage: TAbbyContactPage;
begin
  LPage := FApi.Contacts.List(TAbbyPageQuery.First(5));
  CheckTrue(Length(LPage.Items) <= 5, 'At most the limit');
  if Length(LPage.Items) > 0 then
  begin
    CheckEquals(LPage.Items[0].Id, FApi.Contacts.Get(LPage.Items[0].Id).Id);
    try
      FApi.Customers.GetByContact(LPage.Items[0].Id);
    except
      on E: EAbbyApi do
        if not Tolerated(E) and (E.Status <> 404) then
          raise;
    end;
  end;
end;

procedure TestLiveRead.TestOrganizations;
var
  LPage: TAbbyOrganizationPage;
begin
  LPage := FApi.Organizations.List(TAbbyPageQuery.First(5));
  if Length(LPage.Items) > 0 then
  begin
    CheckEquals(LPage.Items[0].Id, FApi.Organizations.Get(LPage.Items[0].Id).Id);
    FApi.Organizations.ListContacts(LPage.Items[0].Id);
  end;
end;

procedure TestLiveRead.TestBillings;
var
  LTest: Boolean;
  LPage: TAbbyBillingPage;
  LDocument: TAbbyBillingDocument;
  LPdf: TMemoryStream;
  LHead: array[0..3] of Byte;
begin
  for LTest := False to True do
  begin
    LPage := FApi.Billings.List(LTest, TAbbyPageQuery.First(5));
    FApi.Billings.GetStatistics(LTest, TAbbyPageQuery.Empty);
    if Length(LPage.Items) = 0 then
      Continue;
    // A real document of each kind read through both routes.
    LDocument := FApi.Billings.Get(LPage.Items[0].Id);
    CheckEquals(LPage.Items[0].Id, LDocument.Id);
    if LDocument.&Type = cAbbyBillingTypeInvoice then
    begin
      FApi.Invoices.Get(LDocument.Id);
      FApi.Payments.List(LDocument.Id);
    end
    else if (LDocument.&Type = cAbbyBillingTypeEstimate) or (LDocument.&Type = cAbbyBillingTypePurchaseOrder) then
      FApi.Estimates.Get(LDocument.Id)
    else if LDocument.&Type = cAbbyBillingTypeAdvance then
      FApi.Advances.Get(LDocument.Id)
    else if LDocument.&Type = cAbbyBillingTypeCreditNote then
      FApi.CreditNotes.Get(LDocument.Id);
    if LDocument.State <> cAbbyBillingStateDraft then
    begin
      LPdf := TMemoryStream.Create;
      try
        FApi.Billings.Download(LDocument.Id, LPdf);
        CheckTrue(LPdf.Size > 4, 'A PDF');
        LPdf.Position := 0;
        LPdf.ReadBuffer(LHead, 4);
        CheckEquals('%PDF', Chr(LHead[0]) + Chr(LHead[1]) + Chr(LHead[2]) + Chr(LHead[3]));
      finally
        LPdf.Free;
      end;
    end;
  end;
end;

procedure TestLiveRead.TestCatalog;
var
  LPage: TAbbyProductPage;
begin
  LPage := FApi.Catalog.List(TAbbyPageQuery.First(5));
  if Length(LPage.Items) > 0 then
    FApi.Catalog.Get(LPage.Items[0].Id);
end;

procedure TestLiveRead.TestThemes;
var
  LThemes: TAbbyBillingThemeListItemArray;
begin
  LThemes := FApi.Themes.List;
  FApi.Themes.GetAssignments;
  if Length(LThemes) > 0 then
    FApi.Themes.Get(LThemes[0].Id);
  FApi.ThemeAssets.List(cAbbyThemeAssetCategoryLogo);
end;

procedure TestLiveRead.TestWebhooks;
begin
  FApi.Webhooks.List;
end;

procedure TestLiveRead.TestCustomers;
begin
  FApi.Customers.List(TAbbyPageQuery.First(5));
  FApi.Providers.List(TAbbyPageQuery.First(5));
end;

procedure TestLiveRead.TestAccounting;
begin
  try
    FApi.AccountingAccounts.List(TAbbyPageQuery.Empty);
    FApi.IncomeBook.List(TAbbyPageQuery.First(5));
    FApi.IncomeBook.GetStatistics(TAbbyPageQuery.Empty);
    FApi.PurchaseRegister.List(TAbbyPageQuery.First(5));
  except
    on E: EAbbyApi do
      if not Tolerated(E) then
        raise;
  end;
end;

procedure TestLiveRead.TestOpportunitiesAndTasks;
var
  LQuery: TAbbyPageQuery;
begin
  try
    FApi.Opportunities.List(TAbbyPageQuery.First(5));
    FApi.Opportunities.ListCategories;
    // /tasks pages by cursor: a limit, no page.
    LQuery := TAbbyPageQuery.Empty;
    LQuery.AddInt64('limit', 5);
    FApi.Tasks.List(LQuery);
  except
    on E: EAbbyApi do
      if not Tolerated(E) then
        raise;
  end;
end;

procedure TestLiveRead.TestEInvoicing;
begin
  try
    FApi.EInvoicing.ListIncomeFlows(TAbbyPageQuery.First(5));
  except
    on E: EAbbyApi do
      if not Tolerated(E) then
        raise;
  end;
end;

{ TestLiveWrite }

procedure TestLiveWrite.TestInvoiceLifecycle;
var
  LMe: TAbbyMe;
  LContact: TAbbyContact;
  LDraft, LFinal, LPaid: TAbbyBillingDocument;
  LLines: TAbbyUpdateLinesInput;
  LPdf: TMemoryStream;
  LPayments: TAbbyBillingPaymentArray;
  LStamp: string;
  LPaidAt: TDateTime;
begin
  LMe := FApi.Company.GetMe;
  if not (LMe.HasCompany and LMe.Company.IsInTestMode) then
    Fail('The company of the key is not in test mode: the lifecycle would make a real invoice');
  LStamp := FormatDateTime('yyyymmdd"-"hhnnss', Now);
  LContact := FApi.Contacts.Add(TAbbyContactInput.Make('SDK', 'Live test ' + LStamp));
  LDraft := FApi.Invoices.Add(LContact.Id);
  CheckEquals(cAbbyBillingStateDraft, LDraft.State);
  LLines := TAbbyUpdateLinesInput.Make;
  LLines.AddLine(TAbbyLineInput.Service('Abby SDK live test ' + LStamp, 1, cAbbyUnitHour, 1000, cAbbyVatFr2000));
  FApi.Billings.UpdateLines(LDraft.Id, LLines);
  LFinal := FApi.Billings.FinalizeChecked(LDraft.Id);
  CheckTrue(LFinal.Number <> '', 'Finalizing gives a number');
  // 10.00 without tax and 20 % VAT: 12.00, if amounts are cents.
  CheckEquals(1, Length(LFinal.Lines));
  CheckEquals(Int64(1000), LFinal.Lines[0].UnitPrice, 'unitPrice, in cents');
  CheckEquals(Int64(200), LFinal.Lines[0].VatAmount, 'vatAmount, in cents');
  CheckEquals(Int64(1200), LFinal.Lines[0].PriceWithTax, 'priceTotalTax, in cents');
  CheckEquals(Int64(1200), LFinal.Total.RemainingAmountWithTax, 'remainingAmountWithTax, in cents');
  LPdf := TMemoryStream.Create;
  try
    FApi.Billings.Download(LFinal.Id, LPdf);
    CheckTrue(LPdf.Size > 1000, 'A PDF');
  finally
    LPdf.Free;
  end;
  LPaidAt := AbbyUnixToDateTime(NowUnix - 3600);
  CheckEquals(Int64(1200), FApi.Payments.MarkAsPaid(LFinal.Id, LPaidAt, cAbbyPaymentMethodTransfer));
  LPaid := FApi.Invoices.Get(LFinal.Id);
  CheckEquals(cAbbyBillingStatePaid, LPaid.State);
  LPayments := FApi.Payments.List(LFinal.Id);
  CheckEquals(1, Length(LPayments));
  CheckEquals(Int64(1200), LPayments[0].Amount);
  CheckTrue(Abs(LPayments[0].ReceivedAt - LPaidAt) < 1, 'receivedAt reads back as the same day: '
    + AbbyTimestampToStr(LPayments[0].ReceivedAt) + ' for ' + AbbyTimestampToStr(LPaidAt));
  FApi.Billings.Archive(LFinal.Id);
end;

{$IFNDEF FPC}
type
  /// <summary>Records the deliveries a local port receives.</summary>
  TWebhookReceiver = class
  private
    FServer: TIdHTTPServer;
    FLock: TCriticalSection;
    FCount: Integer;
    FHeaders: TAbbyHttpHeaderArray;
    FBody: TBytes;
    procedure HandleRequest(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
      AResponseInfo: TIdHTTPResponseInfo);
  public
    constructor Create(APort: Integer);
    destructor Destroy; override;
    function Count: Integer;
    procedure Last(out AHeaders: TAbbyHttpHeaderArray; out ABody: TBytes);
  end;

constructor TWebhookReceiver.Create(APort: Integer);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FServer := TIdHTTPServer.Create(nil);
  FServer.OnCommandGet := HandleRequest;
  FServer.OnCommandOther := HandleRequest;
  with FServer.Bindings.Add do
  begin
    IP := '127.0.0.1';
    Port := APort;
  end;
  FServer.Active := True;
end;

destructor TWebhookReceiver.Destroy;
begin
  FServer.Active := False;
  FServer.Free;
  FLock.Free;
  inherited;
end;

procedure TWebhookReceiver.HandleRequest(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
  AResponseInfo: TIdHTTPResponseInfo);
var
  LBody: TBytes;
  LHeaders: TAbbyHttpHeaderArray;
  I: Integer;
begin
  LBody := nil;
  if Assigned(ARequestInfo.PostStream) then
  begin
    ARequestInfo.PostStream.Position := 0;
    SetLength(LBody, ARequestInfo.PostStream.Size);
    if Length(LBody) > 0 then
      ARequestInfo.PostStream.ReadBuffer(LBody[0], Length(LBody));
  end;
  LHeaders := nil;
  SetLength(LHeaders, ARequestInfo.RawHeaders.Count);
  for I := 0 to ARequestInfo.RawHeaders.Count - 1 do
    LHeaders[I] := TAbbyHttpHeader.Create(ARequestInfo.RawHeaders.Names[I],
      ARequestInfo.RawHeaders.Values[ARequestInfo.RawHeaders.Names[I]]);
  FLock.Enter;
  try
    Inc(FCount);
    FHeaders := LHeaders;
    FBody := LBody;
  finally
    FLock.Leave;
  end;
  AResponseInfo.ResponseNo := 200;
  AResponseInfo.ContentText := 'ok';
end;

function TWebhookReceiver.Count: Integer;
begin
  FLock.Enter;
  try
    Result := FCount;
  finally
    FLock.Leave;
  end;
end;

procedure TWebhookReceiver.Last(out AHeaders: TAbbyHttpHeaderArray; out ABody: TBytes);
begin
  FLock.Enter;
  try
    AHeaders := Copy(FHeaders);
    ABody := Copy(FBody);
  finally
    FLock.Leave;
  end;
end;
{$ENDIF}

procedure TestLiveWrite.TestWebhookDelivery;
{$IFNDEF FPC}
var
  LUrl, LNames: string;
  LPort: Integer;
  LReceiver: TWebhookReceiver;
  LInput: TAbbyWebhookInput;
  LCreated: TAbbyCreatedWebhook;
  LSent: TAbbyWebhookTestSend;
  LHeaders: TAbbyHttpHeaderArray;
  LBody: TBytes;
  LDeadline: Int64;
  I: Integer;
{$ENDIF}
begin
  {$IFDEF FPC}
  // The receiver uses Indy's server: Delphi only.
  {$ELSE}
  LUrl := GetEnvironmentVariable('ABBY_WEBHOOK_URL');
  if LUrl = '' then
    Exit; // No public URL: nothing to test, by choice.
  if not TryStrToInt(GetEnvironmentVariable('ABBY_WEBHOOK_PORT'), LPort) then
    Fail('ABBY_WEBHOOK_URL needs ABBY_WEBHOOK_PORT, the local port it forwards to');
  LReceiver := TWebhookReceiver.Create(LPort);
  try
    LInput := TAbbyWebhookInput.Empty;
    LInput.Url := LUrl;
    LInput.Description := 'Abby SDK live test';
    LInput.Events := AbbyStrings([cAbbyWebhookEventTaskCreated]);
    LCreated := FApi.Webhooks.Add(LInput);
    try
      CheckTrue(LCreated.IsSigned, 'A /v2 webhook has a secret');
      LSent := FApi.Webhooks.SendTest(LCreated.Id);
      CheckEquals(cAbbyWebhookTestSendOutcomeResponse, LSent.Outcome, 'The receiver answered');
      LDeadline := UptimeMs + 10000;
      while (LReceiver.Count = 0) and (UptimeMs < LDeadline) do
        Sleep(50);
      CheckTrue(LReceiver.Count > 0, 'The delivery reached the local port');
      LReceiver.Last(LHeaders, LBody);
      CheckEquals(cAbbyWebhookEventTest, TAbbyWebhooks.ParseEvent(LBody).&Type);
      if not TAbbyWebhooks.IsValid(LBody, AbbyFindHeader(LHeaders, cAbbyWebhookIdHeader),
        AbbyFindHeader(LHeaders, cAbbyWebhookTimestampHeader), AbbyFindHeader(LHeaders, cAbbyWebhookSignatureHeader),
        LCreated.Secret, NowUnix) then
      begin
        LNames := '';
        for I := 0 to High(LHeaders) do
          LNames := LNames + ' ' + LHeaders[I].Name;
        Fail('The delivery does not verify as Standard Webhooks; it came with these headers:' + LNames);
      end;
      TAbbyWebhooks.VerifyRequest(LBody, LHeaders, LCreated.Secret);
    finally
      FApi.Webhooks.Delete(LCreated.Id);
    end;
  finally
    LReceiver.Free;
  end;
  {$ENDIF}
end;

initialization
  if HasLiveOption('--live') or HasLiveOption('--live-write') then
    RegisterAbbyTest('Live', TestLiveRead);
  if HasLiveOption('--live-write') then
    RegisterAbbyTest('Live', TestLiveWrite);

end.
