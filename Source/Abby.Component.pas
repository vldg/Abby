unit Abby.Component;

{
  The non-visual TAbby component.
  -------------------------------
  A TComponent that builds and holds a TAbbyApi, so that a VCL or LCL
  application drops one component on its form and calls

    Abby1.Api.Company.GetMe

  without building a client. The published settings carry no secret: the
  API key comes from the OnGetApiKey event at each request, so that the
  application keeps it where it wants (a vault, the Windows credential
  store) and nothing writes it to the form file.

  The transport is chosen by name from the registry (TransportName, empty
  for the compiler's native one), or assigned directly (Transport), as the
  tests do. Each setting change scraps the built API: the next access to
  Api rebuilds it. Do not keep a reference to Api across a setting change.

  RunAsync sends work to a background thread; an EAbby it raises reaches
  OnError on the main thread (Abby.Async).

  Only API keys for now: OAuth (phase 5 of the proposal) would add an
  AuthMode beside them.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Classes, Abby.Types, Abby.Http, Abby.Auth, Abby.Client, Abby.Api, Abby.Async;

type
  /// <summary>An EAbby that ended an async call, on the main thread.</summary>
  TAbbyErrorEvent = procedure(Sender: TObject; const AError: EAbby) of object;

  TAbby = class;

  /// <summary>One RunAsync call of a component: bookkeeping only.</summary>
  TAbbyComponentCall = class
  private
    FOwner: TAbby;
    FFinished: Boolean;
    procedure CallDone(ASender: TObject; const AError: EAbby);
  end;

  /// <summary>
  ///   The Abby SDK as one component: the groups hang off its Api property,
  ///   the API key is asked of OnGetApiKey.
  /// </summary>
  TAbby = class(TComponent)
  private
    FBaseURL: string;
    FTransportName: string;
    FTimeoutMs: Integer;
    FMaxRetries: Integer;
    FTransport: IAbbyHttpTransport;
    FClient: TAbbyApi;
    FOnGetApiKey: TAbbyApiKeyEvent;
    FOnLog: TAbbyLogEvent;
    FOnError: TAbbyErrorEvent;
    FCalls: array of TAbbyComponentCall;
    procedure ScrapClient;
    function BuildClient: TAbbyApi;
    function TransportOf: IAbbyHttpTransport;
    procedure HandleApiKey(Sender: TObject; var AApiKey: string);
    procedure HandleLog(Sender: TObject; const ALine: string);
    procedure CleanCalls;
    procedure SetBaseURL(const AValue: string);
    procedure SetTransportName(const AValue: string);
    procedure SetTimeoutMs(AValue: Integer);
    procedure SetMaxRetries(AValue: Integer);
    procedure SetTransport(const AValue: IAbbyHttpTransport);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    /// <summary>The API, built at first access; every setting change scraps it.</summary>
    /// <exception cref="EAbby">TransportName names a transport that is not linked.</exception>
    function Api: TAbbyApi;
    /// <summary>
    ///   Runs AWork on a background thread; when it raises EAbby, OnError
    ///   gets it on the main thread. Do not free the component while calls
    ///   are under way: Destroy waits, briefly.
    /// </summary>
    procedure RunAsync(const AWork: TAbbyWorkMethod);
    /// <summary>The transport to use instead of the registry's, as the tests do.</summary>
    property Transport: IAbbyHttpTransport read FTransport write SetTransport;
    /// <summary>The API the component holds, nil until Api was asked for.</summary>
    property Client: TAbbyApi read FClient;
  published
    /// <summary>The base of every URL; empty keeps cAbbyBaseURL.</summary>
    property BaseURL: string read FBaseURL write SetBaseURL;
    /// <summary>A transport of the registry (cAbbyTransportDelphi, Fpc, Indy); empty keeps the default.</summary>
    property TransportName: string read FTransportName write SetTransportName;
    /// <summary>The deadline of each attempt, in ms; 0 keeps the client's.</summary>
    property TimeoutMs: Integer read FTimeoutMs write SetTimeoutMs default 0;
    /// <summary>The retries after a 429 or a server error; -1 keeps the client's 3.</summary>
    property MaxRetries: Integer read FMaxRetries write SetMaxRetries default -1;
    /// <summary>The API key, asked again at each request (on the thread that sends it).</summary>
    property OnGetApiKey: TAbbyApiKeyEvent read FOnGetApiKey write FOnGetApiKey;
    /// <summary>Method, path without the query, status, duration: never a header or a body.</summary>
    property OnLog: TAbbyLogEvent read FOnLog write FOnLog;
    /// <summary>An async call failed; on the main thread.</summary>
    property OnError: TAbbyErrorEvent read FOnError write FOnError;
  end;

implementation

{ TAbby }

constructor TAbby.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTimeoutMs := 0;
  FMaxRetries := -1;
end;

destructor TAbby.Destroy;
var
  I: Integer;
  LDeadline: Int64;
begin
  // One bounded pump for the calls to come home: CheckSynchronize runs the
  // deliveries of the calls whose work already ended.
  CleanCalls;
  LDeadline := TThread.GetTickCount64 + 2000;
  while (Length(FCalls) > 0) and (TThread.GetTickCount64 < LDeadline)
    and (TThread.CurrentThread.ThreadID = MainThreadID) do
  begin
    {$IFDEF FPC}
    CheckSynchronize(25);
    {$ELSE}
    Sleep(25);
    CheckSynchronize;
    {$ENDIF}
    CleanCalls;
  end;
  // Still unfinished: detach, so that OnError never fires on a dead
  // component. The wrappers stay allocated on purpose: their threads still
  // write through them.
  for I := 0 to High(FCalls) do
    FCalls[I].FOwner := nil;
  ScrapClient;
  inherited;
end;

procedure TAbby.ScrapClient;
begin
  FreeAndNil(FClient);
end;

procedure TAbby.SetBaseURL(const AValue: string);
begin
  if FBaseURL <> AValue then
  begin
    FBaseURL := AValue;
    ScrapClient;
  end;
end;

procedure TAbby.SetTransportName(const AValue: string);
begin
  if FTransportName <> AValue then
  begin
    FTransportName := AValue;
    ScrapClient;
  end;
end;

procedure TAbby.SetTimeoutMs(AValue: Integer);
begin
  if FTimeoutMs <> AValue then
  begin
    FTimeoutMs := AValue;
    ScrapClient;
  end;
end;

procedure TAbby.SetMaxRetries(AValue: Integer);
begin
  if FMaxRetries <> AValue then
  begin
    FMaxRetries := AValue;
    ScrapClient;
  end;
end;

procedure TAbby.SetTransport(const AValue: IAbbyHttpTransport);
begin
  if FTransport <> AValue then
  begin
    FTransport := AValue;
    ScrapClient;
  end;
end;

function TAbby.TransportOf: IAbbyHttpTransport;
begin
  if FTransport <> nil then
    Result := FTransport
  else if FTransportName = '' then
    Result := TAbbyHttpTransports.CreateDefault
  else
    Result := TAbbyHttpTransports.CreateTransport(FTransportName);
end;

procedure TAbby.HandleApiKey(Sender: TObject; var AApiKey: string);
begin
  if Assigned(FOnGetApiKey) then
    FOnGetApiKey(Self, AApiKey);
end;

procedure TAbby.HandleLog(Sender: TObject; const ALine: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, ALine);
end;

function TAbby.BuildClient: TAbbyApi;
begin
  Result := TAbbyApi.Create(TAbbyApiKeyAuth.Create(HandleApiKey), TransportOf);
  if FBaseURL <> '' then
    Result.BaseURL := FBaseURL;
  if FTimeoutMs > 0 then
    Result.TimeoutMs := FTimeoutMs;
  if FMaxRetries >= 0 then
    Result.MaxRetries := FMaxRetries;
  Result.OnLog := HandleLog;
end;

function TAbby.Api: TAbbyApi;
begin
  if FClient = nil then
    FClient := BuildClient;
  Result := FClient;
end;

procedure TAbby.CleanCalls;
var
  I, J: Integer;
begin
  J := 0;
  for I := 0 to High(FCalls) do
  begin
    if FCalls[I].FFinished then
    begin
      // Detach first: the finished thread no longer mentions this wrapper.
      FCalls[I].FOwner := nil;
      FCalls[I].Free;
    end
    else
    begin
      // Keep it, packed to the front: its thread will still call it.
      FCalls[J] := FCalls[I];
      Inc(J);
    end;
  end;
  SetLength(FCalls, J);
end;

procedure TAbby.RunAsync(const AWork: TAbbyWorkMethod);
var
  LCall: TAbbyComponentCall;
begin
  CleanCalls;
  LCall := TAbbyComponentCall.Create;
  LCall.FOwner := Self;
  SetLength(FCalls, Length(FCalls) + 1);
  FCalls[High(FCalls)] := LCall;
  TAbbyAsync.Run(AWork, LCall.CallDone);
end;

{ TAbbyComponentCall }

procedure TAbbyComponentCall.CallDone(ASender: TObject; const AError: EAbby);
begin
  // On the main thread, through TAbbyAsync. The thread frees itself after
  // this returns, so nothing here may touch ASender.
  if (FOwner <> nil) and Assigned(FOwner.FOnError) and (AError <> nil) then
    FOwner.FOnError(FOwner, AError);
  FFinished := True;
end;

end.
