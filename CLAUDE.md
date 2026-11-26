# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Delphi SDK for the **Abby** Public API (French invoicing and accounting SaaS for freelancers and micro-enterprises). Docs: https://docs.abby.fr (in French). Spec: https://api.abby.fr/api-docs/public.json (OpenAPI 3.0.0), with a snapshot in `Spec/abby-public.json` (version `1.130.0+b34f72a8b1f8`, read on 26 November 2026), the one the hand-written slice follows. `Readme.txt` holds the brief, in French. `Doc/SdkProposal.md` holds the analysis, the design, the six phases and the decisions (section 10, defaults accepted on 26 November 2026).

The design and most of the core come from the sibling Pennylane SDK (`F:\Software\Components\Pennylane`), copied and renamed (`Pennylane.*` to `Abby.*`), not shared. Its `CLAUDE.md` explains choices this one does not repeat.

**Phase 1 is written and tested** (26 November 2026, branch `phase-1-core`): the portable core, the four transports (native Delphi, FreePascal, Indy, simulated), the client pipeline with Abby's retry and error rules, API-key authentication, the page query, the model readers, and `GET /v2/company/me`. Its "done when" has one open point: no request has reached the real API yet, for lack of an API key.

**Phase 2 is written and tested** (26 November 2026, branch `phase-2-slice`, on top of phase 1): contacts, organizations, the billing documents, invoices and payments, by hand, in the shape the generator must reproduce. A test runs the whole invoice lifecycle on the simulated transport. Its "done when" is open: the lifecycle has not run on a real company in test mode.

Requirements from the brief:

- **Everything in English**: identifiers, comments, messages, docs. The Abby docs and some API messages are in French; do not carry their wording into the code.
- **Pluggable HTTP**: native Delphi client or Indy, as the Pennylane SDK does.
- **FreePascal compatibility where possible.** See *Portability*.

## Build and test

Only RAD Studio 13 (`Studio\37.0`) is installed. The test project compiles the sources directly: its `DCC_UnitSearchPath` and `DCC_IncludePath` both point at `..\Source`, the latter so the compiler finds `Abby.inc`.

```powershell
cmd /c '"C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild Test\AbbyTests.dproj /t:Build /p:Config=Release /p:Platform=Win32'
```

```powershell
.\Test\Win32\Release\AbbyTests.exe
```

- `/p:Platform=Win64` builds into `Test\Win64\Release`. As of phase 2, all 165 tests pass on both platforms.
- **Release** defines `CONSOLE_TESTRUNNER` and builds the console runner (`Test.Abby.Runner`), whose exit code is the number of errors plus failures. **Debug** builds DUnit's VCL `GUITestRunner`, for the IDE.
- **One test or one group**: `--suite=<text>` keeps the tests whose path (`Suite\Class\Method`, case ignored) contains the text; it can be repeated, and `--exclude=<text>` wins over it. `--list` prints the selection. For example: `AbbyTests.exe --suite=Client\TestClient\Test429Backoff`.
- No test reaches the network. The transport contract runs against a local server on `127.0.0.1` (Indy's under Delphi, fphttpserver's under FPC) with a port the system picks. Everything else runs on the simulated transport with a fake clock.
- There is no linter and no CI.

**FreePascal**: Lazarus 4.8 in `C:\lazarus`, with FPC 3.2.2. `Test\AbbyTestsFpc.lpr` runs the same test units through fpcunit's console runner, minus `Test.Abby.Runner` (DUnit's) and the Indy transport tests, so it has 157 tests instead of 165. Create `Test\fpc\units` before the first build: FPC does not create it.

```powershell
C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe -B "-FuSource" "-FiSource" "-FUTest\fpc\units" "-FETest\fpc" Test\AbbyTestsFpc.lpr
```

```powershell
.\Test\fpc\AbbyTestsFpc.exe --all --format=plain
```

- The exit code is 0 when everything passes: bit 0 is set for failures, bit 1 for errors.
- `--suite=<ClassOrMethod>` runs one class or one test, and `--list` lists them.
- The build gives one note, an unused `Probe` in `Test.Abby.Transport`, carried over from Pennylane.

## Architecture

Units live in `Source/`, layered bottom-up. All are hand-written so far; the generator (phase 3) will write every `Abby.Models.<Group>` and `Abby.Api.<Group>` unit, the hand-written ones included, and rewrite `Abby.Api`.

- `Abby.Types`: `EAbby`, UTF-8 and URL encoding, `TAbbyCents` with `AbbyCentsToCurrency` / `AbbyCurrencyToCents`, `TAbbyDecimal`, ISO 8601 dates, Unix seconds (`AbbyUnixToDateTime`), `IAbbyClock`.
- `Abby.Json`: the SDK's own JSON DOM, `IAbbyJson` / `TAbbyJson`.
- `Abby.Query`: `TAbbyPageQuery` (page, limit, repeated keys, date ranges).
- `Abby.Http`: the transport contract and the registry. The adapters are `Abby.Http.Delphi`, `Abby.Http.Fpc` (FreePascal only), `Abby.Http.Indy` (both compilers; checked under Delphi only) and `Abby.Http.Simulated`.
- `Abby.Auth`: `IAbbyAuth` and `TAbbyApiKeyAuth`.
- `Abby.Hash`: pure-Pascal SHA-256 and HMAC-SHA-256, constant-time compare. Not used yet; the webhooks (phase 4) and PKCE (phase 5) will need it.
- `Abby.Client`: `TAbbyClient`, the pipeline, and `EAbbyApi`.
- `Abby.Async`: `TAbbyAsync.Run`, one background thread per call, completion on the main thread through `Synchronize`. Not used by the SDK yet; the component (phase 6) will.
- `Abby.Models.Base`: `TAbbyPageInfo` and the readers and writers the models call.
- `Abby.Models.Common`: the locale, currency, payment method and sort constants, and `TAbbyAddress`, `TAbbyBankInformation`, `TAbbyClientPreferences`, which are both read and written.
- One `Abby.Models.<Group>` and one `Abby.Api.<Group>` per group, written by hand in the shape the generator must reproduce: `Company` (`GET /v2/company/me`), `Contacts`, `Organizations`, `Billings` (the routes every document type shares: list, get, lines, finalize, download, send by email, archive, delete), `Invoices` (draft, general information) and `Payments` (reconcile, list, mark as unpaid). `Abby.Models.Invoices` holds only the invoice inputs: the invoice routes answer with the shared document record.
- `Abby.Api`: `TAbbyApi`, a `TAbbyClient` that owns one object per group and links the native transport.

Tests: `Test.Abby.ApiCase` is the base of the resource tests (`TApiTestCase`: a `TAbbyApi` on the simulated transport, `CheckBody` compares JSON bodies ignoring member order) and holds the shared payloads (`cContactJson`, `InvoiceJson`). `Test.Abby.Payments` also holds `TestLifecycle`.

Rules that span units:

- **A transport never raises on an HTTP status.** Only a network or TLS failure, or the `TimeoutMs` deadline, raises `EAbbyTransport`. Redirects are not followed. `TAbbyClient.Execute` turns any non-2xx response into `EAbbyApi`.
- **Adding a transport**: register it in its unit's `initialization` (`TAbbyHttpTransports.RegisterTransport`), so the core never references an HTTP client, and test it by deriving from `TestTransportContract` (`Test.Abby.Transport`), overriding only `CreateTransport`. The Indy adapter goes in no package until this machine's FreePascal has Indy.
- **`EAbbySimulation` does not descend from `EAbbyTransport`.** A request the test did not plan is the test's fault, and no retry logic may treat it as a network failure.
- **Retries** (`TAbbyClient.Execute`):
  - A 429 is retried for every method, POST and PATCH included.
  - 500, 502, 503 and 504 are retried for GET, HEAD, OPTIONS, PUT and DELETE only. **PATCH is never retried**: many PATCH routes are state changes (`finalize`, `sign`), and the API has no idempotency keys. A transport failure on POST or PATCH sets `OutcomeUnknown`.
  - The wait is `Retry-After` (seconds), else the body's `retryAfterSeconds`, else 1, 2, 4 s. Retries stop after `MaxRetries` or once a wait would exceed `MaxWaitMs`. `EAbbyApi.RetryAfterMs` reports the server's wait for a 429 or a 503, and 0 when it gave none.
  - A 401 calls `IAbbyAuth.Refresh` once.
- **Credentials go to the API host only.** `IsApiUrl` accepts the base URL followed by `/`, `?`, `#` or nothing, so `https://api.abby.fr.example.test` is another host. A request elsewhere (the S3 signed URL of a theme asset upload) gets no `Authorization`, no forced `Accept`, and no refresh after a 401. `TestNoCredentialsForOtherHosts` checks it.
- **No body, no `Content-Type`.** The docs ask the routes without a body (`finalize`, `sign`, `archive`, `final-invoice`…) to be called without one; `Send` with a nil body sends neither.
- **Throttle**: off by default (`RateLimitRequests = 0`), since Abby publishes no quota and sends no rate-limit headers. When set, a sliding window under a lock.
- **Bodies are rewound before each attempt**: the raw body and the streams of file parts. `TestBodyRewoundBeforeRetry` proves it through `TConsumingTransport`.
- **Secrets**:
  - An API key never appears in an exception message or a log line. `TestNoSecretInMessages` and `TestLogLines` check this.
  - `OnLog` gets method, path without the query, status and duration, never a header or a body.
  - `TAbbyApiKeyAuth` can ask for the key on each attempt through an event, so nothing holds it.
  - Validation messages leave out the rejected values, which may be personal data; they stay in `ValidationErrors[].Value`.
- **Error bodies** (`EAbbyApi.ReadBody`): `statusCode`, `timestamp` and `path`, then `type`, `message`, `data`, and `errors[]` (`property`, `value`, `constraints`) for a validation failure. `Code` is `data.code`, else a `code` member, else a message that looks like a code (`insufficient_scope`, `Unauthorized`). For a 402, `data.agentMessage` (English) goes in the exception message and `data.message` (French) in `ApiMessage`. A body that is not JSON becomes `ApiMessage`.
- **Numbers**: Abby sends amounts as JSON numbers, most of them integer cents. `TAbbyJson.NewDecimal` and `PutDecimal` write a JSON number (normalized), not a string as in Pennylane. JSON numbers keep their text: nothing goes through a float.
- **Model readers** (`Abby.Models.Base`):
  - Billing dates are Unix seconds (`AbbyJsonUnixTime`), other timestamps ISO 8601 (`AbbyJsonTimestamp`), plain dates `YYYY-MM-DD` (`AbbyJsonDate`). All give a UTC `TDateTime`, and 0 when absent, null or unreadable.
  - `AbbyJsonCents` accepts `1999` and `1999.00`, and raises `EAbbyJson` on `19.99` rather than truncating it.
  - Each record keeps its source object in `Json`, so a field the record does not carry can still be read.
- **Billing documents**: the generic routes answer with one of `ReadInvoiceDto`, `ReadEstimateDto`, `ReadAdvanceDto` or `ReadAssetDto`, without a discriminator. `TAbbyBillingDocument` merges the four and is told apart by `Type`; the typed invoice routes return it too. The emitter, legal mentions, display settings, reminder, recurrence, parent, attachments and signature are not mapped yet and stay in `Json`.
- **Inputs** (`T…Input`), Pennylane's model: one record per resource when its create and update bodies share their fields, with one `To…Json` per body; a field is sent once its property is assigned; `Clear` sends null where a body accepts it, `Unset` sends nothing again. `To…Json` raises `EAbby` before anything is sent for a required field left out, a field the body does not accept (the API rejects unknown properties) or a null it does not accept. Arrays are copied on assignment. Small bodies without optional semantics (`TAbbyUpdateLinesInput`, `TAbbySendByEmailInput`, `TAbbyPaymentInput`) are plain records.
- **Lifecycle helpers**: `Billings.FinalizeChecked` reads the document and raises `EAbbyNotFinalizable` (with the unmet requirements) instead of sending the finalize; `Payments.MarkAsPaid` reads the invoice and reconciles one payment of `Total.RemainingAmountWithTax`. `TAbbyLineInput.Service` and `.Goods` take a VAT code: a line without a product needs one, unless it is a disbursement.
- **Downloads** (`Billings.Download`): `Accept: application/pdf, application/json`, so that an error still comes as JSON; the bytes go to the caller's stream from its position; the file name comes from `Content-Disposition` (`AbbyContentDispositionFileName`, which prefers `filename*`, unescapes quoted strings and drops any directory part).
- **Pagination**: `TAbbyPageQuery.Make(page, limit)`, `Next` returns a copy on the next page with the same parameters, and loops test `TAbbyPageInfo.HasNextPage`, since the docs leave `nextPage` unspecified on the last page. Arrays repeat their key (`AddValues`), and `SetRange` writes `range=<from>&range=<to>&rangeType=<field>`.

## Portability

The rules are Pennylane's, checked again on 26 November 2026 with FPC 3.2.2 for Win64: every portable unit builds, and the 157 tests that are not Delphi-only pass.

**Under FreePascal the SDK needs UTF-8 as the default code page.** A Lazarus application gets it from `LazUTF8`; a plain FPC program, the test runner included, calls `SetMultiByteConversionCodePage(CP_UTF8)`.

- The first directive after the unit header is `{$I Abby.inc}`, which sets `{$MODE DELPHI}{$H+}` and `advancedrecords` under FPC, and `{$ZEROBASEDSTRINGS OFF}` under Delphi.
- RTL unit names stay unscoped (`SysUtils`, `Classes`, `SyncObjs`, `DateUtils`).
- None of these in portable units: anonymous methods, `reference to`, inline `var`, string helpers, `TMonitor`, `System.Threading`, `System.JSON`, `System.Net.*`, generics in the public API, dynamic-array `+`, `Intf is TClass` outside `{$IFNDEF FPC}`.
- Use `of object` events, interfaces and named array types (`TAbbyStringArray`…).
- Records with overloaded class methods write `overload; static;`, in that order.
- Assign `Result := nil` before `SetLength(Result, …)` in functions returning a managed type, so the FPC build stays warning-free.
- Delphi-only units: `Abby.Http.Delphi`, `Test.Abby.Runner`, `AbbyTests.dpr`.
- Test units `uses` `{$IFDEF FPC} fpcunit, testregistry {$ELSE} TestFramework {$ENDIF}`, register through `RegisterAbbyTest`, and use only `Check*` and `Fail`.

## Source files are ASCII

- **No non-ASCII byte in any source.** Delphi reads a BOM-less file as ANSI. Tests build such strings from their bytes: `Utf8Text([$C3, $A9])`.
- The file-writing tools decode `\uXXXX`: after any edit near a JSON escape, scan the files for bytes above 127.
- A `{ … }` block comment must not contain `{` or `}` (JSON, a path like `/contact/{id}`): the first `}` closes it. Write `(* … *)` or rephrase, as in `/contact/<id>`.

## API facts the code relies on

- Base URL `https://api.abby.fr`, with no global version: each path carries its own prefix (`/v2/…`, `/v3/purchaseRegister…`, or none: `/contact`, `/organizations`, `/providers`…). There is no sandbox.
- `Authorization: Bearer suk_…`. `GET /v2/company/me` checks a key and says, through `company.isInTestMode`, whether the company is in test mode.
- Lists take `page` (from 1) and `limit`; send both, even where the spec marks them optional. `GET /v2/billings` requires `test=true|false`; `Billings.List` takes it as an argument and replaces any `test` in the query.
- A billing document is built in steps: `POST /v2/billing/invoice/<customerId>` makes an empty draft (no body), `PATCH /v2/billing/<id>/lines` replaces all its lines, `PATCH /v2/billing/<id>/finalize` numbers it. Reconciling (`POST /v2/accounting-billing/invoice/<id>/reconciliate`) needs payments that add up exactly to the remaining amount with tax.
- Discount amounts are hundredths: `1000` is 10 % in `PERCENTAGE` mode and 10.00 in `AMOUNT` mode.
- A payment's `receivedAt` goes out as ISO 8601 (as the docs show); the spec types it as a number in the answers, so `AbbyJsonAnyTime` reads both.
- `Doc/SdkProposal.md` section 11 lists what the docs leave open: money units, timestamp units, the webhook signature, the OAuth endpoints, where an attachment's `fileId` comes from. Check those against a real account before relying on them.
