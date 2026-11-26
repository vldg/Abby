// Extras of Abby.Models.Payments.
//#interface
/// <summary>The sum of the payments' amounts, in cents.</summary>
function AbbyPaymentsTotal(const APayments: TAbbyPaymentInputArray): TAbbyCents;
//#implementation
function AbbyPaymentsTotal(const APayments: TAbbyPaymentInputArray): TAbbyCents;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(APayments) do
    Result := Result + APayments[I].Amount;
end;
