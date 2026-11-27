unit Abby.Client;

{
  Request pipeline of the Abby SDK.
  ---------------------------------
  TAbbyClient sends every request of the API through one path, written once
  whatever the transport:

    defaults (Accept, User-Agent, timeout)
      -> credentials (IAbbyAuth, before each attempt, API host only)
      -> optional throttle (off by default: Abby publishes no quota)
      -> transport
      -> 2xx: the response; otherwise retry or EAbbyApi

  Retries:
    - 429 is retried for every method, POST and PATCH included: the server
      refused it before doing anything. The wait is Retry-After, else the
      body's retryAfterSeconds, else 1, 2, 4 s.
    - 500, 502, 503 and 504 are retried the same way for GET, HEAD, OPTIONS,
      PUT and DELETE only. Abby has no idempotency keys, and many PATCH
      routes are state changes (finalize, sign): neither POST nor PATCH is
      ever resent after a server error.
    - A transport failure is never retried. On a request that is not
      idempotent it raises with OutcomeUnknown = True.
    - A 401 asks IAbbyAuth.Refresh once.
    - Retries stop after MaxRetries, or once a wait would exceed MaxWaitMs.
    - A raw body and file parts are rewound before each attempt.

  Credentials go to the API host only. A request to another host, such as
  the S3 URL a theme asset upload returns, is sent without them.

  Logging: OnLog gets one line per attempt (method, path without the query,
  status, duration), never a header or a body.

  Threads: once configured, a client may serve several threads at once; the
  throttle is shared under a lock. Do not change its settings while requests
  run. OnLog runs on the thread that sends the request.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Classes, SyncObjs, Abby.Types, Abby.Json, Abby.Http, Abby.Auth;

const
  cAbbyBaseURL = 'https://api.abby.fr';
  // The release, as in version.txt; Test-PackageProjectConventions keeps them equal.
  cAbbySdkVersion = '1.0.0';
  cAbbyUserAgent = 'AbbyDelphiSDK/' + cAbbySdkVersion;

type
  TAbbyErrorKind = (
    /// <summary>A status the SDK does not classify, or an unreadable response.</summary>
    aekUnexpected,
    /// <summary>400 or 422: the request itself is wrong, or a business rule refuses it.</summary>
    aekValidation,
    /// <summary>401: the API key is missing, invalid or revoked.</summary>
    aekAuthentication,
    /// <summary>402: the company's plan has no API access; see PlanCode and UpgradeUrl.</summary>
    aekPayment,
    /// <summary>403: a missing scope (Code "insufficient_scope") or a plan feature.</summary>
    aekPermission,
    aekNotFound,
    /// <summary>409: the request conflicts with the resource's current state.</summary>
    aekConflict,
    /// <summary>410: a single-use resource has expired.</summary>
    aekGone,
    /// <summary>429 after the retries, or with a wait above MaxWaitMs; see RetryAfterMs.</summary>
    aekRateLimited,
    /// <summary>5xx.</summary>
    aekServer);

  /// <summary>One entry of a 400 "Validation failed" answer.</summary>
  TAbbyValidationError = record
    /// <summary>The request property at fault, such as "email".</summary>
    Prop: string;
    /// <summary>The value the server refused, as JSON text; empty when absent.</summary>
    Value: string;
    /// <summary>The rules broken, such as "isEmail" or "whitelistValidation".</summary>
    Rules: TAbbyStringArray;
    /// <summary>The message of each rule, in the same order.</summary>
    Messages: TAbbyStringArray;
  end;

  TAbbyValidationErrorArray = array of TAbbyValidationError;

  /// <summary>The API answered with an error status, or with an unreadable body.</summary>
  /// <remarks>
  ///   Abby errors carry statusCode, timestamp and path, and most add type,
  ///   message and sometimes data. A validation error adds errors[], and a 402
  ///   adds data.code, data.agentMessage and data.upgradeUrl. All are read; a
  ///   body that is not JSON becomes ApiMessage.
  /// </remarks>
  EAbbyApi = class(EAbby)
  private
    FStatus: Integer;
    FKind: TAbbyErrorKind;
    FErrorType: string;
    FCode: string;
    FApiMessage: string;
    FAgentMessage: string;
    FUpgradeUrl: string;
    FData: string;
    FTimestamp: string;
    FValidationErrors: TAbbyValidationErrorArray;
    FMethod: string;
    FPath: string;
    FRetryAfterMs: Integer;
    procedure ReadBody(const AText: string);
    procedure ReadValidationErrors(const AErrors: IAbbyJson);
    function BuildMessage: string;
  public
    constructor CreateFromResponse(const AMethod, APath: string;
      const AResponse: IAbbyHttpResponse; ARetryAfterMs: Integer = 0);
    constructor CreateUnreadable(const AMethod, APath: string; AStatus: Integer;
      const AReason: string);
    property Status: Integer read FStatus;
    property Kind: TAbbyErrorKind read FKind;
    /// <summary>The "type" member: rsc_error, authentication_error, api_error, urssaf_error.</summary>
    property ErrorType: string read FErrorType;
    /// <summary>
    ///   A machine-readable code: data.code ("PLAN_UPGRADE_REQUIRED"), a
    ///   "code" member, or a message that is one ("insufficient_scope").
    /// </summary>
    property Code: string read FCode;
    /// <summary>The server's explanation, as it sent it (often in French).</summary>
    property ApiMessage: string read FApiMessage;
    /// <summary>For a 402, the explanation in English meant for programs.</summary>
    property AgentMessage: string read FAgentMessage;
    /// <summary>For a 402, the page where the plan can be upgraded.</summary>
    property UpgradeUrl: string read FUpgradeUrl;
    /// <summary>The "data" member, as JSON text; empty when absent.</summary>
    property Data: string read FData;
    /// <summary>The server's "timestamp", as it sent it.</summary>
    property Timestamp: string read FTimestamp;
    /// <summary>For a 400 "Validation failed", one entry per property at fault.</summary>
    property ValidationErrors: TAbbyValidationErrorArray read FValidationErrors;
    property Method: string read FMethod;
    /// <summary>The path below the base URL, without the query.</summary>
    property Path: string read FPath;
    /// <summary>For a 429 or a 503, how long the server asked to wait; 0 when unknown.</summary>
    property RetryAfterMs: Integer read FRetryAfterMs;
  end;

  TAbbyLogEvent = procedure(Sender: TObject; const ALine: string) of object;

  TAbbyClient = class
  private
    FAuth: IAbbyAuth;
    FTransport: IAbbyHttpTransport;
    FClock: IAbbyClock;
    FLock: TCriticalSection;
    FBaseURL: string;
    FUserAgent: string;
    FTimeoutMs: Integer;
    FMaxRetries: Integer;
    FMaxWaitMs: Integer;
    FRateLimitRequests: Integer;
    FRateLimitWindowMs: Integer;
    FSent: array of Int64;
    FOnLog: TAbbyLogEvent;
    procedure SetBaseURL(const AValue: string);
    procedure SetClock(const AValue: IAbbyClock);
    procedure SetTransport(const AValue: IAbbyHttpTransport);
    procedure Log(const ALine: string);
    procedure Throttle;
    function ServerDelayMs(const AResponse: IAbbyHttpResponse): Integer;
    function RetryDelayMs(const AResponse: IAbbyHttpResponse; ARetries: Integer): Integer;
    function DisplayPath(const AURL: string): string;
  public
    /// <summary>
    ///   ATransport nil takes TAbbyHttpTransports.CreateDefault: the native
    ///   transport of the compiler, when its unit is linked.
    /// </summary>
    /// <exception cref="EAbby">AAuth is nil, or no transport is linked.</exception>
    constructor Create(const AAuth: IAbbyAuth; const ATransport: IAbbyHttpTransport = nil);
    destructor Destroy; override;

    /// <summary>The absolute URL of a path below BaseURL, with its query string.</summary>
    function UrlFor(const APath: string; const AQuery: string = ''): string;
    /// <summary>True for a URL on the API host, the only one that gets the credentials.</summary>
    function IsApiUrl(const AURL: string): Boolean;
    /// <summary>A request on a path below BaseURL, to fill (body, headers) before Execute.</summary>
    function NewRequest(const AMethod, APath: string; const AQuery: string = ''): TAbbyHttpRequest;
    /// <summary>Sends a request through the whole pipeline.</summary>
    /// <returns>The 2xx response.</returns>
    /// <exception cref="EAbbyApi">Any other status, after the retries.</exception>
    /// <exception cref="EAbbyTransport">No response: network, TLS, timeout.</exception>
    function Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
    /// <summary>As Execute, and parses the response; nil for an empty body.</summary>
    function ExecuteJson(const ARequest: TAbbyHttpRequest): IAbbyJson;
    /// <summary>Sends ABody, when given, as application/json; without it, no Content-Type.</summary>
    function Send(const AMethod, APath: string; const AQuery: string = '';
      const ABody: IAbbyJson = nil): IAbbyHttpResponse;
    /// <summary>As Send, and parses the response; nil for an empty body (204).</summary>
    function SendJson(const AMethod, APath: string; const AQuery: string = '';
      const ABody: IAbbyJson = nil): IAbbyJson;
    function Get(const APath: string; const AQuery: string = ''): IAbbyJson;

    /// <summary>Default cAbbyBaseURL.</summary>
    property BaseURL: string read FBaseURL write SetBaseURL;
    property UserAgent: string read FUserAgent write FUserAgent;
    /// <summary>Deadline of each attempt; default 30 000 ms.</summary>
    property TimeoutMs: Integer read FTimeoutMs write FTimeoutMs;
    /// <summary>Retries after a 429 or a server error; default 3.</summary>
    property MaxRetries: Integer read FMaxRetries write FMaxRetries;
    /// <summary>Longest wait before a retry; beyond it the error is raised. Default 10 000 ms.</summary>
    property MaxWaitMs: Integer read FMaxWaitMs write FMaxWaitMs;
    /// <summary>
    ///   Requests allowed per window; 0, the default, disables the client-side
    ///   throttle, since Abby publishes no quota.
    /// </summary>
    property RateLimitRequests: Integer read FRateLimitRequests write FRateLimitRequests;
    /// <summary>Default 1 000 ms.</summary>
    property RateLimitWindowMs: Integer read FRateLimitWindowMs write FRateLimitWindowMs;
    property Auth: IAbbyAuth read FAuth;
    /// <summary>nil restores the default transport.</summary>
    property Transport: IAbbyHttpTransport read FTransport write SetTransport;
    /// <summary>nil restores the system clock. Tests inject one that records waits.</summary>
    property Clock: IAbbyClock read FClock write SetClock;
    property OnLog: TAbbyLogEvent read FOnLog write FOnLog;
  end;

function AbbyErrorKindOfStatus(AStatus: Integer): TAbbyErrorKind;

implementation

function AbbyErrorKindOfStatus(AStatus: Integer): TAbbyErrorKind;
begin
  case AStatus of
    400, 422: Result := aekValidation;
    401: Result := aekAuthentication;
    402: Result := aekPayment;
    403: Result := aekPermission;
    404: Result := aekNotFound;
    409: Result := aekConflict;
    410: Result := aekGone;
    429: Result := aekRateLimited;
    500..599: Result := aekServer;
  else
    Result := aekUnexpected;
  end;
end;

function IsIdempotent(const AMethod: string): Boolean;
begin
  Result := (AMethod = 'GET') or (AMethod = 'HEAD') or (AMethod = 'OPTIONS')
    or (AMethod = 'PUT') or (AMethod = 'DELETE');
end;

function IsRetryableServerError(AStatus: Integer): Boolean;
begin
  Result := (AStatus = 500) or (AStatus = 502) or (AStatus = 503) or (AStatus = 504);
end;

/// <summary>"insufficient_scope", "billing.email.too_many": a code rather than a sentence.</summary>
function LooksLikeCode(const AText: string): Boolean;
var
  I: Integer;
begin
  Result := AText <> '';
  for I := 1 to Length(AText) do
    if not (((AText[I] >= 'a') and (AText[I] <= 'z')) or ((AText[I] >= 'A') and (AText[I] <= 'Z'))
      or ((AText[I] >= '0') and (AText[I] <= '9')) or (AText[I] = '_') or (AText[I] = '.')) then
      Exit(False);
end;

function MemberText(const AObject: IAbbyJson; const AName: string): string;
var
  LValue: IAbbyJson;
begin
  Result := '';
  if not Assigned(AObject) or not AObject.IsObject then
    Exit;
  LValue := AObject.Find(AName);
  if not Assigned(LValue) or LValue.IsNull then
    Exit;
  if LValue.IsObject or LValue.IsArray then
    Result := LValue.ToJson
  else
    Result := LValue.AsString;
end;

/// <summary>Parses AText as a JSON object; nil when it is not one.</summary>
function TryParseObject(const AText: string): IAbbyJson;
begin
  Result := nil;
  if Trim(AText) = '' then
    Exit;
  try
    Result := TAbbyJson.Parse(AText);
  except
    on EAbbyJson do
      Result := nil;
  end;
  if Assigned(Result) and not Result.IsObject then
    Result := nil;
end;

{ EAbbyApi }

constructor EAbbyApi.CreateFromResponse(const AMethod, APath: string;
  const AResponse: IAbbyHttpResponse; ARetryAfterMs: Integer);
begin
  FMethod := AMethod;
  FPath := APath;
  FStatus := AResponse.Status;
  FKind := AbbyErrorKindOfStatus(FStatus);
  FRetryAfterMs := ARetryAfterMs;
  ReadBody(AResponse.BodyText);
  inherited Create(BuildMessage);
end;

constructor EAbbyApi.CreateUnreadable(const AMethod, APath: string; AStatus: Integer;
  const AReason: string);
begin
  FMethod := AMethod;
  FPath := APath;
  FStatus := AStatus;
  FKind := aekUnexpected;
  FApiMessage := AReason;
  inherited CreateFmt('%s %s returned an unreadable response (HTTP %d): %s',
    [AMethod, APath, AStatus, AReason]);
end;

procedure EAbbyApi.ReadBody(const AText: string);
var
  LJson, LData, LMessage: IAbbyJson;
begin
  LJson := TryParseObject(AText);
  if not Assigned(LJson) then
  begin
    FApiMessage := Copy(Trim(AText), 1, 500);
    Exit;
  end;
  FErrorType := MemberText(LJson, 'type');
  FTimestamp := MemberText(LJson, 'timestamp');
  FCode := MemberText(LJson, 'code');
  LMessage := LJson.Find('message');
  if Assigned(LMessage) and LMessage.IsArray then
    // Some frameworks answer a validation failure with an array of messages.
    FApiMessage := LMessage.ToJson
  else
    FApiMessage := MemberText(LJson, 'message');
  if FApiMessage = '' then
    FApiMessage := MemberText(LJson, 'error');
  LData := LJson.Find('data');
  if Assigned(LData) and not LData.IsNull then
  begin
    FData := LData.ToJson;
    if LData.IsObject then
    begin
      if MemberText(LData, 'code') <> '' then
        FCode := MemberText(LData, 'code');
      FAgentMessage := MemberText(LData, 'agentMessage');
      FUpgradeUrl := MemberText(LData, 'upgradeUrl');
      // The 402 body carries its French message in data.message.
      if FApiMessage = '' then
        FApiMessage := MemberText(LData, 'message');
    end;
  end;
  if (FCode = '') and LooksLikeCode(FApiMessage) then
    FCode := FApiMessage;
  ReadValidationErrors(LJson.Find('errors'));
end;

procedure EAbbyApi.ReadValidationErrors(const AErrors: IAbbyJson);
var
  LItem, LConstraints: IAbbyJson;
  LError: TAbbyValidationError;
  I, J: Integer;
begin
  FValidationErrors := nil;
  if not Assigned(AErrors) or not AErrors.IsArray then
    Exit;
  for I := 0 to AErrors.Count - 1 do
  begin
    LItem := AErrors.Item(I);
    if not LItem.IsObject then
      Continue;
    LError.Prop := MemberText(LItem, 'property');
    LError.Value := '';
    if Assigned(LItem.Find('value')) then
      LError.Value := LItem.Find('value').ToJson;
    LError.Rules := nil;
    LError.Messages := nil;
    LConstraints := LItem.Find('constraints');
    if Assigned(LConstraints) and LConstraints.IsObject then
    begin
      SetLength(LError.Rules, LConstraints.Count);
      SetLength(LError.Messages, LConstraints.Count);
      for J := 0 to LConstraints.Count - 1 do
      begin
        LError.Rules[J] := LConstraints.Name(J);
        if LConstraints.Item(J).IsObject or LConstraints.Item(J).IsArray then
          LError.Messages[J] := LConstraints.Item(J).ToJson
        else
          LError.Messages[J] := LConstraints.Item(J).AsString;
      end;
    end;
    SetLength(FValidationErrors, Length(FValidationErrors) + 1);
    FValidationErrors[High(FValidationErrors)] := LError;
  end;
end;

function EAbbyApi.BuildMessage: string;
const
  cShown = 3;
var
  LDetails: string;
  I, J: Integer;
begin
  Result := Format('%s %s failed: HTTP %d', [FMethod, FPath, FStatus]);
  if (FCode <> '') and (FCode <> FApiMessage) then
    Result := Result + ' ' + FCode;
  if FAgentMessage <> '' then
    Result := Result + ': ' + FAgentMessage
  else if FApiMessage <> '' then
    Result := Result + ': ' + FApiMessage;
  // The rejected values stay out of the message: they may be personal data.
  LDetails := '';
  for I := 0 to High(FValidationErrors) do
  begin
    if I = cShown then
    begin
      LDetails := LDetails + Format('; and %d more', [Length(FValidationErrors) - cShown]);
      Break;
    end;
    if LDetails <> '' then
      LDetails := LDetails + '; ';
    LDetails := LDetails + FValidationErrors[I].Prop;
    for J := 0 to High(FValidationErrors[I].Messages) do
    begin
      if J = 0 then
        LDetails := LDetails + ': '
      else
        LDetails := LDetails + ', ';
      LDetails := LDetails + FValidationErrors[I].Messages[J];
    end;
  end;
  if LDetails <> '' then
    Result := Result + ' (' + LDetails + ')';
end;

{ TAbbyClient }

constructor TAbbyClient.Create(const AAuth: IAbbyAuth; const ATransport: IAbbyHttpTransport);
begin
  inherited Create;
  if not Assigned(AAuth) then
    raise EAbby.Create('TAbbyClient needs an IAbbyAuth, such as TAbbyApiKeyAuth');
  FAuth := AAuth;
  FLock := TCriticalSection.Create;
  SetTransport(ATransport);
  SetClock(nil);
  FBaseURL := cAbbyBaseURL;
  FUserAgent := cAbbyUserAgent;
  FTimeoutMs := 30000;
  FMaxRetries := 3;
  FMaxWaitMs := 10000;
  FRateLimitRequests := 0;
  FRateLimitWindowMs := 1000;
end;

destructor TAbbyClient.Destroy;
begin
  FLock.Free;
  inherited;
end;

procedure TAbbyClient.SetBaseURL(const AValue: string);
begin
  FBaseURL := AValue;
  while (FBaseURL <> '') and (FBaseURL[Length(FBaseURL)] = '/') do
    Delete(FBaseURL, Length(FBaseURL), 1);
end;

procedure TAbbyClient.SetClock(const AValue: IAbbyClock);
begin
  if Assigned(AValue) then
    FClock := AValue
  else
    FClock := TAbbySystemClock.Create;
end;

procedure TAbbyClient.SetTransport(const AValue: IAbbyHttpTransport);
begin
  if Assigned(AValue) then
    FTransport := AValue
  else
    FTransport := TAbbyHttpTransports.CreateDefault;
end;

procedure TAbbyClient.Log(const ALine: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, ALine);
end;

function TAbbyClient.UrlFor(const APath, AQuery: string): string;
begin
  Result := FBaseURL;
  if (APath = '') or (APath[1] <> '/') then
    Result := Result + '/';
  Result := Result + APath;
  if AQuery <> '' then
    Result := Result + '?' + AQuery;
end;

function TAbbyClient.IsApiUrl(const AURL: string): Boolean;
var
  LNext: Char;
begin
  // The base URL must be followed by a path, a query or nothing, so that
  // https://api.abby.fr.example.com never passes for the API host.
  Result := (FBaseURL <> '') and SameText(Copy(AURL, 1, Length(FBaseURL)), FBaseURL);
  if Result and (Length(AURL) > Length(FBaseURL)) then
  begin
    LNext := AURL[Length(FBaseURL) + 1];
    Result := (LNext = '/') or (LNext = '?') or (LNext = '#');
  end;
end;

function TAbbyClient.NewRequest(const AMethod, APath, AQuery: string): TAbbyHttpRequest;
begin
  Result := TAbbyHttpRequest.Create(UpperCase(AMethod), UrlFor(APath, AQuery));
end;

function TAbbyClient.DisplayPath(const AURL: string): string;
var
  LQuery, LScheme, I: Integer;
begin
  Result := AURL;
  LQuery := Pos('?', Result);
  if LQuery > 0 then
    Result := Copy(Result, 1, LQuery - 1);
  if IsApiUrl(Result) then
    Exit(Copy(Result, Length(FBaseURL) + 1, MaxInt));
  // Another host: keep the path after it.
  LScheme := Pos('://', Result);
  if LScheme > 0 then
    for I := LScheme + 3 to Length(Result) do
      if Result[I] = '/' then
        Exit(Copy(Result, I, MaxInt));
end;

procedure TAbbyClient.Throttle;
var
  LNow, LWait: Int64;
  LKept, I: Integer;
begin
  if FRateLimitRequests <= 0 then
    Exit;
  while True do
  begin
    LWait := 0;
    FLock.Enter;
    try
      LNow := FClock.TickMs;
      // Forget the requests that left the window; FSent stays sorted.
      LKept := 0;
      for I := 0 to High(FSent) do
        if FSent[I] > LNow - FRateLimitWindowMs then
        begin
          FSent[LKept] := FSent[I];
          Inc(LKept);
        end;
      SetLength(FSent, LKept);
      if LKept >= FRateLimitRequests then
        // Wait until the oldest request that still counts leaves the window.
        LWait := FSent[LKept - FRateLimitRequests] + FRateLimitWindowMs - LNow
      else
      begin
        SetLength(FSent, LKept + 1);
        FSent[LKept] := LNow;
      end;
    finally
      FLock.Leave;
    end;
    if LWait <= 0 then
      Exit;
    if LWait > MaxInt then
      LWait := MaxInt;
    FClock.SleepMs(Integer(LWait));
  end;
end;

function TAbbyClient.ServerDelayMs(const AResponse: IAbbyHttpResponse): Integer;
var
  LSeconds, LDelay: Int64;
  LBody: IAbbyJson;
begin
  LDelay := -1;
  if TryStrToInt64(Trim(AResponse.Header('retry-after')), LSeconds) and (LSeconds >= 0) then
    LDelay := LSeconds * 1000
  else
  begin
    // A 503 body may carry the wait: {"retryAfterSeconds": 30}.
    LBody := TryParseObject(AResponse.BodyText);
    if Assigned(LBody) and Assigned(LBody.Find('retryAfterSeconds')) then
      try
        LSeconds := LBody.GetInt64('retryAfterSeconds', -1);
        if LSeconds >= 0 then
          LDelay := LSeconds * 1000;
      except
        on EAbbyJson do
          LDelay := -1;
      end;
  end;
  if LDelay > MaxInt then
    LDelay := MaxInt;
  Result := Integer(LDelay);
end;

function TAbbyClient.RetryDelayMs(const AResponse: IAbbyHttpResponse; ARetries: Integer): Integer;
var
  LDelay: Int64;
begin
  LDelay := ServerDelayMs(AResponse);
  if LDelay < 0 then
    LDelay := Int64(1000) shl ARetries;
  if LDelay > MaxInt then
    LDelay := MaxInt;
  Result := Integer(LDelay);
end;

function TAbbyClient.Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
var
  LRequest, LAttempt: TAbbyHttpRequest;
  LResponse: IAbbyHttpResponse;
  LPath, LLine: string;
  LBodyStart: Int64;
  LPartStarts: array of Int64;
  LRetries, LDelay, LStatus, I: Integer;
  LRefreshed, LIdempotent, LApiHost, LRetryable: Boolean;
  LStart: Int64;
begin
  Result := nil;
  LRequest := ARequest;
  LRequest.Method := UpperCase(LRequest.Method);
  LApiHost := IsApiUrl(LRequest.URL);
  if LApiHost and (LRequest.Header('Accept') = '') then
    LRequest.SetHeader('Accept', 'application/json');
  if (FUserAgent <> '') and (LRequest.Header('User-Agent') = '') then
    LRequest.SetHeader('User-Agent', FUserAgent);
  if LRequest.TimeoutMs = 0 then
    LRequest.TimeoutMs := FTimeoutMs;
  LPath := DisplayPath(LRequest.URL);
  LIdempotent := IsIdempotent(LRequest.Method);

  LBodyStart := 0;
  if Assigned(LRequest.Body) then
    LBodyStart := LRequest.Body.Position;
  SetLength(LPartStarts, Length(LRequest.Parts));
  for I := 0 to High(LRequest.Parts) do
    if LRequest.Parts[I].IsFile then
      LPartStarts[I] := LRequest.Parts[I].Stream.Position;

  LRetries := 0;
  LRefreshed := False;
  while True do
  begin
    // A real transport reads the body to its end: rewind it before each
    // attempt, or a retry would send nothing.
    if Assigned(LRequest.Body) then
      LRequest.Body.Position := LBodyStart;
    for I := 0 to High(LRequest.Parts) do
      if LRequest.Parts[I].IsFile then
        LRequest.Parts[I].Stream.Position := LPartStarts[I];

    LAttempt := LRequest;
    if LApiHost then
      FAuth.Authorize(LAttempt);
    Throttle;
    LStart := FClock.TickMs;
    try
      LResponse := FTransport.Execute(LAttempt);
    except
      on E: EAbbyTransport do
      begin
        E.OutcomeUnknown := not LIdempotent;
        Log(Format('%s %s failed after %d ms: %s', [LRequest.Method, LPath,
          FClock.TickMs - LStart, E.Cause]));
        raise;
      end;
    end;

    LStatus := LResponse.Status;
    LLine := Format('%s %s %d %d ms', [LRequest.Method, LPath, LStatus, FClock.TickMs - LStart]);
    if LRetries > 0 then
      LLine := LLine + Format(', retry %d', [LRetries]);
    Log(LLine);

    if (LStatus >= 200) and (LStatus < 300) then
      Exit(LResponse);

    if (LStatus = 401) and LApiHost and not LRefreshed and FAuth.Refresh then
    begin
      LRefreshed := True;
      Continue;
    end;

    LRetryable := (LStatus = 429) or (LIdempotent and IsRetryableServerError(LStatus));
    if LRetryable then
    begin
      LDelay := RetryDelayMs(LResponse, LRetries);
      if (LRetries < FMaxRetries) and (LDelay <= FMaxWaitMs) then
      begin
        Inc(LRetries);
        FClock.SleepMs(LDelay);
        Continue;
      end;
    end;

    LDelay := 0;
    if (LStatus = 429) or (LStatus = 503) then
    begin
      LDelay := ServerDelayMs(LResponse);
      if LDelay < 0 then
        LDelay := 0;
    end;
    raise EAbbyApi.CreateFromResponse(LRequest.Method, LPath, LResponse, LDelay);
  end;
end;

function TAbbyClient.Send(const AMethod, APath, AQuery: string;
  const ABody: IAbbyJson): IAbbyHttpResponse;
var
  LRequest: TAbbyHttpRequest;
  LStream: TBytesStream;
begin
  LRequest := NewRequest(AMethod, APath, AQuery);
  LStream := nil;
  try
    if Assigned(ABody) then
    begin
      LStream := TBytesStream.Create(ABody.ToUtf8);
      LRequest.Body := LStream;
      LRequest.SetHeader('Content-Type', 'application/json');
    end;
    Result := Execute(LRequest);
  finally
    LStream.Free;
  end;
end;

function ParseResponse(const AMethod, APath: string;
  const AResponse: IAbbyHttpResponse): IAbbyJson;
var
  LText: string;
begin
  Result := nil;
  LText := AResponse.BodyText;
  if Trim(LText) = '' then
    Exit;
  try
    Result := TAbbyJson.Parse(LText);
  except
    on E: EAbbyJson do
      raise EAbbyApi.CreateUnreadable(AMethod, APath, AResponse.Status, E.Message);
  end;
end;

function TAbbyClient.ExecuteJson(const ARequest: TAbbyHttpRequest): IAbbyJson;
begin
  Result := ParseResponse(UpperCase(ARequest.Method), DisplayPath(ARequest.URL), Execute(ARequest));
end;

function TAbbyClient.SendJson(const AMethod, APath, AQuery: string;
  const ABody: IAbbyJson): IAbbyJson;
begin
  Result := ParseResponse(UpperCase(AMethod), DisplayPath(UrlFor(APath)),
    Send(AMethod, APath, AQuery, ABody));
end;

function TAbbyClient.Get(const APath, AQuery: string): IAbbyJson;
begin
  Result := SendJson('GET', APath, AQuery);
end;

end.
