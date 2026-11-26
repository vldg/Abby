unit Abby.Api.Company;

{
  Company group of the Abby API.
  ------------------------------
  One operation: GET /v2/company/me. It is the way to check an API key: a
  401 says the key is missing, invalid or revoked, and a 402 that the
  company's plan has no API access.

  Resource conventions, which the generated groups will follow: one class
  per group, over a TAbbyClient it does not own, with one method per
  operation that returns the group's model records.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  Abby.Client, Abby.Models.Company;

type
  TAbbyCompanyApi = class
  private
    FClient: TAbbyClient;
  public
    constructor Create(AClient: TAbbyClient);
    /// <summary>The company and the user of the API key, and the e-invoicing state.</summary>
    /// <exception cref="EAbbyApi">aekAuthentication when the key is refused.</exception>
    function GetMe: TAbbyMe;
    property Client: TAbbyClient read FClient;
  end;

implementation

uses
  Abby.Types;

constructor TAbbyCompanyApi.Create(AClient: TAbbyClient);
begin
  inherited Create;
  if not Assigned(AClient) then
    raise EAbby.Create('TAbbyCompanyApi needs a TAbbyClient');
  FClient := AClient;
end;

function TAbbyCompanyApi.GetMe: TAbbyMe;
begin
  Result := TAbbyMe.FromJson(FClient.Get('/v2/company/me'));
end;

end.
