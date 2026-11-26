unit Abby.Api.Billings;

{
  Billings group of the Abby API: the routes every document type shares.
  ----------------------------------------------------------------------
    GET    /v2/billings                      List
    GET    /v2/billing/<id>                  Get
    DELETE /v2/billing/<id>                  Delete
    PATCH  /v2/billing/<id>/archive          Archive
    PATCH  /v2/billing/<id>/unarchive        Unarchive
    PATCH  /v2/billing/<id>/lines            UpdateLines
    PATCH  /v2/billing/<id>/finalize         Finalize, FinalizeChecked
    GET    /v2/billing/<id>/download         Download
    POST   /v2/billing/<id>/send-by-email    SendByEmail

  Finalizing gives a document its legal number: it cannot be undone, and a
  finalized invoice can no longer be deleted. Abby has no sandbox: try the
  lifecycle on a company in test mode (TAbbyCompany.IsInTestMode).

  None of the PATCH routes is resent after a server error or a lost
  connection (see TAbbyClient), since the API has no idempotency keys.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  Classes, Abby.Types, Abby.Query, Abby.Client, Abby.Models.Billings;

type
  /// <summary>FinalizeChecked found a draft that does not meet its requirements; nothing was sent.</summary>
  EAbbyNotFinalizable = class(EAbby)
  private
    FDocumentId: string;
    FRequirements: TAbbyFinalizeRequirementArray;
  public
    constructor Create(const ADocument: TAbbyBillingDocument);
    property DocumentId: string read FDocumentId;
    /// <summary>The unmet requirements, with the API's messages (in French).</summary>
    property Requirements: TAbbyFinalizeRequirementArray read FRequirements;
  end;

  TAbbyBillingsApi = class
  private
    FClient: TAbbyClient;
    function DocumentPath(const AId, ASuffix: string): string;
  public
    constructor Create(AClient: TAbbyClient);
    /// <summary>
    ///   One page of documents of every type. ATest picks the documents
    ///   made in test mode or the others; the API requires it. Give AQuery
    ///   a page and a limit; its other parameters include state and type
    ///   (repeated keys: AddValues), search, customerId, organizationId,
    ///   archived, late, and a date range (SetRange with cAbbyRange*).
    ///   GET /v2/billings
    /// </summary>
    function List(ATest: Boolean; const AQuery: TAbbyPageQuery): TAbbyBillingPage;
    /// <summary>A document of any type. GET /v2/billing/(documentId)</summary>
    function Get(const AId: string): TAbbyBillingDocument;
    /// <summary>Deletes a draft for good. DELETE /v2/billing/(documentId)</summary>
    procedure Delete(const AId: string);
    /// <summary>PATCH /v2/billing/(documentId)/archive</summary>
    function Archive(const AId: string): TAbbyBillingDocument;
    /// <summary>PATCH /v2/billing/(documentId)/unarchive</summary>
    function Unarchive(const AId: string): TAbbyBillingDocument;
    /// <summary>
    ///   Replaces every line of a draft invoice, estimate or credit note
    ///   (advances have no lines). PATCH /v2/billing/(billingId)/lines
    /// </summary>
    function UpdateLines(const AId: string; const AInput: TAbbyUpdateLinesInput): TAbbyBillingDocument;
    /// <summary>
    ///   Numbers the document; this cannot be undone. The API refuses a
    ///   draft whose Finalizable is False. PATCH /v2/billing/(billingId)/finalize
    /// </summary>
    function Finalize(const AId: string): TAbbyBillingDocument;
    /// <summary>
    ///   Reads the document first, and finalizes it only when it is
    ///   Finalizable: two requests instead of one, and an error that names
    ///   the unmet requirements.
    /// </summary>
    /// <exception cref="EAbbyNotFinalizable">The document is not finalizable; nothing was finalized.</exception>
    function FinalizeChecked(const AId: string): TAbbyBillingDocument;
    /// <summary>
    ///   Writes the document's PDF to AStream, from its current position,
    ///   and returns the file name the API gives (empty when it gives
    ///   none). ALocale (cAbbyLocale*) picks the language of the PDF.
    ///   GET /v2/billing/(billingId)/download
    /// </summary>
    function Download(const AId: string; AStream: TStream; const ALocale: string = ''): string;
    /// <summary>Emails the document from Abby. POST /v2/billing/(billingId)/send-by-email</summary>
    procedure SendByEmail(const AId: string; const AInput: TAbbySendByEmailInput);
    property Client: TAbbyClient read FClient;
  end;

implementation

uses
  SysUtils, Abby.Http;

{ EAbbyNotFinalizable }

constructor EAbbyNotFinalizable.Create(const ADocument: TAbbyBillingDocument);
var
  LNames: string;
  I: Integer;
begin
  FDocumentId := ADocument.Id;
  FRequirements := Copy(ADocument.FinalizeRequirements);
  LNames := '';
  for I := 0 to High(FRequirements) do
  begin
    if LNames <> '' then
      LNames := LNames + ', ';
    LNames := LNames + FRequirements[I].Name;
  end;
  if LNames = '' then
    LNames := 'no requirement given, state ' + ADocument.State;
  inherited CreateFmt('Billing document %s cannot be finalized: %s', [FDocumentId, LNames]);
end;

{ TAbbyBillingsApi }

constructor TAbbyBillingsApi.Create(AClient: TAbbyClient);
begin
  inherited Create;
  if not Assigned(AClient) then
    raise EAbby.Create('TAbbyBillingsApi needs a TAbbyClient');
  FClient := AClient;
end;

function TAbbyBillingsApi.DocumentPath(const AId, ASuffix: string): string;
begin
  if AId = '' then
    raise EAbby.Create('A billing document ID is required');
  Result := '/v2/billing/' + AbbyUrlEncode(AId) + ASuffix;
end;

function TAbbyBillingsApi.List(ATest: Boolean; const AQuery: TAbbyPageQuery): TAbbyBillingPage;
var
  LQuery: TAbbyPageQuery;
begin
  LQuery := AQuery;
  LQuery.RemoveParam('test');
  LQuery.AddBoolean('test', ATest);
  Result := TAbbyBillingPage.FromJson(FClient.Get('/v2/billings', LQuery.ToQueryString));
end;

function TAbbyBillingsApi.Get(const AId: string): TAbbyBillingDocument;
begin
  Result := TAbbyBillingDocument.FromJson(FClient.Get(DocumentPath(AId, '')));
end;

procedure TAbbyBillingsApi.Delete(const AId: string);
begin
  FClient.Send('DELETE', DocumentPath(AId, ''));
end;

function TAbbyBillingsApi.Archive(const AId: string): TAbbyBillingDocument;
begin
  Result := TAbbyBillingDocument.FromJson(FClient.SendJson('PATCH', DocumentPath(AId, '/archive')));
end;

function TAbbyBillingsApi.Unarchive(const AId: string): TAbbyBillingDocument;
begin
  Result := TAbbyBillingDocument.FromJson(FClient.SendJson('PATCH', DocumentPath(AId, '/unarchive')));
end;

function TAbbyBillingsApi.UpdateLines(const AId: string;
  const AInput: TAbbyUpdateLinesInput): TAbbyBillingDocument;
begin
  Result := TAbbyBillingDocument.FromJson(FClient.SendJson('PATCH', DocumentPath(AId, '/lines'), '',
    AInput.ToJson));
end;

function TAbbyBillingsApi.Finalize(const AId: string): TAbbyBillingDocument;
begin
  Result := TAbbyBillingDocument.FromJson(FClient.SendJson('PATCH', DocumentPath(AId, '/finalize')));
end;

function TAbbyBillingsApi.FinalizeChecked(const AId: string): TAbbyBillingDocument;
var
  LDocument: TAbbyBillingDocument;
begin
  LDocument := Get(AId);
  if not LDocument.Finalizable then
    raise EAbbyNotFinalizable.Create(LDocument);
  Result := Finalize(AId);
end;

function TAbbyBillingsApi.Download(const AId: string; AStream: TStream; const ALocale: string): string;
var
  LQuery: TAbbyPageQuery;
  LRequest: TAbbyHttpRequest;
  LResponse: IAbbyHttpResponse;
  LBody: TBytes;
begin
  if not Assigned(AStream) then
    raise EAbby.Create('Download needs a stream to write to');
  LQuery := TAbbyPageQuery.Empty;
  if ALocale <> '' then
    LQuery.AddParam('locale', ALocale);
  LRequest := FClient.NewRequest('GET', DocumentPath(AId, '/download'), LQuery.ToQueryString);
  // The PDF, or a JSON error body.
  LRequest.SetHeader('Accept', 'application/pdf, application/json');
  LResponse := FClient.Execute(LRequest);
  LBody := LResponse.Body;
  if Length(LBody) > 0 then
    AStream.WriteBuffer(LBody[0], Length(LBody));
  Result := AbbyContentDispositionFileName(LResponse.Header('Content-Disposition'));
end;

procedure TAbbyBillingsApi.SendByEmail(const AId: string; const AInput: TAbbySendByEmailInput);
begin
  FClient.Send('POST', DocumentPath(AId, '/send-by-email'), '', AInput.ToJson);
end;

end.
