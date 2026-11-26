// Extras of TAbbyPaymentsApi: one payment of what remains.
//#interface
/// <summary>
///   Reads the invoice, and records one payment of its whole remaining
///   amount with tax. Returns that amount, in cents.
/// </summary>
/// <exception cref="EAbby">Nothing remains to be paid; nothing was sent.</exception>
function MarkAsPaid(const AInvoiceId: string; AReceivedAt: TDateTime;
  const AMethod: string): TAbbyCents;
//#implementation-uses
Abby.Models.Common
//#implementation
function TAbbyPaymentsApi.MarkAsPaid(const AInvoiceId: string; AReceivedAt: TDateTime;
  const AMethod: string): TAbbyCents;
var
  LInvoice: TAbbyBillingDocument;
  LPayments: TAbbyPaymentInputArray;
begin
  if (AReceivedAt = 0) or (AMethod = '') then
    raise EAbby.Create('A payment needs the date it was received and a method');
  LInvoice := TAbbyBillingDocument.FromJson(FClient.Get('/v2/billing/'
    + AbbyPathSegment(AInvoiceId, 'invoiceId')));
  Result := LInvoice.Total.RemainingAmountWithTax;
  if Result <= 0 then
    raise EAbby.CreateFmt('Invoice %s has nothing left to pay (state %s)', [AInvoiceId, LInvoice.State]);
  LPayments := nil;
  SetLength(LPayments, 1);
  LPayments[0] := TAbbyPaymentInput.Make(Result, AReceivedAt, AMethod);
  Reconcile(AInvoiceId, LPayments);
end;
