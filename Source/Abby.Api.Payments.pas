unit Abby.Api.Payments;

{
  Payments group of the Abby API (the "accounting billing" routes).
  ------------------------------------------------------------------
    POST /v2/accounting-billing/invoice/<id>/reconciliate     Reconcile
    POST /v2/accounting-billing/advance/<id>/reconciliate     ReconcileAdvance
    GET  /v2/accounting-billing/<id>/payments                 List
    POST /v2/accounting-billing/invoice/<id>/mark-as-unpaid   MarkAsUnpaid

  Reconciling records the payments of a finalized invoice or advance and
  marks it paid. Their amounts must add up exactly to the document's
  Total.RemainingAmountWithTax; MarkAsPaid reads it and records one
  payment of that amount.

  These POST routes are resent after a 429 only, never after a server
  error or a lost connection: a second reconciliation would record the
  payments twice.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  Abby.Types, Abby.Client, Abby.Models.Payments;

type
  TAbbyPaymentsApi = class
  private
    FClient: TAbbyClient;
    function PaymentPath(const APrefix, AId, ASuffix: string): string;
  public
    constructor Create(AClient: TAbbyClient);
    /// <summary>
    ///   Records the payments of a finalized invoice and marks it paid.
    ///   POST /v2/accounting-billing/invoice/(invoiceId)/reconciliate
    /// </summary>
    /// <exception cref="EAbby">APayments is empty; nothing was sent.</exception>
    procedure Reconcile(const AInvoiceId: string; const APayments: TAbbyPaymentInputArray);
    /// <summary>POST /v2/accounting-billing/advance/(advanceId)/reconciliate</summary>
    procedure ReconcileAdvance(const AAdvanceId: string; const APayments: TAbbyPaymentInputArray);
    /// <summary>
    ///   Reads the invoice, and records one payment of its whole remaining
    ///   amount with tax. Returns that amount, in cents.
    /// </summary>
    /// <exception cref="EAbby">Nothing remains to be paid; nothing was sent.</exception>
    function MarkAsPaid(const AInvoiceId: string; AReceivedAt: TDateTime;
      const AMethod: string): TAbbyCents;
    /// <summary>
    ///   The payments of an invoice, an advance or a credit note.
    ///   GET /v2/accounting-billing/(invoiceId)/payments
    /// </summary>
    function List(const ADocumentId: string): TAbbyBillingPaymentArray;
    /// <summary>
    ///   Removes the payments of an invoice and resets its paid state.
    ///   POST /v2/accounting-billing/invoice/(invoiceId)/mark-as-unpaid
    /// </summary>
    procedure MarkAsUnpaid(const AInvoiceId: string);
    property Client: TAbbyClient read FClient;
  end;

implementation

uses
  SysUtils, Abby.Json, Abby.Models.Base, Abby.Models.Billings;

constructor TAbbyPaymentsApi.Create(AClient: TAbbyClient);
begin
  inherited Create;
  if not Assigned(AClient) then
    raise EAbby.Create('TAbbyPaymentsApi needs a TAbbyClient');
  FClient := AClient;
end;

function TAbbyPaymentsApi.PaymentPath(const APrefix, AId, ASuffix: string): string;
begin
  if AId = '' then
    raise EAbby.Create('A billing document ID is required');
  Result := '/v2/accounting-billing/' + APrefix + AbbyUrlEncode(AId) + ASuffix;
end;

procedure TAbbyPaymentsApi.Reconcile(const AInvoiceId: string; const APayments: TAbbyPaymentInputArray);
begin
  FClient.Send('POST', PaymentPath('invoice/', AInvoiceId, '/reconciliate'), '',
    AbbyReconcileJson(APayments));
end;

procedure TAbbyPaymentsApi.ReconcileAdvance(const AAdvanceId: string;
  const APayments: TAbbyPaymentInputArray);
begin
  FClient.Send('POST', PaymentPath('advance/', AAdvanceId, '/reconciliate'), '',
    AbbyReconcileJson(APayments));
end;

function TAbbyPaymentsApi.MarkAsPaid(const AInvoiceId: string; AReceivedAt: TDateTime;
  const AMethod: string): TAbbyCents;
var
  LInvoice: TAbbyBillingDocument;
  LPayments: TAbbyPaymentInputArray;
begin
  if AInvoiceId = '' then
    raise EAbby.Create('A billing document ID is required');
  if (AReceivedAt = 0) or (AMethod = '') then
    raise EAbby.Create('A payment needs the date it was received and a method');
  LInvoice :=TAbbyBillingDocument.FromJson(FClient.Get('/v2/billing/' + AbbyUrlEncode(AInvoiceId)));
  Result := LInvoice.Total.RemainingAmountWithTax;
  if Result <= 0 then
    raise EAbby.CreateFmt('Invoice %s has nothing left to pay (state %s)', [AInvoiceId, LInvoice.State]);
  LPayments := nil;
  SetLength(LPayments, 1);
  LPayments[0] := TAbbyPaymentInput.Make(Result, AReceivedAt, AMethod);
  Reconcile(AInvoiceId, LPayments);
end;

function TAbbyPaymentsApi.List(const ADocumentId: string): TAbbyBillingPaymentArray;
var
  LArray: IAbbyJson;
  I: Integer;
begin
  LArray := AbbyRequireArray(FClient.Get(PaymentPath('', ADocumentId, '/payments')),
    'TAbbyBillingPaymentArray');
  Result := nil;
  SetLength(Result, LArray.Count);
  for I := 0 to LArray.Count - 1 do
    Result[I] := TAbbyBillingPayment.FromJson(LArray.Item(I));
end;

procedure TAbbyPaymentsApi.MarkAsUnpaid(const AInvoiceId: string);
begin
  // No body: the route takes none.
  FClient.Send('POST', PaymentPath('invoice/', AInvoiceId, '/mark-as-unpaid'));
end;

end.
