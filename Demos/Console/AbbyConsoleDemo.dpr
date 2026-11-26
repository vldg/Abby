// Console demo of the Abby SDK.
// -----------------------------
// One source for both compilers: Delphi links Abby.Http.Delphi, FPC
// Abby.Http.Fpc. It reads the API key from the environment, never from the
// source:
//   set ABBY_API_KEY=suk_...
// then reads the company of the key (GET /v2/company/me) and the first page
// of contacts. It changes nothing. Without a key it prints its usage and
// exits with 2. The VCL and Lazarus demos show the asynchronous calls.

program AbbyConsoleDemo;

{$APPTYPE CONSOLE}

{$I Abby.inc}

uses
  SysUtils, Classes,
  Abby.Types, Abby.Query, Abby.Client, Abby.Api, Abby.Component, Abby.Models.Common,
  Abby.Models.Company, Abby.Models.Contacts;

type
  TDemoHooks = class
    procedure GiveKey(Sender: TObject; var AApiKey: string);
    procedure LogLine(Sender: TObject; const ALine: string);
  end;

procedure TDemoHooks.GiveKey(Sender: TObject; var AApiKey: string);
begin
  AApiKey := GetEnvironmentVariable('ABBY_API_KEY');
end;

procedure TDemoHooks.LogLine(Sender: TObject; const ALine: string);
begin
  WriteLn('[log] ', ALine);
end;

var
  LAbby: TAbby;
  LHooks: TDemoHooks;
  LMe: TAbbyMe;
  LPage: TAbbyContactPage;
  I: Integer;
begin
  {$IFDEF FPC}
  // The SDK's strings are UTF-8 under FPC (see CLAUDE.md, Portability).
  SetMultiByteConversionCodePage(CP_UTF8);
  {$ENDIF}
  if GetEnvironmentVariable('ABBY_API_KEY') = '' then
  begin
    WriteLn('Usage: set ABBY_API_KEY to an Abby API key (Settings, Integrations), then run');
    WriteLn('       AbbyConsoleDemo. It only reads: the company of the key and some contacts.');
    ExitCode := 2;
    Exit;
  end;
  LHooks := TDemoHooks.Create;
  LAbby := TAbby.Create(nil);
  try
    try
      LAbby.OnGetApiKey := LHooks.GiveKey;
      LAbby.OnLog := LHooks.LogLine;

      // 1. Whose key is it?
      LMe := LAbby.Api.Company.GetMe;
      if LMe.HasCompany then
      begin
        WriteLn('Company: ', LMe.Company.CommercialName);
        if LMe.Company.IsInTestMode then
          WriteLn('The company is in test mode: its documents are marked test.')
        else
          WriteLn('The company is NOT in test mode: finalized documents are real ones.');
      end;
      if LMe.HasUser then
        WriteLn('Key made by: ', LMe.User.FullName);

      // 2. The first page of contacts.
      LPage := LAbby.Api.Contacts.List(TAbbyPageQuery.First(5));
      WriteLn('Contacts: ', LPage.TotalDocs, ' in all; the first ', Length(LPage.Items), ':');
      for I := 0 to High(LPage.Items) do
        WriteLn('  ', LPage.Items[I].Id, '  ', LPage.Items[I].FullName);
      if LPage.HasNextPage then
        WriteLn('  ... and more on page ', LPage.Page + 1);
      WriteLn('Done.');
    except
      on E: EAbbyApi do
      begin
        WriteLn('Abby error ', E.Status, ': ', E.Message);
        ExitCode := 1;
      end;
      on E: Exception do
      begin
        WriteLn('Error: ', E.ClassName, ': ', E.Message);
        ExitCode := 1;
      end;
    end;
  finally
    LAbby.Free;
    LHooks.Free;
  end;
end.
