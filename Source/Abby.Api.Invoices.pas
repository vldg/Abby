unit Abby.Api.Invoices;

{
  Invoices group of the Abby API: the routes only invoices have.
  --------------------------------------------------------------
    POST  /v2/billing/invoice/<customerId>                    Add
    GET   /v2/billing/invoice/<id>                            Get
    PATCH /v2/billing/invoice/<id>/general-informations       UpdateGeneralInformation

  An invoice is built in steps: Add makes an empty draft for a contact or
  an organization, Billings.UpdateLines sets its lines,
  UpdateGeneralInformation its notes and legal mentions, and
  Billings.Finalize numbers it. The answers are TAbbyBillingDocument
  records, as for the generic routes.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  Abby.Client, Abby.Models.Billings, Abby.Models.Invoices;

type
  TAbbyInvoicesApi = class
  private
    FClient: TAbbyClient;
    function InvoicePath(const AId, ASuffix: string): string;
  public
    constructor Create(AClient: TAbbyClient);
    /// <summary>
    ///   An empty draft invoice for ACustomerId, the ID of a contact or of
    ///   an organization. POST /v2/billing/invoice/(customerId)
    /// </summary>
    function Add(const ACustomerId: string): TAbbyBillingDocument;
    /// <summary>GET /v2/billing/invoice/(invoiceId)</summary>
    function Get(const AId: string): TAbbyBillingDocument;
    /// <summary>
    ///   Sends only the assigned fields. PATCH
    ///   /v2/billing/invoice/(invoiceId)/general-informations
    /// </summary>
    function UpdateGeneralInformation(const AId: string;
      const AInput: TAbbyInvoiceGeneralInformationInput): TAbbyBillingDocument;
    property Client: TAbbyClient read FClient;
  end;

implementation

uses
  Abby.Types;

constructor TAbbyInvoicesApi.Create(AClient: TAbbyClient);
begin
  inherited Create;
  if not Assigned(AClient) then
    raise EAbby.Create('TAbbyInvoicesApi needs a TAbbyClient');
  FClient := AClient;
end;

function TAbbyInvoicesApi.InvoicePath(const AId, ASuffix: string): string;
begin
  if AId = '' then
    raise EAbby.Create('An invoice or customer ID is required');
  Result := '/v2/billing/invoice/' + AbbyUrlEncode(AId) + ASuffix;
end;

function TAbbyInvoicesApi.Add(const ACustomerId: string): TAbbyBillingDocument;
begin
  // No body: the route takes none.
  Result := TAbbyBillingDocument.FromJson(FClient.SendJson('POST', InvoicePath(ACustomerId, '')));
end;

function TAbbyInvoicesApi.Get(const AId: string): TAbbyBillingDocument;
begin
  Result := TAbbyBillingDocument.FromJson(FClient.Get(InvoicePath(AId, '')));
end;

function TAbbyInvoicesApi.UpdateGeneralInformation(const AId: string;
  const AInput: TAbbyInvoiceGeneralInformationInput): TAbbyBillingDocument;
begin
  Result := TAbbyBillingDocument.FromJson(FClient.SendJson('PATCH',
    InvoicePath(AId, '/general-informations'), '', AInput.ToJson));
end;

end.
