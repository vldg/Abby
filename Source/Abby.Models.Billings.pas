unit Abby.Models.Billings;

{
  Models of the Billings group: the billing documents of every type.
  -------------------------------------------------------------------
  Invoices, estimates, advances, credit notes and purchase orders share the
  generic routes /v2/billing/<id>/... The API answers them with one of four
  schemas (ReadInvoiceDto, ReadEstimateDto, ReadAdvanceDto, ReadAssetDto)
  and no discriminator but their "type" field. TAbbyBillingDocument merges
  the four: a field that a type does not have reads as empty, 0 or False.

    GET /v2/billings                  TAbbyBillingPage (ReadBillingCollectionDto)
    GET /v2/billing/<id>              TAbbyBillingDocument
    PATCH /v2/billing/<id>/lines      TAbbyUpdateLinesInput (UpdateBillingLinesDto)
    POST /v2/billing/<id>/send-by-email   TAbbySendByEmailInput (SendBillingByEmailDto)

  Amounts are integer cents (TAbbyCents): 1999 is 19.99 in the document's
  currency. A fraction where cents are expected raises EAbbyJson rather
  than being truncated. Billing dates are Unix seconds, read as UTC.

  Not carried by the records, but kept in their Json: the emitter, the
  legal mentions, the display settings, the reminder, the late penalty, the
  recurrence, the parent document, the attachments, the payment request
  and the electronic signature. The generator will map them.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Json, Abby.Models.Base;

const
  // TAbbyBillingDocument.Type (BillingType)
  cAbbyBillingTypeInvoice = 'invoice';
  cAbbyBillingTypeEstimate = 'estimate';
  cAbbyBillingTypeAdvance = 'advance';
  /// <summary>A credit note; the API calls it an asset.</summary>
  cAbbyBillingTypeCreditNote = 'asset';
  cAbbyBillingTypePurchaseOrder = 'purchase_order';

  // TAbbyBillingDocument.State (BillingState)
  cAbbyBillingStateDraft = 'draft';
  cAbbyBillingStateFinalized = 'finalized';
  cAbbyBillingStateSigned = 'signed';
  cAbbyBillingStateRefused = 'refused';
  cAbbyBillingStatePaid = 'paid';

  // TAbbyBillingDocument.PaymentDelay (PaymentDelay)
  cAbbyPaymentDelayAtReception = 'at_reception';
  cAbbyPaymentDelayEndOfMonth = 'end_of_month';
  cAbbyPaymentDelaySevenDays = 'seven_days';
  cAbbyPaymentDelayTenDays = 'ten_days';
  cAbbyPaymentDelayFifteenDays = 'fifteen_days';
  cAbbyPaymentDelayThirtyDays = 'thirty_days';
  cAbbyPaymentDelayThirtyDaysEndOfMonth = 'thirty_days_end_of_month';
  cAbbyPaymentDelayFortyFiveDays = 'forty_five_days';
  cAbbyPaymentDelayFortyFiveDaysEndOfMonth = 'forty_five_days_end_of_month';
  cAbbyPaymentDelaySixtyDays = 'sixty_days';
  cAbbyPaymentDelaySixtyDaysEndOfMonth = 'sixty_days_end_of_month';
  cAbbyPaymentDelayNinetyDays = 'ninety_days';
  cAbbyPaymentDelayNinetyDaysEndOfMonth = 'ninety_days_end_of_month';
  cAbbyPaymentDelayOneHundredTwentyDays = 'one_hundred_and_twenty_days';
  cAbbyPaymentDelayOther = 'other';

  // Unit of a line's quantity (ProductUnit)
  cAbbyUnitUnit = 'unit';
  cAbbyUnitGram = 'gram';
  cAbbyUnitHour = 'hour';
  cAbbyUnitDay = 'day';
  cAbbyUnitWeek = 'week';
  cAbbyUnitFixedRate = 'fixed_rate';
  cAbbyUnitYear = 'year';
  cAbbyUnitCharacter = 'character';
  cAbbyUnitLine = 'line';
  cAbbyUnitLicense = 'license';
  cAbbyUnitArticle = 'article';
  cAbbyUnitMonth = 'month';
  cAbbyUnitKilogram = 'kilogram';
  cAbbyUnitKilometer = 'kilometer';
  cAbbyUnitLiter = 'liter';
  cAbbyUnitBatch = 'batch';
  cAbbyUnitMeter = 'meter';
  cAbbyUnitSquareMeter = 'square_meter';
  cAbbyUnitCubicMeter = 'cubic_meter';
  cAbbyUnitLinearMeter = 'linear_meter';
  cAbbyUnitPerson = 'person';
  cAbbyUnitTon = 'ton';
  cAbbyUnitWord = 'word';
  cAbbyUnitPage = 'page';
  cAbbyUnitLeaflet = 'leaflet';
  cAbbyUnitParagraph = 'paragraph';
  cAbbyUnitMinute = 'minute';
  cAbbyUnitOvernightStay = 'overnight_stay';

  // Kind of a line, which sets its tax treatment (ProductType)
  cAbbyProductTypeSaleOfGoods = 'sale_of_goods';
  /// <summary>Services of a liberal profession (BNC).</summary>
  cAbbyProductTypeServiceDelivery = 'service_delivery';
  /// <summary>Commercial or craft services (BIC).</summary>
  cAbbyProductTypeCommercialOrCraftServices = 'commercial_or_craft_services';
  cAbbyProductTypeSaleOfManufacturedGoods = 'sale_of_manufactured_goods';
  /// <summary>Costs re-billed at cost; such a line needs no VAT code.</summary>
  cAbbyProductTypeDisbursement = 'disbursement';

  // French VAT codes (VatCode)
  cAbbyVatFr210 = 'FR_210';     // 2.1 %
  cAbbyVatFr550 = 'FR_550';     // 5.5 %
  cAbbyVatFr850 = 'FR_850';     // 8.5 %
  cAbbyVatFr1000 = 'FR_1000';   // 10 %
  cAbbyVatFr2000 = 'FR_2000';   // 20 %
  cAbbyVatFr00HT = 'FR_00HT';   // 0 %
  cAbbyVatFr00UE = 'FR_00UE';   // 0 %, within the EU
  cAbbyVatFr0HUE = 'FR_0HUE';   // 0 %, outside the EU

  // TAbbyDiscount.Mode (DiscountMode)
  cAbbyDiscountPercentage = 'PERCENTAGE';
  cAbbyDiscountAmount = 'AMOUNT';

  // Field a list's date range applies to (BillingRangeType)
  cAbbyRangeEmittedAt = 'emittedAt';
  cAbbyRangePaidAt = 'paidAt';
  cAbbyRangeSignedAt = 'signedAt';
  cAbbyRangeExpiredAt = 'expiredAt';
  cAbbyRangeDueAt = 'dueAt';
  cAbbyRangeRefusedAt = 'refusedAt';

  // TAbbyFinalizeRequirement.Name (FinalizeRequirementName). The case is the API's.
  cAbbyRequirementValidLines = 'hasValidLines';
  cAbbyRequirementLineDesignation = 'hasLineDesignation';
  cAbbyRequirementQuantityNotNegative = 'hasQuantityGreaterThanOrEqualToZero';
  cAbbyRequirementValidLineType = 'hasValidLineType';
  cAbbyRequirementValidPersonalServiceActivityLines = 'hasValidPersonalServiceActivityLines';
  cAbbyRequirementAdvancesFinalized = 'advancesAreAllFinalized';
  cAbbyRequirementValidLineDiscountAmount = 'HasValidLineDiscountAmount';
  cAbbyRequirementValidLineDiscountPercentage = 'HasValidLineDiscountPercentage';
  cAbbyRequirementValidGlobalDiscountAmount = 'HasValidGlobalDiscountAmount';
  cAbbyRequirementValidGlobalDiscountPercentage = 'HasValidGlobalDiscountPercentage';
  cAbbyRequirementValidPersonalServiceUnit = 'hasValidProductQuantityUnitForPersonalServiceActivity';
  cAbbyRequirementConsistentVatRateForEuMention = 'hasConsistentVatRateForEuMention';
  cAbbyRequirementNotAlreadyFinalized = 'isNotAlreadyFinalized';
  cAbbyRequirementValidElectronicSignature = 'hasValidElectronicSignature';
  cAbbyRequirementValidEmittedDate = 'validateEmittedDate';
  cAbbyRequirementValidEmittedAt = 'hasValidEmittedAt';
  cAbbyRequirementValidAmount = 'hasValidAmount';
  cAbbyRequirementPositiveAmount = 'hasPositiveAmount';
  cAbbyRequirementValidReminder = 'hasValidReminder';
  cAbbyRequirementValidPaymentRequestAdvanceAmount = 'hasValidPaymentRequestAdvanceAmount';
  cAbbyRequirementNoUrssafRoundingDrift = 'hasNoUrssafRoundingDrift';

type
  /// <summary>An address on a billing document (AddressDto, ReadCustomerAddressDto).</summary>
  TAbbyBillingAddress = record
    Line1: string;
    Line2: string;
    City: string;
    ZipCode: string;
    /// <summary>ISO 3166-1 alpha-2.</summary>
    Country: string;
    class function FromJson(const AJson: IAbbyJson): TAbbyBillingAddress; static;
  end;

  /// <summary>
  ///   The customer as a billing document records it (ReadBillingCustomerDto,
  ///   ReadCustomerDto): a copy of the contact or the organization taken
  ///   when the document was made.
  /// </summary>
  TAbbyBillingCustomer = record
    Id: string;
    LegacyId: string;
    /// <summary>The contact the customer comes from, if any.</summary>
    ContactId: string;
    /// <summary>The organization the customer comes from, if any.</summary>
    OrganizationId: string;
    FirstName: string;
    LastName: string;
    /// <summary>The full name of a person, or the legal name of a company.</summary>
    Name: string;
    CommercialName: string;
    PhoneNumber: string;
    Emails: TAbbyStringArray;
    HasBillingAddress: Boolean;
    BillingAddress: TAbbyBillingAddress;
    HasDeliveryAddress: Boolean;
    DeliveryAddress: TAbbyBillingAddress;
    DeliveryAddressIsSame: Boolean;
    Language: string;
    Currency: string;
    Siren: string;
    Siret: string;
    NafCode: string;
    VatNumber: string;
    IsDefault: Boolean;
    Test: Boolean;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyBillingCustomer; static;
  end;

  /// <summary>
  ///   A discount on a line or on a whole document (DiscountDto,
  ///   DiscountLineDto). Amount is in hundredths: 1000 is 10 % in
  ///   percentage mode, 10.00 in amount mode.
  /// </summary>
  TAbbyDiscount = record
    /// <summary>cAbbyDiscountPercentage or cAbbyDiscountAmount.</summary>
    Mode: string;
    Amount: Int64;
    /// <summary>AHundredths of a percent: 1000 is 10 %.</summary>
    class function Percentage(AHundredths: Int64): TAbbyDiscount; static;
    /// <summary>A fixed amount, in cents.</summary>
    class function FixedAmount(ACents: TAbbyCents): TAbbyDiscount; static;
    class function FromJson(const AJson: IAbbyJson): TAbbyDiscount; static;
    function ToJson: IAbbyJson;
  end;

  /// <summary>The VAT of one rate on a document (VatDetailDto).</summary>
  TAbbyVatDetail = record
    VatCode: string;
    Amount: TAbbyCents;
    /// <summary>A percentage: 20 is 20 %.</summary>
    VatRate: TAbbyDecimal;
    class function FromJson(const AJson: IAbbyJson): TAbbyVatDetail; static;
  end;

  TAbbyVatDetailArray = array of TAbbyVatDetail;

  /// <summary>A line of a billing document (ReadBillingDetailsLineDto).</summary>
  TAbbyBillingLine = record
    Id: string;
    ProductId: string;
    Designation: string;
    Reference: string;
    Description: string;
    Quantity: TAbbyDecimal;
    /// <summary>One of cAbbyUnit*.</summary>
    QuantityUnit: string;
    /// <summary>One of cAbbyProductType*.</summary>
    &Type: string;
    /// <summary>One of cAbbyVatFr*.</summary>
    VatCode: string;
    PersonalServiceActivity: string;
    /// <summary>The price per unit as entered: with tax when IsTaxIncluded.</summary>
    UnitPrice: TAbbyCents;
    UnitPriceWithoutTax: TAbbyCents;
    IsTaxIncluded: Boolean;
    IsDeliveryOfGoods: Boolean;
    PriceWithoutTaxBeforeDiscount: TAbbyCents;
    HasDiscount: Boolean;
    Discount: TAbbyDiscount;
    DiscountAmount: TAbbyCents;
    PriceWithoutTaxAfterDiscount: TAbbyCents;
    VatAmount: TAbbyCents;
    PriceWithTax: TAbbyCents;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyBillingLine; static;
  end;

  TAbbyBillingLineArray = array of TAbbyBillingLine;

  /// <summary>
  ///   The totals of a document (ReadInvoiceTotalDto, EstimateTotalDto,
  ///   TotalDto). The billed amounts and RemainingAmountToBill are an
  ///   estimate's; RemainingToReconcile is the others'.
  /// </summary>
  TAbbyBillingTotal = record
    AmountWithoutTaxBeforeDiscount: TAbbyCents;
    AmountWithoutTaxAfterDiscount: TAbbyCents;
    AmountWithTaxAfterDiscount: TAbbyCents;
    DiscountAmount: TAbbyCents;
    RemainingAmountWithoutTax: TAbbyCents;
    /// <summary>What the payments of Payments.Reconcile must add up to.</summary>
    RemainingAmountWithTax: TAbbyCents;
    RemainingToReconcile: TAbbyCents;
    RemainingAmountToBill: TAbbyCents;
    BilledAmountWithoutTax: TAbbyCents;
    BilledAmountWithTax: TAbbyCents;
    VatDetails: TAbbyVatDetailArray;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyBillingTotal; static;
  end;

  /// <summary>A condition a draft must meet before it can be finalized (FinalizeRequirementDto).</summary>
  TAbbyFinalizeRequirement = record
    /// <summary>One of cAbbyRequirement*.</summary>
    Name: string;
    /// <summary>The API's explanation, in French.</summary>
    Message: string;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyFinalizeRequirement; static;
  end;

  TAbbyFinalizeRequirementArray = array of TAbbyFinalizeRequirement;

  /// <summary>A warning on a document that does not stop it being finalized (BillingWarningDto).</summary>
  TAbbyBillingWarning = record
    Title: string;
    Message: string;
    class function FromJson(const AJson: IAbbyJson): TAbbyBillingWarning; static;
  end;

  TAbbyBillingWarningArray = array of TAbbyBillingWarning;

  /// <summary>
  ///   A billing document of any type: the merge of ReadInvoiceDto,
  ///   ReadEstimateDto, ReadAdvanceDto and ReadAssetDto, told apart by Type.
  /// </summary>
  TAbbyBillingDocument = record
    Id: string;
    /// <summary>The legal number, given at finalization; empty on a draft.</summary>
    Number: string;
    Title: string;
    /// <summary>One of cAbbyBillingType*.</summary>
    &Type: string;
    /// <summary>One of cAbbyBillingState*.</summary>
    State: string;
    /// <summary>One of cAbbyLocale*.</summary>
    Locale: string;
    /// <summary>One of cAbbyCurrency*.</summary>
    CurrencyCode: string;
    /// <summary>True for a document made while the company was in test mode.</summary>
    Test: Boolean;
    Customer: TAbbyBillingCustomer;
    EmittedAt: TDateTime;
    CreatedAt: TDateTime;
    UpdatedAt: TDateTime;
    FinalizedAt: TDateTime;
    DeliveryDate: TDateTime;
    DueAt: TDateTime;
    PaidAt: TDateTime;
    /// <summary>An estimate's.</summary>
    SignedAt: TDateTime;
    /// <summary>An estimate's.</summary>
    RefusedAt: TDateTime;
    /// <summary>A credit note's.</summary>
    RefundAt: TDateTime;
    ExpiredAt: TDateTime;
    CanceledAt: TDateTime;
    ArchivedAt: TDateTime;
    LastSendByEmailAt: TDateTime;
    LastDownloadAt: TDateTime;
    LastReminderSentAt: TDateTime;
    Locked: Boolean;
    /// <summary>False while FinalizeRequirements is not empty.</summary>
    Finalizable: Boolean;
    IsEditable: Boolean;
    IsDeletable: Boolean;
    IsFinalInvoice: Boolean;
    IsReminderActivated: Boolean;
    IsOnlinePaymentActivated: Boolean;
    HasAssociatedTransaction: Boolean;
    DisplayDeliveryAddress: Boolean;
    /// <summary>One of cAbbyPaymentDelay*.</summary>
    PaymentDelay: string;
    ThemeId: string;
    FinalizeRequirements: TAbbyFinalizeRequirementArray;
    Warnings: TAbbyBillingWarningArray;
    Lines: TAbbyBillingLineArray;
    Total: TAbbyBillingTotal;
    /// <summary>The discount on the whole document.</summary>
    HasDiscount: Boolean;
    Discount: TAbbyDiscount;
    /// <summary>An invoice's: the numbers of the advances it settles.</summary>
    AdvanceNumbers: TAbbyStringArray;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyBillingDocument; static;
  end;

  /// <summary>A document as GET /v2/billings lists it (ReadBillingCollectionItemDto).</summary>
  TAbbyBillingListItem = record
    Id: string;
    Number: string;
    Title: string;
    &Type: string;
    State: string;
    Locale: string;
    CurrencyCode: string;
    Customer: TAbbyBillingCustomer;
    EmittedAt: TDateTime;
    DueAt: TDateTime;
    PaidAt: TDateTime;
    RefundAt: TDateTime;
    SignedAt: TDateTime;
    RefusedAt: TDateTime;
    ExpiredAt: TDateTime;
    CanceledAt: TDateTime;
    ArchivedAt: TDateTime;
    CreatedAt: TDateTime;
    UpdatedAt: TDateTime;
    LastSendByEmailAt: TDateTime;
    TotalAmountWithoutTaxAfterDiscount: TAbbyCents;
    TotalAmountWithTaxAfterDiscount: TAbbyCents;
    RemainingAmountWithoutTax: TAbbyCents;
    RemainingAmountWithTax: TAbbyCents;
    RemainingToReconcile: TAbbyCents;
    Finalizable: Boolean;
    IsEditable: Boolean;
    IsDeletable: Boolean;
    IsReminderActivated: Boolean;
    IsOnlinePaymentActivated: Boolean;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyBillingListItem; static;
  end;

  TAbbyBillingListItemArray = array of TAbbyBillingListItem;

  /// <summary>One page of GET /v2/billings (ReadBillingCollectionDto).</summary>
  TAbbyBillingPage = record
    Items: TAbbyBillingListItemArray;
    Page: Integer;
    Limit: Integer;
    TotalDocs: Int64;
    TotalPages: Integer;
    HasNextPage: Boolean;
    HasPrevPage: Boolean;
    CountWithoutFilters: Int64;
    Json: IAbbyJson;
    class function FromJson(const AJson: IAbbyJson): TAbbyBillingPage; static;
  end;

  TAbbyLineField = (alfProductId, alfUnitPrice, alfQuantity, alfQuantityUnit,
    alfDesignation, alfReference, alfDescription, alfType, alfVatCode,
    alfPersonalServiceActivity, alfDiscount, alfIsDeliveryOfGoods, alfIsTaxIncluded);
  TAbbyLineFields = set of TAbbyLineField;

  /// <summary>
  ///   A line of PATCH /v2/billing/<id>/lines (UpdateLineDto). UnitPrice,
  ///   Quantity, QuantityUnit, Designation and Type are required, and the
  ///   last two accept null. A line without ProductId needs a VatCode,
  ///   unless it is a disbursement.
  /// </summary>
  TAbbyLineInput = record
  private
    FAssigned: TAbbyLineFields;
    FNulls: TAbbyLineFields;
    FProductId: string;
    FUnitPrice: TAbbyCents;
    FQuantity: TAbbyDecimal;
    FQuantityUnit: string;
    FDesignation: string;
    FReference: string;
    FDescription: string;
    FType: string;
    FVatCode: string;
    FPersonalServiceActivity: string;
    FDiscount: TAbbyDiscount;
    FIsDeliveryOfGoods: Boolean;
    FIsTaxIncluded: Boolean;
    procedure Assign(AField: TAbbyLineField);
    procedure SetProductId(const AValue: string);
    procedure SetUnitPrice(AValue: TAbbyCents);
    procedure SetQuantity(const AValue: TAbbyDecimal);
    procedure SetQuantityUnit(const AValue: string);
    procedure SetDesignation(const AValue: string);
    procedure SetReference(const AValue: string);
    procedure SetDescription(const AValue: string);
    procedure SetType(const AValue: string);
    procedure SetVatCode(const AValue: string);
    procedure SetPersonalServiceActivity(const AValue: string);
    procedure SetDiscount(const AValue: TAbbyDiscount);
    procedure SetIsDeliveryOfGoods(AValue: Boolean);
    procedure SetIsTaxIncluded(AValue: Boolean);
  public
    class function Empty: TAbbyLineInput; static;
    /// <summary>A line with its five required fields and a VAT code; AVatCode may be empty.</summary>
    class function Make(const ADesignation: string; const AQuantity: TAbbyDecimal;
      const AUnit: string; AUnitPrice: TAbbyCents; const AType, AVatCode: string): TAbbyLineInput; static;
    /// <summary>A service of a liberal profession (cAbbyProductTypeServiceDelivery), priced without tax.</summary>
    class function Service(const ADesignation: string; const AQuantity: TAbbyDecimal;
      const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput; overload; static;
    class function Service(const ADesignation: string; AQuantity: Int64;
      const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput; overload; static;
    /// <summary>A sale of goods (cAbbyProductTypeSaleOfGoods), priced without tax.</summary>
    class function Goods(const ADesignation: string; const AQuantity: TAbbyDecimal;
      const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput; overload; static;
    class function Goods(const ADesignation: string; AQuantity: Int64;
      const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput; overload; static;
    /// <summary>Sends null; only QuantityUnit and Type accept it.</summary>
    /// <exception cref="EAbby">The field does not accept null.</exception>
    procedure Clear(AField: TAbbyLineField);
    procedure Unset(AField: TAbbyLineField);
    function AssignedFields: TAbbyLineFields;
    function IsNull(AField: TAbbyLineField): Boolean;
    /// <exception cref="EAbby">A required field is missing.</exception>
    function ToJson: IAbbyJson;
    property ProductId: string read FProductId write SetProductId;
    /// <summary>In cents: 1500 is 15.00. Without tax, unless IsTaxIncluded.</summary>
    property UnitPrice: TAbbyCents read FUnitPrice write SetUnitPrice;
    property Quantity: TAbbyDecimal read FQuantity write SetQuantity;
    /// <summary>One of cAbbyUnit*.</summary>
    property QuantityUnit: string read FQuantityUnit write SetQuantityUnit;
    property Designation: string read FDesignation write SetDesignation;
    property Reference: string read FReference write SetReference;
    property Description: string read FDescription write SetDescription;
    /// <summary>One of cAbbyProductType*.</summary>
    property &Type: string read FType write SetType;
    /// <summary>One of cAbbyVatFr*.</summary>
    property VatCode: string read FVatCode write SetVatCode;
    property PersonalServiceActivity: string read FPersonalServiceActivity write SetPersonalServiceActivity;
    property Discount: TAbbyDiscount read FDiscount write SetDiscount;
    property IsDeliveryOfGoods: Boolean read FIsDeliveryOfGoods write SetIsDeliveryOfGoods;
    property IsTaxIncluded: Boolean read FIsTaxIncluded write SetIsTaxIncluded;
  end;

  TAbbyLineInputArray = array of TAbbyLineInput;

  /// <summary>
  ///   The body of PATCH /v2/billing/<id>/lines (UpdateBillingLinesDto): the
  ///   whole list of lines, which replaces the document's, and an optional
  ///   discount on the whole document.
  /// </summary>
  TAbbyUpdateLinesInput = record
    Lines: TAbbyLineInputArray;
    HasDiscount: Boolean;
    Discount: TAbbyDiscount;
    class function Make: TAbbyUpdateLinesInput; static;
    procedure AddLine(const ALine: TAbbyLineInput);
    procedure SetDiscount(const ADiscount: TAbbyDiscount);
    /// <exception cref="EAbby">A line misses a required field.</exception>
    function ToJson: IAbbyJson;
  end;

  /// <summary>The body of POST /v2/billing/<id>/send-by-email (SendBillingByEmailDto).</summary>
  TAbbySendByEmailInput = record
  private
    FInCopySet: Boolean;
    FInCopy: Boolean;
    procedure SetInCopy(AValue: Boolean);
  public
    Emails: TAbbyStringArray;
    Subject: string;
    /// <summary>The message; HTML is accepted.</summary>
    Content: string;
    class function Make(const AEmails: array of string; const ASubject, AContent: string): TAbbySendByEmailInput; static;
    /// <exception cref="EAbby">No address, or no subject.</exception>
    function ToJson: IAbbyJson;
    /// <summary>Sends a copy to the sender. Not sent unless assigned.</summary>
    property InCopy: Boolean read FInCopy write SetInCopy;
  end;

/// <summary>"name: message" for each requirement, joined by "; ".</summary>
function AbbyRequirementsText(const ARequirements: TAbbyFinalizeRequirementArray): string;

implementation

uses
  Abby.Models.Common;

const
  cLineFieldNames: array[TAbbyLineField] of string = ('productId', 'unitPrice',
    'quantity', 'quantityUnit', 'designation', 'reference', 'description', 'type',
    'vatCode', 'personalServiceActivity', 'discount', 'isDeliveryOfGoods', 'isTaxIncluded');
  cLineRequired = [alfUnitPrice, alfQuantity, alfQuantityUnit, alfDesignation, alfType];
  cLineNullable = [alfQuantityUnit, alfType];

function AbbyRequirementsText(const ARequirements: TAbbyFinalizeRequirementArray): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(ARequirements) do
  begin
    if Result <> '' then
      Result := Result + '; ';
    Result := Result + ARequirements[I].Name;
    if ARequirements[I].Message <> '' then
      Result := Result + ': ' + ARequirements[I].Message;
  end;
end;

{ TAbbyBillingAddress }

class function TAbbyBillingAddress.FromJson(const AJson: IAbbyJson): TAbbyBillingAddress;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyBillingAddress');
  Result.Line1 := LJson.GetString('line1');
  Result.Line2 := LJson.GetString('line2');
  Result.City := LJson.GetString('city');
  Result.ZipCode := LJson.GetString('zipCode');
  Result.Country := LJson.GetString('country');
end;

{ TAbbyBillingCustomer }

class function TAbbyBillingCustomer.FromJson(const AJson: IAbbyJson): TAbbyBillingCustomer;
var
  LJson, LObject: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyBillingCustomer');
  Result := Default(TAbbyBillingCustomer);
  Result.Id := LJson.GetString('id');
  Result.LegacyId := LJson.GetString('legacyId');
  Result.ContactId := LJson.GetString('contactId');
  Result.OrganizationId := LJson.GetString('organizationId');
  Result.FirstName := LJson.GetString('firstname');
  Result.LastName := LJson.GetString('lastname');
  Result.Name := LJson.GetString('name');
  Result.CommercialName := LJson.GetString('commercialName');
  Result.PhoneNumber := LJson.GetString('phoneNumber');
  Result.Emails := AbbyJsonStrings(LJson, 'emails');
  LObject := LJson.GetObject('billingAddress');
  Result.HasBillingAddress := Assigned(LObject);
  if Result.HasBillingAddress then
    Result.BillingAddress := TAbbyBillingAddress.FromJson(LObject);
  LObject := LJson.GetObject('deliveryAddress');
  Result.HasDeliveryAddress := Assigned(LObject);
  if Result.HasDeliveryAddress then
    Result.DeliveryAddress := TAbbyBillingAddress.FromJson(LObject);
  Result.DeliveryAddressIsSame := LJson.GetBoolean('deliveryAddressIsSame');
  Result.Language := LJson.GetString('language');
  Result.Currency := LJson.GetString('currency');
  Result.Siren := LJson.GetString('siren');
  Result.Siret := LJson.GetString('siret');
  Result.NafCode := LJson.GetString('nafCode');
  Result.VatNumber := LJson.GetString('vatNumber');
  Result.IsDefault := LJson.GetBoolean('isDefault');
  Result.Test := LJson.GetBoolean('test');
  Result.Json := LJson;
end;

{ TAbbyDiscount }

class function TAbbyDiscount.Percentage(AHundredths: Int64): TAbbyDiscount;
begin
  Result.Mode := cAbbyDiscountPercentage;
  Result.Amount := AHundredths;
end;

class function TAbbyDiscount.FixedAmount(ACents: TAbbyCents): TAbbyDiscount;
begin
  Result.Mode := cAbbyDiscountAmount;
  Result.Amount := ACents;
end;

class function TAbbyDiscount.FromJson(const AJson: IAbbyJson): TAbbyDiscount;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyDiscount');
  Result.Mode := LJson.GetString('mode');
  Result.Amount := AbbyJsonCents(LJson, 'amount');
end;

function TAbbyDiscount.ToJson: IAbbyJson;
begin
  Result := TAbbyJson.NewObject
    .PutString('mode', Mode)
    .PutInt64('amount', Amount);
end;

{ TAbbyVatDetail }

class function TAbbyVatDetail.FromJson(const AJson: IAbbyJson): TAbbyVatDetail;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyVatDetail');
  Result.VatCode := LJson.GetString('vatCode');
  Result.Amount := AbbyJsonCents(LJson, 'amount');
  Result.VatRate := LJson.GetDecimal('vatRate');
end;

{ TAbbyBillingLine }

class function TAbbyBillingLine.FromJson(const AJson: IAbbyJson): TAbbyBillingLine;
var
  LJson, LObject: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyBillingLine');
  Result := Default(TAbbyBillingLine);
  Result.Id := LJson.GetString('id');
  Result.ProductId := LJson.GetString('productId');
  Result.Designation := LJson.GetString('designation');
  Result.Reference := LJson.GetString('reference');
  Result.Description := LJson.GetString('description');
  Result.Quantity := LJson.GetDecimal('quantity');
  Result.QuantityUnit := LJson.GetString('quantityUnit');
  Result.&Type := LJson.GetString('type');
  Result.VatCode := LJson.GetString('vatCode');
  Result.PersonalServiceActivity := LJson.GetString('personalServiceActivity');
  Result.UnitPrice := AbbyJsonCents(LJson, 'unitPrice');
  Result.UnitPriceWithoutTax := AbbyJsonCents(LJson, 'unitPriceHT');
  Result.IsTaxIncluded := LJson.GetBoolean('isTaxIncluded');
  Result.IsDeliveryOfGoods := LJson.GetBoolean('isDeliveryOfGoods');
  Result.PriceWithoutTaxBeforeDiscount := AbbyJsonCents(LJson, 'priceWithoutTaxBeforeDiscount');
  LObject := LJson.GetObject('discount');
  Result.HasDiscount := Assigned(LObject);
  if Result.HasDiscount then
    Result.Discount := TAbbyDiscount.FromJson(LObject);
  Result.DiscountAmount := AbbyJsonCents(LJson, 'discountAmount');
  Result.PriceWithoutTaxAfterDiscount := AbbyJsonCents(LJson, 'priceWithoutTaxAfterDiscount');
  Result.VatAmount := AbbyJsonCents(LJson, 'vatAmount');
  Result.PriceWithTax := AbbyJsonCents(LJson, 'priceTotalTax');
  Result.Json := LJson;
end;

{ TAbbyBillingTotal }

class function TAbbyBillingTotal.FromJson(const AJson: IAbbyJson): TAbbyBillingTotal;
var
  LJson, LArray: IAbbyJson;
  I: Integer;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyBillingTotal');
  Result := Default(TAbbyBillingTotal);
  Result.AmountWithoutTaxBeforeDiscount := AbbyJsonCents(LJson, 'amountWithoutTaxBeforeDiscount');
  Result.AmountWithoutTaxAfterDiscount := AbbyJsonCents(LJson, 'amountWithoutTaxAfterDiscount');
  Result.AmountWithTaxAfterDiscount := AbbyJsonCents(LJson, 'amountWithTaxAfterDiscount');
  Result.DiscountAmount := AbbyJsonCents(LJson, 'discountAmount');
  Result.RemainingAmountWithoutTax := AbbyJsonCents(LJson, 'remainingAmountWithoutTax');
  Result.RemainingAmountWithTax := AbbyJsonCents(LJson, 'remainingAmountWithTax');
  Result.RemainingToReconcile := AbbyJsonCents(LJson, 'remainingReconciliateAmount');
  Result.RemainingAmountToBill := AbbyJsonCents(LJson, 'remainingAmountToBill');
  Result.BilledAmountWithoutTax := AbbyJsonCents(LJson, 'billedAmountWithoutTax');
  Result.BilledAmountWithTax := AbbyJsonCents(LJson, 'billedAmountWithTax');
  LArray := LJson.GetArray('vatDetails');
  if Assigned(LArray) then
  begin
    SetLength(Result.VatDetails, LArray.Count);
    for I := 0 to LArray.Count - 1 do
      Result.VatDetails[I] := TAbbyVatDetail.FromJson(LArray.Item(I));
  end;
  Result.Json := LJson;
end;

{ TAbbyFinalizeRequirement }

class function TAbbyFinalizeRequirement.FromJson(const AJson: IAbbyJson): TAbbyFinalizeRequirement;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyFinalizeRequirement');
  Result.Name := LJson.GetString('name');
  Result.Message := LJson.GetString('message');
  Result.Json := LJson;
end;

{ TAbbyBillingWarning }

class function TAbbyBillingWarning.FromJson(const AJson: IAbbyJson): TAbbyBillingWarning;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyBillingWarning');
  Result.Title := LJson.GetString('title');
  Result.Message := LJson.GetString('message');
end;

{ TAbbyBillingDocument }

class function TAbbyBillingDocument.FromJson(const AJson: IAbbyJson): TAbbyBillingDocument;
var
  LJson, LObject, LArray: IAbbyJson;
  I: Integer;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyBillingDocument');
  Result := Default(TAbbyBillingDocument);
  Result.Id := LJson.GetString('id');
  Result.Number := LJson.GetString('number');
  Result.Title := LJson.GetString('title');
  Result.&Type := LJson.GetString('type');
  Result.State := LJson.GetString('state');
  Result.Locale := LJson.GetString('locale');
  Result.CurrencyCode := LJson.GetString('currencyCode');
  Result.Test := LJson.GetBoolean('test');
  LObject := LJson.GetObject('customer');
  if Assigned(LObject) then
    Result.Customer := TAbbyBillingCustomer.FromJson(LObject);
  Result.EmittedAt := AbbyJsonUnixTime(LJson, 'emittedAt');
  Result.CreatedAt := AbbyJsonUnixTime(LJson, 'createdAt');
  Result.UpdatedAt := AbbyJsonUnixTime(LJson, 'updatedAt');
  Result.FinalizedAt := AbbyJsonUnixTime(LJson, 'finalizedAt');
  Result.DeliveryDate := AbbyJsonUnixTime(LJson, 'deliveryDate');
  Result.DueAt := AbbyJsonUnixTime(LJson, 'dueAt');
  Result.PaidAt := AbbyJsonUnixTime(LJson, 'paidAt');
  Result.SignedAt := AbbyJsonUnixTime(LJson, 'signedAt');
  Result.RefusedAt := AbbyJsonUnixTime(LJson, 'refusedAt');
  Result.RefundAt := AbbyJsonUnixTime(LJson, 'refundAt');
  Result.ExpiredAt := AbbyJsonUnixTime(LJson, 'expiredAt');
  Result.CanceledAt := AbbyJsonUnixTime(LJson, 'canceledAt');
  Result.ArchivedAt := AbbyJsonUnixTime(LJson, 'archivedAt');
  Result.LastSendByEmailAt := AbbyJsonUnixTime(LJson, 'lastSendByEmailAt');
  Result.LastDownloadAt := AbbyJsonUnixTime(LJson, 'lastDownloadAt');
  Result.LastReminderSentAt := AbbyJsonUnixTime(LJson, 'lastReminderSentAt');
  Result.Locked := LJson.GetBoolean('locked');
  Result.Finalizable := LJson.GetBoolean('finalizable');
  Result.IsEditable := LJson.GetBoolean('isEditable');
  Result.IsDeletable := LJson.GetBoolean('isDeletable');
  Result.IsFinalInvoice := LJson.GetBoolean('isFinalInvoice');
  Result.IsReminderActivated := LJson.GetBoolean('isReminderActivated');
  Result.IsOnlinePaymentActivated := LJson.GetBoolean('isOnlinePaymentActivated');
  Result.HasAssociatedTransaction := LJson.GetBoolean('hasAssociatedTransaction');
  Result.DisplayDeliveryAddress := LJson.GetBoolean('displayDeliveryAddress');
  Result.PaymentDelay := LJson.GetString('paymentDelay');
  Result.ThemeId := LJson.GetString('themeId');
  LArray := LJson.GetArray('finalizeRequirements');
  if Assigned(LArray) then
  begin
    SetLength(Result.FinalizeRequirements, LArray.Count);
    for I := 0 to LArray.Count - 1 do
      Result.FinalizeRequirements[I] := TAbbyFinalizeRequirement.FromJson(LArray.Item(I));
  end;
  LArray := LJson.GetArray('warnings');
  if Assigned(LArray) then
  begin
    SetLength(Result.Warnings, LArray.Count);
    for I := 0 to LArray.Count - 1 do
      Result.Warnings[I] := TAbbyBillingWarning.FromJson(LArray.Item(I));
  end;
  LArray := LJson.GetArray('lines');
  if Assigned(LArray) then
  begin
    SetLength(Result.Lines, LArray.Count);
    for I := 0 to LArray.Count - 1 do
      Result.Lines[I] := TAbbyBillingLine.FromJson(LArray.Item(I));
  end;
  LObject := LJson.GetObject('total');
  if Assigned(LObject) then
    Result.Total := TAbbyBillingTotal.FromJson(LObject);
  LObject := LJson.GetObject('discount');
  Result.HasDiscount := Assigned(LObject);
  if Result.HasDiscount then
    Result.Discount := TAbbyDiscount.FromJson(LObject);
  Result.AdvanceNumbers := AbbyJsonStrings(LJson, 'advanceNumbers');
  Result.Json := LJson;
end;

{ TAbbyBillingListItem }

class function TAbbyBillingListItem.FromJson(const AJson: IAbbyJson): TAbbyBillingListItem;
var
  LJson, LObject: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyBillingListItem');
  Result := Default(TAbbyBillingListItem);
  Result.Id := LJson.GetString('id');
  Result.Number := LJson.GetString('number');
  Result.Title := LJson.GetString('title');
  Result.&Type := LJson.GetString('type');
  Result.State := LJson.GetString('state');
  Result.Locale := LJson.GetString('locale');
  Result.CurrencyCode := LJson.GetString('currencyCode');
  LObject := LJson.GetObject('customer');
  if Assigned(LObject) then
    Result.Customer := TAbbyBillingCustomer.FromJson(LObject);
  Result.EmittedAt := AbbyJsonUnixTime(LJson, 'emittedAt');
  Result.DueAt := AbbyJsonUnixTime(LJson, 'dueAt');
  Result.PaidAt := AbbyJsonUnixTime(LJson, 'paidAt');
  Result.RefundAt := AbbyJsonUnixTime(LJson, 'refundAt');
  Result.SignedAt := AbbyJsonUnixTime(LJson, 'signedAt');
  Result.RefusedAt := AbbyJsonUnixTime(LJson, 'refusedAt');
  Result.ExpiredAt := AbbyJsonUnixTime(LJson, 'expiredAt');
  Result.CanceledAt := AbbyJsonUnixTime(LJson, 'canceledAt');
  Result.ArchivedAt := AbbyJsonUnixTime(LJson, 'archivedAt');
  Result.CreatedAt := AbbyJsonUnixTime(LJson, 'createdAt');
  Result.UpdatedAt := AbbyJsonUnixTime(LJson, 'updatedAt');
  Result.LastSendByEmailAt := AbbyJsonUnixTime(LJson, 'lastSendByEmailAt');
  Result.TotalAmountWithoutTaxAfterDiscount := AbbyJsonCents(LJson, 'totalAmountWithoutTaxAfterDiscount');
  Result.TotalAmountWithTaxAfterDiscount := AbbyJsonCents(LJson, 'totalAmountWithTaxAfterDiscount');
  Result.RemainingAmountWithoutTax := AbbyJsonCents(LJson, 'remainingAmountWithoutTax');
  Result.RemainingAmountWithTax := AbbyJsonCents(LJson, 'remainingAmountWithTax');
  Result.RemainingToReconcile := AbbyJsonCents(LJson, 'remainingReconciliateAmount');
  Result.Finalizable := LJson.GetBoolean('finalizable');
  Result.IsEditable := LJson.GetBoolean('isEditable');
  Result.IsDeletable := LJson.GetBoolean('isDeletable');
  Result.IsReminderActivated := LJson.GetBoolean('isReminderActivated');
  Result.IsOnlinePaymentActivated := LJson.GetBoolean('isOnlinePaymentActivated');
  Result.Json := LJson;
end;

{ TAbbyBillingPage }

class function TAbbyBillingPage.FromJson(const AJson: IAbbyJson): TAbbyBillingPage;
var
  LDocs: IAbbyJson;
  LInfo: TAbbyPageInfo;
  I: Integer;
begin
  LDocs := AbbyRequireDocs(AJson, 'TAbbyBillingPage');
  LInfo := TAbbyPageInfo.FromJson(AJson);
  Result.Items := nil;
  SetLength(Result.Items, LDocs.Count);
  for I := 0 to LDocs.Count - 1 do
    Result.Items[I] := TAbbyBillingListItem.FromJson(LDocs.Item(I));
  Result.Page := LInfo.Page;
  Result.Limit := LInfo.Limit;
  Result.TotalDocs := LInfo.TotalDocs;
  Result.TotalPages := LInfo.TotalPages;
  Result.HasNextPage := LInfo.HasNextPage;
  Result.HasPrevPage := LInfo.HasPrevPage;
  Result.CountWithoutFilters := LInfo.CountWithoutFilters;
  Result.Json := AJson;
end;

{ TAbbyLineInput }

class function TAbbyLineInput.Empty: TAbbyLineInput;
begin
  Result := Default(TAbbyLineInput);
end;

class function TAbbyLineInput.Make(const ADesignation: string; const AQuantity: TAbbyDecimal;
  const AUnit: string; AUnitPrice: TAbbyCents; const AType, AVatCode: string): TAbbyLineInput;
begin
  Result := Default(TAbbyLineInput);
  Result.Designation := ADesignation;
  Result.Quantity := AQuantity;
  Result.QuantityUnit := AUnit;
  Result.UnitPrice := AUnitPrice;
  Result.&Type := AType;
  if AVatCode <> '' then
    Result.VatCode := AVatCode;
end;

class function TAbbyLineInput.Service(const ADesignation: string; const AQuantity: TAbbyDecimal;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput;
begin
  Result := Make(ADesignation, AQuantity, AUnit, AUnitPrice, cAbbyProductTypeServiceDelivery, AVatCode);
end;

class function TAbbyLineInput.Service(const ADesignation: string; AQuantity: Int64;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput;
begin
  Result := Service(ADesignation, TAbbyDecimal.FromInt64(AQuantity), AUnit, AUnitPrice, AVatCode);
end;

class function TAbbyLineInput.Goods(const ADesignation: string; const AQuantity: TAbbyDecimal;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput;
begin
  Result := Make(ADesignation, AQuantity, AUnit, AUnitPrice, cAbbyProductTypeSaleOfGoods, AVatCode);
end;

class function TAbbyLineInput.Goods(const ADesignation: string; AQuantity: Int64;
  const AUnit: string; AUnitPrice: TAbbyCents; const AVatCode: string): TAbbyLineInput;
begin
  Result := Goods(ADesignation, TAbbyDecimal.FromInt64(AQuantity), AUnit, AUnitPrice, AVatCode);
end;

procedure TAbbyLineInput.Assign(AField: TAbbyLineField);
begin
  Include(FAssigned, AField);
  Exclude(FNulls, AField);
end;

procedure TAbbyLineInput.Clear(AField: TAbbyLineField);
begin
  if not (AField in cLineNullable) then
    raise EAbby.CreateFmt('Line field "%s" cannot be null', [cLineFieldNames[AField]]);
  Include(FAssigned, AField);
  Include(FNulls, AField);
end;

procedure TAbbyLineInput.Unset(AField: TAbbyLineField);
begin
  Exclude(FAssigned, AField);
  Exclude(FNulls, AField);
end;

function TAbbyLineInput.AssignedFields: TAbbyLineFields;
begin
  Result := FAssigned;
end;

function TAbbyLineInput.IsNull(AField: TAbbyLineField): Boolean;
begin
  Result := AField in FNulls;
end;

function TAbbyLineInput.ToJson: IAbbyJson;
var
  LField: TAbbyLineField;
begin
  for LField := Low(TAbbyLineField) to High(TAbbyLineField) do
    if (LField in cLineRequired) and not (LField in FAssigned) then
      raise EAbby.CreateFmt('Line field "%s" is required by PATCH /v2/billing/<id>/lines',
        [cLineFieldNames[LField]]);
  Result := TAbbyJson.NewObject;
  for LField := Low(TAbbyLineField) to High(TAbbyLineField) do
  begin
    if not (LField in FAssigned) then
      Continue;
    if LField in FNulls then
    begin
      Result.PutNull(cLineFieldNames[LField]);
      Continue;
    end;
    case LField of
      alfProductId: Result.PutString('productId', FProductId);
      alfUnitPrice: Result.PutInt64('unitPrice', FUnitPrice);
      alfQuantity: Result.PutDecimal('quantity', FQuantity);
      alfQuantityUnit: Result.PutString('quantityUnit', FQuantityUnit);
      alfDesignation: Result.PutString('designation', FDesignation);
      alfReference: Result.PutString('reference', FReference);
      alfDescription: Result.PutString('description', FDescription);
      alfType: Result.PutString('type', FType);
      alfVatCode: Result.PutString('vatCode', FVatCode);
      alfPersonalServiceActivity: Result.PutString('personalServiceActivity', FPersonalServiceActivity);
      alfDiscount: Result.Put('discount', FDiscount.ToJson);
      alfIsDeliveryOfGoods: Result.PutBoolean('isDeliveryOfGoods', FIsDeliveryOfGoods);
      alfIsTaxIncluded: Result.PutBoolean('isTaxIncluded', FIsTaxIncluded);
    end;
  end;
end;

procedure TAbbyLineInput.SetProductId(const AValue: string);
begin
  FProductId := AValue;
  Assign(alfProductId);
end;

procedure TAbbyLineInput.SetUnitPrice(AValue: TAbbyCents);
begin
  FUnitPrice := AValue;
  Assign(alfUnitPrice);
end;

procedure TAbbyLineInput.SetQuantity(const AValue: TAbbyDecimal);
begin
  if AValue.IsNull then
    raise EAbby.Create('Line field "quantity" cannot be null');
  FQuantity := AValue;
  Assign(alfQuantity);
end;

procedure TAbbyLineInput.SetQuantityUnit(const AValue: string);
begin
  FQuantityUnit := AValue;
  Assign(alfQuantityUnit);
end;

procedure TAbbyLineInput.SetDesignation(const AValue: string);
begin
  FDesignation := AValue;
  Assign(alfDesignation);
end;

procedure TAbbyLineInput.SetReference(const AValue: string);
begin
  FReference := AValue;
  Assign(alfReference);
end;

procedure TAbbyLineInput.SetDescription(const AValue: string);
begin
  FDescription := AValue;
  Assign(alfDescription);
end;

procedure TAbbyLineInput.SetType(const AValue: string);
begin
  FType := AValue;
  Assign(alfType);
end;

procedure TAbbyLineInput.SetVatCode(const AValue: string);
begin
  FVatCode := AValue;
  Assign(alfVatCode);
end;

procedure TAbbyLineInput.SetPersonalServiceActivity(const AValue: string);
begin
  FPersonalServiceActivity := AValue;
  Assign(alfPersonalServiceActivity);
end;

procedure TAbbyLineInput.SetDiscount(const AValue: TAbbyDiscount);
begin
  FDiscount := AValue;
  Assign(alfDiscount);
end;

procedure TAbbyLineInput.SetIsDeliveryOfGoods(AValue: Boolean);
begin
  FIsDeliveryOfGoods := AValue;
  Assign(alfIsDeliveryOfGoods);
end;

procedure TAbbyLineInput.SetIsTaxIncluded(AValue: Boolean);
begin
  FIsTaxIncluded := AValue;
  Assign(alfIsTaxIncluded);
end;

{ TAbbyUpdateLinesInput }

class function TAbbyUpdateLinesInput.Make: TAbbyUpdateLinesInput;
begin
  Result := Default(TAbbyUpdateLinesInput);
end;

procedure TAbbyUpdateLinesInput.AddLine(const ALine: TAbbyLineInput);
begin
  SetLength(Lines, Length(Lines) + 1);
  Lines[High(Lines)] := ALine;
end;

procedure TAbbyUpdateLinesInput.SetDiscount(const ADiscount: TAbbyDiscount);
begin
  Discount := ADiscount;
  HasDiscount := True;
end;

function TAbbyUpdateLinesInput.ToJson: IAbbyJson;
var
  LLines: IAbbyJson;
  I: Integer;
begin
  LLines := TAbbyJson.NewArray;
  for I := 0 to High(Lines) do
    LLines.Add(Lines[I].ToJson);
  Result := TAbbyJson.NewObject.Put('lines', LLines);
  if HasDiscount then
    Result.Put('discount', Discount.ToJson);
end;

{ TAbbySendByEmailInput }

class function TAbbySendByEmailInput.Make(const AEmails: array of string;
  const ASubject, AContent: string): TAbbySendByEmailInput;
begin
  Result := Default(TAbbySendByEmailInput);
  Result.Emails := AbbyStrings(AEmails);
  Result.Subject := ASubject;
  Result.Content := AContent;
end;

procedure TAbbySendByEmailInput.SetInCopy(AValue: Boolean);
begin
  FInCopy := AValue;
  FInCopySet := True;
end;

function TAbbySendByEmailInput.ToJson: IAbbyJson;
begin
  if Length(Emails) = 0 then
    raise EAbby.Create('Sending a billing document by email needs at least one address');
  if Subject = '' then
    raise EAbby.Create('Sending a billing document by email needs a subject');
  Result := TAbbyJson.NewObject
    .Put('emails', AbbyJsonStringsValue(Emails))
    .PutString('subject', Subject)
    .PutString('content', Content);
  if FInCopySet then
    Result.PutBoolean('inCopy', FInCopy);
end;

end.
