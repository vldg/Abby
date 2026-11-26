unit Test.Abby.Contacts;

{
  The Contacts group: the records it reads, the bodies it writes, and the
  checks its input makes before anything is sent.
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
  Abby.Models.Contacts, Test.Abby.ApiCase;

type
  TestContacts = class(TApiTestCase)
  published
    procedure TestGet;
    procedure TestList;
    procedure TestAdd;
    procedure TestUpdateClearsNotes;
    procedure TestClearRefused;
    procedure TestRequiredFields;
    procedure TestUnsetAndArrays;
    procedure TestDelete;
    procedure TestIdEncoded;
  end;

implementation

uses
  Test.Abby.Support;

procedure TestContacts.TestGet;
var
  LContact: TAbbyContact;
begin
  FSimulated.Plan('GET', Url('/contact/ct-1'), 200, cContactJson);
  LContact := FApi.Contacts.Get('ct-1');
  CheckEquals('ct-1', LContact.Id);
  CheckEquals('Jean', LContact.FirstName);
  CheckEquals('Dupont', LContact.LastName);
  CheckEquals(1, Length(LContact.Emails));
  CheckEquals('+33100000000', LContact.Phone);
  CheckEquals('Manager', LContact.JobTitle);
  CheckTrue(LContact.HasOrganization);
  CheckEquals('Atelier Dupont', LContact.Organization.Name);
  CheckTrue(LContact.Organization.ArchivedAt = 0);
  CheckTrue(LContact.IsDefaultContact);
  CheckEquals('2025-11-18T00:00:00.000Z', AbbyTimestampToStr(LContact.CreatedAt));
  CheckTrue(LContact.ArchivedAt = 0);
  CheckTrue(LContact.Test);
  CheckTrue(LContact.HasBillingAddress);
  CheckEquals('1 rue de la Paix', LContact.BillingAddress.Address);
  CheckEquals('', LContact.BillingAddress.Complement, 'null reads as empty');
  CheckEquals('75002', LContact.BillingAddress.ZipCode);
  CheckEquals('FR', LContact.BillingAddress.Country);
  CheckFalse(LContact.HasDeliveryAddress, 'A null address');
  CheckTrue(LContact.HasBankInformation);
  CheckEquals('TESTFRPP', LContact.BankInformation.Bic);
  CheckEquals('Calls in the morning', LContact.Notes);
  CheckEquals(cAbbyLocaleFr, LContact.Language);
  CheckEquals(cAbbyCurrencyEur, LContact.Currency);
  CheckEquals(cAbbyPaymentMethodCheque, LContact.PaymentMethods[1]);
end;

procedure TestContacts.TestList;
var
  LQuery: TAbbyPageQuery;
  LPage: TAbbyContactPage;
begin
  FSimulated.Plan('GET', Url('/contacts?page=2&limit=50&search=Dupont&orderBy=name&orderDirection=DESC'),
    200, '{"countWithoutFilters":120,"totalDocs":51,"limit":50,"totalPages":2,'
    + '"hasNextPage":false,"hasPrevPage":true,"nextPage":null,"page":2,"prevPage":1,'
    + '"docs":[{"id":"ct-9","fullname":"Jeanne Dupont","emails":[],"createdAt":1763424000,'
    + '"test":false,"hasBillings":true,"organization":{"id":"org-1","name":"Atelier Dupont"},'
    + '"tiersPrestation":{"state":"synced"}}]}');
  LQuery := TAbbyPageQuery.Make(2, 50);
  LQuery.AddParam('search', 'Dupont');
  LQuery.AddParam('orderBy', cAbbyOrderByName);
  LQuery.AddParam('orderDirection', cAbbyOrderDescending);
  LPage := FApi.Contacts.List(LQuery);
  CheckEquals(1, Length(LPage.Items));
  CheckEquals('Jeanne Dupont', LPage.Items[0].FullName);
  CheckTrue(LPage.Items[0].HasBillings);
  CheckTrue(LPage.Items[0].HasOrganization);
  CheckTrue(LPage.Items[0].HasThirdPartyPayment);
  CheckEquals(cAbbyClientStateSynced, LPage.Items[0].ThirdPartyPayment.State);
  CheckEquals(2, LPage.Page);
  CheckEquals(Int64(51), LPage.TotalDocs);
  CheckEquals(Int64(120), LPage.CountWithoutFilters);
  CheckFalse(LPage.HasNextPage);
  CheckTrue(LPage.HasPrevPage);
end;

procedure TestContacts.TestAdd;
var
  LInput: TAbbyContactInput;
  LContact: TAbbyContact;
begin
  FSimulated.Plan('POST', Url('/contact'), 201, cContactJson);
  LInput := TAbbyContactInput.Make('Jean', 'Dupont');
  LInput.Emails := StringsOf(['jean.dupont@example.test']);
  LInput.BillingAddress := TAbbyAddress.Make('1 rue de la Paix', '75002', 'Paris', 'FR');
  LInput.BankInformation := TAbbyBankInformation.Make('FR7600000000000000000000000', 'TESTFRPP', 'Jean Dupont');
  LInput.Preferences := TAbbyClientPreferences.Make(cAbbyLocaleEn, '', [cAbbyPaymentMethodTransfer]);
  LContact := FApi.Contacts.Add(LInput);
  CheckEquals('ct-1', LContact.Id);
  CheckEquals('POST', Request(0).Method);
  CheckBody(0, '{"firstname":"Jean","lastname":"Dupont","emails":["jean.dupont@example.test"],'
    + '"billingAddress":{"address":"1 rue de la Paix","city":"Paris","zipCode":"75002","country":"FR"},'
    + '"bankInformations":{"iban":"FR7600000000000000000000000","bic":"TESTFRPP","holder":"Jean Dupont"},'
    + '"preferences":{"language":"en","paymentMethods":["transfer"]}}');
end;

procedure TestContacts.TestUpdateClearsNotes;
var
  LInput: TAbbyContactInput;
begin
  FSimulated.Plan('PUT', Url('/contact/ct-1'), 200, cContactJson);
  LInput := TAbbyContactInput.Make('Jean', 'Dupont');
  LInput.Notes := 'Old';
  LInput.Clear(acfNotes);
  CheckTrue(LInput.IsNull(acfNotes));
  FApi.Contacts.Update('ct-1', LInput);
  CheckEquals('PUT', Request(0).Method);
  CheckBody(0, '{"firstname":"Jean","lastname":"Dupont","notes":null}');
  LInput.Notes := 'New';
  CheckFalse(LInput.IsNull(acfNotes), 'Assigning a value undoes Clear');
end;

procedure TestContacts.TestClearRefused;
var
  LInput: TAbbyContactInput;
begin
  LInput := TAbbyContactInput.Make('Jean', 'Dupont');
  try
    LInput.Clear(acfPhone);
    Fail('No body accepts a null phone');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'phone'), E.Message);
  end;
  LInput.Clear(acfNotes);
  try
    LInput.ToCreateJson;
    Fail('The create body does not accept a null note');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'POST /contact'), E.Message);
  end;
end;

procedure TestContacts.TestRequiredFields;
var
  LInput: TAbbyContactInput;
begin
  LInput := TAbbyContactInput.Empty;
  LInput.FirstName := 'Jean';
  try
    FApi.Contacts.Add(LInput);
    Fail('lastname is required');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'lastname'), E.Message);
  end;
  CheckEquals(0, RequestCount, 'Nothing was sent');
end;

procedure TestContacts.TestUnsetAndArrays;
var
  LInput: TAbbyContactInput;
  LEmails: TAbbyStringArray;
begin
  LInput := TAbbyContactInput.Make('Jean', 'Dupont');
  LInput.Phone := '+33100000000';
  LInput.Unset(acfPhone);
  CheckFalse(acfPhone in LInput.AssignedFields);
  LEmails := StringsOf(['a@example.test']);
  LInput.Emails := LEmails;
  LEmails[0] := 'changed@example.test';
  CheckEquals('a@example.test', LInput.Emails[0], 'The input keeps its own copy');
  CheckEquals(CanonicalJson('{"firstname":"Jean","lastname":"Dupont","emails":["a@example.test"]}'),
    CanonicalJson(LInput.ToUpdateJson.ToJson));
end;

procedure TestContacts.TestDelete;
begin
  FSimulated.Plan('DELETE', Url('/contact/ct-1'), 200, '');
  FApi.Contacts.Delete('ct-1');
  CheckEquals('DELETE', Request(0).Method);
  CheckNoBody(0);
end;

procedure TestContacts.TestIdEncoded;
begin
  FSimulated.Plan('GET', Url('/contact/by-legacy/a%2Fb%3F'), 200, cContactJson);
  CheckEquals('ct-1', FApi.Contacts.GetByLegacyId('a/b?').Id,
    'An ID cannot escape its path segment');
end;

initialization
  RegisterAbbyTest('Resources', TestContacts);

end.
