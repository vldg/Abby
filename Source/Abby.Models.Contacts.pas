unit Abby.Models.Contacts;

{
  Models of the Contacts group.
  -----------------------------
  A contact is a person: a client of its own, or a member of an
  organization. Its ID is one of the two kinds of customerId a billing
  document takes.

    GET /contacts          TAbbyContactPage    (ReadContactsDto)
    GET /contact/<id>      TAbbyContact        (ReadContactDto)
    POST /contact          TAbbyContactInput.ToCreateJson (CreateContactDto)
    PUT /contact/<id>      TAbbyContactInput.ToUpdateJson (UpdateContactDto)

  Input conventions, which the generated groups will follow:
    - one input record per resource when its create and update bodies share
      their fields, with one To...Json per body;
    - a field is sent only once it is assigned, through its property;
    - Clear sends null where a body accepts it, Unset sends nothing again;
    - To...Json raises EAbby, before anything is sent, for a field the body
      does not accept (the API rejects unknown properties), a null it does
      not accept, or a required field left out.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Json, Abby.Models.Base, Abby.Models.Common;

const
  // Sort of the contact and organization lists (ContactOrderBy, OrganizationOrderBy)
  cAbbyOrderByName = 'name';
  cAbbyOrderByCreatedAt = 'createdAt';

  // TAbbyContactListItem.TiersPrestationState (ClientState): the client's
  // state with URSSAF third-party payment ("avance immediate").
  cAbbyClientStateSynced = 'synced';
  cAbbyClientStatePending = 'pending';
  cAbbyClientStateUserActionRequired = 'end_user_action_required';
  cAbbyClientStateError = 'error';

type
  /// <summary>The organization a contact belongs to (ContactOrganizationDto, ContactListOrganizationDto).</summary>
  TAbbyContactOrganization = record
    Id: string;
    Name: string;
    /// <summary>0 while the organization is not archived.</summary>
    ArchivedAt: TDateTime;
    class function FromJson(const AJson: IAbbyJson): TAbbyContactOrganization; static;
  end;

  /// <summary>A contact (ReadContactDto).</summary>
  TAbbyContact = record
    Id: string;
    FirstName: string;
    LastName: string;
    Emails: TAbbyStringArray;
    Phone: string;
    JobTitle: string;
    Notes: string;
    HasOrganization: Boolean;
    Organization: TAbbyContactOrganization;
    /// <summary>True for the default contact of its organization.</summary>
    IsDefaultContact: Boolean;
    CreatedAt: TDateTime;
    /// <summary>0 while the contact is not archived.</summary>
    ArchivedAt: TDateTime;
    /// <summary>True once a billing document names the contact.</summary>
    HasBillings: Boolean;
    /// <summary>True for a contact made while the company was in test mode.</summary>
    Test: Boolean;
    HasBillingAddress: Boolean;
    BillingAddress: TAbbyAddress;
    HasDeliveryAddress: Boolean;
    DeliveryAddress: TAbbyAddress;
    HasBankInformation: Boolean;
    BankInformation: TAbbyBankInformation;
    /// <summary>True when the contact uses URSSAF third-party payment.</summary>
    HasTiersPrestation: Boolean;
    /// <summary>One of cAbbyLocale*.</summary>
    Language: string;
    /// <summary>One of cAbbyCurrency*.</summary>
    Currency: string;
    /// <summary>cAbbyPaymentMethod* values.</summary>
    PaymentMethods: TAbbyStringArray;
    /// <summary>The object this record was read from, for the fields it does not carry.</summary>
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyContact; static;
  end;

  /// <summary>A contact as the lists give it (ReadContactListItemDto).</summary>
  TAbbyContactListItem = record
    Id: string;
    FullName: string;
    Emails: TAbbyStringArray;
    HasOrganization: Boolean;
    Organization: TAbbyContactOrganization;
    IsDefaultContact: Boolean;
    CreatedAt: TDateTime;
    ArchivedAt: TDateTime;
    HasBillings: Boolean;
    Test: Boolean;
    /// <summary>One of cAbbyClientState*; empty without URSSAF third-party payment.</summary>
    TiersPrestationState: string;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyContactListItem; static;
  end;

  TAbbyContactListItemArray = array of TAbbyContactListItem;

  /// <summary>One page of GET /contacts (ReadContactsDto).</summary>
  TAbbyContactPage = record
    Items: TAbbyContactListItemArray;
    Page: Integer;
    Limit: Integer;
    TotalDocs: Int64;
    TotalPages: Integer;
    HasNextPage: Boolean;
    HasPrevPage: Boolean;
    CountWithoutFilters: Int64;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyContactPage; static;
  end;

  TAbbyContactField = (acfFirstName, acfLastName, acfPhone, acfJobTitle, acfEmails,
    acfNotes, acfBillingAddress, acfDeliveryAddress, acfBankInformation, acfPreferences);
  TAbbyContactFields = set of TAbbyContactField;

  /// <summary>
  ///   The body of POST /contact (CreateContactDto) and PUT /contact/<id>
  ///   (UpdateContactDto). Both require FirstName and LastName; only the
  ///   update accepts a null Notes.
  /// </summary>
  TAbbyContactInput = record
  private
    FAssigned: TAbbyContactFields;
    FNulls: TAbbyContactFields;
    FFirstName: string;
    FLastName: string;
    FPhone: string;
    FJobTitle: string;
    FEmails: TAbbyStringArray;
    FNotes: string;
    FBillingAddress: TAbbyAddress;
    FDeliveryAddress: TAbbyAddress;
    FBankInformation: TAbbyBankInformation;
    FPreferences: TAbbyClientPreferences;
    procedure Assign(AField: TAbbyContactField);
    function BuildJson(const AOperation: string;
      const AAllowed, ARequired, ANullable: TAbbyContactFields): IAbbyJson;
    procedure SetFirstName(const AValue: string);
    procedure SetLastName(const AValue: string);
    procedure SetPhone(const AValue: string);
    procedure SetJobTitle(const AValue: string);
    procedure SetEmails(const AValue: TAbbyStringArray);
    procedure SetNotes(const AValue: string);
    procedure SetBillingAddress(const AValue: TAbbyAddress);
    procedure SetDeliveryAddress(const AValue: TAbbyAddress);
    procedure SetBankInformation(const AValue: TAbbyBankInformation);
    procedure SetPreferences(const AValue: TAbbyClientPreferences);
  public
    /// <summary>Nothing assigned.</summary>
    class function Empty: TAbbyContactInput; static;
    /// <summary>The two required fields assigned.</summary>
    class function Make(const AFirstName, ALastName: string): TAbbyContactInput; static;
    /// <summary>Sends null for a field that accepts it.</summary>
    /// <exception cref="EAbby">No body accepts a null for this field.</exception>
    procedure Clear(AField: TAbbyContactField);
    /// <summary>Sends nothing for this field.</summary>
    procedure Unset(AField: TAbbyContactField);
    function AssignedFields: TAbbyContactFields;
    function IsNull(AField: TAbbyContactField): Boolean;
    /// <exception cref="EAbby">A required field is missing, or a null is not accepted.</exception>
    function ToCreateJson: IAbbyJson;
    /// <exception cref="EAbby">A required field is missing.</exception>
    function ToUpdateJson: IAbbyJson;
    property FirstName: string read FFirstName write SetFirstName;
    property LastName: string read FLastName write SetLastName;
    property Phone: string read FPhone write SetPhone;
    property JobTitle: string read FJobTitle write SetJobTitle;
    property Emails: TAbbyStringArray read FEmails write SetEmails;
    property Notes: string read FNotes write SetNotes;
    property BillingAddress: TAbbyAddress read FBillingAddress write SetBillingAddress;
    property DeliveryAddress: TAbbyAddress read FDeliveryAddress write SetDeliveryAddress;
    property BankInformation: TAbbyBankInformation read FBankInformation write SetBankInformation;
    property Preferences: TAbbyClientPreferences read FPreferences write SetPreferences;
  end;

implementation

const
  cContactFieldNames: array[TAbbyContactField] of string = ('firstname', 'lastname',
    'phone', 'jobTitle', 'emails', 'notes', 'billingAddress', 'deliveryAddress',
    'bankInformations', 'preferences');
  cContactAllFields = [Low(TAbbyContactField)..High(TAbbyContactField)];
  cContactRequired = [acfFirstName, acfLastName];

{ TAbbyContactOrganization }

class function TAbbyContactOrganization.FromJson(const AJson: IAbbyJson): TAbbyContactOrganization;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyContactOrganization');
  Result.Id := LJson.GetString('id');
  Result.Name := LJson.GetString('name');
  Result.ArchivedAt := AbbyJsonUnixTime(LJson, 'archivedAt');
end;

{ TAbbyContact }

class function TAbbyContact.FromJson(const AJson: IAbbyJson): TAbbyContact;
var
  LJson, LObject: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyContact');
  Result := Default(TAbbyContact);
  Result.Id := LJson.GetString('id');
  Result.FirstName := LJson.GetString('firstname');
  Result.LastName := LJson.GetString('lastname');
  Result.Emails := AbbyJsonStrings(LJson, 'emails');
  Result.Phone := LJson.GetString('phone');
  Result.JobTitle := LJson.GetString('jobTitle');
  Result.Notes := LJson.GetString('notes');
  LObject := LJson.GetObject('organization');
  Result.HasOrganization := Assigned(LObject);
  if Result.HasOrganization then
    Result.Organization := TAbbyContactOrganization.FromJson(LObject);
  Result.IsDefaultContact := LJson.GetBoolean('defaultContact');
  Result.CreatedAt := AbbyJsonUnixTime(LJson, 'createdAt');
  Result.ArchivedAt := AbbyJsonUnixTime(LJson, 'archivedAt');
  Result.HasBillings := LJson.GetBoolean('hasBillings');
  Result.Test := LJson.GetBoolean('test');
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
  Result.HasTiersPrestation := LJson.GetBoolean('hasTiersPrestation');
  Result.Language := LJson.GetString('language');
  Result.Currency := LJson.GetString('currency');
  Result.PaymentMethods := AbbyJsonStrings(LJson, 'paymentMethods');
  Result.Json := LJson;
end;

{ TAbbyContactListItem }

class function TAbbyContactListItem.FromJson(const AJson: IAbbyJson): TAbbyContactListItem;
var
  LJson, LObject: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyContactListItem');
  Result := Default(TAbbyContactListItem);
  Result.Id := LJson.GetString('id');
  Result.FullName := LJson.GetString('fullname');
  Result.Emails := AbbyJsonStrings(LJson, 'emails');
  LObject := LJson.GetObject('organization');
  Result.HasOrganization := Assigned(LObject);
  if Result.HasOrganization then
    Result.Organization := TAbbyContactOrganization.FromJson(LObject);
  Result.IsDefaultContact := LJson.GetBoolean('defaultContact');
  Result.CreatedAt := AbbyJsonUnixTime(LJson, 'createdAt');
  Result.ArchivedAt := AbbyJsonUnixTime(LJson, 'archivedAt');
  Result.HasBillings := LJson.GetBoolean('hasBillings');
  Result.Test := LJson.GetBoolean('test');
  LObject := LJson.GetObject('tiersPrestation');
  if Assigned(LObject) then
    Result.TiersPrestationState := LObject.GetString('state');
  Result.Json := LJson;
end;

{ TAbbyContactPage }

class function TAbbyContactPage.FromJson(const AJson: IAbbyJson): TAbbyContactPage;
var
  LDocs: IAbbyJson;
  LInfo: TAbbyPageInfo;
  I: Integer;
begin
  LDocs := AbbyRequireDocs(AJson, 'TAbbyContactPage');
  LInfo := TAbbyPageInfo.FromJson(AJson);
  Result.Items := nil;
  SetLength(Result.Items, LDocs.Count);
  for I := 0 to LDocs.Count - 1 do
    Result.Items[I] := TAbbyContactListItem.FromJson(LDocs.Item(I));
  Result.Page := LInfo.Page;
  Result.Limit := LInfo.Limit;
  Result.TotalDocs := LInfo.TotalDocs;
  Result.TotalPages := LInfo.TotalPages;
  Result.HasNextPage := LInfo.HasNextPage;
  Result.HasPrevPage := LInfo.HasPrevPage;
  Result.CountWithoutFilters := LInfo.CountWithoutFilters;
  Result.Json := AJson;
end;

{ TAbbyContactInput }

class function TAbbyContactInput.Empty: TAbbyContactInput;
begin
  Result := Default(TAbbyContactInput);
end;

class function TAbbyContactInput.Make(const AFirstName, ALastName: string): TAbbyContactInput;
begin
  Result := Default(TAbbyContactInput);
  Result.FirstName := AFirstName;
  Result.LastName := ALastName;
end;

procedure TAbbyContactInput.Assign(AField: TAbbyContactField);
begin
  Include(FAssigned, AField);
  Exclude(FNulls, AField);
end;

procedure TAbbyContactInput.Clear(AField: TAbbyContactField);
begin
  if AField <> acfNotes then
    raise EAbby.CreateFmt('Contact field "%s" cannot be null', [cContactFieldNames[AField]]);
  Include(FAssigned, AField);
  Include(FNulls, AField);
end;

procedure TAbbyContactInput.Unset(AField: TAbbyContactField);
begin
  Exclude(FAssigned, AField);
  Exclude(FNulls, AField);
end;

function TAbbyContactInput.AssignedFields: TAbbyContactFields;
begin
  Result := FAssigned;
end;

function TAbbyContactInput.IsNull(AField: TAbbyContactField): Boolean;
begin
  Result := AField in FNulls;
end;

function TAbbyContactInput.BuildJson(const AOperation: string;
  const AAllowed, ARequired, ANullable: TAbbyContactFields): IAbbyJson;
var
  LField: TAbbyContactField;
begin
  for LField := Low(TAbbyContactField) to High(TAbbyContactField) do
    if (LField in ARequired) and (not (LField in FAssigned) or (LField in FNulls)) then
      raise EAbby.CreateFmt('Contact field "%s" is required by %s', [cContactFieldNames[LField], AOperation]);
  Result := TAbbyJson.NewObject;
  for LField := Low(TAbbyContactField) to High(TAbbyContactField) do
  begin
    if not (LField in FAssigned) then
      Continue;
    if not (LField in AAllowed) then
      raise EAbby.CreateFmt('Contact field "%s" is not accepted by %s', [cContactFieldNames[LField], AOperation]);
    if LField in FNulls then
    begin
      if not (LField in ANullable) then
        raise EAbby.CreateFmt('Contact field "%s" cannot be null in %s', [cContactFieldNames[LField], AOperation]);
      Result.PutNull(cContactFieldNames[LField]);
      Continue;
    end;
    case LField of
      acfFirstName: Result.PutString('firstname', FFirstName);
      acfLastName: Result.PutString('lastname', FLastName);
      acfPhone: Result.PutString('phone', FPhone);
      acfJobTitle: Result.PutString('jobTitle', FJobTitle);
      acfEmails: Result.Put('emails', AbbyJsonStringsValue(FEmails));
      acfNotes: Result.PutString('notes', FNotes);
      acfBillingAddress: Result.Put('billingAddress', FBillingAddress.ToJson);
      acfDeliveryAddress: Result.Put('deliveryAddress', FDeliveryAddress.ToJson);
      acfBankInformation: Result.Put('bankInformations', FBankInformation.ToJson);
      acfPreferences: Result.Put('preferences', FPreferences.ToJson);
    end;
  end;
end;

function TAbbyContactInput.ToCreateJson: IAbbyJson;
begin
  Result := BuildJson('POST /contact', cContactAllFields, cContactRequired, []);
end;

function TAbbyContactInput.ToUpdateJson: IAbbyJson;
begin
  Result := BuildJson('PUT /contact', cContactAllFields, cContactRequired, [acfNotes]);
end;

procedure TAbbyContactInput.SetFirstName(const AValue: string);
begin
  FFirstName := AValue;
  Assign(acfFirstName);
end;

procedure TAbbyContactInput.SetLastName(const AValue: string);
begin
  FLastName := AValue;
  Assign(acfLastName);
end;

procedure TAbbyContactInput.SetPhone(const AValue: string);
begin
  FPhone := AValue;
  Assign(acfPhone);
end;

procedure TAbbyContactInput.SetJobTitle(const AValue: string);
begin
  FJobTitle := AValue;
  Assign(acfJobTitle);
end;

procedure TAbbyContactInput.SetEmails(const AValue: TAbbyStringArray);
begin
  FEmails := Copy(AValue);
  Assign(acfEmails);
end;

procedure TAbbyContactInput.SetNotes(const AValue: string);
begin
  FNotes := AValue;
  Assign(acfNotes);
end;

procedure TAbbyContactInput.SetBillingAddress(const AValue: TAbbyAddress);
begin
  FBillingAddress := AValue;
  Assign(acfBillingAddress);
end;

procedure TAbbyContactInput.SetDeliveryAddress(const AValue: TAbbyAddress);
begin
  FDeliveryAddress := AValue;
  Assign(acfDeliveryAddress);
end;

procedure TAbbyContactInput.SetBankInformation(const AValue: TAbbyBankInformation);
begin
  FBankInformation := AValue;
  Assign(acfBankInformation);
end;

procedure TAbbyContactInput.SetPreferences(const AValue: TAbbyClientPreferences);
begin
  FPreferences := AValue;
  FPreferences.PaymentMethods := Copy(AValue.PaymentMethods);
  Assign(acfPreferences);
end;

end.
