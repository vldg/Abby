unit Abby.Api;

{
  The whole Abby API behind one object.
  -------------------------------------
  TAbbyApi is a TAbbyClient that also owns one resource object per API
  group:

    Api := TAbbyApi.Create('suk_...');
    try
      Me := Api.Company.GetMe;
    finally
      Api.Free;
    end;

  An application that wants to link only some groups can instead create a
  TAbbyClient and the group classes it needs (TAbbyCompanyApi...).

  This unit links the compiler's native transport (Abby.Http.Delphi or
  Abby.Http.Fpc), so that the default transport always exists.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  Abby.Http, Abby.Auth, Abby.Client, Abby.Api.Company;

type
  TAbbyApi = class(TAbbyClient)
  private
    FCompany: TAbbyCompanyApi;
  public
    constructor Create(const AAuth: IAbbyAuth; const ATransport: IAbbyHttpTransport = nil); overload;
    /// <summary>A client authenticated by an API key kept in memory.</summary>
    constructor Create(const AApiKey: string; const ATransport: IAbbyHttpTransport = nil); overload;
    destructor Destroy; override;
    property Company: TAbbyCompanyApi read FCompany;
  end;

implementation

uses
  {$IFDEF FPC}
  Abby.Http.Fpc;
  {$ELSE}
  Abby.Http.Delphi;
  {$ENDIF}

constructor TAbbyApi.Create(const AAuth: IAbbyAuth; const ATransport: IAbbyHttpTransport);
begin
  inherited Create(AAuth, ATransport);
  FCompany := TAbbyCompanyApi.Create(Self);
end;

constructor TAbbyApi.Create(const AApiKey: string; const ATransport: IAbbyHttpTransport);
begin
  Create(TAbbyApiKeyAuth.Create(AApiKey), ATransport);
end;

destructor TAbbyApi.Destroy;
begin
  FCompany.Free;
  inherited;
end;

end.
