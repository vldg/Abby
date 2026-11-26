unit Abby.Models.Company;

{
  Models of the Company group.
  ----------------------------
  GET /v2/company/me returns the company the API key belongs to, the user
  who made the key, the company's preferences and its e-invoicing state
  (schema ReadMeDto, operation CompanyController_getMe_v2).

  Model conventions, which the generated groups will follow:
    - one record per schema, read by a FromJson class function;
    - enumerations stay strings, with constants for the known values, so a
      value the API adds later is still readable;
    - a nullable object comes with a Has<Name> flag;
    - Json keeps the object the record was read from, for the fields the
      record does not carry (the preferences, here).

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Json;

const
  // TAbbyEInvoicing.DirectoryLineStatus (DirectoryLineStatus)
  cAbbyDirectoryLineStatusPending = 'PENDING';
  cAbbyDirectoryLineStatusActive = 'ACTIVE';
  cAbbyDirectoryLineStatusSuspended = 'SUSPENDED';
  cAbbyDirectoryLineStatusInactive = 'INACTIVE';
  cAbbyDirectoryLineStatusError = 'ERROR';

  // TAbbyEInvoicing.MandateStatus (PDPMandateStatus)
  cAbbyMandateStatusPending = 'pending';
  cAbbyMandateStatusSigned = 'signed';
  cAbbyMandateStatusCancelled = 'cancelled';

  // TAbbyEInvoicing.RegistrationStatus (RegistrationStatus)
  cAbbyRegistrationStatusQueued = 'QUEUED';
  cAbbyRegistrationStatusProcessing = 'PROCESSING';
  cAbbyRegistrationStatusSubmitted = 'SUBMITTED';
  cAbbyRegistrationStatusFailed = 'FAILED';
  cAbbyRegistrationStatusAwaitingSie = 'AWAITING_SIE';

  // TAbbyEInvoicing.MissingFields (CompanyProfileField)
  cAbbyCompanyProfileFieldName = 'name';
  cAbbyCompanyProfileFieldSiren = 'siren';
  cAbbyCompanyProfileFieldSiret = 'siret';
  cAbbyCompanyProfileFieldLegalStatus = 'legalStatus';
  cAbbyCompanyProfileFieldAddress = 'address';
  cAbbyCompanyProfileFieldZipCode = 'zipCode';
  cAbbyCompanyProfileFieldCity = 'city';

type
  /// <summary>The company of the API key (schema CompanyDto).</summary>
  TAbbyCompany = record
    Id: string;
    CommercialName: string;
    Siret: string;
    /// <summary>A code from 1 to 14 (LegacyLegalStatus); the docs do not name them.</summary>
    LegalStatus: Integer;
    Address: string;
    AdditionalAddress: string;
    ZipCode: string;
    City: string;
    Country: string;
    CountryCode: string;
    /// <summary>
    ///   True for a company in test mode, whose documents are marked test.
    ///   Live tests that finalize documents run only on such a company.
    /// </summary>
    IsInTestMode: Boolean;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyCompany; static;
  end;

  /// <summary>The user who made the API key (schema UserDto).</summary>
  TAbbyUser = record
    Id: string;
    Email: string;
    FirstName: string;
    LastName: string;
    FullName: string;
    Address: string;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyUser; static;
  end;

  /// <summary>The company's e-invoicing state (schema ReadMeEInvoicingDto).</summary>
  TAbbyEInvoicing = record
    HasDirectoryLine: Boolean;
    /// <summary>One of cAbbyDirectoryLineStatus*; empty when null.</summary>
    DirectoryLineStatus: string;
    /// <summary>One of cAbbyRegistrationStatus*; empty when null.</summary>
    RegistrationStatus: string;
    /// <summary>One of cAbbyMandateStatus*; empty when null.</summary>
    MandateStatus: string;
    IsLegacyMandate: Boolean;
    AddressingIdentifier: string;
    /// <summary>The profile fields to fill before registering; cAbbyCompanyProfileField*.</summary>
    MissingFields: TAbbyStringArray;
    /// <summary>UTC; 0 when the registration was not revoked.</summary>
    RevokedAt: TDateTime;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyEInvoicing; static;
  end;

  /// <summary>The answer of GET /v2/company/me (schema ReadMeDto).</summary>
  TAbbyMe = record
    Company: TAbbyCompany;
    User: TAbbyUser;
    EInvoicing: TAbbyEInvoicing;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyMe; static;
  end;

implementation

uses
  Abby.Models.Base;

{ TAbbyCompany }

class function TAbbyCompany.FromJson(const AJson: IAbbyJson): TAbbyCompany;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyCompany');
  Result.Id := LJson.GetString('id');
  Result.CommercialName := LJson.GetString('commercialName');
  Result.Siret := LJson.GetString('siret');
  Result.LegalStatus := LJson.GetInteger('legalStatut');
  Result.Address := LJson.GetString('address');
  Result.AdditionalAddress := LJson.GetString('additionalAddress');
  Result.ZipCode := LJson.GetString('zipCode');
  Result.City := LJson.GetString('city');
  Result.Country := LJson.GetString('country');
  Result.CountryCode := LJson.GetString('countryCode');
  Result.IsInTestMode := LJson.GetBoolean('isInTestMode');
  Result.Json := LJson;
end;

{ TAbbyUser }

class function TAbbyUser.FromJson(const AJson: IAbbyJson): TAbbyUser;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyUser');
  Result.Id := LJson.GetString('id');
  Result.Email := LJson.GetString('email');
  Result.FirstName := LJson.GetString('firstname');
  Result.LastName := LJson.GetString('lastname');
  Result.FullName := LJson.GetString('fullname');
  Result.Address := LJson.GetString('address');
  Result.Json := LJson;
end;

{ TAbbyEInvoicing }

class function TAbbyEInvoicing.FromJson(const AJson: IAbbyJson): TAbbyEInvoicing;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyEInvoicing');
  Result.HasDirectoryLine := LJson.GetBoolean('hasDirectoryLine');
  Result.DirectoryLineStatus := LJson.GetString('directoryLineStatus');
  Result.RegistrationStatus := LJson.GetString('registrationStatus');
  Result.MandateStatus := LJson.GetString('mandatStatus');
  Result.IsLegacyMandate := LJson.GetBoolean('isLegacyMandate');
  Result.AddressingIdentifier := LJson.GetString('addressingIdentifier');
  Result.MissingFields := AbbyJsonStrings(LJson, 'missingFields');
  Result.RevokedAt := AbbyJsonTimestamp(LJson, 'revokedAt');
  Result.Json := LJson;
end;

{ TAbbyMe }

class function TAbbyMe.FromJson(const AJson: IAbbyJson): TAbbyMe;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyMe');
  Result.Company := TAbbyCompany.FromJson(LJson.Get('company'));
  Result.User := TAbbyUser.FromJson(LJson.Get('user'));
  Result.EInvoicing := TAbbyEInvoicing.FromJson(LJson.Get('eInvoicing'));
  Result.Json := LJson;
end;

end.
