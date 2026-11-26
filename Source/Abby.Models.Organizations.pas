unit Abby.Models.Organizations;

{
  Models of the Organizations group.
  ----------------------------------
  An organization is a client company, with its own contacts. Its ID is
  the other kind of customerId a billing document takes.

    GET /organizations                TAbbyOrganizationPage   (ReadOrganizationsDto)
    GET /organization/<id>            TAbbyOrganization       (ReadOrganizationDto)
    POST /organization                TAbbyOrganizationInput.ToCreateJson
    PUT /organization/<id>            TAbbyOrganizationInput.ToUpdateJson
    POST /organization/<id>/contact   TAbbyOrganizationContactInput.ToCreateJson
    PUT /organization/contact/<id>    TAbbyOrganizationContactInput.ToUpdateJson

  The contacts of an organization come back as Abby.Models.Contacts
  records. The input conventions are those of Abby.Models.Contacts.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Json, Abby.Models.Base, Abby.Models.Common;

type
  /// <summary>An organization (ReadOrganizationDto).</summary>
  TAbbyOrganization = record
    Id: string;
    /// <summary>The legal name.</summary>
    Name: string;
    /// <summary>The trading name.</summary>
    CommercialName: string;
    Emails: TAbbyStringArray;
    Siret: string;
    VatNumber: string;
    ContactCount: Integer;
    HasBillingAddress: Boolean;
    BillingAddress: TAbbyAddress;
    HasDeliveryAddress: Boolean;
    DeliveryAddress: TAbbyAddress;
    HasBankInformation: Boolean;
    BankInformation: TAbbyBankInformation;
    Notes: string;
    CreatedAt: TDateTime;
    /// <summary>0 while the organization is not archived.</summary>
    ArchivedAt: TDateTime;
    HasBillings: Boolean;
    Test: Boolean;
    /// <summary>One of cAbbyLocale*.</summary>
    Language: string;
    /// <summary>One of cAbbyCurrency*.</summary>
    Currency: string;
    PaymentMethods: TAbbyStringArray;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyOrganization; static;
  end;

  TAbbyOrganizationArray = array of TAbbyOrganization;

  /// <summary>One page of GET /organizations (ReadOrganizationsDto).</summary>
  TAbbyOrganizationPage = record
    Items: TAbbyOrganizationArray;
    Page: Integer;
    Limit: Integer;
    TotalDocs: Int64;
    TotalPages: Integer;
    HasNextPage: Boolean;
    HasPrevPage: Boolean;
    CountWithoutFilters: Int64;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyOrganizationPage; static;
  end;

  TAbbyOrganizationField = (aofName, aofCommercialName, aofEmails, aofSiret, aofVatNumber,
    aofBillingAddress, aofDeliveryAddress, aofNotes, aofBankInformation, aofPreferences);
  TAbbyOrganizationFields = set of TAbbyOrganizationField;

  /// <summary>
  ///   The body of POST /organization (CreateOrganizationDto) and
  ///   PUT /organization/<id> (UpdateOrganizationDto). Both require Name.
  /// </summary>
  TAbbyOrganizationInput = record
  private
    FAssigned: TAbbyOrganizationFields;
    FName: string;
    FCommercialName: string;
    FEmails: TAbbyStringArray;
    FSiret: string;
    FVatNumber: string;
    FBillingAddress: TAbbyAddress;
    FDeliveryAddress: TAbbyAddress;
    FNotes: string;
    FBankInformation: TAbbyBankInformation;
    FPreferences: TAbbyClientPreferences;
    function BuildJson(const AOperation: string): IAbbyJson;
    procedure SetName(const AValue: string);
    procedure SetCommercialName(const AValue: string);
    procedure SetEmails(const AValue: TAbbyStringArray);
    procedure SetSiret(const AValue: string);
    procedure SetVatNumber(const AValue: string);
    procedure SetBillingAddress(const AValue: TAbbyAddress);
    procedure SetDeliveryAddress(const AValue: TAbbyAddress);
    procedure SetNotes(const AValue: string);
    procedure SetBankInformation(const AValue: TAbbyBankInformation);
    procedure SetPreferences(const AValue: TAbbyClientPreferences);
  public
    class function Empty: TAbbyOrganizationInput; static;
    /// <summary>The required field assigned.</summary>
    class function Make(const AName: string): TAbbyOrganizationInput; static;
    /// <summary>Sends nothing for this field. No field of these bodies accepts null.</summary>
    procedure Unset(AField: TAbbyOrganizationField);
    function AssignedFields: TAbbyOrganizationFields;
    /// <exception cref="EAbby">Name is missing.</exception>
    function ToCreateJson: IAbbyJson;
    /// <exception cref="EAbby">Name is missing.</exception>
    function ToUpdateJson: IAbbyJson;
    property Name: string read FName write SetName;
    property CommercialName: string read FCommercialName write SetCommercialName;
    property Emails: TAbbyStringArray read FEmails write SetEmails;
    /// <summary>Required by the API for a French organization.</summary>
    property Siret: string read FSiret write SetSiret;
    property VatNumber: string read FVatNumber write SetVatNumber;
    property BillingAddress: TAbbyAddress read FBillingAddress write SetBillingAddress;
    property DeliveryAddress: TAbbyAddress read FDeliveryAddress write SetDeliveryAddress;
    property Notes: string read FNotes write SetNotes;
    property BankInformation: TAbbyBankInformation read FBankInformation write SetBankInformation;
    property Preferences: TAbbyClientPreferences read FPreferences write SetPreferences;
  end;

  TAbbyOrganizationContactField = (aocFirstName, aocLastName, aocPhone, aocJobTitle,
    aocEmails, aocNotes, aocDefaultContact);
  TAbbyOrganizationContactFields = set of TAbbyOrganizationContactField;

  /// <summary>
  ///   The body of POST /organization/<id>/contact
  ///   (CreateOrganizationContactDto) and PUT /organization/contact/<id>
  ///   (UpdateOrganizationContactDto). Both require FirstName and LastName;
  ///   only the update takes IsDefaultContact.
  /// </summary>
  TAbbyOrganizationContactInput = record
  private
    FAssigned: TAbbyOrganizationContactFields;
    FFirstName: string;
    FLastName: string;
    FPhone: string;
    FJobTitle: string;
    FEmails: TAbbyStringArray;
    FNotes: string;
    FIsDefaultContact: Boolean;
    function BuildJson(const AOperation: string;
      const AAllowed: TAbbyOrganizationContactFields): IAbbyJson;
    procedure SetFirstName(const AValue: string);
    procedure SetLastName(const AValue: string);
    procedure SetPhone(const AValue: string);
    procedure SetJobTitle(const AValue: string);
    procedure SetEmails(const AValue: TAbbyStringArray);
    procedure SetNotes(const AValue: string);
    procedure SetIsDefaultContact(AValue: Boolean);
  public
    class function Empty: TAbbyOrganizationContactInput; static;
    class function Make(const AFirstName, ALastName: string): TAbbyOrganizationContactInput; static;
    procedure Unset(AField: TAbbyOrganizationContactField);
    function AssignedFields: TAbbyOrganizationContactFields;
    /// <exception cref="EAbby">A required field is missing, or IsDefaultContact is assigned.</exception>
    function ToCreateJson: IAbbyJson;
    /// <exception cref="EAbby">A required field is missing.</exception>
    function ToUpdateJson: IAbbyJson;
    property FirstName: string read FFirstName write SetFirstName;
    property LastName: string read FLastName write SetLastName;
    property Phone: string read FPhone write SetPhone;
    property JobTitle: string read FJobTitle write SetJobTitle;
    property Emails: TAbbyStringArray read FEmails write SetEmails;
    property Notes: string read FNotes write SetNotes;
    /// <summary>Update only: makes the contact its organization's default one.</summary>
    property IsDefaultContact: Boolean read FIsDefaultContact write SetIsDefaultContact;
  end;

implementation

const
  cOrganizationFieldNames: array[TAbbyOrganizationField] of string = ('name',
    'commercialName', 'emails', 'siret', 'vatNumber', 'billingAddress', 'deliveryAddress',
    'notes', 'bankInformations', 'preferences');
  cOrganizationContactFieldNames: array[TAbbyOrganizationContactField] of string = (
    'firstname', 'lastname', 'phone', 'jobTitle', 'emails', 'notes', 'defaultContact');

{ TAbbyOrganization }

class function TAbbyOrganization.FromJson(const AJson: IAbbyJson): TAbbyOrganization;
var
  LJson, LObject: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyOrganization');
  Result := Default(TAbbyOrganization);
  Result.Id := LJson.GetString('id');
  Result.Name := LJson.GetString('name');
  Result.CommercialName := LJson.GetString('commercialName');
  Result.Emails := AbbyJsonStrings(LJson, 'emails');
  Result.Siret := LJson.GetString('siret');
  Result.VatNumber := LJson.GetString('vatNumber');
  Result.ContactCount := LJson.GetInteger('countContacts');
  LObject := LJson.GetObject('billingAddress');
  Result.HasBillingAddress := Assigned(LObject);
  if Result.HasBillingAddress then
    Result.BillingAddress := TAbbyAddress.FromJson(LObject);
  LObject := LJson.GetObject('deliveryAddress');
  Result.HasDeliveryAddress := Assigned(LObject);
  if Result.HasDeliveryAddress then
    Result.DeliveryAddress := TAbbyAddress.FromJson(LObject);
  LObject := LJson.GetObject('bankInformations');
  Result.HasBankInformation := Assigned(LObject);
  if Result.HasBankInformation then
    Result.BankInformation := TAbbyBankInformation.FromJson(LObject);
  Result.Notes := LJson.GetString('notes');
  Result.CreatedAt := AbbyJsonUnixTime(LJson, 'createdAt');
  Result.ArchivedAt := AbbyJsonUnixTime(LJson, 'archivedAt');
  Result.HasBillings := LJson.GetBoolean('hasBillings');
  Result.Test := LJson.GetBoolean('test');
  Result.Language := LJson.GetString('language');
  Result.Currency := LJson.GetString('currency');
  Result.PaymentMethods := AbbyJsonStrings(LJson, 'paymentMethods');
  Result.Json := LJson;
end;

{ TAbbyOrganizationPage }

class function TAbbyOrganizationPage.FromJson(const AJson: IAbbyJson): TAbbyOrganizationPage;
var
  LDocs: IAbbyJson;
  LInfo: TAbbyPageInfo;
  I: Integer;
begin
  LDocs := AbbyRequireDocs(AJson, 'TAbbyOrganizationPage');
  LInfo := TAbbyPageInfo.FromJson(AJson);
  Result.Items := nil;
  SetLength(Result.Items, LDocs.Count);
  for I := 0 to LDocs.Count - 1 do
    Result.Items[I] := TAbbyOrganization.FromJson(LDocs.Item(I));
  Result.Page := LInfo.Page;
  Result.Limit := LInfo.Limit;
  Result.TotalDocs := LInfo.TotalDocs;
  Result.TotalPages := LInfo.TotalPages;
  Result.HasNextPage := LInfo.HasNextPage;
  Result.HasPrevPage := LInfo.HasPrevPage;
  Result.CountWithoutFilters := LInfo.CountWithoutFilters;
  Result.Json := AJson;
end;

{ TAbbyOrganizationInput }

class function TAbbyOrganizationInput.Empty: TAbbyOrganizationInput;
begin
  Result := Default(TAbbyOrganizationInput);
end;

class function TAbbyOrganizationInput.Make(const AName: string): TAbbyOrganizationInput;
begin
  Result := Default(TAbbyOrganizationInput);
  Result.Name := AName;
end;

procedure TAbbyOrganizationInput.Unset(AField: TAbbyOrganizationField);
begin
  Exclude(FAssigned, AField);
end;

function TAbbyOrganizationInput.AssignedFields: TAbbyOrganizationFields;
begin
  Result := FAssigned;
end;

function TAbbyOrganizationInput.BuildJson(const AOperation: string): IAbbyJson;
var
  LField: TAbbyOrganizationField;
begin
  if not (aofName in FAssigned) then
    raise EAbby.CreateFmt('Organization field "%s" is required by %s',
      [cOrganizationFieldNames[aofName], AOperation]);
  Result := TAbbyJson.NewObject;
  for LField := Low(TAbbyOrganizationField) to High(TAbbyOrganizationField) do
  begin
    if not (LField in FAssigned) then
      Continue;
    case LField of
      aofName: Result.PutString('name', FName);
      aofCommercialName: Result.PutString('commercialName', FCommercialName);
      aofEmails: Result.Put('emails', AbbyJsonStringsValue(FEmails));
      aofSiret: Result.PutString('siret', FSiret);
      aofVatNumber: Result.PutString('vatNumber', FVatNumber);
      aofBillingAddress: Result.Put('billingAddress', FBillingAddress.ToJson);
      aofDeliveryAddress: Result.Put('deliveryAddress', FDeliveryAddress.ToJson);
      aofNotes: Result.PutString('notes', FNotes);
      aofBankInformation: Result.Put('bankInformations', FBankInformation.ToJson);
      aofPreferences: Result.Put('preferences', FPreferences.ToJson);
    end;
  end;
end;

function TAbbyOrganizationInput.ToCreateJson: IAbbyJson;
begin
  Result := BuildJson('POST /organization');
end;

function TAbbyOrganizationInput.ToUpdateJson: IAbbyJson;
begin
  Result := BuildJson('PUT /organization');
end;

procedure TAbbyOrganizationInput.SetName(const AValue: string);
begin
  FName := AValue;
  Include(FAssigned, aofName);
end;

procedure TAbbyOrganizationInput.SetCommercialName(const AValue: string);
begin
  FCommercialName := AValue;
  Include(FAssigned, aofCommercialName);
end;

procedure TAbbyOrganizationInput.SetEmails(const AValue: TAbbyStringArray);
begin
  FEmails := Copy(AValue);
  Include(FAssigned, aofEmails);
end;

procedure TAbbyOrganizationInput.SetSiret(const AValue: string);
begin
  FSiret := AValue;
  Include(FAssigned, aofSiret);
end;

procedure TAbbyOrganizationInput.SetVatNumber(const AValue: string);
begin
  FVatNumber := AValue;
  Include(FAssigned, aofVatNumber);
end;

procedure TAbbyOrganizationInput.SetBillingAddress(const AValue: TAbbyAddress);
begin
  FBillingAddress := AValue;
  Include(FAssigned, aofBillingAddress);
end;

procedure TAbbyOrganizationInput.SetDeliveryAddress(const AValue: TAbbyAddress);
begin
  FDeliveryAddress := AValue;
  Include(FAssigned, aofDeliveryAddress);
end;

procedure TAbbyOrganizationInput.SetNotes(const AValue: string);
begin
  FNotes := AValue;
  Include(FAssigned, aofNotes);
end;

procedure TAbbyOrganizationInput.SetBankInformation(const AValue: TAbbyBankInformation);
begin
  FBankInformation := AValue;
  Include(FAssigned, aofBankInformation);
end;

procedure TAbbyOrganizationInput.SetPreferences(const AValue: TAbbyClientPreferences);
begin
  FPreferences := AValue;
  FPreferences.PaymentMethods := Copy(AValue.PaymentMethods);
  Include(FAssigned, aofPreferences);
end;

{ TAbbyOrganizationContactInput }

class function TAbbyOrganizationContactInput.Empty: TAbbyOrganizationContactInput;
begin
  Result := Default(TAbbyOrganizationContactInput);
end;

class function TAbbyOrganizationContactInput.Make(const AFirstName,
  ALastName: string): TAbbyOrganizationContactInput;
begin
  Result := Default(TAbbyOrganizationContactInput);
  Result.FirstName := AFirstName;
  Result.LastName := ALastName;
end;

procedure TAbbyOrganizationContactInput.Unset(AField: TAbbyOrganizationContactField);
begin
  Exclude(FAssigned, AField);
end;

function TAbbyOrganizationContactInput.AssignedFields: TAbbyOrganizationContactFields;
begin
  Result := FAssigned;
end;

function TAbbyOrganizationContactInput.BuildJson(const AOperation: string;
  const AAllowed: TAbbyOrganizationContactFields): IAbbyJson;
var
  LField: TAbbyOrganizationContactField;
begin
  for LField := aocFirstName to aocLastName do
    if not (LField in FAssigned) then
      raise EAbby.CreateFmt('Contact field "%s" is required by %s',
        [cOrganizationContactFieldNames[LField], AOperation]);
  Result := TAbbyJson.NewObject;
  for LField := Low(TAbbyOrganizationContactField) to High(TAbbyOrganizationContactField) do
  begin
    if not (LField in FAssigned) then
      Continue;
    if not (LField in AAllowed) then
      raise EAbby.CreateFmt('Contact field "%s" is not accepted by %s',
        [cOrganizationContactFieldNames[LField], AOperation]);
    case LField of
      aocFirstName: Result.PutString('firstname', FFirstName);
      aocLastName: Result.PutString('lastname', FLastName);
      aocPhone: Result.PutString('phone', FPhone);
      aocJobTitle: Result.PutString('jobTitle', FJobTitle);
      aocEmails: Result.Put('emails', AbbyJsonStringsValue(FEmails));
      aocNotes: Result.PutString('notes', FNotes);
      aocDefaultContact: Result.PutBoolean('defaultContact', FIsDefaultContact);
    end;
  end;
end;

function TAbbyOrganizationContactInput.ToCreateJson: IAbbyJson;
begin
  Result := BuildJson('POST /organization/<id>/contact',
    [aocFirstName, aocLastName, aocPhone, aocJobTitle, aocEmails, aocNotes]);
end;

function TAbbyOrganizationContactInput.ToUpdateJson: IAbbyJson;
begin
  Result := BuildJson('PUT /organization/contact/<id>',
    [Low(TAbbyOrganizationContactField)..High(TAbbyOrganizationContactField)]);
end;

procedure TAbbyOrganizationContactInput.SetFirstName(const AValue: string);
begin
  FFirstName := AValue;
  Include(FAssigned, aocFirstName);
end;

procedure TAbbyOrganizationContactInput.SetLastName(const AValue: string);
begin
  FLastName := AValue;
  Include(FAssigned, aocLastName);
end;

procedure TAbbyOrganizationContactInput.SetPhone(const AValue: string);
begin
  FPhone := AValue;
  Include(FAssigned, aocPhone);
end;

procedure TAbbyOrganizationContactInput.SetJobTitle(const AValue: string);
begin
  FJobTitle := AValue;
  Include(FAssigned, aocJobTitle);
end;

procedure TAbbyOrganizationContactInput.SetEmails(const AValue: TAbbyStringArray);
begin
  FEmails := Copy(AValue);
  Include(FAssigned, aocEmails);
end;

procedure TAbbyOrganizationContactInput.SetNotes(const AValue: string);
begin
  FNotes := AValue;
  Include(FAssigned, aocNotes);
end;

procedure TAbbyOrganizationContactInput.SetIsDefaultContact(AValue: Boolean);
begin
  FIsDefaultContact := AValue;
  Include(FAssigned, aocDefaultContact);
end;

end.
