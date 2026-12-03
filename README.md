# Abby SDK

A Delphi SDK for the [Abby Public API](https://docs.abby.fr) — the French invoicing
and accounting SaaS for freelancers and micro-enterprises. The SDK covers every live
operation of the published [specification](https://api.abby.fr/api-docs/public.json)
(147 operations in 22 groups), works in Delphi 13 and in FreePascal 3.2.2 (Lazarus),
and ships a non-visual `TAbby` component.

```pascal
var
  Api: TAbbyApi;
  Contact: TAbbyContact;
begin
  Api := TAbbyApi.Create('suk_...');   // or an IAbbyAuth asked at each request
  try
    Contact := Api.Contacts.Get('42');
    Writeln(Contact.FirstName);
  finally
    Api.Free;
  end;
end;
```

## Features

- **Every operation of the spec**, generated from it (`Abby.Api.<Group>` and
  `Abby.Models.<Group>`, 22 groups: contacts, organizations, billing documents,
  invoices, estimates, credit notes, payments, catalog, themes, e-invoicing,
  opportunities, tasks, purchase register, income book, webhooks…).
- **A pluggable HTTP transport**: the native Delphi client, an Indy client, the
  native FreePascal client, or a simulated transport for tests. Registering another
  one is a few lines.
- **The client pipeline of the API rules built in**: retry with backoff on 429 and
  5xx (`Retry-After` honored, PATCH never retried — the API has no idempotency
  keys), one refresh on 401, typed errors (`EAbbyApi` with the body's `code`,
  `message` and validation errors), page query helpers.
- **Lifecycle helpers**: `Billings.FinalizeChecked` refuses to send a finalize that
  cannot succeed, `Payments.MarkAsPaid` reconciles the remaining amount with tax.
- **The two-step theme image upload** (`ThemeAssets.UploadFile`), with signed S3
  URLs and no credentials sent to third-party hosts.
- **Webhook deliveries** (`Abby.Webhooks`): parsing and Standard Webhooks signature
  verification, constant-time, with 300 s of tolerance.
- **`TAbby`**, a non-visual component for the IDE palette: published settings,
  API key asked per request through an event (nothing holds the secret), logging,
  and asynchronous calls with completion on the main thread.
- **Discretion by design**: no secret in an exception message or a log line; the
  API key goes to the API host only.

## Installation

The packages target Delphi 13 (Studio 37.0) on Win32 and Win64; the runtime units
also build with FreePascal 3.2.2.

### GetIt Package Manager (local package)

In the RAD Studio IDE: **Tools > GetIt Package Manager > … > Load Local Package**,
then pick `Abby-Delphi13.json` from a `Build-GetItPackage.ps1` output. The package
compiles both Delphi packages, installs the design-time one in the IDE, and adds
the library, debug DCU and browsing paths.

### DPM (Delphi Package Manager)

```text
dpm sources add -name=hvsoft -source=<folder holding the .dpkg files>
dpm install hvsoft.Abby -compiler=delphi13.0
```

### TMS Smart Setup

Add the private registry, then install:

```text
tms server-add hvsoft zipfile <url of hvsoft-registry.zip>
tms install hvsoft.abby
```

### Manually

Build `Package/<nnn>/AbbyRT.dpk` and `AbbyDT.dpk` (in that order, or let the IDE do
it), then install `AbbyDT<nnn>.bpl` in the IDE and add `Source` to the library path,
where `<nnn>` matches your Delphi release (`270` = 10.4, `280` = 11, `290` = 12,
`370` = 13). Under Lazarus, install `Package/Lazarus/abby_dt.lpk`. See `CLAUDE.md`
for the exact command lines.

## Usage

`Doc/Usage.md` is the full guide: the client, the page query, the input records,
the document lifecycle, downloads, theme assets, webhooks, the `TAbby` component
(including asynchronous calls with `RunAsync`), and the FreePascal specifics.

```pascal
procedure TForm1.FormCreate(Sender: TObject);
begin
  Abby1.OnGetApiKey := GiveKey;   // asked at each request, kept nowhere
end;

procedure TForm1.GiveKey(Sender: TObject; var AApiKey: string);
begin
  AApiKey := MyVault.Read('abby');
end;

procedure TForm1.ListContacts(Sender: TObject);
var
  Page: TAbbyContactPage;
begin
  Page := Abby1.Api.Contacts.List(TAbbyPageQuery.Make(1, 50));
  // ...
end;
```

## Tests

`Test/` holds 338 tests (DUnit under Delphi, 330 of them also under fpcunit): the
transport contract against a local server, every generated operation against the
simulated transport, the invoice lifecycle, the webhook vectors, and the component.
Nothing reaches the network unless `--live` or `--live-write` is given; the live
tests read every group with a real key and run a whole invoice lifecycle on a
company in test mode.

## Documentation

- `Doc/Usage.md` — the user guide.
- `Doc/SdkProposal.md` — the analysis, the design, the phases and the decisions.
- `CLAUDE.md` — the architecture and the working conventions.
- [Abby's API documentation](https://docs.abby.fr) (in French).

## License

[MIT](LICENSE) — Copyright (c) 2026 hvsoft.
