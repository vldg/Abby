unit Abby.Api.Contacts;

{
  Contacts group of the Abby API.
  -------------------------------
    GET    /contacts                   List
    GET    /contact/<id>               Get
    GET    /contact/by-legacy/<id>     GetByLegacyId
    POST   /contact                    Add
    PUT    /contact/<id>               Update
    DELETE /contact/<id>               Delete

  List takes a TAbbyPageQuery; always give it a page and a limit (100 at
  most), which this route requires although the spec marks them optional.
  Its other parameters: search, orderBy (cAbbyOrderBy*), orderDirection
  (cAbbyOrderAscending, cAbbyOrderDescending), archived and forCertificate.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  Abby.Query, Abby.Client, Abby.Models.Contacts;

type
  TAbbyContactsApi = class
  private
    FClient: TAbbyClient;
  public
    constructor Create(AClient: TAbbyClient);
    /// <summary>One page of contacts. GET /contacts</summary>
    function List(const AQuery: TAbbyPageQuery): TAbbyContactPage;
    /// <summary>GET /contact/(id)</summary>
    function Get(const AId: string): TAbbyContact;
    /// <summary>A contact by its ID in the former Abby. GET /contact/by-legacy/(legacyId)</summary>
    function GetByLegacyId(const ALegacyId: string): TAbbyContact;
    /// <summary>POST /contact</summary>
    function Add(const AInput: TAbbyContactInput): TAbbyContact;
    /// <summary>FirstName and LastName are required, as in Add. PUT /contact/(id)</summary>
    function Update(const AId: string; const AInput: TAbbyContactInput): TAbbyContact;
    /// <summary>DELETE /contact/(id)</summary>
    procedure Delete(const AId: string);
    property Client: TAbbyClient read FClient;
  end;

implementation

uses
  Abby.Types;

constructor TAbbyContactsApi.Create(AClient: TAbbyClient);
begin
  inherited Create;
  if not Assigned(AClient) then
    raise EAbby.Create('TAbbyContactsApi needs a TAbbyClient');
  FClient := AClient;
end;

function TAbbyContactsApi.List(const AQuery: TAbbyPageQuery): TAbbyContactPage;
begin
  Result := TAbbyContactPage.FromJson(FClient.Get('/contacts', AQuery.ToQueryString));
end;

function TAbbyContactsApi.Get(const AId: string): TAbbyContact;
begin
  Result := TAbbyContact.FromJson(FClient.Get('/contact/' + AbbyUrlEncode(AId)));
end;

function TAbbyContactsApi.GetByLegacyId(const ALegacyId: string): TAbbyContact;
begin
  Result := TAbbyContact.FromJson(FClient.Get('/contact/by-legacy/' + AbbyUrlEncode(ALegacyId)));
end;

function TAbbyContactsApi.Add(const AInput: TAbbyContactInput): TAbbyContact;
begin
  Result := TAbbyContact.FromJson(FClient.SendJson('POST', '/contact', '', AInput.ToCreateJson));
end;

function TAbbyContactsApi.Update(const AId: string; const AInput: TAbbyContactInput): TAbbyContact;
begin
  Result := TAbbyContact.FromJson(FClient.SendJson('PUT', '/contact/' + AbbyUrlEncode(AId), '',
    AInput.ToUpdateJson));
end;

procedure TAbbyContactsApi.Delete(const AId: string);
begin
  FClient.Send('DELETE', '/contact/' + AbbyUrlEncode(AId));
end;

end.
