unit Abby.Models.Common;

{
  Models shared by several groups.
  --------------------------------
  The enumerations that contacts, organizations and billing documents all
  use (locale, currency, payment method, sort direction), and the three
  objects their bodies share: the client address (ClientAddressDto), the
  bank details (BankInformationsDto) and the client preferences
  (ClientPreferencesDto).

  These records are both read and written: FromJson reads one from a
  response, ToJson writes it into a body.

  Country codes are ISO 3166-1 alpha-2 ("FR", "BE"...). The spec lists 251
  of them; they get no constants.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Json;

const
  // Language of documents and clients (BillingLocale)
  cAbbyLocaleFr = 'fr';
  cAbbyLocaleEn = 'en';
  cAbbyLocaleDe = 'de';
  cAbbyLocaleIt = 'it';
  cAbbyLocaleNl = 'nl';
  cAbbyLocalePt = 'pt';
  cAbbyLocaleEs = 'es';

  // ISO 4217 currencies the API accepts (CurrencyCode)
  cAbbyCurrencyEur = 'EUR';
  cAbbyCurrencyGbp = 'GBP';
  cAbbyCurrencyChf = 'CHF';
  cAbbyCurrencyUsd = 'USD';
  cAbbyCurrencyAud = 'AUD';
  cAbbyCurrencyCad = 'CAD';
  cAbbyCurrencyJpy = 'JPY';
  cAbbyCurrencyCnh = 'CNH';
  cAbbyCurrencyCzk = 'CZK';
  cAbbyCurrencyDkk = 'DKK';
  cAbbyCurrencyBgn = 'BGN';
  cAbbyCurrencyPln = 'PLN';
  cAbbyCurrencyHuf = 'HUF';
  cAbbyCurrencyRon = 'RON';
  cAbbyCurrencySek = 'SEK';
  cAbbyCurrencyNok = 'NOK';
  cAbbyCurrencyTry = 'TRY';
  cAbbyCurrencyBrl = 'BRL';
  cAbbyCurrencyHkd = 'HKD';
  cAbbyCurrencyIls = 'ILS';
  cAbbyCurrencyInr = 'INR';
  cAbbyCurrencyKrw = 'KRW';
  cAbbyCurrencyMxn = 'MXN';
  cAbbyCurrencyXpf = 'XPF';
  cAbbyCurrencyXof = 'XOF';
  cAbbyCurrencyXaf = 'XAF';

  // PaymentMethod
  cAbbyPaymentMethodTransfer = 'transfer';
  cAbbyPaymentMethodDirectDebit = 'direct_debit';
  cAbbyPaymentMethodCreditCard = 'credit_card';
  cAbbyPaymentMethodCheque = 'cheque';
  /// <summary>The French CESU, universal employment service cheque.</summary>
  cAbbyPaymentMethodEmploymentCheque = 'universal_employment_service_cheque';
  cAbbyPaymentMethodCash = 'cash';
  cAbbyPaymentMethodPaypal = 'paypal';
  cAbbyPaymentMethodStripe = 'stripe';
  cAbbyPaymentMethodOther = 'other';

  // OrderDirection
  cAbbyOrderAscending = 'ASC';
  cAbbyOrderDescending = 'DESC';

type
  /// <summary>
  ///   The address of a contact or an organization (ClientAddressDto). The
  ///   API requires Address, City, ZipCode and Country, and accepts null
  ///   for the first three: an empty one is written as null.
  /// </summary>
  TAbbyAddress = record
    Address: string;
    /// <summary>A second line: building, floor, apartment.</summary>
    Complement: string;
    City: string;
    ZipCode: string;
    /// <summary>State or province, where the country has them.</summary>
    State: string;
    /// <summary>ISO 3166-1 alpha-2, such as "FR".</summary>
    Country: string;
    class function Make(const AAddress, AZipCode, ACity, ACountry: string): TAbbyAddress; static;
    class function FromJson(const AJson: IAbbyJson): TAbbyAddress; static;
    function ToJson: IAbbyJson;
  end;

  /// <summary>Bank details of a client (BankInformationsDto); the API requires all three.</summary>
  TAbbyBankInformation = record
    Iban: string;
    Bic: string;
    /// <summary>The account holder's name.</summary>
    Holder: string;
    class function Make(const AIban, ABic, AHolder: string): TAbbyBankInformation; static;
    class function FromJson(const AJson: IAbbyJson): TAbbyBankInformation; static;
    function ToJson: IAbbyJson;
  end;

  /// <summary>
  ///   What a client prefers on its documents (ClientPreferencesDto). Each
  ///   field is optional: ToJson writes only those that are not empty.
  /// </summary>
  TAbbyClientPreferences = record
    /// <summary>One of cAbbyLocale*.</summary>
    Language: string;
    /// <summary>One of cAbbyCurrency*.</summary>
    Currency: string;
    /// <summary>cAbbyPaymentMethod* values.</summary>
    PaymentMethods: TAbbyStringArray;
    class function Make(const ALanguage, ACurrency: string;
      const APaymentMethods: array of string): TAbbyClientPreferences; static;
    function ToJson: IAbbyJson;
  end;

/// <summary>A Pascal open array as a TAbbyStringArray.</summary>
function AbbyStrings(const AValues: array of string): TAbbyStringArray;

implementation

uses
  Abby.Models.Base;

function AbbyStrings(const AValues: array of string): TAbbyStringArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(AValues));
  for I := 0 to High(AValues) do
    Result[I] := AValues[I];
end;

/// <summary>A string, or null when it is empty.</summary>
function StringOrNull(const AValue: string): IAbbyJson;
begin
  if AValue = '' then
    Result := TAbbyJson.NewNull
  else
    Result := TAbbyJson.NewString(AValue);
end;

{ TAbbyAddress }

class function TAbbyAddress.Make(const AAddress, AZipCode, ACity, ACountry: string): TAbbyAddress;
begin
  Result := Default(TAbbyAddress);
  Result.Address := AAddress;
  Result.ZipCode := AZipCode;
  Result.City := ACity;
  Result.Country := ACountry;
end;

class function TAbbyAddress.FromJson(const AJson: IAbbyJson): TAbbyAddress;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyAddress');
  Result.Address := LJson.GetString('address');
  Result.Complement := LJson.GetString('complement');
  Result.City := LJson.GetString('city');
  Result.ZipCode := LJson.GetString('zipCode');
  Result.State := LJson.GetString('state');
  Result.Country := LJson.GetString('country');
end;

function TAbbyAddress.ToJson: IAbbyJson;
begin
  Result := TAbbyJson.NewObject;
  Result.Put('address', StringOrNull(Address));
  if Complement <> '' then
    Result.PutString('complement', Complement);
  Result.Put('city', StringOrNull(City));
  Result.Put('zipCode', StringOrNull(ZipCode));
  if State <> '' then
    Result.PutString('state', State);
  Result.PutString('country', Country);
end;

{ TAbbyBankInformation }

class function TAbbyBankInformation.Make(const AIban, ABic, AHolder: string): TAbbyBankInformation;
begin
  Result.Iban := AIban;
  Result.Bic := ABic;
  Result.Holder := AHolder;
end;

class function TAbbyBankInformation.FromJson(const AJson: IAbbyJson): TAbbyBankInformation;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyBankInformation');
  Result.Iban := LJson.GetString('iban');
  Result.Bic := LJson.GetString('bic');
  Result.Holder := LJson.GetString('holder');
end;

function TAbbyBankInformation.ToJson: IAbbyJson;
begin
  Result := TAbbyJson.NewObject
    .PutString('iban', Iban)
    .PutString('bic', Bic)
    .PutString('holder', Holder);
end;

{ TAbbyClientPreferences }

class function TAbbyClientPreferences.Make(const ALanguage, ACurrency: string;
  const APaymentMethods: array of string): TAbbyClientPreferences;
begin
  Result.Language := ALanguage;
  Result.Currency := ACurrency;
  Result.PaymentMethods := AbbyStrings(APaymentMethods);
end;

function TAbbyClientPreferences.ToJson: IAbbyJson;
begin
  Result := TAbbyJson.NewObject;
  if Language <> '' then
    Result.PutString('language', Language);
  if Currency <> '' then
    Result.PutString('currency', Currency);
  if Length(PaymentMethods) > 0 then
    Result.Put('paymentMethods', AbbyJsonStringsValue(PaymentMethods));
end;

end.
