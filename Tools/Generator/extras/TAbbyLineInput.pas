// Extras of TAbbyLineInput: the two kinds of line most documents need.
//#interface
/// <summary>A service of a liberal profession (cAbbyProductTypeServiceDelivery), priced without tax.</summary>
class function Service(const ADesignation: string; const AQuantity: TAbbyDecimal;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput; overload; static;
class function Service(const ADesignation: string; AQuantity: Int64;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput; overload; static;
/// <summary>A sale of goods (cAbbyProductTypeSaleOfGoods), priced without tax.</summary>
class function Goods(const ADesignation: string; const AQuantity: TAbbyDecimal;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput; overload; static;
class function Goods(const ADesignation: string; AQuantity: Int64;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput; overload; static;
//#implementation
class function TAbbyLineInput.Service(const ADesignation: string; const AQuantity: TAbbyDecimal;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput;
begin
  Result := Make(ADesignation, AQuantity, AUnit, AUnitPrice, cAbbyProductTypeServiceDelivery, AVatCode);
end;

class function TAbbyLineInput.Service(const ADesignation: string; AQuantity: Int64;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput;
begin
  Result := Service(ADesignation, TAbbyDecimal.FromInt64(AQuantity), AUnit, AUnitPrice, AVatCode);
end;

class function TAbbyLineInput.Goods(const ADesignation: string; const AQuantity: TAbbyDecimal;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput;
begin
  Result := Make(ADesignation, AQuantity, AUnit, AUnitPrice, cAbbyProductTypeSaleOfGoods, AVatCode);
end;

class function TAbbyLineInput.Goods(const ADesignation: string; AQuantity: Int64;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput;
begin
  Result := Goods(ADesignation, TAbbyDecimal.FromInt64(AQuantity), AUnit, AUnitPrice, AVatCode);
end;
