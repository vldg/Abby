unit Abby.Api;

{
  The whole Abby API behind one object.
  -------------------------------------
  TAbbyApi is a TAbbyClient that also owns one resource object per API
  group:

    Api := TAbbyApi.Create('suk_...');
    try
      Me := Api.Company.GetMe;
      Draft := Api.Invoices.Add(ContactId);
      Lines := TAbbyUpdateLinesInput.Make;
      Lines.AddLine(TAbbyLineInput.Service('Consulting', 2, cAbbyUnitDay, 50000, cAbbyVatFr2000));
      Api.Billings.UpdateLines(Draft.Id, Lines);
      Api.Billings.FinalizeChecked(Draft.Id);
      Api.Billings.Download(Draft.Id, PdfStream);
    finally
      Api.Free;
    end;

  An application that wants to link only some groups can instead create a
  TAbbyClient and the group classes it needs (TAbbyCompanyApi...).

  This unit links the compiler's native transport (Abby.Http.Delphi or
  Abby.Http.Fpc), so that the default transport always exists.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  Abby.Http, Abby.Auth, Abby.Client, Abby.Api.Company, Abby.Api.Contacts,
  Abby.Api.Organizations, Abby.Api.Billings, Abby.Api.Invoices, Abby.Api.Payments;

type
  TAbbyApi = class(TAbbyClient)
  private
    FCompany: TAbbyCompanyApi;
    FContacts: TAbbyContactsApi;
    FOrganizations: TAbbyOrganizationsApi;
    FBillings: TAbbyBillingsApi;
    FInvoices: TAbbyInvoicesApi;
    FPayments: TAbbyPaymentsApi;
  public
    constructor Create(const AAuth: IAbbyAuth; const ATransport: IAbbyHttpTransport = nil); overload;
    /// <summary>A client authenticated by an API key kept in memory.</summary>
    constructor Create(const AApiKey: string; const ATransport: IAbbyHttpTransport = nil); overload;
    destructor Destroy; override;
    property Company: TAbbyCompanyApi read FCompany;
    property Contacts: TAbbyContactsApi read FContacts;
    property Organizations: TAbbyOrganizationsApi read FOrganizations;
    /// <summary>The routes every document type shares.</summary>
    property Billings: TAbbyBillingsApi read FBillings;
    property Invoices: TAbbyInvoicesApi read FInvoices;
    property Payments: TAbbyPaymentsApi read FPayments;
  end;

implementation

uses
  {$IFDEF FPC}
  Abby.Http.Fpc;
  {$ELSE}
  Abby.Http.Delphi;
  {$ENDIF}

constructor TAbbyApi.Create(const AAuth: IAbbyAuth; const ATransport: IAbbyHttpTransport);
begin
  inherited Create(AAuth, ATransport);
  FCompany := TAbbyCompanyApi.Create(Self);
  FContacts := TAbbyContactsApi.Create(Self);
  FOrganizations := TAbbyOrganizationsApi.Create(Self);
  FBillings := TAbbyBillingsApi.Create(Self);
  FInvoices := TAbbyInvoicesApi.Create(Self);
  FPayments := TAbbyPaymentsApi.Create(Self);
end;

constructor TAbbyApi.Create(const AApiKey: string; const ATransport: IAbbyHttpTransport);
begin
  Create(TAbbyApiKeyAuth.Create(AApiKey), ATransport);
end;

destructor TAbbyApi.Destroy;
begin
  FPayments.Free;
  FInvoices.Free;
  FBillings.Free;
  FOrganizations.Free;
  FContacts.Free;
  FCompany.Free;
  inherited;
end;

end.
