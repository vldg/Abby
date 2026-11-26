// Extras of TAbbyBillingsApi: finalizing only what can be.
//#interface
/// <summary>
///   Reads the document first, and finalizes it only when it is
///   Finalizable: two requests instead of one, and an error that names
///   the unmet requirements.
/// </summary>
/// <exception cref="EAbbyNotFinalizable">The document is not finalizable; nothing was finalized.</exception>
function FinalizeChecked(const AId: string): TAbbyBillingDocument;
//#implementation
function TAbbyBillingsApi.FinalizeChecked(const AId: string): TAbbyBillingDocument;
var
  LDocument: TAbbyBillingDocument;
begin
  LDocument := Get(AId);
  if not LDocument.Finalizable then
    raise EAbbyNotFinalizable.Create(LDocument);
  Result := Finalize(AId);
end;
