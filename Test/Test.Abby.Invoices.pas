unit Test.Abby.Invoices;

{
  The Invoices group: the empty draft and the general information body.
}

{$I Abby.inc}

interface

uses
  SysUtils,
  {$IFDEF FPC}
  fpcunit, testregistry,
  {$ELSE}
  TestFramework,
  {$ENDIF}
  Abby.Types, Abby.Json, Abby.Models.Common, Abby.Models.Billings, Abby.Models.Invoices,
  Test.Abby.ApiCase;

type
  TestInvoices = class(TApiTestCase)
  published
    procedure TestAddDraft;
    procedure TestGet;
    procedure TestGeneralInformation;
    procedure TestGeneralInformationNulls;
    procedure TestEmptyIdRefused;
  end;

implementation

uses
  Test.Abby.Support;

procedure TestInvoices.TestAddDraft;
var
  LDraft: TAbbyBillingDocument;
begin
  FSimulated.Plan('POST', Url('/v2/billing/invoice/ct-1'), 201, InvoiceJson(cAbbyBillingStateDraft, False));
  LDraft := FApi.Invoices.Add('ct-1');
  CheckEquals('inv-1', LDraft.Id);
  CheckEquals(cAbbyBillingStateDraft, LDraft.State);
  CheckEquals('POST', Request(0).Method);
  CheckNoBody(0);
end;

procedure TestInvoices.TestGet;
begin
  FSimulated.Plan('GET', Url('/v2/billing/invoice/inv-1'), 200,
    InvoiceJson(cAbbyBillingStatePaid, False, 0, 'F-2026-001'));
  CheckEquals(Int64(0), FApi.Invoices.Get('inv-1').Total.RemainingAmountWithTax);
end;

procedure TestInvoices.TestGeneralInformation;
var
  LInput: TAbbyInvoiceGeneralInformationInput;
  LReminder: TAbbyReminderSettings;
begin
  FSimulated.Plan('PATCH', Url('/v2/billing/invoice/inv-1/general-informations'), 200,
    InvoiceJson(cAbbyBillingStateDraft, True));
  LInput := TAbbyInvoiceGeneralInformationInput.Empty;
  CheckEquals('{}', LInput.ToJson.ToJson, 'Nothing assigned, nothing sent');
  LInput.FooterNote := 'Payment by transfer within 30 days.';
  LInput.PaymentMethods := StringsOf([cAbbyPaymentMethodTransfer]);
  LInput.VatMention := cAbbyVatMentionNotApplicable;
  LInput.LatePenalty := TAbbyMention.Make(cAbbyLatePenaltyThreeTimesLegalRate);
  LInput.LumpSumCompensation := TAbbyMention.Make(cAbbyLumpSumOther, 'A fee of 40 EUR');
  LReminder := TAbbyReminderSettings.Make(True, cAbbyReminderEveryWeek, 3, False);
  LReminder.Recipients := StringsOf(['accounts@example.test']);
  LInput.Reminder := LReminder;
  LInput.IsOnlinePaymentActivated := False;
  FApi.Invoices.UpdateGeneralInformation('inv-1', LInput);
  CheckBody(0, '{"footerNote":"Payment by transfer within 30 days.","paymentMethods":["transfer"],'
    + '"vatMention":"vat_not_applicable","latePenalty":{"value":"three_time_legal_rate"},'
    + '"lumpSumCompensation":{"value":"other","otherValue":"A fee of 40 EUR"},'
    + '"isOnlinePaymentActivated":false,"reminder":{"active":true,"frequency":"every_week",'
    + '"numberOfRemindersToSend":3,"inCopy":false,"recipients":["accounts@example.test"]}}');
end;

procedure TestInvoices.TestGeneralInformationNulls;
var
  LInput: TAbbyInvoiceGeneralInformationInput;
begin
  LInput := TAbbyInvoiceGeneralInformationInput.Empty;
  LInput.LatePenalty := TAbbyMention.Make(cAbbyLatePenaltyOther, 'x');
  LInput.Clear(agiLatePenalty);
  LInput.Clear(agiEarlyPaymentDiscount);
  CheckEquals(CanonicalJson('{"latePenalty":null,"discountAdvancePayment":null}'),
    CanonicalJson(LInput.ToJson.ToJson));
  try
    LInput.Clear(agiHeaderNote);
    Fail('headerNote does not accept null');
  except
    on E: EAbby do
      CheckTrue(TextContains(E.Message, 'headerNote'), E.Message);
  end;
end;

procedure TestInvoices.TestEmptyIdRefused;
begin
  try
    FApi.Invoices.Add('');
    Fail('A draft needs a customer');
  except
    on EAbby do
      ;
  end;
  CheckEquals(0, RequestCount);
end;

initialization
  RegisterAbbyTest('Resources', TestInvoices);

end.
