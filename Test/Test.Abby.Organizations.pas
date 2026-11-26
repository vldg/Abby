unit Test.Abby.Organizations;

{
  The Organizations group and the contacts of an organization.
}

{$I Abby.inc}

interface

uses
  SysUtils,
  {$IFDEF FPC}
  fpcunit, testregistry,
  {$ELSE}
  TestFramework,
  {$ENDIF}
  Abby.Types, Abby.Json, Abby.Query, Abby.Client, Abby.Models.Common,
  Abby.Models.Contacts, Abby.Models.Organizations, Test.Abby.ApiCase;

type
  TestOrganizations = class(TApiTestCase)
  published
    procedure TestList;
    procedure TestAdd;
    procedure TestNameRequired;
    procedure TestListContacts;
    procedure TestAddContact;
    procedure TestDefaultContactOnUpdateOnly;
    procedure TestSetDefaultContact;
  end;

implementation

uses
  Test.Abby.Support;

const
  cOrganizationJson = '{"language":"fr","currency":"EUR","paymentMethods":["transfer"],'
    + '"id":"org-1","name":"Atelier Dupont SARL","commercialName":"Atelier Dupont",'
    + '"emails":["contact@example.test"],"siret":"12345678900012","vatNumber":"FR00123456789",'
    + '"countContacts":3,"billingAddress":{"address":"1 rue de la Paix","complement":"Bat. B",'
    + '"city":"Paris","zipCode":"75002","country":"FR"},"deliveryAddress":null,'
    + '"bankInformations":null,"notes":"","createdAt":1763424000,"archivedAt":1763510400,'
    + '"hasBillings":true,"test":false}';

procedure TestOrganizations.TestList;
var
  LQuery: TAbbyPageQuery;
  LPage: TAbbyOrganizationPage;
  LOrganization: TAbbyOrganization;
begin
  FSimulated.Plan('GET', Url('/organizations?page=1&limit=100&archived=true'), 200,
    '{"countWithoutFilters":1,"totalDocs":1,"limit":100,"totalPages":1,"hasNextPage":false,'
    + '"hasPrevPage":false,"nextPage":null,"page":1,"prevPage":null,"docs":[' + cOrganizationJson + ']}');
  LQuery := TAbbyPageQuery.First(100);
  LQuery.AddBoolean('archived', True);
  LPage := FApi.Organizations.List(LQuery);
  CheckEquals(1, Length(LPage.Items));
  CheckFalse(LPage.HasNextPage);
  LOrganization := LPage.Items[0];
  CheckEquals('org-1', LOrganization.Id);
  CheckEquals('Atelier Dupont SARL', LOrganization.Name);
  CheckEquals('Atelier Dupont', LOrganization.CommercialName);
  CheckEquals('12345678900012', LOrganization.Siret);
  CheckEquals('FR00123456789', LOrganization.VatNumber);
  CheckEquals(3, LOrganization.ContactCount);
  CheckEquals('Bat. B', LOrganization.BillingAddress.Complement);
  CheckFalse(LOrganization.HasDeliveryAddress);
  CheckFalse(LOrganization.HasBankInformation, 'A null object');
  CheckEquals('2025-11-19T00:00:00.000Z', AbbyTimestampToStr(LOrganization.ArchivedAt));
  CheckTrue(LOrganization.HasBillings);
  CheckEquals(cAbbyPaymentMethodTransfer, LOrganization.PaymentMethods[0]);
end;

procedure TestOrganizations.TestAdd;
var
  LInput: TAbbyOrganizationInput;
begin
  FSimulated.Plan('POST', Url('/organization'), 201, cOrganizationJson);
  LInput := TAbbyOrganizationInput.Make('Atelier Dupont SARL');
  LInput.Siret := '12345678900012';
  LInput.BillingAddress := TAbbyAddress.Make('1 rue de la Paix', '75002', 'Paris', 'FR');
  CheckEquals('org-1', FApi.Organizations.Add(LInput).Id);
  CheckBody(0, '{"name":"Atelier Dupont SARL","siret":"12345678900012",'
    + '"billingAddress":{"address":"1 rue de la Paix","city":"Paris","zipCode":"75002","country":"FR"}}');
end;

procedure TestOrganizations.TestNameRequired;
var
  LInput: TAbbyOrganizationInput;
begin
  LInput := TAbbyOrganizationInput.Empty;
  LInput.Siret := '12345678900012';
  try
    FApi.Organizations.Update('org-1', LInput);
    Fail('name is required');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'name'), E.Message);
  end;
  CheckEquals(0, RequestCount);
end;

procedure TestOrganizations.TestListContacts;
var
  LContacts: TAbbyContactListItemArray;
begin
  FSimulated.Plan('GET', Url('/organization/org-1/contacts'), 200,
    '[{"id":"ct-1","fullname":"Jean Dupont","createdAt":1763424000,"test":false,'
    + '"hasBillings":false,"defaultContact":true},{"id":"ct-2","fullname":"Paul Martin",'
    + '"createdAt":1763424000,"test":false,"hasBillings":false}]');
  LContacts := FApi.Organizations.ListContacts('org-1');
  CheckEquals(2, Length(LContacts));
  CheckTrue(LContacts[0].IsDefaultContact);
  CheckEquals('Paul Martin', LContacts[1].FullName);
  CheckFalse(LContacts[1].HasOrganization);
end;

procedure TestOrganizations.TestAddContact;
var
  LInput: TAbbyOrganizationContactInput;
begin
  FSimulated.Plan('POST', Url('/organization/org-1/contact'), 201, cContactJson);
  LInput := TAbbyOrganizationContactInput.Make('Jean', 'Dupont');
  LInput.JobTitle := 'Manager';
  CheckEquals('ct-1', FApi.Organizations.AddContact('org-1', LInput).Id);
  CheckBody(0, '{"firstname":"Jean","lastname":"Dupont","jobTitle":"Manager"}');
end;

procedure TestOrganizations.TestDefaultContactOnUpdateOnly;
var
  LInput: TAbbyOrganizationContactInput;
begin
  LInput := TAbbyOrganizationContactInput.Make('Jean', 'Dupont');
  LInput.IsDefaultContact := True;
  try
    FApi.Organizations.AddContact('org-1', LInput);
    Fail('The create body has no defaultContact');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'defaultContact'), E.Message);
  end;
  CheckEquals(0, RequestCount);
  FSimulated.Plan('PUT', Url('/organization/contact/ct-1'), 200, cContactJson);
  FApi.Organizations.UpdateContact('ct-1', LInput);
  CheckBody(0, '{"firstname":"Jean","lastname":"Dupont","defaultContact":true}');
end;

procedure TestOrganizations.TestSetDefaultContact;
begin
  FSimulated.Plan('PATCH', Url('/organization/org-1/default-contact'), 200, '');
  FApi.Organizations.SetDefaultContact('org-1', 'ct-2');
  CheckBody(0, '{"defaultContactId":"ct-2"}');
end;

initialization
  RegisterAbbyTest('Resources', TestOrganizations);

end.
