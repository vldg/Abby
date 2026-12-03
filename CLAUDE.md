# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Delphi SDK for the **Abby** Public API (French invoicing and accounting SaaS for freelancers and micro-enterprises). Docs: https://docs.abby.fr (in French). Spec: https://api.abby.fr/api-docs/public.json (OpenAPI 3.0.0), with a snapshot in `Spec/abby-public.json` (version `1.130.0+877448cc8015`, read on 27 November 2026), the one the generator reads. The brief, in French, was `Readme.txt` (removed on 29 November 2026; its requirements are listed below). `Doc/SdkProposal.md` holds the analysis, the design, the six phases and the decisions (section 10, defaults accepted on 26 November 2026).

The design and most of the core come from the sibling Pennylane SDK (`F:\Software\Components\Pennylane`), copied and renamed (`Pennylane.*` to `Abby.*`), not shared. Its `CLAUDE.md` explains choices this one does not repeat.

**Repository**: public on GitHub, https://github.com/vldg/Abby (published 29 November 2026), as the remote `github`. Its only branch is `main`, the latest state; the local `main` tracks it, and the local phase branches (`phase-1-core` to `phase-7-live-tests`, `master`) are its ancestors and stay unpublished. That day the history was rewritten so that every commit carries `vldg <vldg@users.noreply.github.com>`, the repository's local identity: commit with it, never with a personal address. The Smart Setup bare repository `F:\Software\Components\TMS\Registry\hvsoft.abby.git` got the rewritten history the same day (every branch force-pushed, `main` added and made its `HEAD`, so Smart Setup clones `main`), and `Build-TMSRegistry.ps1 -TmsExe` installed `5a53750` from it in a private root; the shared registry entry did not change. Push `main` to both remotes. The real Smart Setup root then needed `tms uninstall hvsoft.abby` and `tms install hvsoft.abby` rather than `tms update`: Smart Setup keeps the branch of the first clone (`Products\hvsoft.abby\tms.defaultbranch.txt`, then `phase-7-live-tests`) and updates it with `git pull`, which a rewritten history defeats. Since then the root holds `main` at `fbea788`, and `AbbyDT370.bpl` (1.0.0.0) is registered again in Delphi 13.

**Phase 1 is written and tested** (26 November 2026, branch `phase-1-core`): the portable core, the four transports (native Delphi, FreePascal, Indy, simulated), the client pipeline with Abby's retry and error rules, API-key authentication, the page query, the model readers, and `GET /v2/company/me`. Its "done when" has one open point: no request has reached the real API yet, for lack of an API key.

**Phase 2 is written and tested** (26 November 2026, branch `phase-2-slice`, on top of phase 1): contacts, organizations, the billing documents, invoices and payments, by hand, in the shape the generator must reproduce. A test runs the whole invoice lifecycle on the simulated transport. Its "done when" is open: the lifecycle has not run on a real company in test mode.

**Phase 3 is written and tested** (26 November 2026, branch `phase-3-generator`, on top of phase 2): `Tools/Generator/generate.py` writes the models and resource classes of all 147 live operations in 22 groups from the spec snapshot, the phase 2 groups included, and `Test.Abby.Generated` calls every operation. The phase 2 tests run against the generated code, `--check` is clean, and every generated test passes: that is the phase's "done when", with the deviations listed under *Generator*.

**Phase 4 is written and tested** (26 November 2026, branch `phase-4-files-webhooks`, on top of phase 3): `ThemeAssets.UploadFile` (the two-step theme image upload), `Abby.Webhooks` (the delivery envelope and a signature check), and base64 in `Abby.Types`. Abby documents neither its signature scheme nor its retries; `Abby.Webhooks` checks the Standard Webhooks scheme, which the `whsec_` secret suggests. Its "done when", a real delivery of `Webhooks.SendTest` that verifies, needs an account.

**Phase 5 (OAuth 2.0 with PKCE) is not built**: the proposal makes it conditional on decision 4, and nothing asked for an application serving other Abby users. The OAuth endpoints are undocumented anyway (`Doc/SdkProposal.md`, section 11).

**Phase 6 is written** (26 November 2026, branch `phase-6-component`, on top of phase 4): the `TAbby` component (`Abby.Component`, registered by `Abby.Reg`), the Delphi and Lazarus packages, which the generator writes, the console, VCL and Lazarus demos, and `Doc/Usage.md`, whose samples compile. Both Delphi packages and both Lazarus packages build, the console demo exits with 2 without a key under both compilers, and the two GUI demos start. Its "done when" is open: installing the design-time packages in each IDE is a manual step, and running the demos with a key needs an account.

**Live tests are written** (26 November 2026, branch `phase-7-live-tests`, on top of phase 6), as section 8 of the proposal plans them: `Test.Abby.Live`, registered only with `--live` or `--live-write`. They have not run: there is no API key here. They are the way to close the open "done when" points of phases 1, 2 and 4 (see *Live tests*).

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

- `/p:Platform=Win64` builds into `Test\Win64\Release`. As of phase 6, all 338 tests pass on both platforms; 147 of them are the generated ones (`--suite=Generated`).
- **Release** defines `CONSOLE_TESTRUNNER` and builds the console runner (`Test.Abby.Runner`), whose exit code is the number of errors plus failures. **Debug** builds DUnit's VCL `GUITestRunner`, for the IDE.
- **One test or one group**: `--suite=<text>` keeps the tests whose path (`Suite\Class\Method`, case ignored) contains the text; it can be repeated, and `--exclude=<text>` wins over it. `--list` prints the selection. For example: `AbbyTests.exe --suite=Client\TestClient\Test429Backoff`.
- No test reaches the network unless `--live` or `--live-write` is given (see *Live tests*). The transport contract runs against a local server on `127.0.0.1` (Indy's under Delphi, fphttpserver's under FPC) with a port the system picks. Everything else runs on the simulated transport with a fake clock.
- There is no linter and no CI.

**FreePascal**: Lazarus 4.8 in `C:\lazarus`, with FPC 3.2.2. `Test\AbbyTestsFpc.lpr` runs the same test units through fpcunit's console runner, minus `Test.Abby.Runner` (DUnit's) and the Indy transport tests, so it has 330 tests instead of 338. Create `Test\fpc\units` before the first build: FPC does not create it.

```powershell
C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe -B "-FuSource" "-FiSource" "-FUTest\fpc\units" "-FETest\fpc" Test\AbbyTestsFpc.lpr
```

```powershell
.\Test\fpc\AbbyTestsFpc.exe --all --format=plain
```

- The exit code is 0 when everything passes: bit 0 is set for failures, bit 1 for errors.
- `--suite=<ClassOrMethod>` runs one class or one test, and `--list` lists them.
- The build gives one note, an unused `Probe` in `Test.Abby.Transport`, carried over from Pennylane.

**Live tests** (`Test.Abby.Live`), against the real API, with the key in `ABBY_API_KEY`. Both runners accept the two options; without one, the unit registers nothing.

```powershell
.\Test\Win32\Release\AbbyTests.exe --live "--suite=Live\"
```

```powershell
.\Test\fpc\AbbyTestsFpc.exe --live --suite=TestLiveRead --format=plain
```

- `--live` reads only: the company, then a list and a read in every group, a document of each kind through both its routes, its payments, and the PDF of a finalized one. A 402 or 403 (a plan or a scope without the feature) is accepted.
- `--live-write` adds `TestLiveWrite`. Its `TestInvoiceLifecycle` refuses to run unless the company is in test mode. It makes a contact and an invoice of one hour at 10.00 with 20 % VAT, finalizes it, downloads the PDF, marks it paid and archives it, and checks the open points along the way: the line's 1000, 200 and 1200 and the remaining 1200 (amounts in cents), and the payment's `receivedAt` read back. It leaves the test contact and the archived test invoice.
- `TestWebhookDelivery` (Delphi only, Indy's server) needs `ABBY_WEBHOOK_URL`, a public https URL that forwards to `127.0.0.1:<ABBY_WEBHOOK_PORT>` (a tunnel such as `cloudflared tunnel --url http://127.0.0.1:8787`); without the URL it does nothing. It makes a webhook, sends its test event, verifies what arrives with `TAbbyWebhooks`, and deletes the webhook. When the signature does not verify, it names the headers that came, never their values.
- `--suite=Live\` (with the backslash) selects the live suite only: `Live` alone also matches test names such as `TestDeliversOnMainThread`.

**Packages** (written by the generator, see *Generator*):

- Delphi: one `Package\<nnn>` folder per Delphi release (`270` = 10.4, `280` = 11, `290` = 12, `370` = 13), each with `AbbyRT.dpk` (runtime, requires `rtl`, holds `Abby.Http.Delphi`) and `AbbyDT.dpk` (design-time, requires `designide` and `AbbyRT`, holds `Abby.Reg`, whose palette icon is `Source\Abby.Reg.dcr`). The `.dproj` files are hand-written once from the IDE's own (see *Installation packages*): they enable Win32 and Win64 and send the DCUs to `..\..\Lib\<delphi>\$(Platform)\$(Config)`, while the BPL and DCP go to the IDE's default `$(BDSCOMMONDIR)` folders. The packages pin `LIBSUFFIX '<nnn>'`, as their folder, and the projects carry the matching `DllSuffix`. Build them with the compiler, keeping the output out of the IDE's own BPL folder (create `Win32\Release` first):

```powershell
cmd /c '"C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && cd Package\370 && dcc32 -B -Q AbbyRT.dpk -U..\..\Source -I..\..\Source -NSSystem -N0.\Win32\Release -LE.\Win32\Release -LN.\Win32\Release && dcc32 -B -Q AbbyDT.dpk -U..\..\Source;.\Win32\Release -I..\..\Source -NSSystem -N0.\Win32\Release -LE.\Win32\Release -LN.\Win32\Release'
```

- Lazarus: `Package\Lazarus\abby.lpk` (runtime, requires FCL, holds `Abby.Http.Fpc`) and `abby_dt.lpk` (design-time, requires `abby` and IDEIntf; `Abby.Reg` has its register flag, so the palette gets `TAbby`). Neither holds `Abby.Http.Indy`, which needs Indy's packages.

```powershell
C:\lazarus\lazbuild.exe Package\Lazarus\abby.lpk
```

```powershell
C:\lazarus\lazbuild.exe Package\Lazarus\abby_dt.lpk
```

- `lazbuild` leaves a `packagefiles.xml` in the working folder (ignored) and records both packages in the user's Lazarus configuration. It would rewrite `abby.pas` and `abby_dt.pas` if they differed from what it writes; the generator writes the same bytes (CRLF, uses lines of at most 80 columns), so `--check` stays clean after a build.

**Installation packages** (as the sibling LogProject has them): `version.txt` (`hvsoft.abby: 1.0.0`), `LICENSE` (MIT, hvsoft), `README.md` (English, the readme of the DPM and GetIt packages), `tmsbuild.yaml` (TMS Smart Setup), `hvsoft.Abby.dspec` (DPM), and `Scripts/`. The store scripts are the generic ones of the `delphi-store-publishing` skill (`assets/templates/Scripts`), copied unchanged since 28 November 2026: `BuildTools.ps1` and the `Build-*.ps1` name no product, and every Abby value they need (packages, `Package\370`, pinned LIBSUFFIX, Delphi 13, Win32/Win64, the `.dcu` sample, `cAbbySdkVersion`, the GetIt content with `Doc/`, the `hvsoft` registry) lives in `Scripts/Product.psd1`. Fix a script bug in the skill's template and copy it here, never in Abby's copy alone; change a product value in `Product.psd1` only. `Scripts/Invoke-StoreValidation.ps1 [-TmsExe <path>] [-DpmExe <path>] [-Skip DPM]` runs the convention check, the MSBuild builds, the Smart Setup bundle, DPM and GetIt in order and writes `Output\results.json`; `Scripts/Build-Packages.ps1` builds the `.dpk` with dcc (Win32 and Win64) and `Scripts/Build-PackageProjects.ps1 [-KeepResources]` the `.dproj` with MSBuild, outputs redirected to `Output\`. The component icon is the one Abby script that stays its own: `Scripts/Build-ComponentIcons.ps1` draws the original artwork with System.Drawing at 16, 24, 32 and 128 pixels (see `Resources/ComponentIcons/README.md`; the template's script would replace it with a monogram), writes `Source/Abby.Reg.rc` and compiles it with `brcc32` into `Source/Abby.Reg.dcr`. Everything builds for Delphi 13 on Win32 and Win64; the packages cover Delphi 10.4 to 13 (`Package\270` to `Package\370`), and only Delphi 13 is installed on this machine, so the older folders are checked statically (convention check, MSBuild would need the matching IDEs). GetIt is limited to Delphi 11 and later: local GetIt packages need RAD Studio 11+. A new Delphi release needs its own `Package\<nnn>` folder, its name in `Product.psd1` and one line in both definition files. `Test-PackageProjectConventions` (in `BuildTools.ps1`) statically checks the two definition files and both `.dproj` against each other, and the version everywhere it appears (`VersionConstants` of `Product.psd1` for `cAbbySdkVersion`); every script below runs it first. Checked on 28 November 2026 with the generic scripts: convention check, dcc and MSBuild builds (Win32, Win64), `tms build -full` in a private root, GetIt package; `Build-DPMPackage.ps1 -DpmExe <dpm.exe>` (DPM 1.0.363: pack, private folder source and cache, `dpm cache install` built AbbyRT370 for Win32 and Win64 and AbbyDT370 for Win32; `%APPDATA%\.dpm\trust-state.yaml` already listed `hvsoft.Abby` and was not rewritten). The BPLs carry a version resource: each `.dpk` links `{$R *.res}`, each `.dproj` sets `VerInfo_IncludeVerInfo`, and MSBuild writes `<package>.res` from the `FileVersion` of `VerInfo_Keys` (checked 28 November 2026: the `VerInfo_MajorVer`/`MinorVer`/`Release`/`Build` numbers do not change what command-line MSBuild writes; they are what the IDE shows and saves, so they stay equal). The `.res` is tracked, and MSBuild rewrites it with the same bytes as long as the version does not change, so a build leaves the tree clean, Smart Setup's clone included.

**Releasing a version** X.Y.Z: change `version.txt`, the dspec `version`, `FileVersion` and `ProductVersion` in the `VerInfo_Keys` of both `.dproj` and their four `VerInfo_*` numbers, and `cAbbySdkVersion` in `Source\Abby.Client.pas` (the `User-Agent`). Run `Scripts/Build-PackageProjects.ps1 -KeepResources` (the BPL and DCP go to `Output\`) so that the two `.res` carry the new version, then `Scripts/Invoke-StoreValidation.ps1`, whose convention check reads the version out of the `.res`, and commit everything together. All builds go to `Output\` (ignored) and touch no machine state: private Smart Setup roots, private DPM caches and sources, no IDE registration.

- **TMS Smart Setup**: `Scripts/Build-TMSBundle.ps1 [-TmsExe <path>]` copies the publishable files into a private Smart Setup root and runs `tms build -full` there; `Scripts/Build-TMSRegistry.ps1 [-RepositoryUrl <url>] [-PublishDirectory <folder>]` packs `tmsbuild.yaml` with the git url (a local path written with forward slashes) as a private zipfile registry, installs from it when `tms.exe` is available, and with `-PublishDirectory` merges the product into the `hvsoft-registry.zip` of that folder: the other products of the shared registry stay (`Set-TmsRegistryEntry`). Never copy the one-product zip over the shared one. This machine's `tms.exe` lives in `F:\Software\Components\TMS\TMS Setup`, off the PATH: pass `-TmsExe 'F:\Software\Components\TMS\TMS Setup\tms.exe'`. The bundle build is validated, and the product is installed for real (26 November 2026): the remote is the local bare repository `F:\Software\Components\TMS\Registry\hvsoft.abby.git` (push the branch there to publish an update, then run `Build-TMSRegistry.ps1 -RepositoryUrl F:/Software/Components/TMS/Registry/hvsoft.abby.git -PublishDirectory F:\Software\Components\TMS\Registry`), the Smart Setup root is `F:\Software\Components\TMS\SmartSetup`, and the registry url must carry forward slashes — Smart Setup refuses backslash ones. `tms install hvsoft.abby` (from that root) built and registered `AbbyDT370.bpl` in Delphi 13; the old hand-installed `AbbyDT.bpl` of the shared BPL folder was unregistered and removed, and an installation from GetIt or DPM in the IDE would replace it the same way.
- **DPM**: `Scripts/Build-DPMPackage.ps1 [-PublishDirectory <folder>]` runs `dpm pack` on the dspec (one `.dpkg` per compiler), pushes it to a private folder source, and installs it into a private cache, where DPM compiles it with MSBuild; the outputs are checked (BPL, DCP and DCUs of both packages, the design one on Win32 only). The dspec's `readme` (`Doc/Usage.md`) and `icon` are packed by their fields: do not also list them as template `src` entries, DPM refuses duplicate entries. Validated on this machine with DPM 1.0.363.
- **GetIt (local)**: `Scripts/Build-GetItPackage.ps1` writes `Output\GetIt\Abby-1.0.0.zip`, `LICENSE.txt`, `Abby.png` and `Abby-Delphi13.json`, whose 18 actions compile the packages, install the design package in the 32-bit IDE, add the `Lib\37.0\<platform>` library and debug DCU paths and the `Source` browsing path, and undo all of it on uninstall. The zip's entries are named with forward slashes (under Windows PowerShell 5.1, `ZipFile.CreateFromDirectory` stores backslashes; the check refuses them). The IDE loads it with Tools > GetIt Package Manager > Load Local Package (needs an active Update Subscription); importing it in the IDE is a manual step.

**Demos**:

- `Demos\Console\AbbyConsoleDemo.dpr`, one source for both compilers. Without `ABBY_API_KEY` it prints its usage and exits with 2: the smoke check a CI could run. With a key it only reads (the company, a page of contacts).

```powershell
cmd /c '"C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && cd Demos\Console && dcc32 -B -Q AbbyConsoleDemo.dpr -U..\..\Source -I..\..\Source -NSSystem -N0.\Win32 -E.\Win32'
```

```powershell
C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe -B "-FuSource" "-FiSource" "-FUDemos\Console\Win32\fpc" "-FEDemos\Console\Win32\fpc" Demos\Console\AbbyConsoleDemo.dpr
```

- `Demos\Vcl` (Delphi): `brcc32 -foAbbyVclDemo.res demo.rc`, then `dcc32 -B -Q AbbyVclDemo.dpr -U..\..\Source -I..\..\Source -NSSystem;Vcl;Winapi -N0.\Win32 -E.\Win32` in that folder. `Demos\Lazarus`: `lazbuild Demos\Lazarus\AbbyLazarusDemo.lpi`. Both run their requests through `RunAsync`, copy the key from the edit box on the main thread first, and queue the log lines to the memo, since `OnLog` and `OnGetApiKey` run on the sending thread. They were started and closed by hand; nothing drives their buttons.
- Create the output folders first: `Demos\Console\Win32`, `Demos\Console\Win32\fpc`, `Demos\Vcl\Win32`, `Package\370\Win32\Release`. All build output is ignored.

## Architecture

Units live in `Source/`, layered bottom-up. The units down to `Abby.Models.Base`, and `Abby.Webhooks`, are hand-written; the model and resource units are **generated**: never edit a unit whose first line says "Generated by Tools/Generator/generate.py".

- `Abby.Types`: `EAbby`, `AbbyStrings` (an open array as a `TAbbyStringArray`), UTF-8, URL and base64 encoding (`AbbyBase64Encode`, `AbbyBase64UrlEncode`, `AbbyBase64Decode`, which takes either alphabet, padded or not), `AbbyPathSegment` (an encoded path segment, refused when empty), `TAbbyCents` with `AbbyCentsToCurrency` / `AbbyCurrencyToCents`, `TAbbyDecimal`, ISO 8601 dates, Unix seconds (`AbbyUnixToDateTime`), `IAbbyClock`.
- `Abby.Json`: the SDK's own JSON DOM, `IAbbyJson` / `TAbbyJson`.
- `Abby.Query`: `TAbbyPageQuery` (page, limit, repeated keys, date ranges).
- `Abby.Http`: the transport contract and the registry. The adapters are `Abby.Http.Delphi`, `Abby.Http.Fpc` (FreePascal only), `Abby.Http.Indy` (both compilers; checked under Delphi only) and `Abby.Http.Simulated`.
- `Abby.Auth`: `IAbbyAuth` and `TAbbyApiKeyAuth`.
- `Abby.Hash`: pure-Pascal SHA-256 and HMAC-SHA-256, constant-time compare, for `Abby.Webhooks` and, later, PKCE (phase 5).
- `Abby.Client`: `TAbbyClient`, the pipeline, and `EAbbyApi`.
- `Abby.Async`: `TAbbyAsync.Run`, one background thread per call, completion on the main thread through `Synchronize`, for `TAbby.RunAsync`.
- `Abby.Models.Base`: `TAbbyPageInfo` and the readers and writers the generated code calls (`AbbyJsonCents`, `AbbyJsonUnixTime`, `AbbyJsonMember`, `AbbyStrings`...).
- `Abby.Models.Common` (generated): the records and constants several groups use, among them `TAbbyBillingDocument` with its lines, totals and customer, the contact records, `TAbbyAddress`, `TAbbyBankInformation`, `TAbbyDiscount`, `TAbbyMention`, and the locale, currency, payment method, unit, VAT and sort constants.
- `Abby.Models.<Group>` and `Abby.Api.<Group>` (generated): one pair per group, 22 groups: `Company`, `Contacts`, `Organizations`, `Billings` (the routes every document type shares), `Invoices`, `Estimates`, `Advances`, `CreditNotes` (the API's assets), `Payments` (the API's accounting billing), `Customers`, `Catalog`, `Themes`, `ThemeAssets`, `EInvoicing`, `Opportunities`, `Tasks`, `Providers`, `PurchaseRegister`, `IncomeBook`, `AccountingAccounts`, `Transactions`, `Webhooks`.
- `Abby.Api` (generated): `TAbbyApi`, a `TAbbyClient` that owns one object per group and links the native transport.
- `Abby.Component` (hand-written): `TAbby`, the non-visual component. Published `BaseURL`, `TransportName`, `TimeoutMs`, `MaxRetries`, `OnGetApiKey` (asked at each request, on the sending thread), `OnLog`, `OnError` (an `EAbby` from `RunAsync`, on the main thread); public `Api` (built at first use, scrapped by any setting change), `Client`, `Transport` (overrides the registry, for tests), `RunAsync`. No secret is published. `Abby.Reg` registers it on the *Abby* palette page, for the design-time packages only.
- `Abby.Webhooks` (hand-written, above the models): `TAbbyWebhooks.ParseEvent`, `Verify`, `VerifyRequest`, `IsValid`, `Sign`, and `TAbbyWebhookEvent` with `ResourceId`, `Opportunity` and `Task`. The event constants are the generated `cAbbyWebhookEvent*`, plus `cAbbyWebhookEventTest`.

Tests: `Test.Abby.ApiCase` is the base of the resource tests (`TApiTestCase`: a `TAbbyApi` on the simulated transport, `CheckBody` compares JSON bodies ignoring member order) and holds the shared payloads (`cContactJson`, `InvoiceJson`). `Test.Abby.Payments` also holds `TestLifecycle`. `Test.Abby.Generated` is generated: one test per operation (see *Generator*). `Test.Abby.Webhooks` holds the base64 tests and the Standard Webhooks example vector; `Test.Abby.ThemeAssets` the two-step upload; `Test.Abby.Component` the component (key per request, settings, rebuild on change, transport by name, log, `RunAsync`).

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
  - Each read record keeps its source object in `Json`, so a field the record does not carry can still be read.
  - Every object field of a read record has a `Has<Name>` flag: the API sends null for objects the spec calls required (an organization's `deliveryAddress`).
- **Billing documents**: the generic routes answer with one of `ReadInvoiceDto`, `ReadEstimateDto`, `ReadAdvanceDto` or `ReadAssetDto`, without a discriminator. `TAbbyBillingDocument` merges the four and is told apart by `Type`; the typed routes of every document type return it too. Its `Parent` and `Advances` would hold the record itself, so they stay `IAbbyJson`, read with `TAbbyBillingDocument.FromJson` and `AbbyBillingDocumentArrayFromJson`.
- **Inputs** (`T…Input`), Pennylane's model: one record per resource when its create and update bodies share their fields (`Create<X>Dto` and `Update<X>Dto`), with one `To…Json` per body; a field is sent once its property is assigned; `Clear` sends null where a body accepts it, `Unset` sends nothing again; assigning a null `TAbbyDecimal` clears the field where a body accepts null, and raises elsewhere. `To…Json` raises `EAbby` before anything is sent for a required field left out, a field the body does not accept (the API rejects unknown properties), a null it does not accept, or too few items (`minItems` in the config). Arrays are copied on assignment.
- **Value records** (`TAbbyAddress`, `TAbbyDiscount`, `TAbbyPaymentInput`, `TAbbyMention`…): an object written inside a body, whose optional fields can all say "absent" by their own value (empty string, null decimal, 0 date, `Has<Name>` False, empty array). Plain fields, `Make`, `FromJson`, and `ToJson`, which writes an optional field only when it is not empty, a required empty one as null where it is nullable, and raises otherwise. A nested body object with an optional number or Boolean is an input record instead.
- **Single-field bodies** are flattened into an argument (`Billings.AddAttachment(AId, AFileId)`, `Payments.Reconcile(AId, APayments)`), unless the field accepts null; then the body is an input record with `Clear`.
- **Path parameters** go through `AbbyPathSegment`, which encodes them and raises `EAbby` on an empty one before anything is sent.
- **Lifecycle helpers**: `Billings.FinalizeChecked` reads the document and raises `EAbbyNotFinalizable` (with the unmet requirements) instead of sending the finalize; `Payments.MarkAsPaid` reads the invoice and reconciles one payment of `Total.RemainingAmountWithTax`. `TAbbyLineInput.Service` and `.Goods` take a VAT code: a line without a product needs one, unless it is a disbursement.
- **Downloads** (`Billings.Download`, `EInvoicing.DownloadPdf`, `DownloadXml`): `Accept` lists the file's type and `application/json`, so that an error still comes as JSON; the bytes go to the caller's stream from its position; the file name comes from `Content-Disposition` (`AbbyContentDispositionFileName`, which prefers `filename*`, unescapes quoted strings and drops any directory part).
- **Theme images** (`ThemeAssets.UploadFile(AFileName, ACategory, AStream)`): `Upload` declares the file (name, MIME type and extension from the file name: png, jpg or jpeg, else `EAbby` before anything is sent) and returns a signed S3 URL, valid 5 minutes; the bytes of the stream, from its position, then go there in a `PUT` with the image's `Content-Type`. The client sends no API key to that host, and resends the `PUT` from the start after a 5xx. A mock S3 URL (`isMockS3`, dev and preview environments) needs a multipart upload the SDK does not send: it raises, naming the asset. The asset's `Id` then goes into a theme (`Themes.UpdateLogo`...).
- **Webhooks** (`Abby.Webhooks`):
  - The body is `type` and `data`: the opportunity or the task for `.created` and `.updated`, the ID string for `.deleted`; the docs leave `invoice.paid` and `advance.paid` undescribed. `ResourceId` is `data.id` or the ID string.
  - `Verify` checks the Standard Webhooks scheme: headers `webhook-id`, `webhook-timestamp`, `webhook-signature` (space-separated `v1,<base64>` entries, any of which may match), HMAC-SHA-256 over `<id>.<timestamp>.<raw body>`, keyed by the secret after `whsec_` decoded from base64 or base64url, 300 s of tolerance, constant-time compare. **This is a guess from the secret's format**, not a documented scheme: a wrong guess refuses every delivery and cannot accept a forged one. Until a real delivery verifies, the unit header advises reading the resource again through the API before acting on it.
  - The secret never appears in a message. The raw body must be the bytes received, before any decoding.
- **Pagination**: `TAbbyPageQuery.Make(page, limit)`, `Next` returns a copy on the next page with the same parameters, and loops test `TAbbyPageInfo.HasNextPage`, since the docs leave `nextPage` unspecified on the last page. Arrays repeat their key (`AddValues`), and `SetRange` writes `range=<from>&range=<to>&rangeType=<field>`.
- **Query arguments**: an operation with `page` or `limit`, more than two query parameters, or an optional one that is not a string takes a `TAbbyPageQuery` (its doc lists the parameters); a required parameter other than `page` and `limit` becomes a typed argument that replaces any value in the query (`Billings.List(ATest, AQuery)`). The others become string arguments that default to '' and are sent when not empty (`Download(AId, AStream, ALocale)`).

## Generator

Regenerate after any change to the spec, `config.json` or the extras, then build and run both test suites and commit the generated units with the change:

```powershell
python -I Tools\Generator\generate.py
```

```powershell
python -I Tools\Generator\generate.py --check
```

- **`--check`** writes nothing; it exits 1 and names the units that differ from what would be generated, so a hand edit shows up. **`--out <folder>`** writes elsewhere, to look before replacing `Source/`.
- It writes `Source/Abby.Models.*.pas`, `Source/Abby.Api.*.pas`, `Source/Abby.Api.pas`, `Test/Test.Abby.Generated.pas` and the four package files of `Package/` (from the units of `Source/`: every unit but `Abby.Reg`, which only the design-time packages hold, and `Abby.Http.Indy`; each compiler's native transport in its own package), with LF line ends (CRLF for the Lazarus main units), and deletes the generated units it no longer produces (only files whose first line is its header).
- Files: `generate.py` (the entry point), `spec_reader.py` (the spec into records, enums and operations), `pascal_writer.py` (the units), `test_writer.py` (the tests), `packages.py` (the packages), `naming.py`, `config.json`, `extras/`.
- **`Tools/diff_spec.py [<new file or URL>]`** compares the snapshot with a fresh copy (default: the live spec) by operation and by schema; exit 1 when they differ. The snapshot followed the live spec twice: `1.130.0+b34f72a8b1f8` to `+eaa896cb6cee` on 26 November 2026 (new `minimum` and `maximum` on the `page` and `limit` of `GET /incomeBook/items`, no change to the generated code), then to `+877448cc8015` on 27 November 2026 (`MCP_PROMO` and `MCP_SETTINGS_BADGE` added to `DismissPreferencesDto`, hence two fields of `TAbbyDismissPreferences`).
- **What the reader does**: it walks the live operations (deprecated ones and the `skip` list left out: the legacy webhook and purchase register routes), unwraps single-`$ref` `allOf`, merges a `oneOf` whose members share one record name, and gives each schema a record:
  - Names: `Read<X>Dto` gives `<X>`; a `Create<X>Dto` and `Update<X>Dto` pair gives `<X>Input`; another body `<X>Input`; a written twin of a read schema (`LogoDto` beside `ReadLogoDto`) `<X>Input`. Two schemas that would get one name without the config saying so stop the generator.
  - Roles: `read`, `value`, `input` or `page` (an object with `docs` and `totalDocs`), as described under the rules above.
  - Numbers, since the spec types all of them `number`: Unix seconds for names ending in `At`, `Date` or starting with `date`, or a description that says timestamp; cents for a description that says cents, or a money name (`amount`, `price`, `…WithTax`, `remaining…`); `Int64` for counts and IDs; `TAbbyDecimal` otherwise. Strings with `format: date-time` are ISO 8601, date-like names without a format ISO or `YYYY-MM-DD` by their example.
  - Placement: a record or enum that one group reaches goes to its unit, else to `Common`; a record held by a record of another unit goes to `Common` too.
  - A record that would contain itself (a document's parent, a customer's parent) keeps that field as `IAbbyJson`.
- **`config.json`**:
  - `groups`: tag to group. `skip`: operationIds left out besides the deprecated ones.
  - `records`: schema to record name; several schemas given one name are merged (the four documents, the five mentions, the three totals).
  - `fields`: Pascal names, by JSON name, `Schema.json` or `Record.json` (`firstname` → `FirstName`, `tiersPrestation` → `ThirdPartyPayment`, the French `dateDebutEmploi` → `EmploymentStartDate`). `kinds`: forces a field's kind (`anytime`, `int64`, `decimal`, `json`…).
  - `enums`: constant prefix, value names (`asset` → `CreditNote`), value docs, `skip` (country codes, URSSAF codes, French activity and tax lists). Numeric enums get no constants.
  - `operations`: method `name`, `doc`, `custom` (left to the extras). `params`: argument names.
  - `make`: the parameters of `Make` (`"field?"` is an optional one with a default; `[]` a parameterless one; `false` none). Without it, `Make` takes the required fields in schema order.
  - `collections` (`UpdateLinesInput.lines` → `AddLine`), `fieldPrefixes` (`ContactInput` → `acf`), `minItems`, `homes` (force a record's group), `docs`, `unitDocs`, `groupDocs`, `bodyMethods`, `noFlatten`, `inputs`.
- **Extras** (`Tools/Generator/extras/<Name>.pas`): hand-written Pascal copied into the generated code, in sections `//#interface`, `//#implementation`, and for a unit `//#const`, `//#types`, `//#uses`, `//#implementation-uses`. A file named after a type (`TAbbyLineInput`, `TAbbyBillingsApi`) goes inside it; one named after a unit (`Abby.Api.Billings`) at unit level. They hold `Service` and `Goods`, `TAbbyDiscount.Percentage` and `FixedAmount`, `AbbyRequirementsText`, `AbbyPaymentsTotal`, `EAbbyNotFinalizable` with `FinalizeChecked`, `MarkAsPaid`, and `ThemeAssets.UploadFile`. An extras file that matches nothing stops the generator.
- **`Test.Abby.Generated`**: one test per operation. It plans a response built from the response record (the property examples where they fit the field's kind, typed placeholders elsewhere), calls the method with samples that fill every field each body accepts, and checks the method, the path, the required query arguments, that the body holds only declared members (or that there is none), and that the response was read.
- **Where the generated code differs from the phase 2 hand-written code**, and the tests changed with it:
  - Shared records moved to `Abby.Models.Common`: the billing document and its parts, the contact records.
  - `TAbbyContactListItem.TiersPrestationState` is `ThirdPartyPayment.State`, and `HasTiersPrestation` is `HasThirdPartyPayment`.
  - `TAbbyUpdateLinesInput` and `TAbbySendByEmailInput` are input records: `SetDiscount` is the `Discount` property, and an empty `Emails` is refused through `minItems`.
  - The records carry every field of their schemas, nested objects as records (emitter, legal mentions, display settings, reminder, payment request, frequency…), and every object field of a read record has a `Has` flag.
  - An empty path parameter raises on every route, with the message `The path parameter "<name>" is empty`.

## Portability

The rules are Pennylane's, checked again on 26 November 2026 with FPC 3.2.2 for Win64: every portable unit builds, the generated ones included, and the 330 tests that are not Delphi-only pass.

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
