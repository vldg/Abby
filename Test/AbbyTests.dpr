program AbbyTests;

{
  DUnit test suite of the Abby SDK.
  ---------------------------------
  Two configurations:
    - Debug   : graphical runner (GUITestRunner), handy from the IDE (F9).
    - Release : console runner, exit code = errors + failures, for the
                command line. See Test.Abby.Runner for --suite.

  The switch is the CONSOLE_TESTRUNNER define, set by the Release
  configuration of the .dproj.

  No test reaches the network: the transport contract runs against a local
  server on 127.0.0.1, everything else against the simulated transport.
}

{$IFDEF CONSOLE_TESTRUNNER}
{$APPTYPE CONSOLE}
{$ENDIF}

uses
  System.SysUtils,
  TestFramework,
{$IFDEF CONSOLE_TESTRUNNER}
  Test.Abby.Runner in 'Test.Abby.Runner.pas',
{$ELSE}
  Vcl.Forms,
  GUITestRunner,
{$ENDIF}
  Test.Abby.Support in 'Test.Abby.Support.pas',
  Test.Abby.Types in 'Test.Abby.Types.pas',
  Test.Abby.Json in 'Test.Abby.Json.pas',
  Test.Abby.Query in 'Test.Abby.Query.pas',
  Test.Abby.Http in 'Test.Abby.Http.pas',
  Test.Abby.Transport in 'Test.Abby.Transport.pas',
  Test.Abby.Hash in 'Test.Abby.Hash.pas',
  Test.Abby.Async in 'Test.Abby.Async.pas',
  Test.Abby.Client in 'Test.Abby.Client.pas',
  Test.Abby.Models in 'Test.Abby.Models.pas',
  Test.Abby.Company in 'Test.Abby.Company.pas',
  Test.Abby.ApiCase in 'Test.Abby.ApiCase.pas',
  Test.Abby.Contacts in 'Test.Abby.Contacts.pas',
  Test.Abby.Organizations in 'Test.Abby.Organizations.pas',
  Test.Abby.Billings in 'Test.Abby.Billings.pas',
  Test.Abby.Invoices in 'Test.Abby.Invoices.pas',
  Test.Abby.Payments in 'Test.Abby.Payments.pas',
  Test.Abby.Generated in 'Test.Abby.Generated.pas',
  Test.Abby.Webhooks in 'Test.Abby.Webhooks.pas',
  Test.Abby.ThemeAssets in 'Test.Abby.ThemeAssets.pas',
  Test.Abby.Component in 'Test.Abby.Component.pas',
  Test.Abby.Live in 'Test.Abby.Live.pas';

begin
  {$WARN SYMBOL_PLATFORM OFF}
  ReportMemoryLeaksOnShutdown := DebugHook <> 0;
  {$WARN SYMBOL_PLATFORM DEFAULT}

{$IFDEF CONSOLE_TESTRUNNER}
  RunConsoleTests;
{$ELSE}
  Application.Initialize;
  GUITestRunner.RunRegisteredTests;
{$ENDIF}
end.
