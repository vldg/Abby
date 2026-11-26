unit Abby.Auth;

{
  Authentication of the Abby SDK.
  -------------------------------
  IAbbyAuth adds the credentials to each attempt of a request. Two
  implementations are planned:
    - TAbbyApiKeyAuth, here: an API key, sent as "Authorization: Bearer
      <key>". Keys start with "suk_". They are made in the Abby app, under
      Settings > Integrations, shown once, never expire, and stay valid until
      revoked. A key belongs to one company and to the user who made it.
    - An OAuth 2.0 provider with PKCE, later, for applications that serve
      other Abby users. Its Refresh trades the refresh token after a 401.

  A key is a secret: it is never published, logged or quoted in an exception
  message. TAbbyApiKeyAuth can ask for it at each request through an event,
  so the application decides where it lives.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Http;

type
  IAbbyAuth = interface
    ['{B7A6182B-3580-4427-8FEA-7BA5A9C24B6D}']
    /// <summary>Adds the credentials to a request, before each attempt.</summary>
    /// <exception cref="EAbby">No credentials are available.</exception>
    procedure Authorize(var ARequest: TAbbyHttpRequest);
    /// <summary>
    ///   Called after a 401. True when new credentials were obtained, so that
    ///   one more attempt may succeed.
    /// </summary>
    function Refresh: Boolean;
  end;

  /// <summary>Gives the API key for the next request.</summary>
  /// <remarks>Runs on the thread that sends the request.</remarks>
  TAbbyApiKeyEvent = procedure(Sender: TObject; var AApiKey: string) of object;

  /// <summary>An Abby API key, sent as a Bearer token.</summary>
  TAbbyApiKeyAuth = class(TInterfacedObject, IAbbyAuth)
  private
    FApiKey: string;
    FOnGetApiKey: TAbbyApiKeyEvent;
  public
    /// <summary>A fixed key, kept in memory.</summary>
    constructor Create(const AApiKey: string); overload;
    /// <summary>A key asked of AOnGetApiKey at each request, and kept nowhere.</summary>
    constructor Create(AOnGetApiKey: TAbbyApiKeyEvent); overload;
    procedure Authorize(var ARequest: TAbbyHttpRequest);
    /// <summary>False: a refused API key cannot be renewed here.</summary>
    function Refresh: Boolean;
  end;

implementation

{ TAbbyApiKeyAuth }

constructor TAbbyApiKeyAuth.Create(const AApiKey: string);
begin
  inherited Create;
  FApiKey := AApiKey;
end;

constructor TAbbyApiKeyAuth.Create(AOnGetApiKey: TAbbyApiKeyEvent);
begin
  inherited Create;
  FOnGetApiKey := AOnGetApiKey;
end;

procedure TAbbyApiKeyAuth.Authorize(var ARequest: TAbbyHttpRequest);
var
  LApiKey: string;
begin
  LApiKey := FApiKey;
  if Assigned(FOnGetApiKey) then
    FOnGetApiKey(Self, LApiKey);
  LApiKey := Trim(LApiKey);
  if LApiKey = '' then
    raise EAbby.Create('No Abby API key: the request was not sent');
  ARequest.SetHeader('Authorization', 'Bearer ' + LApiKey);
end;

function TAbbyApiKeyAuth.Refresh: Boolean;
begin
  Result := False;
end;

end.
