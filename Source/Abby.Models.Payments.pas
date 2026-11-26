unit Abby.Models.Payments;

{
  Models of the Payments group (the API's "accounting billing" routes).
  ---------------------------------------------------------------------
    POST /v2/accounting-billing/invoice/<id>/reconciliate
      ReconciliateInvoiceDto: the TAbbyPaymentInputArray that marks a
      finalized invoice as paid. The amounts, in cents, must add up exactly
      to its RemainingAmountWithTax.
    GET /v2/accounting-billing/<id>/payments
      TAbbyBillingPaymentArray (ReadBillingPaymentDto).

  receivedAt goes out as an ISO 8601 timestamp, as the docs show, and the
  spec types it as a number in the answers: TAbbyBillingPayment reads both.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Json, Abby.Models.Base;

type
  /// <summary>
  ///   Costs taken from a payment (RegulationsDto, ReadRegulationsDto). The
  ///   docs give no unit; the values pass through unchanged.
  /// </summary>
  TAbbyPaymentRegulations = record
    Commission: TAbbyDecimal;
    LossOfValueChangeRate: TAbbyDecimal;
    class function FromJson(const AJson: IAbbyJson): TAbbyPaymentRegulations; static;
    function ToJson: IAbbyJson;
  end;

  /// <summary>One payment of an invoice (PaymentDto).</summary>
  TAbbyPaymentInput = record
    /// <summary>In cents.</summary>
    Amount: TAbbyCents;
    /// <summary>UTC.</summary>
    ReceivedAt: TDateTime;
    /// <summary>One of cAbbyPaymentMethod*.</summary>
    Method: string;
    /// <summary>The method's name when Method is cAbbyPaymentMethodOther.</summary>
    OtherMethod: string;
    /// <summary>The bank transaction the payment comes from, if any.</summary>
    TransactionId: string;
    HasRegulations: Boolean;
    Regulations: TAbbyPaymentRegulations;
    class function Make(AAmount: TAbbyCents; AReceivedAt: TDateTime;
      const AMethod: string): TAbbyPaymentInput; static;
    /// <exception cref="EAbby">No date, or no method.</exception>
    function ToJson: IAbbyJson;
  end;

  TAbbyPaymentInputArray = array of TAbbyPaymentInput;

  /// <summary>A payment recorded on a document (ReadBillingPaymentDto).</summary>
  TAbbyBillingPayment = record
    Id: string;
    /// <summary>In cents.</summary>
    Amount: TAbbyCents;
    /// <summary>One of cAbbyPaymentMethod* (paymentMethod).</summary>
    Method: string;
    OtherMethod: string;
    ReceivedAt: TDateTime;
    TransactionId: string;
    Regulations: TAbbyPaymentRegulations;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyBillingPayment; static;
  end;

  TAbbyBillingPaymentArray = array of TAbbyBillingPayment;

/// <summary>The body of the reconcile routes (ReconciliateInvoiceDto).</summary>
/// <exception cref="EAbby">No payment.</exception>
function AbbyReconcileJson(const APayments: TAbbyPaymentInputArray): IAbbyJson;
/// <summary>The sum of the amounts, in cents.</summary>
function AbbyPaymentsTotal(const APayments: TAbbyPaymentInputArray): TAbbyCents;

implementation

function AbbyReconcileJson(const APayments: TAbbyPaymentInputArray): IAbbyJson;
var
  LArray: IAbbyJson;
  I: Integer;
begin
  if Length(APayments) = 0 then
    raise EAbby.Create('Marking an invoice as paid needs at least one payment');
  LArray := TAbbyJson.NewArray;
  for I := 0 to High(APayments) do
    LArray.Add(APayments[I].ToJson);
  Result := TAbbyJson.NewObject.Put('payments', LArray);
end;

function AbbyPaymentsTotal(const APayments: TAbbyPaymentInputArray): TAbbyCents;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(APayments) do
    Result := Result + APayments[I].Amount;
end;

{ TAbbyPaymentRegulations }

class function TAbbyPaymentRegulations.FromJson(const AJson: IAbbyJson): TAbbyPaymentRegulations;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyPaymentRegulations');
  Result.Commission := LJson.GetDecimal('commission');
  Result.LossOfValueChangeRate := LJson.GetDecimal('lossOfValueChangeRate');
end;

function TAbbyPaymentRegulations.ToJson: IAbbyJson;
begin
  Result := TAbbyJson.NewObject;
  if not Commission.IsNull then
    Result.PutDecimal('commission', Commission);
  if not LossOfValueChangeRate.IsNull then
    Result.PutDecimal('lossOfValueChangeRate', LossOfValueChangeRate);
end;

{ TAbbyPaymentInput }

class function TAbbyPaymentInput.Make(AAmount: TAbbyCents; AReceivedAt: TDateTime;
  const AMethod: string): TAbbyPaymentInput;
begin
  Result := Default(TAbbyPaymentInput);
  Result.Amount := AAmount;
  Result.ReceivedAt := AReceivedAt;
  Result.Method := AMethod;
end;

function TAbbyPaymentInput.ToJson: IAbbyJson;
begin
  if ReceivedAt = 0 then
    raise EAbby.Create('A payment needs the date it was received');
  if Method = '' then
    raise EAbby.Create('A payment needs a method');
  Result := TAbbyJson.NewObject
    .PutInt64('amount', Amount)
    .PutString('receivedAt', AbbyTimestampToStr(ReceivedAt))
    .PutString('method', Method);
  if OtherMethod <> '' then
    Result.PutString('otherMethod', OtherMethod);
  if TransactionId <> '' then
    Result.PutString('transactionId', TransactionId);
  if HasRegulations then
    Result.Put('regulations', Regulations.ToJson);
end;

{ TAbbyBillingPayment }

class function TAbbyBillingPayment.FromJson(const AJson: IAbbyJson): TAbbyBillingPayment;
var
  LJson, LObject: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyBillingPayment');
  Result := Default(TAbbyBillingPayment);
  Result.Id := LJson.GetString('id');
  Result.Amount := AbbyJsonCents(LJson, 'amount');
  Result.Method := LJson.GetString('paymentMethod');
  Result.OtherMethod := LJson.GetString('otherMethod');
  Result.ReceivedAt := AbbyJsonAnyTime(LJson, 'receivedAt');
  Result.TransactionId := LJson.GetString('transactionId');
  LObject := LJson.GetObject('regulations');
  // Without regulations, both values stay null.
  if Assigned(LObject) then
    Result.Regulations := TAbbyPaymentRegulations.FromJson(LObject);
  Result.Json := LJson;
end;

end.
