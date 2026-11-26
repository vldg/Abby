// Extras of TAbbyDiscount: its two modes. Amount is in hundredths.
//#interface
/// <summary>AHundredths of a percent: 1000 is 10 %.</summary>
class function Percentage(AHundredths: Int64): TAbbyDiscount; static;
/// <summary>A fixed amount, in cents.</summary>
class function FixedAmount(ACents: TAbbyCents): TAbbyDiscount; static;
//#implementation
class function TAbbyDiscount.Percentage(AHundredths: Int64): TAbbyDiscount;
begin
  Result := Default(TAbbyDiscount);
  Result.Mode := cAbbyDiscountPercentage;
  Result.Amount := AHundredths;
end;

class function TAbbyDiscount.FixedAmount(ACents: TAbbyCents): TAbbyDiscount;
begin
  Result := Default(TAbbyDiscount);
  Result.Mode := cAbbyDiscountAmount;
  Result.Amount := ACents;
end;
