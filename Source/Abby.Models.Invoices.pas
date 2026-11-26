unit Abby.Models.Invoices;

{
  Models of the Invoices group.
  -----------------------------
  The invoice routes answer with ReadInvoiceDto, read as the
  TAbbyBillingDocument of Abby.Models.Billings. This unit holds what only
  invoices take: the body of
  PATCH /v2/billing/invoice/<id>/general-informations
  (UpdateInvoiceGeneralInformationsDto), its mentions and its reminder.

  The input conventions are those of Abby.Models.Contacts.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Json, Abby.Models.Base;

const
  // TAbbyInvoiceGeneralInformationInput.VatMention (VatMention)
  cAbbyVatMentionNotSubject = 'not_subject';
  cAbbyVatMentionSecondHandGood = 'second_hand_good';
  cAbbyVatMentionArtObject = 'art_object';
  cAbbyVatMentionCollectionAntique = 'collection_antique';
  cAbbyVatMentionTravelAgency = 'travel_agency';
  cAbbyVatMentionNotApplicable = 'vat_not_applicable';
  cAbbyVatMentionNotApplicable2 = 'vat_not_applicable_2';
  cAbbyVatMentionExemption = 'vat_exemption';
  cAbbyVatMentionExemptionEuSale = 'vat_exemption_eu_sale';
  cAbbyVatMentionExemptionEuService = 'vat_exemption_eu_service';
  cAbbyVatMentionConstruction = 'vat_construction';
  cAbbyVatMentionPsychologist = 'vat_psychologist';
  cAbbyVatMentionPsychologist2 = 'vat_psychologist_2';
  cAbbyVatMentionReverseCharge = 'vat_reverse_charge';
  cAbbyVatMentionReverseCharge2 = 'vat_reverse_charge_2';
  cAbbyVatMentionReverseCharge3 = 'vat_reverse_charge_3';
  cAbbyVatMentionReverseCharge4 = 'vat_reverse_charge_4';
  cAbbyVatMentionReducedRate = 'vat_reduced_rate';
  cAbbyVatMentionReducedRate2 = 'vat_reduced_rate_2';
  cAbbyVatMentionArticle261C = 'vat_article_261c_cgi';
  cAbbyVatMentionExemption294 = 'vat_exemption_294_cgi';

  // LatePenalty: the rate of the late-payment penalty
  cAbbyLatePenaltyThreeTimesLegalRate = 'three_time_legal_rate';
  cAbbyLatePenaltyEcbRatePlusTenPoints = 'bce_director_rate_plus_ten_points';
  cAbbyLatePenaltyOther = 'other';

  // LumpSumCompensation: the fixed recovery fee owed by a late professional payer
  cAbbyLumpSumFortyEuros = 'forty_euros';
  cAbbyLumpSumOther = 'other';

  // DiscountAdvancePayment: the discount for early payment
  cAbbyEarlyPaymentDiscountNone = 'none';
  cAbbyEarlyPaymentDiscountOther = 'other';

  // TAbbyReminderSettings.Frequency (ReminderFrequency)
  cAbbyReminderOnDueDate = 'on_due_date';
  cAbbyReminderEveryWeek = 'every_week';

type
  /// <summary>
  ///   A legal mention chosen from a list, with a free text when Value is
  ///   "other" (BillingLatePenaltyDto, BillingLumpSumCompensationDto,
  ///   BillingDiscountAdvancePaymentDto).
  /// </summary>
  TAbbyMention = record
    Value: string;
    /// <summary>The text printed when Value is "other".</summary>
    OtherValue: string;
    class function Make(const AValue: string; const AOtherValue: string = ''): TAbbyMention; static;
    function ToJson: IAbbyJson;
  end;

  /// <summary>The automatic payment reminders of an invoice (BillingReminderDto).</summary>
  TAbbyReminderSettings = record
    Active: Boolean;
    /// <summary>One of cAbbyReminder*.</summary>
    Frequency: string;
    NumberOfRemindersToSend: Integer;
    /// <summary>Sends the sender a copy of each reminder.</summary>
    InCopy: Boolean;
    /// <summary>Optional: written only when not empty.</summary>
    Recipients: TAbbyStringArray;
    class function Make(AActive: Boolean; const AFrequency: string;
      ANumberOfReminders: Integer; AInCopy: Boolean): TAbbyReminderSettings; static;
    function ToJson: IAbbyJson;
  end;

  TAbbyGeneralInformationField = (agiHeaderNote, agiFooterNote, agiTermsOfSale,
    agiMediatorMention, agiPaymentMethods, agiOtherPaymentMethod, agiVatMention,
    agiLatePenalty, agiLumpSumCompensation, agiEarlyPaymentDiscount,
    agiIsOnlinePaymentActivated, agiReminder);
  TAbbyGeneralInformationFields = set of TAbbyGeneralInformationField;

  /// <summary>
  ///   The body of PATCH /v2/billing/invoice/<id>/general-informations
  ///   (UpdateInvoiceGeneralInformationsDto). Every field is optional;
  ///   LatePenalty, LumpSumCompensation and EarlyPaymentDiscount accept null.
  /// </summary>
  TAbbyInvoiceGeneralInformationInput = record
  private
    FAssigned: TAbbyGeneralInformationFields;
    FNulls: TAbbyGeneralInformationFields;
    FHeaderNote: string;
    FFooterNote: string;
    FTermsOfSale: string;
    FMediatorMention: string;
    FPaymentMethods: TAbbyStringArray;
    FOtherPaymentMethod: string;
    FVatMention: string;
    FLatePenalty: TAbbyMention;
    FLumpSumCompensation: TAbbyMention;
    FEarlyPaymentDiscount: TAbbyMention;
    FIsOnlinePaymentActivated: Boolean;
    FReminder: TAbbyReminderSettings;
    procedure Assign(AField: TAbbyGeneralInformationField);
    procedure SetHeaderNote(const AValue: string);
    procedure SetFooterNote(const AValue: string);
    procedure SetTermsOfSale(const AValue: string);
    procedure SetMediatorMention(const AValue: string);
    procedure SetPaymentMethods(const AValue: TAbbyStringArray);
    procedure SetOtherPaymentMethod(const AValue: string);
    procedure SetVatMention(const AValue: string);
    procedure SetLatePenalty(const AValue: TAbbyMention);
    procedure SetLumpSumCompensation(const AValue: TAbbyMention);
    procedure SetEarlyPaymentDiscount(const AValue: TAbbyMention);
    procedure SetIsOnlinePaymentActivated(AValue: Boolean);
    procedure SetReminder(const AValue: TAbbyReminderSettings);
  public
    class function Empty: TAbbyInvoiceGeneralInformationInput; static;
    /// <exception cref="EAbby">The field does not accept null.</exception>
    procedure Clear(AField: TAbbyGeneralInformationField);
    procedure Unset(AField: TAbbyGeneralInformationField);
    function AssignedFields: TAbbyGeneralInformationFields;
    function IsNull(AField: TAbbyGeneralInformationField): Boolean;
    function ToJson: IAbbyJson;
    /// <summary>A note printed above the lines.</summary>
    property HeaderNote: string read FHeaderNote write SetHeaderNote;
    /// <summary>A note printed below the lines.</summary>
    property FooterNote: string read FFooterNote write SetFooterNote;
    /// <summary>The general terms and conditions of sale.</summary>
    property TermsOfSale: string read FTermsOfSale write SetTermsOfSale;
    /// <summary>The consumer mediator mention, which French law asks of sellers to consumers.</summary>
    property MediatorMention: string read FMediatorMention write SetMediatorMention;
    /// <summary>cAbbyPaymentMethod* values.</summary>
    property PaymentMethods: TAbbyStringArray read FPaymentMethods write SetPaymentMethods;
    property OtherPaymentMethod: string read FOtherPaymentMethod write SetOtherPaymentMethod;
    /// <summary>One of cAbbyVatMention*.</summary>
    property VatMention: string read FVatMention write SetVatMention;
    /// <summary>A cAbbyLatePenalty* value.</summary>
    property LatePenalty: TAbbyMention read FLatePenalty write SetLatePenalty;
    /// <summary>A cAbbyLumpSum* value.</summary>
    property LumpSumCompensation: TAbbyMention read FLumpSumCompensation write SetLumpSumCompensation;
    /// <summary>A cAbbyEarlyPaymentDiscount* value (discountAdvancePayment).</summary>
    property EarlyPaymentDiscount: TAbbyMention read FEarlyPaymentDiscount write SetEarlyPaymentDiscount;
    property IsOnlinePaymentActivated: Boolean read FIsOnlinePaymentActivated write SetIsOnlinePaymentActivated;
    property Reminder: TAbbyReminderSettings read FReminder write SetReminder;
  end;

implementation

const
  cGeneralInformationNames: array[TAbbyGeneralInformationField] of string = ('headerNote',
    'footerNote', 'generalTermsAndConditionsOfSale', 'mentionMediator', 'paymentMethods',
    'otherPaymentMethod', 'vatMention', 'latePenalty', 'lumpSumCompensation',
    'discountAdvancePayment', 'isOnlinePaymentActivated', 'reminder');
  cGeneralInformationNullable = [agiLatePenalty, agiLumpSumCompensation, agiEarlyPaymentDiscount];

{ TAbbyMention }

class function TAbbyMention.Make(const AValue, AOtherValue: string): TAbbyMention;
begin
  Result.Value := AValue;
  Result.OtherValue := AOtherValue;
end;

function TAbbyMention.ToJson: IAbbyJson;
begin
  Result := TAbbyJson.NewObject.PutString('value', Value);
  if OtherValue <> '' then
    Result.PutString('otherValue', OtherValue);
end;

{ TAbbyReminderSettings }

class function TAbbyReminderSettings.Make(AActive: Boolean; const AFrequency: string;
  ANumberOfReminders: Integer; AInCopy: Boolean): TAbbyReminderSettings;
begin
  Result := Default(TAbbyReminderSettings);
  Result.Active := AActive;
  Result.Frequency := AFrequency;
  Result.NumberOfRemindersToSend := ANumberOfReminders;
  Result.InCopy := AInCopy;
end;

function TAbbyReminderSettings.ToJson: IAbbyJson;
begin
  Result := TAbbyJson.NewObject
    .PutBoolean('active', Active)
    .PutString('frequency', Frequency)
    .PutInt64('numberOfRemindersToSend', NumberOfRemindersToSend)
    .PutBoolean('inCopy', InCopy);
  if Length(Recipients) > 0 then
    Result.Put('recipients', AbbyJsonStringsValue(Recipients));
end;

{ TAbbyInvoiceGeneralInformationInput }

class function TAbbyInvoiceGeneralInformationInput.Empty: TAbbyInvoiceGeneralInformationInput;
begin
  Result := Default(TAbbyInvoiceGeneralInformationInput);
end;

procedure TAbbyInvoiceGeneralInformationInput.Assign(AField: TAbbyGeneralInformationField);
begin
  Include(FAssigned, AField);
  Exclude(FNulls, AField);
end;

procedure TAbbyInvoiceGeneralInformationInput.Clear(AField: TAbbyGeneralInformationField);
begin
  if not (AField in cGeneralInformationNullable) then
    raise EAbby.CreateFmt('Invoice field "%s" cannot be null', [cGeneralInformationNames[AField]]);
  Include(FAssigned, AField);
  Include(FNulls, AField);
end;

procedure TAbbyInvoiceGeneralInformationInput.Unset(AField: TAbbyGeneralInformationField);
begin
  Exclude(FAssigned, AField);
  Exclude(FNulls, AField);
end;

function TAbbyInvoiceGeneralInformationInput.AssignedFields: TAbbyGeneralInformationFields;
begin
  Result := FAssigned;
end;

function TAbbyInvoiceGeneralInformationInput.IsNull(AField: TAbbyGeneralInformationField): Boolean;
begin
  Result := AField in FNulls;
end;

function TAbbyInvoiceGeneralInformationInput.ToJson: IAbbyJson;
var
  LField: TAbbyGeneralInformationField;
begin
  Result := TAbbyJson.NewObject;
  for LField := Low(TAbbyGeneralInformationField) to High(TAbbyGeneralInformationField) do
  begin
    if not (LField in FAssigned) then
      Continue;
    if LField in FNulls then
    begin
      Result.PutNull(cGeneralInformationNames[LField]);
      Continue;
    end;
    case LField of
      agiHeaderNote: Result.PutString('headerNote', FHeaderNote);
      agiFooterNote: Result.PutString('footerNote', FFooterNote);
      agiTermsOfSale: Result.PutString('generalTermsAndConditionsOfSale', FTermsOfSale);
      agiMediatorMention: Result.PutString('mentionMediator', FMediatorMention);
      agiPaymentMethods: Result.Put('paymentMethods', AbbyJsonStringsValue(FPaymentMethods));
      agiOtherPaymentMethod: Result.PutString('otherPaymentMethod', FOtherPaymentMethod);
      agiVatMention: Result.PutString('vatMention', FVatMention);
      agiLatePenalty: Result.Put('latePenalty', FLatePenalty.ToJson);
      agiLumpSumCompensation: Result.Put('lumpSumCompensation', FLumpSumCompensation.ToJson);
      agiEarlyPaymentDiscount: Result.Put('discountAdvancePayment', FEarlyPaymentDiscount.ToJson);
      agiIsOnlinePaymentActivated: Result.PutBoolean('isOnlinePaymentActivated', FIsOnlinePaymentActivated);
      agiReminder: Result.Put('reminder', FReminder.ToJson);
    end;
  end;
end;

procedure TAbbyInvoiceGeneralInformationInput.SetHeaderNote(const AValue: string);
begin
  FHeaderNote := AValue;
  Assign(agiHeaderNote);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetFooterNote(const AValue: string);
begin
  FFooterNote := AValue;
  Assign(agiFooterNote);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetTermsOfSale(const AValue: string);
begin
  FTermsOfSale := AValue;
  Assign(agiTermsOfSale);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetMediatorMention(const AValue: string);
begin
  FMediatorMention := AValue;
  Assign(agiMediatorMention);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetPaymentMethods(const AValue: TAbbyStringArray);
begin
  FPaymentMethods := Copy(AValue);
  Assign(agiPaymentMethods);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetOtherPaymentMethod(const AValue: string);
begin
  FOtherPaymentMethod := AValue;
  Assign(agiOtherPaymentMethod);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetVatMention(const AValue: string);
begin
  FVatMention := AValue;
  Assign(agiVatMention);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetLatePenalty(const AValue: TAbbyMention);
begin
  FLatePenalty := AValue;
  Assign(agiLatePenalty);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetLumpSumCompensation(const AValue: TAbbyMention);
begin
  FLumpSumCompensation := AValue;
  Assign(agiLumpSumCompensation);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetEarlyPaymentDiscount(const AValue: TAbbyMention);
begin
  FEarlyPaymentDiscount := AValue;
  Assign(agiEarlyPaymentDiscount);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetIsOnlinePaymentActivated(AValue: Boolean);
begin
  FIsOnlinePaymentActivated := AValue;
  Assign(agiIsOnlinePaymentActivated);
end;

procedure TAbbyInvoiceGeneralInformationInput.SetReminder(const AValue: TAbbyReminderSettings);
begin
  FReminder := AValue;
  FReminder.Recipients := Copy(AValue.Recipients);
  Assign(agiReminder);
end;

end.
