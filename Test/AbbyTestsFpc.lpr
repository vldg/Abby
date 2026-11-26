program AbbyTestsFpc;

{
  fpcunit test suite of the Abby SDK, for FreePascal.
  ---------------------------------------------------
  The same test units as AbbyTests.dpr, minus the Delphi-only one:
  Test.Abby.Runner (DUnit's). Test.Abby.Transport now runs here
  too, with fphttpserver's server and the FPC transport.

  Console runner of fpcunit: --all runs everything (the default here),
  --suite=<name> one test or one class, --list the registered tests,
  --format=plain|xml|latex. The exit code is 0 when everything passes,
  bit 0 set for failures, bit 1 for errors.
}

{$I Abby.inc}

uses
  SysUtils, Classes, consoletestrunner,
  Test.Abby.Support,
  Test.Abby.Types,
  Test.Abby.Json,
  Test.Abby.Query,
  Test.Abby.Http,
  Test.Abby.Transport,
  Test.Abby.Hash,
  Test.Abby.Async,
  Test.Abby.Client,
  Test.Abby.Models,
  Test.Abby.Company,
  Test.Abby.ApiCase,
  Test.Abby.Contacts,
  Test.Abby.Organizations,
  Test.Abby.Billings,
  Test.Abby.Invoices,
  Test.Abby.Payments,
  Test.Abby.Generated,
  Test.Abby.Webhooks,
  Test.Abby.ThemeAssets,
  Test.Abby.Component;

var
  LRunner: TTestRunner;
begin
  // Under FreePascal the SDK's strings are UTF-8 AnsiStrings, as in Lazarus,
  // whose LazUTF8 unit makes UTF-8 the default code page. A plain FPC
  // program keeps the ANSI code page (1252 here), where a character outside
  // it, such as an emoji, is lost when UTF-8 becomes a string.
  SetMultiByteConversionCodePage(CP_UTF8);
  DefaultFormat := fPlain;
  DefaultRunAllTests := True;
  LRunner := TTestRunner.Create(nil);
  try
    LRunner.Initialize;
    LRunner.Title := 'AbbyTestsFpc';
    LRunner.Run;
  finally
    LRunner.Free;
  end;
end.
