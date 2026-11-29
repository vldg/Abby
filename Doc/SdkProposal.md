# Abby SDK for Delphi: analysis and proposal

Status, 26 November 2026:

- The defaults of section 10 were accepted.
- Phase 1 is written and tested (branch `phase-1-core`): the copied core, the four transports, `Abby.Client` with Abby's retries and errors, API-key authentication, `TAbbyPageQuery`, the model readers (Unix seconds, cents, page envelope) and `GET /v2/company/me`. 120 tests pass on Delphi 13 Win32 and Win64, and 112 on FreePascal 3.2.2 Win64 (the Indy transport tests run under Delphi only). Its "done when" still lacks one real call to `/v2/company/me`, for want of an API key.
- Phase 2 is written and tested (branch `phase-2-slice`, on top of phase 1): contacts, organizations, the billing documents (list, get, lines, finalize, PDF download, send by email, archive, delete), invoices (draft, general information) and payments (reconcile, list, mark as unpaid, `MarkAsPaid`). 165 tests pass on Delphi 13 Win32 and Win64, and 157 on FreePascal 3.2.2 Win64; one of them runs the whole invoice lifecycle on the simulated transport. Its "done when" still needs a company in test mode (decision 5). The slice follows the spec snapshot `Spec/abby-public.json`, version `1.130.0+b34f72a8b1f8`.
- Phase 3 is written and tested (branch `phase-3-generator`, on top of phase 2): `Tools/Generator/generate.py` writes every model and resource unit, the phase 2 ones included, for the 147 live operations in 22 groups (197 records), and `Test.Abby.Generated` calls each operation on the simulated transport. The phase 2 tests pass against the generated code, with two small changes and the deviations listed in CLAUDE.md; `--check` is clean; 312 tests pass on Delphi 13 Win32 and Win64, and 304 on FreePascal 3.2.2 Win64. `Tools/diff_spec.py` found the live spec already at `1.130.0+eaa896cb6cee`, which changes only the `page` and `limit` parameters of `GET /incomeBook/items`.
- Phase 4 is written and tested (branch `phase-4-files-webhooks`, on top of phase 3): `ThemeAssets.UploadFile` makes both calls of a theme image upload, `Abby.Webhooks` reads deliveries and checks their signature, and `Abby.Types` gained base64. The docs still describe neither the signature nor the retries (re-read on 26 November 2026); the spec only says that the secret is `whsec_` and 32 bytes in base64url. `Verify` therefore checks the Standard Webhooks scheme, tested on that specification's example vector, and is documented as unconfirmed: a wrong guess refuses every delivery, it cannot accept a forged one. This departs from section 2, which deferred verification. 329 tests pass on Delphi 13 Win32 and Win64, 321 on FreePascal 3.2.2. The "done when" needs a real delivery of `Webhooks.SendTest`.
- Phase 5 (OAuth) is not built: decision 4 never asked for an application serving other Abby users, and the OAuth endpoints are still undocumented (section 11, item 4).
- Phase 6 is written (branch `phase-6-component`, on top of phase 4): the `TAbby` component, API keys only (an `AuthMode` comes with OAuth); the packages `Package/370/AbbyRT.dpk` and `AbbyDT.dpk`, `Package/Lazarus/abby.lpk` and `abby_dt.lpk`, which the generator writes from the units of `Source/` so that `--check` covers them; the console demo (both compilers), the VCL and the Lazarus demos; and `Doc/Usage.md`, whose samples were compiled. The four packages and the four demo builds succeed, the console demo exits with 2 without a key, and the GUI demos start. 338 tests pass on Delphi 13 Win32 and Win64, 330 on FreePascal 3.2.2. Still open for its "done when": installing the design-time packages in each IDE, and running the demos with a key.
- The live tests of section 8 are written (branch `phase-7-live-tests`, on top of phase 6): `Test.Abby.Live`, registered only with `--live` (read-only, every group) or `--live-write` (the invoice lifecycle, refused outside test mode, with checks of the cents and of `receivedAt`; and a real webhook test delivery received on a local port through a tunnel, which settles the signature scheme). They have not run: there is no key here. A run with a key would close the "done when" of phases 1, 2 and 4, and items 1, 3 and 11 of section 11.
- CLAUDE.md describes the code as it is.

Sources read on 26 November 2026:

- The brief, `Readme.txt` (removed on 29 November 2026; its requirements are in `CLAUDE.md`).
- The Abby documentation at https://docs.abby.fr: concepts, the reference pages for billing, invoices, credit notes, payments, contacts, organizations, products and the company, the guides, and the Node.js SDK page.
- The OpenAPI spec at https://api.abby.fr/api-docs/public.json (OpenAPI 3.0.0, "Abby Public API", version `1.130.0+b34f72a8b1f8`). All the counts below come from it.
- The sibling Pennylane SDK (`F:\Software\Components\Pennylane`): its `CLAUDE.md`, `Doc/SdkProposal.md`, sources, packages and generator.

## 1. Summary

- **Target the Abby Public API** at `https://api.abby.fr`. It has 163 operations in 24 tags. 11 of them are deprecated, which leaves about 150 to cover.
- **Reuse the Pennylane SDK's design and most of its code.** That SDK already meets the three requirements of the brief: everything in English, a pluggable transport (native Delphi, Indy, FreePascal, simulated), and a core that compiles under FreePascal 3.2. About two thirds of its hand-written units carry over with a rename (`Pennylane.*` to `Abby.*`). What changes is what Abby does differently: page-based pagination, amounts in integer cents, Unix timestamps, its error shapes and its retry rules.
- **Generate the resource layer from the spec.** This is easier than for Pennylane, which had to merge about 190 HTML pages and recognise schemas by their shape. Abby publishes one complete JSON file with 341 named schemas (`ReadInvoiceDto`, `CreateContactDto`…). The Pennylane generator, `generate.py`, is forked; its Pascal writers are kept and its schema reader is rewritten for `$ref` components.
- **Write one hand-made slice first**, the invoice lifecycle (contact, draft invoice, lines, finalize, PDF, email, payment), and use it as the generator's template, as Pennylane did.
- **Ship the same packaging as Pennylane**: a non-visual `TAbby` component, Delphi runtime and design-time packages, Lazarus runtime and design-time packages, and console, VCL and Lazarus demos.
- **Abby has no sandbox.** That is the main risk: a finalized invoice is legally numbered and cannot be deleted. Live tests need a company in test mode (section 10, decision 5).

## 2. The API, as far as it shapes the design

| Topic | What the docs and the spec say | Consequence for the SDK |
|---|---|---|
| Base URL and versions | One production server, `https://api.abby.fr`, and no sandbox. There is no global version: 121 operations sit under `/v2/`, 5 under `/v3/` (purchase register), and 37 have no prefix (`/contact`, `/organizations`, `/providers`, `/tasks`, `/incomeBook`…). | The client takes each operation's full path. There is no base path to configure. |
| Auth | API key sent as `Authorization: Bearer suk_…`. It is created in the Abby app (Settings, Integrations) and shown once. It never expires and is revoked by hand. It belongs to one company and one user. OAuth 2.0 exists for third-party apps: `authorization_code` and `refresh_token` only, PKCE with `S256` only, client authentication `none` or `client_secret_post`. Scopes are `billing`, `catalog`, `client` and `declaration`, each `:read` or `:write`. A token with no `:write` scope can only call GET, HEAD and OPTIONS. A missing scope returns 403 `insufficient_scope`. `GET /v2/company/me` checks a key. | The same `IAbbyAuth` interface as Pennylane, with an API-key provider first. The OAuth provider adds PKCE to Pennylane's and needs a secure random source on both compilers. |
| Pagination | `page` (from 1) and `limit`. Some routes document them as optional but require them (`/contacts`), so they are always sent. The maximum is 100 on contacts, organizations and the purchase register, and not stated elsewhere. Nine collection schemas share one envelope: `docs`, `totalDocs`, `limit`, `page`, `totalPages`, `hasNextPage`, `hasPrevPage`, `nextPage`, `prevPage`, `countWithoutFilters`. `nextPage` is unspecified on the last page, so loops test `hasNextPage`. Eight lists return a plain array with no envelope (`/providers`, `/v2/webhooks`, themes…). | Use `TAbbyPageQuery` with `Page`, `Limit` and extra parameters, and one generated `T…Page` record per collection. Plain-array lists return a `T…Array`. Pennylane's cursor code does not carry over. |
| Filters and sort | Array filters repeat the key: `state=draft&state=finalized`. `range` is two `YYYY-MM-DD` dates in Europe/Paris and is ignored unless `rangeType` is set. `GET /v2/billings` **requires** `test` (true or false). Sort parameters differ by resource: `orderBy` and `orderDirection`, or `sortBy` and `sortDesc[]`. | The query builder writes repeated keys. The generator types each list's own parameters, and `test` becomes a required argument of `Billings.List`. |
| Amounts | Usually integer cents (`amountInCents: 1999` is 19.99 EUR), but the spec types all 454 numeric fields as `number` (there is no `integer` in the spec), and only 51 of them say "cents". Bank transactions (`GET /v2/transactions/{id}`) are in euros. A discount amount of `1000` means 10 % or 10 EUR depending on its mode. Payments must add up exactly to the remaining amount with tax. | The generator cannot rely on the type. It classifies each number (section 4.3). Money in cents becomes `Int64`, with exact conversions to `Currency`. Anything else that is not a whole number becomes `TAbbyDecimal`, which loses nothing. |
| Dates | Billing timestamps (`createdAt`, `emittedAt`, `dueAt`, `paidAt`, about 100 fields) are numbers: Unix seconds. 70 other fields are ISO 8601 strings (company, e-invoicing, payment `receivedAt`). Query dates are `YYYY-MM-DD`. The API's time zone is Europe/Paris. | The readers handle both kinds and produce a UTC `TDateTime`. Query dates go out as `YYYY-MM-DD`. |
| IDs and enums | IDs are opaque strings (UUID or 24 hex characters). There are 86 enums, among them `BillingState` (`draft`, `finalized`, `signed`, `refused`, `paid`), `BillingType` (`invoice`, `estimate`, `purchase_order`, `advance`, `asset`), `PaymentMethod`, `VatCode` and `CurrencyCode`. To create a document, `customerId` is a contact ID or an organization ID. | Enums stay strings with `c…` constants, as in Pennylane. IDs are `string`. |
| Writes | JSON bodies only (80 operations, no multipart). The server rejects any unknown property (`whitelistValidation`). In some PATCH bodies `null` has a meaning ("`null` clears the description"). 19 POST or PATCH operations take no body (`finalize`, `sign`, `archive`, `final-invoice`…). | Input records send only the fields that were assigned, with `Clear` for an explicit `null`, which is Pennylane's model. Operations without a body send no `Content-Type`, as the docs ask. |
| Documents | A billing document is built in steps: `POST /v2/billing/invoice/{customerId}` creates an empty draft, then separate PATCH routes set the lines, general information, delivery address, display settings and bank details. `PATCH /v2/billing/{id}/finalize` numbers it, after its `finalizable` and `finalizeRequirements` fields say it can be. Generic routes (`/v2/billing/{id}/…`) work on every document type. Typed routes (`/invoice/`, `/estimate/`, `/advance/`, `/asset/`) handle what is specific to each. 13 responses are a `oneOf` over the five document types, with no discriminator but with a `type` field. | The generator merges each `oneOf` into one `TAbbyBillingDocument` record keyed on `type`. Hand-written helpers in the extras cover the lifecycle: `Finalize` checks `Finalizable` and raises with the unmet requirements before calling the API. |
| Errors | `{statusCode, timestamp, path}`, plus `type` (`rsc_error`, `authentication_error`, `api_error`, `urssaf_error`), `message` and sometimes `data`. A 400 validation error carries `errors[]` with `property`, `value` and `constraints`. A 402 carries `data.code` (`PLAN_UPGRADE_REQUIRED`, `TRIAL_ENDED`), `message` (French), `agentMessage` (English) and `upgradeUrl`. The codes used are 400, 401, 402, 403, 404, 409, 410, 422, 429, 500, 502, 503 and 504. | `EAbbyApi` exposes the status, the type, the message, the validation errors, the plan code and the upgrade URL, and keeps the raw body. |
| Rate limit | No published quota and no rate-limit headers. A 429 or a 503 may carry `Retry-After` in seconds, and a 503 body carries `retryAfterSeconds`. There are no idempotency keys. | No client-side throttle by default, but an optional one. Retries follow section 4.5. |
| Files | Two PDF downloads and one XML download (`GET /v2/billing/{id}/download`, e-invoicing flows), returned as binary, with the file name in `Content-Disposition`. A theme asset upload takes two steps: `POST /v2/billing/theme/assets/upload` returns an S3 `signedUrl`, then the bytes go to that URL. `POST /v2/billing/{id}/attachment` takes a `fileId`, but no public route creates a file. | Downloads write to a `TStream`. The S3 upload is a request to an absolute URL that must **not** carry the API key. The client sends the key only to `api.abby.fr`. |
| Webhooks | v2: list, create, update, delete and a test send (`POST /v2/webhooks/{id}/test`). There are 8 public events: `opportunity.created`, `.updated`, `.deleted`, `task.created`, `.updated`, `.deleted`, `invoice.paid` and `advance.paid`. The secret is `whsec_` followed by 32 random bytes in base64url, and only the creation response returns it. The body is `{ "type": "<event>", "data": … }`. **The signature scheme is not documented.** The legacy `/webhook` routes have no signature. | `Abby.Webhooks` parses the envelope now. Signature verification waits until the scheme is confirmed (section 11). The `whsec_` prefix suggests the Standard Webhooks scheme, but the SDK will not rely on a guess. |
| Spec | One downloadable JSON file, 304 KB: 139 paths, 163 operations, 341 named schemas, 291 `allOf` (mostly a single `$ref` wrapped to carry a description), 13 `oneOf` and 195 nullable fields. No response has an example, and 663 of the 2,064 properties carry one. The version hash changed between two reads on the same day. | Commit a snapshot as `Spec/abby-public.json`, and have the generator's `--check` and a diff script catch changes. Test payloads are built from the schemas, since the spec has no response examples to read. |
| Language | The docs are in French. Field names are English camelCase, except two URSSAF fields (`dateDebutEmploi`, `dateFinEmploi`). Tags mix styles (`contact`, `Billing`, `Accounting billing-v2`, `billing-theme`). | Map tags to English group names in the generator config, and give those two fields English Pascal names (`EmploymentStartDate`, `EmploymentEndDate`) while keeping their JSON keys. |

## 3. Architecture

The units live in `Source/`, layered bottom-up as in Pennylane. "Copied" means taken from Pennylane, renamed and adjusted. "New" means written for Abby.

| Unit | Origin | Content |
|---|---|---|
| `Abby.inc` | copied | `{$MODE DELPHI}{$H+}` and `advancedrecords` under FPC, `{$ZEROBASEDSTRINGS OFF}` under Delphi |
| `Abby.Types` | copied, extended | `EAbby`, UTF-8 and URL encoding, `TAbbyDecimal`, ISO 8601 and **Unix-seconds** dates, `TAbbyCents` and its conversions, base64 and base64url, `IAbbyClock` |
| `Abby.Json` | copied | The SDK's own JSON DOM, in which numbers keep their text |
| `Abby.Query` | new | `TAbbyPageQuery` (page, limit, repeated keys, date ranges) |
| `Abby.Http` | copied | The transport contract and registry. A transport never raises on an HTTP status. |
| `Abby.Http.Delphi`, `.Fpc`, `.Indy`, `.Simulated` | copied | `THTTPClient`, `TFPHTTPClient`, `TIdHTTP`, and the test transport. Binary responses go to a stream. |
| `Abby.Auth` | copied | `IAbbyAuth`, `TAbbyApiKeyAuth`, which can ask for the key on each attempt through an event so that nothing holds it |
| `Abby.OAuth` | copied, extended | Authorization code with **PKCE S256**, serialized refreshes, `IAbbyTokenStore`. Only built if decision 4 calls for it. |
| `Abby.Hash` | copied | SHA-256, HMAC-SHA-256, constant-time compare. Used by PKCE and the webhooks. |
| `Abby.Webhooks` | new | Envelope parsing and event constants. `Verify` comes once the scheme is known. |
| `Abby.Client` | copied, reworked | `TAbbyClient`: the pipeline, Abby's retry rules, `EAbbyApi` decoding, and the check that keeps the key on `api.abby.fr` |
| `Abby.Async` | copied | One background thread per call, completion on the main thread, `procedure of object` work |
| `Abby.Component` | copied | `TAbby`, the non-visual wrapper (section 4.7) |
| `Abby.Reg` | copied | `RegisterComponents('Abby', [TAbby])`, design-time only |
| `Abby.Models.Base` | copied, extended | The readers and writers the generated code calls, including the cents and Unix-time ones |
| `Abby.Models.Common`, `Abby.Models.<Group>`, `Abby.Api.<Group>` | **generated** | One pair per group (section 5) |
| `Abby.Api` | **generated** | `TAbbyApi`, a `TAbbyClient` that owns one object per group |

Usage, as phase 2 wrote it:

```pascal
Abby := TAbbyApi.Create('suk_...');            // native transport by default
try
  Me := Abby.Company.GetMe;
  Draft := Abby.Invoices.Add(ContactId);        // empty draft
  Lines := TAbbyUpdateLinesInput.Make;
  Lines.AddLine(TAbbyLineInput.Service('Consulting', 2, cAbbyUnitDay, 50000, cAbbyVatFr2000)); // 500.00 EUR
  Abby.Billings.UpdateLines(Draft.Id, Lines);
  Abby.Billings.FinalizeChecked(Draft.Id);      // raises EAbbyNotFinalizable with the unmet requirements
  Abby.Billings.Download(Draft.Id, PdfStream);
  Abby.Payments.MarkAsPaid(Draft.Id, Date, cAbbyPaymentMethodTransfer); // one payment of what remains
finally
  Abby.Free;
end;
```

`Finalize` is the plain call; `FinalizeChecked` reads the document first, at the cost of a second request, and sends nothing when it is not finalizable.

## 4. Key design choices

### 4.1 Portable core shared in design with Pennylane

The Pennylane core is already English and FreePascal-portable, so unlike DARVA's code it could be shared. The default (decision 2) still copies it and renames it to `Abby.*`. The two SDKs then evolve and ship apart, and nothing in the finished Pennylane SDK changes. A shared library can be extracted once both are stable. The copy keeps every portability rule from Pennylane's `CLAUDE.md`: no anonymous methods, no inline `var`, no string helpers, no `System.JSON` or `System.Net.*` in portable units, named array types, `of object` events, ASCII-only sources, UTF-8 as the default code page under FPC.

### 4.2 Pagination

```pascal
Query := TAbbyPageQuery.Make(1, 100);
Query.AddParam('search', 'Dupont');
repeat
  Page := Abby.Contacts.List(Query);
  for I := 0 to High(Page.Items) do ...;
  Query.Page := Page.Page + 1;
until not Page.HasNextPage;
```

Each `T…Page` record keeps the full envelope (`TotalDocs`, `TotalPages`, `CountWithoutFilters`) plus its source object in `Json`. Array parameters go through `AddValues('state', [cAbbyBillingStateDraft, cAbbyBillingStateFinalized])`, which writes repeated keys, and date ranges through `SetRange(rangeType, From, To)`.

### 4.3 Numbers

Since the spec types every number as `number`, the generator classifies each numeric field in this order:

1. A timestamp: a name ending in `At`, or a date field such as `deliveryDate`. It becomes a `TDateTime` read from Unix seconds.
2. A count: `page`, `limit`, `totalDocs`, `rank`, `durationMs`… It becomes `Int64`.
3. Money in cents: a description that says cents, or a money-like name (`amount`, `price`, `vatAmount`, `total…`, `remaining…`). It becomes `TAbbyCents` (an `Int64`), with `AbbyCentsToCurrency` and `AbbyCurrencyToCents`, both exact and both refusing to drop a digit. Exceptions are listed in the config, starting with bank transactions, which are in euros.
4. Everything else (quantities, rates, percentages, sizes): `TAbbyDecimal`, string-backed as in Pennylane.

A cents field that receives a fraction raises `EAbby` instead of truncating, and every record keeps its JSON, so a wrong guess shows up at once and never loses data silently. The units of the ambiguous money fields still need checking on a real account (section 11).

### 4.4 Models and inputs

- One record per named response schema, read by `class function FromJson`. `Read…Dto` loses its prefix and suffix: `ReadContactDto` becomes `TAbbyContact`. Schemas of the same shape share one record (`ContactOrganizationDto` and `ContactListOrganizationDto` give `TAbbyContactOrganization`), and the four document schemas give `TAbbyBillingDocument` (below), which the typed invoice routes return too.
- Phase 2 settled the inputs on Pennylane's model after all: one input record per resource when its create and update bodies share their fields (`CreateContactDto` and `UpdateContactDto` give `TAbbyContactInput`, with `ToCreateJson` and `ToUpdateJson`), and one per body otherwise. Each `To…Json` knows the fields, required fields and nulls its body accepts, and raises before sending anything else. Abby's paired bodies differ only by a nullable field or one extra field, so a single record is simpler to fill and still sends exactly what each body accepts.
- Pennylane's conventions carry over: assigned-field sets, `Clear` and `Unset`, `Has<Name>` for nullable objects, `&Type` for reserved words, enums as strings with constants, value semantics on arrays.
- A single-`$ref` `allOf` is unwrapped to its target. A `oneOf` over the document types is merged into `TAbbyBillingDocument`.

### 4.5 Retries and errors

| Status | Retried for | Wait |
|---|---|---|
| 429 | every method (the request was refused before being processed) | `Retry-After`, else 1, 2, 4 s |
| 503 | GET, HEAD, OPTIONS, PUT, DELETE | `Retry-After`, else the body's `retryAfterSeconds`, else 1, 2, 4 s |
| 500, 502, 504 | GET, HEAD, OPTIONS, PUT, DELETE | 1, 2, 4 s |
| 401 | once, after `IAbbyAuth.Refresh` (OAuth only) | none |
| any other | never | — |

POST and PATCH are never resent after a 5xx or a transport failure. Many PATCH routes are state transitions (`finalize`, `sign`), and the API has no idempotency keys. A transport failure on those methods sets `OutcomeUnknown`, as in Pennylane. `MaxRetries` and `MaxWaitMs` bound the loop, and bodies are rewound before each attempt.

### 4.6 Files

- `Billings.Download(Id, AStream, ALocale)` and the e-invoicing PDF and XML downloads write to a caller's stream. The file name from `Content-Disposition` is returned.
- `ThemeAssets.UploadFile(FileName, Category, AStream)`, as phase 4 wrote it, takes the MIME type from the file name (png, jpg or jpeg) and raises on a mock S3 URL, which needs a multipart upload. The plan was: `ThemeAssets.Upload(Name, Category, AStream, AMimeType)` makes both calls: the API call, then a `PUT` of the bytes to the signed URL, sent through the same transport but outside the API pipeline, without the `Authorization` header.
- `Billings.AddAttachment(Id, FileId)` is generated as it is. Where a `fileId` comes from is an open point.

### 4.7 Component

`TAbby` is the non-visual wrapper:

- Published settings: `TransportName`, `TimeoutMs`, `MaxRetries`, `AuthMode` (API key or OAuth), and the OAuth client metadata. As phase 6 wrote it: `BaseURL`, `TransportName`, `TimeoutMs` and `MaxRetries`; `AuthMode`, the OAuth metadata and `OnTokenStored` wait for phase 5.
- Events: `OnGetApiKey`, `OnTokenStored`, `OnLog` (method, path without the query, status, duration; never a header or a body) and `OnError`.
- `Api` is read-only. No secret is ever published or stored in the form file, and every setting change rebuilds the client.

## 5. Code generation

As phase 3 wrote it, the generator takes Pennylane's naming helpers but not its writers: the shapes it reproduces are those of the Abby phase 2 code (per-body `To…Json` through one `BuildJson`, value records, flattened single-field bodies), which differ enough from Pennylane's that new writers were simpler. CLAUDE.md, under *Generator*, describes the rules and the config as they are. The plan was:

- `Tools/Generator/generate.py` is forked from Pennylane. The Pascal writers for records, `FromJson`, inputs with field sets, resource classes and packages carry over. The spec reader is rewritten: named components and `$ref` instead of shape matching, `allOf` unwrapping, `oneOf` merging, number classification, and deprecation filtering.
- `Tools/Generator/config.json` maps the 24 tags to 22 English groups. `Billing` and `Billings` become `Billings`, `asset` becomes `CreditNotes`, `Accounting billing-v2` becomes `Payments`, `Income book-v2` merges into `IncomeBook`, and so on. It also holds method names (operationIds such as `BillingController_downloadPDF_v2` become `Download`), parameters that are required in practice, number-class overrides and field renames.
- On each group's main path, the methods are `List`, `Get`, `Add`, `Update` and `Delete`, as in Pennylane. Other operations keep a Pascal-cased operationId with the controller prefix and the `_v2` suffix removed (`SendByEmail`, `Finalize`, `MarkAsUnpaid`).
- By default the generator leaves out the 11 deprecated operations and the legacy routes that a v2 or v3 route replaces (`POST /webhook`, `POST /v2/purchaseRegister`…). That leaves about 147 operations.
- `--check` writes nothing and fails when a generated unit differs, which catches hand edits. `diff_spec.py` compares a fresh download with the committed snapshot and lists added, removed and changed operations.
- Extras (`Tools/Generator/extras/*.pas`) hold the hand-written conveniences: lifecycle helpers, `TAbbyLineInput.Service` and `.Goods`, the cents conversions, and the two-step upload.

## 6. FreePascal strategy

As in Pennylane:

- FPC 3.2 in Delphi mode for every portable unit.
- `Abby.Http.Fpc` over `TFPHTTPClient`, with OpenSSL for TLS.
- `Abby.Http.Delphi` stops an FPC build with `{$FATAL}`.
- `Abby.Http.Indy` is checked under Delphi only until indylaz is installed here. This machine has Lazarus 4.8 and FPC 3.2.2, used by Pennylane.

One addition: PKCE needs cryptographic randomness. `Abby.Types` gets `AbbyRandomBytes`, using `BCryptGenRandom` on Windows under both compilers and `/dev/urandom` elsewhere.

## 7. Packages and layout

```
Abby/
  Doc/          SdkProposal.md, Usage.md
  Spec/         abby-public.json (committed snapshot)
  Source/       Abby.*.pas, Abby.inc
  Tools/        Generator/ (generate.py, config.json, extras/), diff_spec.py
  Test/         AbbyTests.dproj (DUnit), AbbyTestsFpc.lpr (fpcunit)
  Package/370/  AbbyRT.dpk (rtl only), AbbyDT.dpk (designide)
  Package/Lazarus/  abby.lpk, abby_dt.lpk
  Demos/        Console (both compilers), Vcl, Lazarus
```

## 8. Tests

- The same harness as Pennylane: DUnit under Delphi (console runner in Release, GUI runner in Debug), fpcunit under FPC, the same `--suite` filters, no network.
- The transport contract runs against a local HTTP server on `127.0.0.1` for each adapter. Everything else runs on the simulated transport with a fake clock.
- The generated tests build a payload for every operation from its schema: the property examples where the spec has them (663 of them), a typed placeholder elsewhere. They check that every response record reads its payload, and that every input record writes only fields its schema declares, since the server rejects any other.
- Live tests are opt-in (`--live`, with a key from an environment variable) and read-only by default; `--live-write` adds the writes. The lifecycle test, which finalizes a document, runs only when the company answers `isInTestMode = true` to `GET /v2/company/me`.

## 9. Phases

| Phase | Content | Done when |
|---|---|---|
| 0 | Decisions in section 10, `git init`, spec snapshot | — |
| 1 | Copied core (types, JSON, query, transports Delphi, FPC, Indy and simulated, hash, async), `Abby.Client` with Abby's retries and errors, API-key auth, `GET /v2/company/me` | The suite passes on Delphi 13 Win32 and Win64 and on FPC 3.2.2, and one real call to `/v2/company/me` succeeds |
| 2 | Hand-written slice: contacts, organizations, billing documents (get, lines, finalize, download, send by email), invoices (draft, general information), payments (reconcile, mark as unpaid) | A full invoice lifecycle runs on a test-mode company: draft, lines, finalize, PDF, marked paid |
| 3 | Forked generator, `config.json`, all groups, `--check`, `diff_spec.py` | The slice's tests pass against the generated code, `--check` is clean, and every operation's generated test passes |
| 4 | Files and webhooks: two-step theme asset upload, webhook envelope, signature verification | A real delivery from `POST /v2/webhooks/{id}/test` verifies |
| 5 | OAuth 2.0 with PKCE and token store, only if decision 4 calls for it | A consent flow and a refresh work on a real account |
| 6 | `TAbby` component, packages for both IDEs, demos, `Usage.md`, `CLAUDE.md` | The packages install in both IDEs and the demos run with a key |

Compared with Pennylane's eight phases, the FPC and Indy phases are gone, since the copied core brings both transports with it.

## 10. Decisions needed

Each decision has the default I would use if you just say go.

1. **Naming.** The default is `Abby.*` units and `TAbby*` types, like `Pennylane.*` and `TPennylane*`.
2. **Core: copy or share.** The default copies the Pennylane core and renames it (section 4.1). The alternative extracts a common English core used by both SDKs: one fix serves both, but the finished Pennylane SDK has to change and the two get tied together.
3. **Oldest versions.** The default is Delphi 10.4 and FPC 3.2, as in Pennylane, with only Delphi 13 build-checked here.
4. **Use case.** Is this for your own company, where an API key is enough, or for an application serving other Abby users, which needs OAuth and moves phase 5 forward? Which resources come first? The default slice is contacts, organizations, the invoice lifecycle and payments.
5. **Test account.** Abby has no sandbox. Is there an Abby company in test mode with an API key? Phase 2's "done when" needs one, and nothing that finalizes a document will run against a real company.
6. **Vocabulary.** The default keeps Abby's resource names (`Advances`, `Providers`, `IncomeBook`…) except `asset`, which becomes `CreditNotes`, because in English an asset is something owned, not a credit note. The alternative keeps `Assets`, matching the API paths.
7. **Deprecated and legacy routes.** The default leaves them out. The alternative generates them with the `deprecated` directive.

## 11. To verify

1. **Money units**: 222 numeric fields are neither timestamps, nor counts, nor described as cents. Many are money, among them `amount`, `vatAmount`, `priceTotalTax` and `remainingAmountWithTax`. Check cents against euros on a real document, and list every field in euros besides bank transactions.
2. **Timestamps**: seconds, as the conventions page says, and not milliseconds. Check which time zone the date-only fields (`deliveryDate`) refer to.
3. **Webhook signature**: `Abby.Webhooks.Verify` assumes Standard Webhooks (phase 4); one real delivery of `Webhooks.SendTest` confirms or refutes it. The docs and the spec give no header names, signed content, algorithm or encoding. Check whether the secret is decoded from base64url before the HMAC. To be read from a real test delivery, or asked of Abby.
4. **OAuth**: the authorize and token URLs (the auth page does not give them, and the `openid` scope suggests an OpenID discovery document), token lifetimes, and whether refresh tokens rotate.
5. **Attachments**: where the `fileId` for `POST /v2/billing/{id}/attachment` comes from, since the public spec has no file upload.
6. **Catalog delete**: the spec has `DELETE /v2/catalog/product/{productId}`, but the products page says the API has no delete route.
7. **Page size**: the maximum `limit` on `/v2/billings` and `/v2/catalog`.
8. **Required parameters** that the spec marks optional, beyond `page` and `limit` on `/contacts`.
9. **Rate limits**: there is no published quota. Watch for 429s during live tests and tune the optional throttle.
10. **Spec drift**: the version hash changed between two reads on 26 November 2026. Decide how often to rerun `diff_spec.py`.
11. **Payment dates**: a payment's `receivedAt` is a string in `PaymentDto` (ISO 8601 in the docs) and a number in `ReadBillingPaymentDto`. The SDK writes ISO 8601 and reads both; check what a real answer holds.
12. **Computed amounts**: whether `vatAmount`, `priceTotalTax` and the totals are always whole cents, or can carry a fraction of a cent (20 % of 19.99 is 399.8 cents). A fraction makes the read raise, by design (section 4.3); a real document will tell whether these fields need `TAbbyDecimal`.
13. **PUT semantics**: whether `PUT /contact/<id>` and `PUT /organization/<id>` clear the fields a body leaves out, or keep them.
14. **Download name**: whether `GET /v2/billing/<id>/download` sends a `Content-Disposition` file name.
