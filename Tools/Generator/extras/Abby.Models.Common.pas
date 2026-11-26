// Extras of Abby.Models.Common.
//#interface
/// <summary>"name: message" for each requirement, joined by "; ".</summary>
function AbbyRequirementsText(const ARequirements: TAbbyFinalizeRequirementArray): string;
//#implementation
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
