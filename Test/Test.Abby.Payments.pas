unit Test.Abby.Payments;

{
  The Payments group, and the whole invoice lifecycle the phase 2 slice
  covers: draft, lines, finalization, PDF, payment.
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
  Abby.Types, Abby.Json, Abby.Http, Abby.Http.Simulated, Abby.Client, Abby.Models.Common, Abby.Models.Billings,
  Abby.Models.Payments, Test.Abby.ApiCase;

type
  TestPayments = class(TApiTestCase)
  published
    procedure TestReconcile;
    procedure TestReconcileNeedsPayments;
    procedure TestReconcileNotRetried;
    procedure TestList;
    procedure TestMarkAsPaid;
    procedure TestMarkAsPaidNothingLeft;
    procedure TestMarkAsUnpaid;
  end;

  TestLifecycle = class(TApiTestCase)
  published
    procedure TestInvoiceLifecycle;
  end;

implementation

uses
  Test.Abby.Support;

const
  cReconcilePath = '/v2/accounting-billing/invoice/inv-1/reconciliate';

procedure TestPayments.TestReconcile;
var
  LPayments: TAbbyPaymentInputArray;
begin
  FSimulated.Plan('POST', Url(cReconcilePath), 201, '');
  LPayments := nil;
  SetLength(LPayments, 2);
  LPayments[0] := TAbbyPaymentInput.Make(50000, EncodeDate(2026, 11, 18), cAbbyPaymentMethodTransfer);
  LPayments[0].TransactionId := 'tx-1';
  LPayments[1] := TAbbyPaymentInput.Make(31000, EncodeDate(2026, 11, 20) + EncodeTime(14, 30, 0, 0),
    cAbbyPaymentMethodOther);
  LPayments[1].OtherMethod := 'Lydia';
  LPayments[1].HasRegulations := True;
  LPayments[1].Regulations.Commission := TAbbyDecimal.FromInt64(120);
  CheckEquals(Int64(81000), AbbyPaymentsTotal(LPayments));
  FApi.Payments.Reconcile('inv-1', LPayments);
  CheckBody(0, '{"payments":[{"amount":50000,"receivedAt":"2026-11-18T00:00:00.000Z",'
    + '"method":"transfer","transactionId":"tx-1"},{"amount":31000,'
    + '"receivedAt":"2026-11-20T14:30:00.000Z","method":"other","otherMethod":"Lydia",'
    + '"regulations":{"commission":120}}]}');
end;

procedure TestPayments.TestReconcileNeedsPayments;
var
  LPayments: TAbbyPaymentInputArray;
begin
  LPayments := nil;
  try
    FApi.Payments.Reconcile('inv-1', LPayments);
    Fail('No payment');
  except
    on EAbby do
      ;
  end;
  SetLength(LPayments, 1);
  LPayments[0] := TAbbyPaymentInput.Make(81000, 0, cAbbyPaymentMethodCash);
  try
    FApi.Payments.Reconcile('inv-1', LPayments);
    Fail('No date');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'date'), E.Message);
  end;
  CheckEquals(0, RequestCount);
end;

procedure TestPayments.TestReconcileNotRetried;
var
  LPayments: TAbbyPaymentInputArray;
begin
  FSimulated.Plan('POST', Url(cReconcilePath), 502, '');
  LPayments := nil;
  SetLength(LPayments, 1);
  LPayments[0] := TAbbyPaymentInput.Make(81000, EncodeDate(2026, 11, 18), cAbbyPaymentMethodTransfer);
  try
    FApi.Payments.Reconcile('inv-1', LPayments);
    Fail('A 502 must raise');
  except
    on E: EAbbyApi do
      CheckEquals(502, E.Status);
  end;
  CheckEquals(1, RequestCount, 'Recording payments twice would be worse than an error');
end;

procedure TestPayments.TestList;
var
  LPayments: TAbbyBillingPaymentArray;
begin
  FSimulated.Plan('GET', Url('/v2/accounting-billing/inv-1/payments'), 200,
    '[{"id":"pay-1","amount":50000,"paymentMethod":"transfer","receivedAt":1763424000,'
    + '"transactionId":"tx-1","regulations":{"commission":0,"lossOfValueChangeRate":0}},'
    + '{"id":"pay-2","amount":31000,"paymentMethod":"cheque","receivedAt":"2026-11-20T14:30:00.000Z",'
    + '"regulations":null}]');
  LPayments := FApi.Payments.List('inv-1');
  CheckEquals(2, Length(LPayments));
  CheckEquals(Int64(50000), LPayments[0].Amount);
  CheckEquals(cAbbyPaymentMethodTransfer, LPayments[0].Method);
  CheckEquals('2025-11-18T00:00:00.000Z', AbbyTimestampToStr(LPayments[0].ReceivedAt),
    'Unix seconds, as the spec says');
  CheckEquals('0', LPayments[0].Regulations.Commission.ToString);
  CheckEquals('2026-11-20T14:30:00.000Z', AbbyTimestampToStr(LPayments[1].ReceivedAt),
    'ISO 8601, as the docs show');
  CheckTrue(LPayments[1].Regulations.Commission.IsNull);
end;

procedure TestPayments.TestMarkAsPaid;
begin
  FSimulated.Plan('GET', Url('/v2/billing/inv-1'), 200,
    InvoiceJson(cAbbyBillingStateFinalized, False, 81000, 'F-2026-001'));
  FSimulated.Plan('POST', Url(cReconcilePath), 201, '');
  CheckEquals(Int64(81000), FApi.Payments.MarkAsPaid('inv-1', EncodeDate(2026, 11, 18),
    cAbbyPaymentMethodTransfer));
  CheckEquals(2, RequestCount);
  CheckBody(1, '{"payments":[{"amount":81000,"receivedAt":"2026-11-18T00:00:00.000Z",'
    + '"method":"transfer"}]}');
end;

procedure TestPayments.TestMarkAsPaidNothingLeft;
begin
  FSimulated.Plan('GET', Url('/v2/billing/inv-1'), 200,
    InvoiceJson(cAbbyBillingStatePaid, False, 0, 'F-2026-001'));
  try
    FApi.Payments.MarkAsPaid('inv-1', EncodeDate(2026, 11, 18), cAbbyPaymentMethodTransfer);
    Fail('A paid invoice');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'paid'), E.Message);
  end;
  CheckEquals(1, RequestCount, 'No reconciliation sent');
  try
    FApi.Payments.MarkAsPaid('inv-1', 0, cAbbyPaymentMethodTransfer);
    Fail('No date');
  except
    on EAbby do
      ;
  end;
  CheckEquals(1, RequestCount, 'Checked before reading the invoice');
end;

procedure TestPayments.TestMarkAsUnpaid;
begin
  FSimulated.Plan('POST', Url('/v2/accounting-billing/invoice/inv-1/mark-as-unpaid'), 201, '');
  FApi.Payments.MarkAsUnpaid('inv-1');
  CheckNoBody(0);
end;

procedure TestLifecycle.TestInvoiceLifecycle;
var
  LDraft, LFinal: TAbbyBillingDocument;
  LLines: TAbbyUpdateLinesInput;
  LPdf: TMemoryStream;
  I: Integer;
const
  cExpected: array[0..7] of string = (
    'POST /v2/billing/invoice/ct-1',
    'PATCH /v2/billing/inv-1/lines',
    'GET /v2/billing/inv-1',
    'PATCH /v2/billing/inv-1/finalize',
    'GET /v2/billing/inv-1/download',
    'GET /v2/billing/inv-1',
    'POST /v2/accounting-billing/invoice/inv-1/reconciliate',
    'GET /v2/billing/invoice/inv-1');
begin
  FSimulated.Plan('POST', Url('/v2/billing/invoice/ct-1'), 201, InvoiceJson(cAbbyBillingStateDraft, False));
  FSimulated.Plan('PATCH', Url('/v2/billing/inv-1/lines'), 200, InvoiceJson(cAbbyBillingStateDraft, True));
  FSimulated.Plan('GET', Url('/v2/billing/inv-1'), 200, InvoiceJson(cAbbyBillingStateDraft, True));
  FSimulated.Plan('PATCH', Url('/v2/billing/inv-1/finalize'), 200,
    InvoiceJson(cAbbyBillingStateFinalized, False, 81000, 'F-2026-001'));
  FSimulated.PlanBytes('GET', Url('/v2/billing/inv-1/download'), 200, BytesOf([$25, $50, $44, $46]),
    AbbyHeaders(['Content-Disposition', 'attachment; filename="F-2026-001.pdf"']));
  FSimulated.Plan('GET', Url('/v2/billing/inv-1'), 200,
    InvoiceJson(cAbbyBillingStateFinalized, False, 81000, 'F-2026-001'));
  FSimulated.Plan('POST', Url(cReconcilePath), 201, '');
  FSimulated.Plan('GET', Url('/v2/billing/invoice/inv-1'), 200,
    InvoiceJson(cAbbyBillingStatePaid, False, 0, 'F-2026-001'));

  LDraft := FApi.Invoices.Add('ct-1');
  CheckFalse(LDraft.Finalizable, 'An empty draft');
  LLines := TAbbyUpdateLinesInput.Make;
  LLines.AddLine(TAbbyLineInput.Service('Consulting', TAbbyDecimal.FromString('1.5'), cAbbyUnitDay,
    50000, cAbbyVatFr2000));
  CheckTrue(FApi.Billings.UpdateLines(LDraft.Id, LLines).Finalizable);
  LFinal := FApi.Billings.FinalizeChecked(LDraft.Id);
  CheckEquals('F-2026-001', LFinal.Number);
  LPdf := TMemoryStream.Create;
  try
    CheckEquals('F-2026-001.pdf', FApi.Billings.Download(LFinal.Id, LPdf));
    CheckEquals(Int64(4), Int64(LPdf.Size));
  finally
    LPdf.Free;
  end;
  CheckEquals(Int64(81000), FApi.Payments.MarkAsPaid(LFinal.Id, EncodeDate(2026, 11, 18),
    cAbbyPaymentMethodTransfer));
  CheckEquals(cAbbyBillingStatePaid, FApi.Invoices.Get(LFinal.Id).State);

  CheckEquals(Length(cExpected), RequestCount);
  for I := 0 to High(cExpected) do
  begin
    CheckEquals(Copy(cExpected[I], 1, Pos(' ', cExpected[I]) - 1), Request(I).Method, cExpected[I]);
    CheckEquals(cAbbyBaseURL + Copy(cExpected[I], Pos(' ', cExpected[I]) + 1, MaxInt),
      Request(I).URL, cExpected[I]);
  end;
  CheckEquals(0, FSimulated.Remaining, 'Every planned response was used');
end;

initialization
  RegisterAbbyTest('Resources', TestPayments);
  RegisterAbbyTest('Resources', TestLifecycle);

end.
