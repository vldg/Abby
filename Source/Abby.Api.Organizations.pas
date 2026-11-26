unit Abby.Api.Organizations;

{
  Organizations group of the Abby API.
  ------------------------------------
    GET    /organizations                         List
    GET    /organization/<id>                     Get
    POST   /organization                          Add
    PUT    /organization/<id>                     Update
    DELETE /organization/<id>                     Delete
    GET    /organization/<id>/contacts            ListContacts
    POST   /organization/<id>/contact             AddContact
    PUT    /organization/contact/<id>             UpdateContact
    PATCH  /organization/<id>/default-contact     SetDefaultContact

  List requires a page and a limit (100 at most). Its other parameters:
  search, orderBy (cAbbyOrderBy*), orderDirection and archived.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  Abby.Query, Abby.Client, Abby.Models.Contacts, Abby.Models.Organizations;

type
  TAbbyOrganizationsApi = class
  private
    FClient: TAbbyClient;
  public
    constructor Create(AClient: TAbbyClient);
    /// <summary>One page of organizations. GET /organizations</summary>
    function List(const AQuery: TAbbyPageQuery): TAbbyOrganizationPage;
    /// <summary>GET /organization/(id)</summary>
    function Get(const AId: string): TAbbyOrganization;
    /// <summary>POST /organization</summary>
    function Add(const AInput: TAbbyOrganizationInput): TAbbyOrganization;
    /// <summary>Name is required, as in Add. PUT /organization/(id)</summary>
    function Update(const AId: string; const AInput: TAbbyOrganizationInput): TAbbyOrganization;
    /// <summary>DELETE /organization/(organizationId)</summary>
    procedure Delete(const AId: string);
    /// <summary>Every contact of the organization, in one array. GET /organization/(id)/contacts</summary>
    function ListContacts(const AId: string): TAbbyContactListItemArray;
    /// <summary>POST /organization/(id)/contact</summary>
    function AddContact(const AId: string; const AInput: TAbbyOrganizationContactInput): TAbbyContact;
    /// <summary>PUT /organization/contact/(id), with the contact's ID.</summary>
    function UpdateContact(const AContactId: string; const AInput: TAbbyOrganizationContactInput): TAbbyContact;
    /// <summary>PATCH /organization/(organizationId)/default-contact</summary>
    procedure SetDefaultContact(const AId, AContactId: string);
    property Client: TAbbyClient read FClient;
  end;

implementation

uses
  Abby.Types, Abby.Json, Abby.Models.Base;

constructor TAbbyOrganizationsApi.Create(AClient: TAbbyClient);
begin
  inherited Create;
  if not Assigned(AClient) then
    raise EAbby.Create('TAbbyOrganizationsApi needs a TAbbyClient');
  FClient := AClient;
end;

function TAbbyOrganizationsApi.List(const AQuery: TAbbyPageQuery): TAbbyOrganizationPage;
begin
  Result := TAbbyOrganizationPage.FromJson(FClient.Get('/organizations', AQuery.ToQueryString));
end;

function TAbbyOrganizationsApi.Get(const AId: string): TAbbyOrganization;
begin
  Result := TAbbyOrganization.FromJson(FClient.Get('/organization/' + AbbyUrlEncode(AId)));
end;

function TAbbyOrganizationsApi.Add(const AInput: TAbbyOrganizationInput): TAbbyOrganization;
begin
  Result := TAbbyOrganization.FromJson(FClient.SendJson('POST', '/organization', '',
    AInput.ToCreateJson));
end;

function TAbbyOrganizationsApi.Update(const AId: string;
  const AInput: TAbbyOrganizationInput): TAbbyOrganization;
begin
  Result := TAbbyOrganization.FromJson(FClient.SendJson('PUT', '/organization/' + AbbyUrlEncode(AId),
    '', AInput.ToUpdateJson));
end;

procedure TAbbyOrganizationsApi.Delete(const AId: string);
begin
  FClient.Send('DELETE', '/organization/' + AbbyUrlEncode(AId));
end;

function TAbbyOrganizationsApi.ListContacts(const AId: string): TAbbyContactListItemArray;
var
  LArray: IAbbyJson;
  I: Integer;
begin
  LArray := AbbyRequireArray(FClient.Get('/organization/' + AbbyUrlEncode(AId) + '/contacts'),
    'TAbbyContactListItemArray');
  Result := nil;
  SetLength(Result, LArray.Count);
  for I := 0 to LArray.Count - 1 do
    Result[I] := TAbbyContactListItem.FromJson(LArray.Item(I));
end;

function TAbbyOrganizationsApi.AddContact(const AId: string;
  const AInput: TAbbyOrganizationContactInput): TAbbyContact;
begin
  Result := TAbbyContact.FromJson(FClient.SendJson('POST',
    '/organization/' + AbbyUrlEncode(AId) + '/contact', '', AInput.ToCreateJson));
end;

function TAbbyOrganizationsApi.UpdateContact(const AContactId: string;
  const AInput: TAbbyOrganizationContactInput): TAbbyContact;
begin
  Result := TAbbyContact.FromJson(FClient.SendJson('PUT',
    '/organization/contact/' + AbbyUrlEncode(AContactId), '', AInput.ToUpdateJson));
end;

procedure TAbbyOrganizationsApi.SetDefaultContact(const AId, AContactId: string);
begin
  if AContactId = '' then
    raise EAbby.Create('SetDefaultContact needs a contact ID');
  FClient.Send('PATCH', '/organization/' + AbbyUrlEncode(AId) + '/default-contact', '',
    TAbbyJson.NewObject.PutString('defaultContactId', AContactId));
end;

end.
