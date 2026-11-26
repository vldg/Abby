unit Test.Abby.Billings;

{
  The Billings group: the merged document record, the line bodies, the
  finalization, the PDF download and the sending by email.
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
  Abby.Types, Abby.Json, Abby.Query, Abby.Http, Abby.Http.Simulated, Abby.Client,
  Abby.Models.Common, Abby.Models.Billings, Abby.Api.Billings, Test.Abby.ApiCase;

type
  TestBillings = class(TApiTestCase)
  published
    procedure TestGetInvoice;
    procedure TestGetEstimate;
    procedure TestList;
    procedure TestUpdateLines;
    procedure TestLineRequiredFields;
    procedure TestLineNulls;
    procedure TestFinalizeSendsNoBody;
    procedure TestFinalizeNotRetried;
    procedure TestFinalizeChecked;
    procedure TestDownload;
    procedure TestDownloadError;
    procedure TestSendByEmail;
    procedure TestFractionalCentsRaise;
    procedure TestArchive;
  end;

implementation

uses
  Test.Abby.Support;

procedure TestBillings.TestGetInvoice;
var
  LDocument: TAbbyBillingDocument;
  LLine: TAbbyBillingLine;
begin
  FSimulated.Plan('GET', Url('/v2/billing/inv-1'), 200, InvoiceJson(cAbbyBillingStateDraft, False));
  LDocument := FApi.Billings.Get('inv-1');
  CheckEquals('inv-1', LDocument.Id);
  CheckEquals('', LDocument.Number, 'A draft has no number');
  CheckEquals(cAbbyBillingTypeInvoice, LDocument.&Type);
  CheckEquals(cAbbyBillingStateDraft, LDocument.State);
  CheckEquals(cAbbyLocaleFr, LDocument.Locale);
  CheckEquals(cAbbyCurrencyEur, LDocument.CurrencyCode);
  CheckTrue(LDocument.Test);
  CheckEquals('Jean Dupont', LDocument.Customer.Name);
  CheckEquals('ct-1', LDocument.Customer.ContactId);
  CheckTrue(LDocument.Customer.HasBillingAddress);
  CheckEquals('1 rue de la Paix', LDocument.Customer.BillingAddress.Line1);
  CheckEquals('', LDocument.Customer.BillingAddress.Line2);
  CheckFalse(LDocument.Customer.HasDeliveryAddress);
  CheckTrue(LDocument.Customer.DeliveryAddressIsSame);
  CheckEquals('2025-11-18T00:00:00.000Z', AbbyTimestampToStr(LDocument.EmittedAt));
  CheckEquals('2025-11-18T01:00:00.000Z', AbbyTimestampToStr(LDocument.UpdatedAt));
  CheckEquals('2025-11-17T00:00:00.000Z', AbbyTimestampToStr(LDocument.DeliveryDate));
  CheckEquals('2025-12-18T00:00:00.000Z', AbbyTimestampToStr(LDocument.DueAt));
  CheckTrue(LDocument.PaidAt = 0);
  CheckTrue(LDocument.FinalizedAt = 0);
  CheckFalse(LDocument.Finalizable);
  CheckTrue(LDocument.IsEditable);
  CheckTrue(LDocument.IsDeletable);
  CheckEquals(cAbbyPaymentDelayThirtyDays, LDocument.PaymentDelay);
  CheckEquals(1, Length(LDocument.FinalizeRequirements));
  CheckEquals(cAbbyRequirementValidLines, LDocument.FinalizeRequirements[0].Name);
  CheckEquals('hasValidLines: The document needs a valid line',
    AbbyRequirementsText(LDocument.FinalizeRequirements));
  CheckEquals(1, Length(LDocument.Warnings));
  CheckEquals('No delivery date', LDocument.Warnings[0].Title);
  CheckEquals('AC-2026-001', LDocument.AdvanceNumbers[0]);
  CheckFalse(LDocument.HasDiscount, 'A null discount');

  CheckEquals(1, Length(LDocument.Lines));
  LLine := LDocument.Lines[0];
  CheckEquals('Consulting', LLine.Designation);
  CheckEquals('1.5', LLine.Quantity.ToString);
  CheckEquals(cAbbyUnitDay, LLine.QuantityUnit);
  CheckEquals(cAbbyProductTypeServiceDelivery, LLine.&Type);
  CheckEquals(cAbbyVatFr2000, LLine.VatCode);
  CheckEquals(Int64(50000), LLine.UnitPrice);
  CheckEquals(Int64(50000), LLine.UnitPriceWithoutTax);
  CheckEquals(Int64(75000), LLine.PriceWithoutTaxBeforeDiscount);
  CheckTrue(LLine.HasDiscount);
  CheckEquals(cAbbyDiscountPercentage, LLine.Discount.Mode);
  CheckEquals(Int64(1000), LLine.Discount.Amount);
  CheckEquals(Int64(7500), LLine.DiscountAmount);
  CheckEquals(Int64(13500), LLine.VatAmount);
  CheckEquals(Int64(81000), LLine.PriceWithTax);
  CheckTrue(AbbyCentsToCurrency(LLine.PriceWithTax) = 810);

  CheckEquals(Int64(67500), LDocument.Total.AmountWithoutTaxAfterDiscount);
  CheckEquals(Int64(81000), LDocument.Total.AmountWithTaxAfterDiscount);
  CheckEquals(Int64(81000), LDocument.Total.RemainingAmountWithTax);
  CheckEquals(Int64(81000), LDocument.Total.RemainingToReconcile);
  CheckEquals(Int64(0), LDocument.Total.RemainingAmountToBill, 'An estimate field');
  CheckEquals(1, Length(LDocument.Total.VatDetails));
  CheckEquals('20', LDocument.Total.VatDetails[0].VatRate.ToString);
  CheckEquals('tok-1', LDocument.Customer.Json.GetString('token'),
    'A field the record does not carry stays readable');
end;

procedure TestBillings.TestGetEstimate;
var
  LDocument: TAbbyBillingDocument;
begin
  FSimulated.Plan('GET', Url('/v2/billing/est-1'), 200,
    '{"id":"est-1","number":"D-2026-004","type":"estimate","state":"signed",'
    + '"customer":{"id":"cus-2","organizationId":"org-1","name":"Atelier Dupont SARL","test":false},'
    + '"locale":"en","emittedAt":1763424000,"finalizable":false,"test":false,"currencyCode":"EUR",'
    + '"signedAt":1763510400,"expiredAt":1766016000,"withElectronicSignature":true,'
    + '"total":{"amountWithoutTaxBeforeDiscount":100000,"amountWithoutTaxAfterDiscount":100000,'
    + '"amountWithTaxAfterDiscount":120000,"remainingAmountWithoutTax":70000,'
    + '"remainingAmountWithTax":84000,"remainingAmountToBill":70000,"billedAmountWithoutTax":30000,'
    + '"billedAmountWithTax":36000,"vatDetails":[]},"lines":[]}');
  LDocument := FApi.Billings.Get('est-1');
  CheckEquals(cAbbyBillingTypeEstimate, LDocument.&Type);
  CheckEquals(cAbbyBillingStateSigned, LDocument.State);
  CheckEquals('D-2026-004', LDocument.Number);
  CheckEquals('org-1', LDocument.Customer.OrganizationId);
  CheckEquals('2025-11-19T00:00:00.000Z', AbbyTimestampToStr(LDocument.SignedAt));
  CheckTrue(LDocument.RefundAt = 0, 'A credit note field');
  CheckEquals(Int64(70000), LDocument.Total.RemainingAmountToBill);
  CheckEquals(Int64(36000), LDocument.Total.BilledAmountWithTax);
  CheckEquals(0, Length(LDocument.Lines));
  CheckTrue(LDocument.Json.GetBoolean('withElectronicSignature'));
end;

procedure TestBillings.TestList;
var
  LQuery: TAbbyPageQuery;
  LPage: TAbbyBillingPage;
begin
  FSimulated.Plan('GET', Url('/v2/billings?page=1&limit=20&state=draft&state=finalized'
    + '&range=2026-01-01&range=2026-03-31&rangeType=emittedAt&test=false'), 200,
    '{"countWithoutFilters":9,"totalDocs":1,"limit":20,"totalPages":1,"hasNextPage":false,'
    + '"hasPrevPage":false,"nextPage":null,"page":1,"prevPage":null,"docs":[{"id":"inv-1",'
    + '"number":"F-2026-001","type":"invoice","state":"finalized","emittedAt":1763424000,'
    + '"customer":{"id":"cus-1","name":"Jean Dupont","test":false},'
    + '"totalAmountWithoutTaxAfterDiscount":67500,"totalAmountWithTaxAfterDiscount":81000,'
    + '"remainingAmountWithTax":81000,"remainingReconciliateAmount":81000,"isDeletable":false,'
    + '"finalizable":false,"currencyCode":"EUR","compatibilityVersion":"V3",'
    + '"createdAt":1763424000,"updatedAt":1763424000}]}');
  LQuery := TAbbyPageQuery.First(20);
  LQuery.AddValues('state', [cAbbyBillingStateDraft, cAbbyBillingStateFinalized]);
  LQuery.SetRange(cAbbyRangeEmittedAt, EncodeDate(2026, 1, 1), EncodeDate(2026, 3, 31));
  LQuery.AddBoolean('test', True);
  LPage := FApi.Billings.List(False, LQuery);
  CheckEquals(1, Length(LPage.Items));
  CheckEquals('F-2026-001', LPage.Items[0].Number);
  CheckEquals('Jean Dupont', LPage.Items[0].Customer.Name);
  CheckEquals(Int64(81000), LPage.Items[0].TotalAmountWithTaxAfterDiscount);
  CheckEquals(Int64(81000), LPage.Items[0].RemainingToReconcile);
  CheckEquals(Int64(9), LPage.CountWithoutFilters);
  CheckEquals('true', LQuery.Param('test'), 'The caller''s query is left as it was');
end;

procedure TestBillings.TestUpdateLines;
var
  LLines: TAbbyUpdateLinesInput;
  LLine: TAbbyLineInput;
begin
  FSimulated.Plan('PATCH', Url('/v2/billing/inv-1/lines'), 200, InvoiceJson(cAbbyBillingStateDraft, True));
  LLines := TAbbyUpdateLinesInput.Make;
  LLine := TAbbyLineInput.Service('Consulting', TAbbyDecimal.FromString('1.50'), cAbbyUnitDay,
    50000, cAbbyVatFr2000);
  LLine.Discount := TAbbyDiscount.Percentage(1000);
  LLine.Reference := 'CONS';
  LLines.AddLine(LLine);
  LLines.AddLine(TAbbyLineInput.Goods('Cable', 3, cAbbyUnitUnit, 1999, cAbbyVatFr2000));
  LLines.SetDiscount(TAbbyDiscount.FixedAmount(500));
  CheckTrue(FApi.Billings.UpdateLines('inv-1', LLines).Finalizable);
  CheckEquals('PATCH', Request(0).Method);
  CheckBody(0, '{"lines":[{"designation":"Consulting","quantity":1.5,"quantityUnit":"day",'
    + '"unitPrice":50000,"type":"service_delivery","vatCode":"FR_2000","reference":"CONS",'
    + '"discount":{"mode":"PERCENTAGE","amount":1000}},{"designation":"Cable","quantity":3,'
    + '"quantityUnit":"unit","unitPrice":1999,"type":"sale_of_goods","vatCode":"FR_2000"}],'
    + '"discount":{"mode":"AMOUNT","amount":500}}');
end;

procedure TestBillings.TestLineRequiredFields;
var
  LLines: TAbbyUpdateLinesInput;
  LLine: TAbbyLineInput;
begin
  LLine := TAbbyLineInput.Empty;
  LLine.Designation := 'Consulting';
  LLine.UnitPrice := 50000;
  LLine.Quantity := TAbbyDecimal.FromInt64(1);
  LLine.QuantityUnit := cAbbyUnitDay;
  LLines := TAbbyUpdateLinesInput.Make;
  LLines.AddLine(LLine);
  try
    FApi.Billings.UpdateLines('inv-1', LLines);
    Fail('type is required');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, '"type"'), E.Message);
  end;
  CheckEquals(0, RequestCount, 'Nothing was sent');
  try
    LLine.Quantity := TAbbyDecimal.Null;
    Fail('A null quantity');
  except
    on EAbby do
      ;
  end;
end;

procedure TestBillings.TestLineNulls;
var
  LLine: TAbbyLineInput;
begin
  LLine := TAbbyLineInput.Make('Travel costs', TAbbyDecimal.FromInt64(1), cAbbyUnitFixedRate, 12000,
    cAbbyProductTypeDisbursement, '');
  CheckFalse(alfVatCode in LLine.AssignedFields, 'An empty VAT code is not sent');
  LLine.Clear(alfQuantityUnit);
  CheckEquals(CanonicalJson('{"designation":"Travel costs","quantity":1,"quantityUnit":null,'
    + '"unitPrice":12000,"type":"disbursement"}'), CanonicalJson(LLine.ToJson.ToJson));
  try
    LLine.Clear(alfUnitPrice);
    Fail('unitPrice does not accept null');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'unitPrice'), E.Message);
  end;
end;

procedure TestBillings.TestFinalizeSendsNoBody;
var
  LDocument: TAbbyBillingDocument;
begin
  FSimulated.Plan('PATCH', Url('/v2/billing/inv-1/finalize'), 200,
    InvoiceJson(cAbbyBillingStateFinalized, False, 81000, 'F-2026-001'));
  LDocument := FApi.Billings.Finalize('inv-1');
  CheckEquals('F-2026-001', LDocument.Number);
  CheckEquals(cAbbyBillingStateFinalized, LDocument.State);
  CheckNoBody(0);
end;

procedure TestBillings.TestFinalizeNotRetried;
begin
  FSimulated.Plan('PATCH', Url('/v2/billing/inv-1/finalize'), 503,
    '{"statusCode":503,"message":"Service Unavailable","retryAfterSeconds":1}');
  try
    FApi.Billings.Finalize('inv-1');
    Fail('A 503 on a PATCH must raise');
  except
    on E: EAbbyApi do
      CheckEquals(503, E.Status);
  end;
  CheckEquals(1, RequestCount, 'A state change is never resent after a server error');
end;

procedure TestBillings.TestFinalizeChecked;
begin
  FSimulated.Plan('GET', Url('/v2/billing/inv-1'), 200, InvoiceJson(cAbbyBillingStateDraft, False));
  try
    FApi.Billings.FinalizeChecked('inv-1');
    Fail('A draft that is not finalizable');
  except
    on E: EAbbyNotFinalizable do
    begin
      CheckEquals('inv-1', E.DocumentId);
      CheckEquals(1, Length(E.Requirements));
      CheckTrue(TextContains(E.Message, cAbbyRequirementValidLines), E.Message);
    end;
  end;
  CheckEquals(1, RequestCount, 'Only the read was sent');

  FSimulated.Plan('GET', Url('/v2/billing/inv-1'), 200, InvoiceJson(cAbbyBillingStateDraft, True));
  FSimulated.Plan('PATCH', Url('/v2/billing/inv-1/finalize'), 200,
    InvoiceJson(cAbbyBillingStateFinalized, False, 81000, 'F-2026-001'));
  CheckEquals('F-2026-001', FApi.Billings.FinalizeChecked('inv-1').Number);
  CheckEquals(3, RequestCount);
end;

procedure TestBillings.TestDownload;
var
  LStream: TMemoryStream;
  LFileName: string;
  LPdf: TBytes;
begin
  LPdf := BytesOf([$25, $50, $44, $46, $2D, $31, $2E, $37, $0A, $00, $FF]);
  FSimulated.PlanBytes('GET', Url('/v2/billing/inv-1/download?locale=en'), 200, LPdf,
    AbbyHeaders(['Content-Type', 'application/pdf',
      'Content-Disposition', 'attachment; filename="F-2026-001.pdf"']));
  LStream := TMemoryStream.Create;
  try
    LStream.WriteBuffer(LPdf[0], 2);
    LFileName := FApi.Billings.Download('inv-1', LStream, cAbbyLocaleEn);
    CheckEquals('F-2026-001.pdf', LFileName);
    CheckEquals(Int64(2 + Length(LPdf)), Int64(LStream.Size), 'Written from the stream''s position');
    CheckEquals($FF, PByte(PAnsiChar(LStream.Memory) + LStream.Size - 1)^, 'Binary bytes kept');
  finally
    LStream.Free;
  end;
  CheckEquals('application/pdf, application/json', Request(0).Header('Accept'));
  CheckEquals('Bearer suk_test', Request(0).Header('Authorization'));
end;

procedure TestBillings.TestDownloadError;
var
  LStream: TMemoryStream;
begin
  FSimulated.Plan('GET', Url('/v2/billing/nope/download'), 404,
    '{"statusCode":404,"message":"Billing document not found"}',
    AbbyHeaders(['Content-Type', 'application/json']));
  LStream := TMemoryStream.Create;
  try
    try
      FApi.Billings.Download('nope', LStream);
      Fail('A 404 must raise');
    except
      on E: EAbbyApi do
        CheckTrue(E.Kind = aekNotFound);
    end;
    CheckEquals(Int64(0), Int64(LStream.Size), 'Nothing written');
  finally
    LStream.Free;
  end;
end;

procedure TestBillings.TestSendByEmail;
var
  LInput: TAbbySendByEmailInput;
begin
  FSimulated.Plan('POST', Url('/v2/billing/inv-1/send-by-email'), 201, '');
  LInput := TAbbySendByEmailInput.Make(['jean.dupont@example.test'], 'Invoice F-2026-001',
    '<p>Please find the invoice attached.</p>');
  FApi.Billings.SendByEmail('inv-1', LInput);
  CheckBody(0, '{"emails":["jean.dupont@example.test"],"subject":"Invoice F-2026-001",'
    + '"content":"<p>Please find the invoice attached.</p>"}');
  LInput.InCopy := False;
  CheckEquals(CanonicalJson('{"emails":["jean.dupont@example.test"],"subject":"Invoice F-2026-001",'
    + '"content":"<p>Please find the invoice attached.</p>","inCopy":false}'),
    CanonicalJson(LInput.ToJson.ToJson), 'inCopy once assigned, even to False');
  LInput.Emails := nil;
  try
    LInput.ToJson;
    Fail('No address');
  except
    on EAbby do
      ;
  end;
end;

procedure TestBillings.TestFractionalCentsRaise;
begin
  FSimulated.Plan('GET', Url('/v2/billing/inv-1'), 200,
    StringReplace(InvoiceJson(cAbbyBillingStateDraft, True), '"vatAmount":13500', '"vatAmount":135.5', []));
  try
    FApi.Billings.Get('inv-1');
    Fail('An amount with a fraction is not cents');
  except
    on E: EAbbyJson do
      CheckTrue(TextContains(E.Message, 'vatAmount'), E.Message);
  end;
end;

procedure TestBillings.TestArchive;
begin
  FSimulated.Plan('PATCH', Url('/v2/billing/inv-1/archive'), 200,
    StringReplace(InvoiceJson(cAbbyBillingStatePaid, False, 0), '"archivedAt":null',
      '"archivedAt":1763510400', []));
  CheckEquals('2025-11-19T00:00:00.000Z', AbbyTimestampToStr(FApi.Billings.Archive('inv-1').ArchivedAt));
  CheckNoBody(0);
  try
    FApi.Billings.Get('');
    Fail('An empty ID');
  except
    on EAbby do
      ;
  end;
end;

initialization
  RegisterAbbyTest('Resources', TestBillings);

end.
