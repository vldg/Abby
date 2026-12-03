# Abby SDK for Delphi and FreePascal: usage guide

This guide covers the day-to-day use of the SDK on Delphi (10.4 or later; built and tested with 13) and FreePascal 3.2. The design, the phases and the open questions are in `SdkProposal.md`; `CLAUDE.md` describes the code for whoever changes it. The code samples use the units as they are; the demos under `Demos/` compile as shown.

Contents:

1. What you need
2. Installing
3. The component
4. The client without the component
5. Lists and pagination
6. Creating and updating
7. Billing documents, from draft to paid
8. Files: PDFs and theme images
9. Errors and retries
10. Background calls and logging
11. Webhooks
12. What is not verified yet

## 1. What you need

- **An Abby API key** (`suk_...`), made in the Abby app under Settings, Integrations. It belongs to one company and one user, never expires, and is shown once: keep it in a vault or the system's credential store. The SDK never writes it anywhere; it asks for it at each request.
- **A company in test mode for anything that finalizes a document.** Abby has no sandbox. A finalized invoice gets a legal number and cannot be deleted. `Api.Company.GetMe` tells you whether the key's company is in test mode (`Company.IsInTestMode`).
- Every URL starts with `https://api.abby.fr`. Paths carry their own version (`/v2/...`, `/v3/...`, or none).

OAuth for applications that serve other Abby users is not in the SDK yet (phase 5 of the proposal).

## 2. Installing

**Delphi.** Add `Source` to the project's search path (units and include files: the units include `Abby.inc`). To put the component on the palette, open `Package\<nnn>\AbbyRT.dpk` and build it, then open `Package\<nnn>\AbbyDT.dpk`, build it and install it, where `<nnn>` matches your Delphi release (`270` = 10.4, `280` = 11, `290` = 12, `370` = 13). The component appears on the *Abby* page.

**Lazarus.** Open `Package\Lazarus\abby.lpk` and compile it, then open `Package\Lazarus\abby_dt.lpk` and install it (Lazarus rebuilds the IDE). Or add `abby` as a required package of your project, without the component on the palette.

**FreePascal without Lazarus.** Pass `-FuSource -FiSource`. The SDK's strings must be UTF-8 under FPC: a Lazarus application gets it from `LazUTF8`; a plain program calls `SetMultiByteConversionCodePage(CP_UTF8)` first, as `Demos\Console\AbbyConsoleDemo.dpr` does.

**Transports.** `Abby.Api` links the compiler's native one: `Abby.Http.Delphi` (`THTTPClient`) or `Abby.Http.Fpc` (`TFPHTTPClient`, with OpenSSL). To use Indy instead, add `Abby.Http.Indy` to a uses clause and choose it by name:

```pascal
Api := TAbbyApi.Create('suk_...', TAbbyHttpTransports.CreateTransport(cAbbyTransportIndy));
```

## 3. The component

Drop a `TAbby` on a form (or create one), give it the key through `OnGetApiKey`, and call `Api`:

```pascal
procedure TForm1.FormCreate(Sender: TObject);
begin
  Abby1.OnGetApiKey := GiveKey;
end;

procedure TForm1.GiveKey(Sender: TObject; var AApiKey: string);
begin
  AApiKey := MyVault.Read('abby');      // asked at each request, kept nowhere
end;

procedure TForm1.ButtonClick(Sender: TObject);
begin
  Caption := Abby1.Api.Company.GetMe.Company.CommercialName;
end;
```

- `OnGetApiKey` runs on the thread that sends the request: in a background call, not the main thread.
- The published settings are `BaseURL`, `TransportName` (empty for the native transport), `TimeoutMs` and `MaxRetries`; none holds a secret. Changing one scraps the built API, and the next `Api` builds another: do not keep a reference to `Api` across a change.
- `OnLog` and `OnError` are described in section 10.

## 4. The client without the component

`TAbbyApi` is a `TAbbyClient` that owns one object per API group: `Company`, `Contacts`, `Organizations`, `Billings` (the routes every document type shares), `Invoices`, `Estimates`, `Advances`, `CreditNotes` (the API's "assets"), `Payments`, `Customers`, `Catalog`, `Themes`, `ThemeAssets`, `EInvoicing`, `Opportunities`, `Tasks`, `Providers`, `PurchaseRegister`, `IncomeBook`, `AccountingAccounts`, `Transactions` and `Webhooks`.

```pascal
uses
  Abby.Api, Abby.Models.Company;
var
  Api: TAbbyApi;
  Me: TAbbyMe;
begin
  Api := TAbbyApi.Create('suk_...');                   // a key kept in memory
  // or: TAbbyApi.Create(TAbbyApiKeyAuth.Create(GiveKey)), asked at each request
  try
    Me := Api.Company.GetMe;
    if Me.HasCompany and not Me.Company.IsInTestMode then
      raise Exception.Create('Not a test company');
  finally
    Api.Free;
  end;
end;
```

To link only some groups, create a `TAbbyClient` and the group classes you need: `TAbbyContactsApi.Create(Client)`.

**Records.** A response comes back as a record: `TAbbyContact`, `TAbbyBillingDocument`... Each keeps the JSON object it was read from in `Json`, so a field the record does not map can still be read (`Contact.Json.GetString('x')`). An object field comes with a `HasX` flag: the API sends null even for objects the spec calls required. Enumerations stay strings, with constants for the known values (`cAbbyBillingStateDraft`, `cAbbyVatFr2000`...), so a value the API adds later is still readable.

**Numbers.** Amounts are integer cents (`TAbbyCents`, an `Int64`): `1999` is 19.99 in the document's currency. `AbbyCentsToCurrency` and `AbbyCurrencyToCents` convert exactly. A cents field that receives a fraction raises `EAbbyJson` instead of being truncated. Quantities, rates and the like are `TAbbyDecimal`, which keeps the digits it was given. Billing dates are Unix seconds and other timestamps ISO 8601; both read as a UTC `TDateTime`, and as 0 when absent or null.

## 5. Lists and pagination

A list takes a `TAbbyPageQuery`. Always give it a page and a limit (100 at most on contacts and organizations): some routes require both although the spec marks them optional.

```pascal
Query := TAbbyPageQuery.First(100);         // page 1, 100 per page
Query.AddParam('search', 'Dupont');
repeat
  Page := Api.Contacts.List(Query);
  for I := 0 to High(Page.Items) do
    Writeln(Page.Items[I].FullName);
  Query := Query.Next;                       // the same parameters, next page
until not Page.HasNextPage;
```

- The doc comment of each list method names the parameters it takes.
- A parameter that takes several values repeats its key: `Query.AddValues('state', [cAbbyBillingStateDraft, cAbbyBillingStateFinalized])`.
- A date range is `Query.SetRange(cAbbyRangeEmittedAt, StartOfTheMonth(Date), Date)`.
- A required parameter is an argument of its own: `Api.Billings.List(False, Query)` lists the documents that are not in test mode; the API requires the choice.
- `Page.TotalDocs`, `Page.TotalPages` and `Page.CountWithoutFilters` come with each page.

## 6. Creating and updating

A request body is an input record (`T...Input`). A field is sent only once its property is assigned; `Make` assigns the required ones.

```pascal
Input := TAbbyContactInput.Make('Jean', 'Dupont');
Input.Emails := AbbyStrings(['jean.dupont@example.com']);
Input.BillingAddress := TAbbyAddress.Make('1 rue de la Paix', '75002', 'Paris', 'FR');
Contact := Api.Contacts.Add(Input);

Input := TAbbyContactInput.Make(Contact.FirstName, Contact.LastName);
Input.Clear(acfNotes);                       // sends "notes": null
Api.Contacts.Update(Contact.Id, Input);
```

- `Clear(field)` sends null, where the body accepts it; `Unset(field)` sends nothing again.
- When a create body and an update body share their fields, one record writes both (`ToCreateJson`, `ToUpdateJson`); the method picks the right one.
- `To...Json`, and so the method, raises `EAbby` before anything is sent for a required field left out, a field the body does not accept (the API rejects unknown members) or a null it does not accept.
- Small objects inside bodies are plain records with `Make`: `TAbbyAddress`, `TAbbyDiscount`, `TAbbyMention`, `TAbbyPaymentInput`... They write an optional field only when it is not empty.
- A body of one field is an argument: `Api.Billings.AddAttachment(Id, FileId)`, `Api.Themes.Add('Spring')`.
- An empty ID raises `EAbby` before anything is sent: `Api.Contacts.Delete('')` never becomes `DELETE /contact/`.

## 7. Billing documents, from draft to paid

Invoices, estimates, advances, credit notes and purchase orders all come back as one record, `TAbbyBillingDocument`, told apart by `Type` (`cAbbyBillingTypeInvoice`...). A document is built in steps:

```pascal
Draft := Api.Invoices.Add(ContactId);                 // an empty draft; or an organization ID

Lines := TAbbyUpdateLinesInput.Make;
Lines.AddLine(TAbbyLineInput.Service('Consulting', 2, cAbbyUnitDay, 50000, cAbbyVatFr2000)); // 2 x 500.00
Lines.AddLine(TAbbyLineInput.Goods('Cable', 3, cAbbyUnitUnit, 1999, cAbbyVatFr2000));
Lines.Discount := TAbbyDiscount.Percentage(1000);    // 10 %: hundredths
Api.Billings.UpdateLines(Draft.Id, Lines);           // replaces every line

Document := Api.Billings.FinalizeChecked(Draft.Id);  // numbers it: cannot be undone

Pdf := TFileStream.Create(Document.Number + '.pdf', fmCreate);
try
  Api.Billings.Download(Document.Id, Pdf, cAbbyLocaleEn);
finally
  Pdf.Free;
end;

Api.Billings.SendByEmail(Document.Id, TAbbySendByEmailInput.Make(['client@example.com'],
  'Invoice ' + Document.Number, '<p>Please find your invoice attached.</p>'));

Api.Payments.MarkAsPaid(Document.Id, Date, cAbbyPaymentMethodTransfer);
```

- A line without a product needs a VAT code, unless it is a disbursement (`cAbbyProductTypeDisbursement`).
- A discount amount is in hundredths: `TAbbyDiscount.Percentage(1000)` is 10 %, `TAbbyDiscount.FixedAmount(1000)` is 10.00.
- `Finalize` sends the request as it is. `FinalizeChecked` reads the document first, at the cost of a second request, and when `Finalizable` is False raises `EAbbyNotFinalizable` with the unmet `Requirements` instead of sending anything; `AbbyRequirementsText` makes them readable.
- `MarkAsPaid` reads the invoice and records one payment of `Total.RemainingAmountWithTax`. To record several, call `Payments.Reconcile(Id, Payments)`: their amounts must add up exactly to that remaining amount.
- The general information of an invoice (notes, payment methods, VAT mention, penalties, reminders) goes through `Api.Invoices.UpdateGeneralInformation(Id, TAbbyInvoiceGeneralInformationInput)`; its dates through `UpdateTimeline`.
- `Document.Parent` and `Document.Advances` stay JSON (a record cannot hold itself): read them with `TAbbyBillingDocument.FromJson(Document.Parent)` and `AbbyBillingDocumentArrayFromJson(Document.Advances)`.

## 8. Files: PDFs and theme images

**Downloads.** `Billings.Download`, `EInvoicing.DownloadPdf` and `DownloadXml` write the file to your stream, from its current position, and return the file name the API gives (empty when it gives none). An error still comes back as `EAbbyApi`.

**Theme images.** `ThemeAssets.UploadFile` makes both calls the API asks for: it declares the image, then sends its bytes to the signed S3 URL the API returns, without the API key. The file name's extension (png, jpg or jpeg) gives the MIME type.

```pascal
Logo := TFileStream.Create('logo.png', fmOpenRead or fmShareDenyWrite);
try
  Asset := Api.ThemeAssets.UploadFile('logo.png', cAbbyThemeAssetCategoryLogo, Logo);
finally
  Logo.Free;
end;
LogoInput := TAbbyLogoInput.Make(150);               // 150 px
LogoInput.Id := Asset.Id;
Api.Themes.UpdateLogo(ThemeId, TAbbyThemeLogoInput.Make(LogoInput));
```

## 9. Errors and retries

- `EAbbyApi` (unit `Abby.Client`): any answer other than 2xx, after the retries. `Status`, `ErrorType`, `Code` (`data.code`, such as `PLAN_UPGRADE_REQUIRED`), `ApiMessage` (often French), `ValidationErrors` (`Prop`, `Value`, `Rules`, `Messages` of a 400), `UpgradeUrl` (a 402), `RetryAfterMs` (a 429 or 503), `Method` and `Path`. The message never holds the key, nor the values a validation refused.
- `EAbbyTransport` (unit `Abby.Http`): no answer at all (network, TLS, the `TimeoutMs` deadline). `OutcomeUnknown` is True when the request was a POST or PATCH that the server may still have carried out.
- `EAbby`: refused before sending (a missing required field, an empty ID, no key), or anything else of the SDK's. `EAbbyApi` and `EAbbyTransport` descend from it.

Retries are automatic and bounded by `MaxRetries` (3) and `MaxWaitMs`:

- A 429 is retried for every method, after `Retry-After` or 1, 2, 4 s.
- A 500, 502, 503 or 504 is retried for GET, PUT and DELETE only. A POST or a PATCH is never sent twice after a server error or a lost connection: `finalize`, a reconciliation or an e-mail would happen twice, and the API has no idempotency keys.

Abby publishes no rate limit. To spread a large batch, set `RateLimitRequests` and `RateLimitWindowMs` on the client: a sliding window then holds the requests back.

## 10. Background calls and logging

`TAbby.RunAsync(Work)` runs a method on a background thread; when it raises `EAbby`, `OnError` receives it on the main thread. Bring results back with `TThread.Synchronize` or `TThread.Queue`, as the VCL and Lazarus demos do. Do not free the component while calls are running: its destructor waits two seconds at most.

`OnLog` (on the component or the client) gets one line per attempt: method, path without the query, status, duration, and the retry number. It never gets a header or a body. It runs on the thread that sent the request.

## 11. Webhooks

Register a webhook with `Api.Webhooks.Add`. Its secret (`whsec_...`) comes back only in that answer (`TAbbyCreatedWebhook.Secret`): store it then.

```pascal
Input := TAbbyWebhookInput.Empty;
Input.Url := 'https://example.com/hooks/abby';
Input.Events := AbbyStrings([cAbbyWebhookEventInvoicePaid, cAbbyWebhookEventTaskCreated]);
Created := Api.Webhooks.Add(Input);
SaveSecret(Created.Secret);
Api.Webhooks.SendTest(Created.Id);                   // one webhook.test delivery
```

In the receiver, verify the delivery, then read it (unit `Abby.Webhooks`):

```pascal
TAbbyWebhooks.VerifyRequest(RawBody, RequestHeaders, Secret);   // raises EAbbyWebhookSignature
Event := TAbbyWebhooks.ParseEvent(RawBody);
if Event.&Type = cAbbyWebhookEventTaskCreated then
  Handle(Event.Task)
else if Event.IsDeletion then
  Forget(Event.ResourceId);
```

- `RawBody` must be the bytes received, before any decoding.
- The same event may arrive twice: deduplicate on the `webhook-id` header.
- **The signature check is not confirmed.** Abby documents no scheme; `Verify` checks the Standard Webhooks one, which the `whsec_` secret suggests. If it is wrong, every delivery is refused (it cannot accept a forged one). Until a real `SendTest` delivery verifies, read the resource again through the API, by `ResourceId`, before acting on a delivery.

## 12. What is not verified yet

No request of the SDK has reached the real API yet; everything was tested on a simulated transport, with payloads built from the published spec. Section 11 of `SdkProposal.md` lists what to check on a real account. The live tests check most of it in one run, with your key:

```powershell
$env:ABBY_API_KEY = 'suk_...'
.\Test\Win32\Release\AbbyTests.exe --live "--suite=Live\"
```

`--live` only reads. `--live-write` also runs a whole invoice lifecycle, but only on a company in test mode, and, with `ABBY_WEBHOOK_URL` (a public https URL that forwards to the local port `ABBY_WEBHOOK_PORT`, through a tunnel), a real webhook test delivery whose signature it checks. `CLAUDE.md`, under *Live tests*, says what each test checks. The open points:

- Whether every field read as cents is in cents (some may be in euros), and whether the computed totals are always whole cents.
- Whether a `PUT` clears the fields it leaves out.
- The webhook signature scheme.
- The OAuth endpoints, before phase 5.
