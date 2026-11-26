// Extras of Abby.Api.Billings: the error of FinalizeChecked.
//#types
  /// <summary>FinalizeChecked found a draft that does not meet its requirements; nothing was sent.</summary>
  EAbbyNotFinalizable = class(EAbby)
  private
    FDocumentId: string;
    FRequirements: TAbbyFinalizeRequirementArray;
  public
    constructor Create(const ADocument: TAbbyBillingDocument);
    property DocumentId: string read FDocumentId;
    /// <summary>The unmet requirements, with the API's messages (in French).</summary>
    property Requirements: TAbbyFinalizeRequirementArray read FRequirements;
  end;
//#implementation
{ EAbbyNotFinalizable }

constructor EAbbyNotFinalizable.Create(const ADocument: TAbbyBillingDocument);
var
  LNames: string;
  I: Integer;
begin
  FDocumentId := ADocument.Id;
  FRequirements := Copy(ADocument.FinalizeRequirements);
  LNames := '';
  for I := 0 to High(FRequirements) do
  begin
    if LNames <> '' then
      LNames := LNames + ', ';
    LNames := LNames + FRequirements[I].Name;
  end;
  if LNames = '' then
    LNames := 'no requirement given, state ' + ADocument.State;
  inherited CreateFmt('Billing document %s cannot be finalized: %s', [FDocumentId, LNames]);
end;
