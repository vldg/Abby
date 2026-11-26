unit Test.Abby.Transport;

{
  The contract of IAbbyHttpTransport, checked on a real transport.
  ----------------------------------------------------------------
  Against a local server bound to 127.0.0.1 on a port the system picks:
  nothing listens outside, and no request leaves the machine. The contract:
  no status raises; a network failure or an exceeded deadline raises
  EAbbyTransport; headers, raw body, form and parts arrive as sent;
  redirects are not followed.

  TestTransportContract is abstract: each transport derives from it and only
  creates itself, so every transport passes the same tests.

  Certificate refusal is not tested: it would need a local TLS server.

  On both compilers: the server is Indy's under Delphi, fphttpserver's
  under FreePascal, and the transport follows the compiler.
}

{$I Abby.inc}

interface

uses
  SysUtils, Classes, SyncObjs,
  {$IFDEF FPC}
  sockets, ssockets, fphttpserver, fpcunit, testregistry,
  {$ELSE}
  TestFramework, IdHTTPServer, IdContext, IdCustomHTTPServer,
  {$ENDIF}
  Abby.Types, Abby.Http
  {$IFDEF FPC}
  , Abby.Http.Fpc;
  {$ELSE}
  , Abby.Http.Indy, Abby.Http.Delphi;
  {$ENDIF}

type
  {$IFDEF FPC}
  /// <summary>fphttpserver's server, with the port it binds and its stop.</summary>
  TTestHttpServer = class(TFPHttpServer)
  private
    FInetServer: TInetServer;
  protected
    procedure DoConnect(Sender: TObject; Data: TSocketStream); override;
  public
    /// <summary>The listen socket, kept when the first connection is accepted.</summary>
    property CapturedSocket: TInetServer read FInetServer;
    procedure Stop;
    class function PickFreePort: Integer;
  end;

  /// <summary>Runs the server, whose start blocks in the accept loop.</summary>
  TTestHttpServerThread = class(TThread)
  private
    FServer: TTestHttpServer;
  protected
    procedure Execute; override;
  public
    constructor Create(AServer: TTestHttpServer);
  end;

  /// <summary>A local fphttpserver's server, keeping the last request received.</summary>
  TTestServer = class
  private
    FLock: TCriticalSection;
    FMethod: string;
    FDocument: string;
    FHeaders: TStringList;
    FBody: TBytes;
    FPort: Integer;
    FServer: TTestHttpServer;
    FThread: TTestHttpServerThread;
    procedure HandleRequest(Sender: TObject; var ARequest: TFPHTTPConnectionRequest;
      var AResponse: TFPHTTPConnectionResponse);
    function ServerListens: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    function URL(const APath: string): string;
    function Method: string;
    function Document: string;
    function Header(const AName: string): string;
    function Body: TBytes;
  end;
  {$ENDIF}

  {$IFNDEF FPC}
  /// <summary>A local Indy server that keeps a copy of the last request received.</summary>
  TTestServer = class
  private
    FServer: TIdHTTPServer;
    FLock: TCriticalSection;
    FMethod: string;
    FDocument: string;
    FHeaders: TStringList;
    FBody: TBytes;
    FPort: Integer;
    procedure HandleRequest(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
      AResponseInfo: TIdHTTPResponseInfo);
    procedure AcceptAuthentication(AContext: TIdContext; const AAuthType, AAuthData: string;
      var VUsername, VPassword: string; var VHandled: Boolean);
  public
    constructor Create;
    destructor Destroy; override;
    function URL(const APath: string): string;
    function Method: string;
    function Document: string;
    function Header(const AName: string): string;
    function Body: TBytes;
  end;
  {$ENDIF}

  TestTransportContract = class(TTestCase)
  protected
    FServer: TTestServer;
    FTransport: IAbbyHttpTransport;
    function CreateTransport: IAbbyHttpTransport; virtual; abstract;
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestStatusesDoNotRaise;
    procedure TestResponseBodyAndHeaders;
    procedure TestHeadersAndRawBodySent;
    procedure TestFormEncoded;
    procedure TestMultipart;
    procedure TestRedirectNotFollowed;
    procedure TestNetworkFailure;
    procedure TestTimeout;
  end;

  {$IFNDEF FPC}
  TestDelphiTransport = class(TestTransportContract)
  protected
    function CreateTransport: IAbbyHttpTransport; override;
  end;

  /// <summary>Indy ships with RAD Studio; this machine has no Indy for
  ///   FreePascal, so the test waits for indylaz to run there too.</summary>
  TestIndyTransport = class(TestTransportContract)
  protected
    function CreateTransport: IAbbyHttpTransport; override;
  end;
  {$ENDIF}

  {$IFDEF FPC}
  TestFpcTransport = class(TestTransportContract)
  protected
    function CreateTransport: IAbbyHttpTransport; override;
  end;
  {$ENDIF}

implementation

uses
  Test.Abby.Support;

const
  cErrorBody = '{"error":"The access token is invalid","status":401}';

{$IFNDEF FPC}
{ TTestServer }

constructor TTestServer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FHeaders := TStringList.Create;
  FServer := TIdHTTPServer.Create(nil);
  FServer.OnCommandGet := HandleRequest;
  FServer.OnCommandOther := HandleRequest;
  // Indy knows only Basic and answers 401 to "Bearer": the test server
  // accepts every scheme, and the header stays readable.
  FServer.OnParseAuthentication := AcceptAuthentication;
  // Loopback only, and a port the system picks.
  with FServer.Bindings.Add do
  begin
    IP := '127.0.0.1';
    Port := 0;
  end;
  FServer.Active := True;
  FPort := FServer.Bindings[0].Port;
end;

destructor TTestServer.Destroy;
begin
  FServer.Active := False;
  FServer.Free;
  FHeaders.Free;
  FLock.Free;
  inherited;
end;

procedure TTestServer.HandleRequest(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
  AResponseInfo: TIdHTTPResponseInfo);
var
  LBody: TBytes;
  LStatus: Integer;
begin
  LBody := nil;
  if Assigned(ARequestInfo.PostStream) then
  begin
    ARequestInfo.PostStream.Position := 0;
    SetLength(LBody, ARequestInfo.PostStream.Size);
    if Length(LBody) > 0 then
      ARequestInfo.PostStream.ReadBuffer(LBody[0], Length(LBody));
  end
  else if ARequestInfo.FormParams <> '' then
    // Indy keeps an encoded form, hence ASCII, in FormParams.
    LBody := TEncoding.ASCII.GetBytes(ARequestInfo.FormParams);
  FLock.Enter;
  try
    FMethod := ARequestInfo.Command;
    FDocument := ARequestInfo.Document;
    FHeaders.Text := ARequestInfo.RawHeaders.Text;
    FBody := LBody;
  finally
    FLock.Leave;
  end;

  if Copy(ARequestInfo.Document, 1, Length('/status/')) = '/status/' then
  begin
    LStatus := StrToInt(Copy(ARequestInfo.Document, Length('/status/') + 1, MaxInt));
    AResponseInfo.ResponseNo := LStatus;
    AResponseInfo.CustomHeaders.AddValue('ratelimit-remaining', '24');
    AResponseInfo.CustomHeaders.AddValue('ratelimit-reset', '1767225605');
    if LStatus <> 204 then
    begin
      AResponseInfo.ContentType := 'application/json';
      AResponseInfo.CharSet := 'utf-8';
      AResponseInfo.ContentStream := TBytesStream.Create(AbbyUtf8Encode(cErrorBody));
      AResponseInfo.FreeContentStream := True;
    end;
  end
  else if ARequestInfo.Document = '/slow' then
  begin
    Sleep(1500);
    AResponseInfo.ResponseNo := 200;
    AResponseInfo.ContentText := 'slow';
  end
  else if ARequestInfo.Document = '/redirect' then
    AResponseInfo.Redirect(URL('/target'))
  else
  begin
    AResponseInfo.ResponseNo := 200;
    AResponseInfo.ContentText := 'ok';
  end;
end;

procedure TTestServer.AcceptAuthentication(AContext: TIdContext;
  const AAuthType, AAuthData: string; var VUsername, VPassword: string; var VHandled: Boolean);
begin
  VHandled := True;
end;
{$ENDIF}

{$IFDEF FPC}
{ TTestHttpServer }

procedure TTestHttpServer.DoConnect(Sender: TObject; Data: TSocketStream);
begin
  // The accepted connection, the probe the test waits on, carries the listen
  // socket as the sender: keep its reference, whose Stop wakes the accept
  // loop when the server is torn down.
  if FInetServer = nil then
    FInetServer := TInetServer(Sender);
  inherited DoConnect(Sender, Data);
end;

procedure TTestHttpServer.Stop;
begin
  // StopAccepting(False) does not wake the blocking accept: aborting the
  // listen socket does, and the loop then reads FAccepting as false.
  if Assigned(FInetServer) then
    FInetServer.StopAccepting(True);
end;

{ TTestHttpServerThread }

constructor TTestHttpServerThread.Create(AServer: TTestHttpServer);
begin
  FServer := AServer;
  inherited Create(False);
end;

procedure TTestHttpServerThread.Execute;
begin
  FServer.Active := True;
end;
{$ENDIF}

{ TTestServer }

{$IFNDEF FPC}
function TTestServer.URL(const APath: string): string;
begin
  Result := Format('http://127.0.0.1:%d%s', [FPort, APath]);
end;

function TTestServer.Method: string;
begin
  FLock.Enter;
  try
    Result := FMethod;
  finally
    FLock.Leave;
  end;
end;

function TTestServer.Document: string;
begin
  FLock.Enter;
  try
    Result := FDocument;
  finally
    FLock.Leave;
  end;
end;

function TTestServer.Header(const AName: string): string;
var
  I: Integer;
  LLine: string;
begin
  Result := '';
  FLock.Enter;
  try
    // RawHeaders separates name and value by ":".
    for I := 0 to FHeaders.Count - 1 do
    begin
      LLine := FHeaders[I];
      if SameText(Copy(LLine, 1, Length(AName) + 1), AName + ':') then
        Exit(Trim(Copy(LLine, Length(AName) + 2, MaxInt)));
    end;
  finally
    FLock.Leave;
  end;
end;

function TTestServer.Body: TBytes;
begin
  FLock.Enter;
  try
    Result := Copy(FBody);
  finally
    FLock.Leave;
  end;
end;
{$ENDIF}

{$IFDEF FPC}
class function TTestHttpServer.PickFreePort: Integer;
var
  Probe: TInetServer;
  LAddr: TSockAddr;
  LLen: tsocklen;
begin
  // A socket bound to port 0, whose bound port is read back and freed: the
  // next bind on it finds it free.
  Probe := TInetServer.Create('127.0.0.1', 0);
  try
    Probe.Bind;
    LLen := SizeOf(LAddr);
    FillChar(LAddr, LLen, 0);
    sockets.fpGetSockName(Probe.Socket, @LAddr, @LLen);
    Result := (Word(LAddr.sin_port) shr 8) or ((Word(LAddr.sin_port) and $FF) shl 8);
  finally
    Probe.Free;
  end;
end;

constructor TTestServer.Create;
var
  Probe: TInetSocket;
  LStart: Int64;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FHeaders := TStringList.Create;
  FPort := TTestHttpServer.PickFreePort;
  FServer := TTestHttpServer.Create(nil);
  // Loopback only, on the port just found free.
  FServer.Address := '127.0.0.1';
  FServer.Port := FPort;
  // One thread per connection, so a slow one holds nothing back.
  FServer.Threaded := True;
  FServer.OnRequest := HandleRequest;
  // The server's start blocks in the accept loop: it runs in its own thread.
  FThread := TTestHttpServerThread.Create(FServer);
  LStart := SysUtils.GetTickCount64;
  while (not ServerListens) and (SysUtils.GetTickCount64 - LStart < 5000) do
    Sleep(1);
  // The probe above was accepted, which carried the listen socket in: its
  // capture must be over before this returns, or the teardown, left without
  // the socket to abort, would wait for an accept nobody wakes.
  while (FServer.CapturedSocket = nil) and (SysUtils.GetTickCount64 - LStart < 5000) do
    Sleep(1);
  if FServer.CapturedSocket = nil then
    raise EAbby.Create('The test server did not start within 5 s');
end;

destructor TTestServer.Destroy;
begin
  // StopAccepting(False) does not wake the blocking accept: aborting the
  // listen socket does, and the loop then reads FAccepting as false.
  FServer.Stop;
  FThread.WaitFor;
  FreeAndNil(FThread);
  // The base path of the start freed the listen socket as it returned; the
  // server object itself is still owned here.
  FreeAndNil(FServer);
  FHeaders.Free;
  FLock.Free;
  inherited;
end;

function TTestServer.ServerListens: Boolean;
var
  Probe: TInetSocket;
begin
  // A connection with nothing in it: it closes right away, keeping its
  // acceptance alive in the server as the socket to stop on teardown.
  try
    Probe := TInetSocket.Create('127.0.0.1', FPort);
    try
      Result := True;
    finally
      Probe.Free;
    end;
  except
    on E: ESocketError do
      Result := False;
  end;
end;

procedure TTestServer.HandleRequest(Sender: TObject; var ARequest: TFPHTTPConnectionRequest;
  var AResponse: TFPHTTPConnectionResponse);
var
  LBody: TBytes;
  LStatus, I: Integer;
begin
  LBody := nil;
  // Content holds the raw body: its bytes, read from the socket. The test
  // program made UTF-8 the string's code page, so no conversion touches them.
  SetLength(LBody, Length(ARequest.Content));
  if Length(LBody) > 0 then
    Move(ARequest.Content[1], LBody[0], Length(LBody));
  FLock.Enter;
  try
    FMethod := ARequest.Method;
    FDocument := ARequest.PathInfo;
    FHeaders.Clear;
    if ARequest.Authorization <> '' then
      FHeaders.Values['Authorization'] := ARequest.Authorization;
    if ARequest.ContentType <> '' then
      FHeaders.Values['Content-Type'] := ARequest.ContentType;
    // Headers fphttpserver does not know are kept as Name=Value lines.
    for I := 0 to ARequest.CustomHeaders.Count - 1 do
      FHeaders.Add(ARequest.CustomHeaders[I]);
    FBody := LBody;
  finally
    FLock.Leave;
  end;

  if Copy(ARequest.PathInfo, 1, Length('/status/')) = '/status/' then
  begin
    LStatus := StrToInt(Copy(ARequest.PathInfo, Length('/status/') + 1, MaxInt));
    AResponse.Code := LStatus;
    // Custom headers keep a Name=Value pair: a bare "Name: value" line would
    // come back with an empty value and be dropped.
    AResponse.CustomHeaders.Add('ratelimit-remaining=24');
    AResponse.CustomHeaders.Add('ratelimit-reset=1767225605');
    if LStatus <> 204 then
    begin
      AResponse.ContentType := 'application/json';
      AResponse.ContentStream := TBytesStream.Create(AbbyUtf8Encode(cErrorBody));
      AResponse.FreeContentStream := True;
    end;
  end
  else if ARequest.PathInfo = '/slow' then
  begin
    Sleep(1500);
    AResponse.Code := 200;
    AResponse.ContentStream := TBytesStream.Create(AbbyUtf8Encode('slow'));
    AResponse.FreeContentStream := True;
  end
  else if ARequest.PathInfo = '/redirect' then
  begin
    AResponse.Code := 302;
    AResponse.CustomHeaders.Add('Location=' + URL('/target'));
  end
  else
  begin
    AResponse.Code := 200;
    AResponse.ContentStream := TBytesStream.Create(AbbyUtf8Encode('ok'));
    AResponse.FreeContentStream := True;
  end;
end;

function TTestServer.URL(const APath: string): string;
begin
  Result := Format('http://127.0.0.1:%d%s', [FPort, APath]);
end;

function TTestServer.Method: string;
begin
  FLock.Enter;
  try
    Result := FMethod;
  finally
    FLock.Leave;
  end;
end;

function TTestServer.Document: string;
begin
  FLock.Enter;
  try
    Result := FDocument;
  finally
    FLock.Leave;
  end;
end;

function TTestServer.Header(const AName: string): string;
var
  I: Integer;
  LLine: string;
begin
  Result := '';
  FLock.Enter;
  try
    // Known and unknown headers are kept as Name=Value lines.
    for I := 0 to FHeaders.Count - 1 do
    begin
      LLine := FHeaders[I];
      if SameText(Copy(LLine, 1, Length(AName) + 1), AName + '=') then
        Exit(Trim(Copy(LLine, Length(AName) + 2, MaxInt)));
    end;
  finally
    FLock.Leave;
  end;
end;

function TTestServer.Body: TBytes;
begin
  FLock.Enter;
  try
    Result := Copy(FBody);
  finally
    FLock.Leave;
  end;
end;
{$ENDIF}

{ TestTransportContract }

procedure TestTransportContract.SetUp;
begin
  inherited;
  FServer := TTestServer.Create;
  FTransport := CreateTransport;
end;

procedure TestTransportContract.TearDown;
begin
  FTransport := nil;
  FServer.Free;
  inherited;
end;

procedure TestTransportContract.TestStatusesDoNotRaise;
const
  cStatuses: array[0..11] of Integer = (200, 201, 204, 400, 401, 403, 404, 409, 422, 429, 500, 503);
var
  LStatus: Integer;
begin
  for LStatus in cStatuses do
    CheckEquals(LStatus, FTransport.Execute(TAbbyHttpRequest.Create('GET',
      FServer.URL('/status/' + IntToStr(LStatus)))).Status,
      'The status comes back as it is: ' + IntToStr(LStatus));
end;

procedure TestTransportContract.TestResponseBodyAndHeaders;
var
  LResponse: IAbbyHttpResponse;
begin
  LResponse := FTransport.Execute(TAbbyHttpRequest.Create('GET', FServer.URL('/status/401')));
  CheckEquals(401, LResponse.Status);
  CheckEquals(cErrorBody, LResponse.BodyText, 'Body read as UTF-8');
  CheckEquals('24', LResponse.Header('RateLimit-Remaining'));
  CheckEquals('1767225605', LResponse.Header('RATELIMIT-RESET'));
end;

procedure TestTransportContract.TestHeadersAndRawBodySent;
var
  LRequest: TAbbyHttpRequest;
  LBody: TBytesStream;
  LJson: string;
begin
  LJson := '{"label":"' + Utf8Text([$C3, $A9, $E2, $82, $AC]) + '"}';
  LBody := TBytesStream.Create(AbbyUtf8Encode(LJson));
  try
    LRequest := TAbbyHttpRequest.Create('PUT', FServer.URL('/echo'));
    LRequest.AddHeader('Authorization', 'Bearer abc');
    LRequest.AddHeader('X-Company-Id', '12345');
    LRequest.AddHeader('Content-Type', 'application/json');
    LRequest.Body := LBody;
    CheckEquals(200, FTransport.Execute(LRequest).Status);
  finally
    LBody.Free;
  end;
  CheckEquals('PUT', FServer.Method);
  CheckEquals('/echo', FServer.Document);
  CheckEquals('Bearer abc', FServer.Header('Authorization'));
  CheckEquals('12345', FServer.Header('X-Company-Id'));
  CheckEquals(LJson, AbbyUtf8Decode(FServer.Body));
end;

procedure TestTransportContract.TestFormEncoded;
var
  LRequest: TAbbyHttpRequest;
begin
  LRequest := TAbbyHttpRequest.Create('POST', FServer.URL('/oauth/token'));
  LRequest.AddFormField('grant_type', 'refresh_token');
  LRequest.AddFormField('refresh_token', 'a b&=+%');
  CheckEquals(200, FTransport.Execute(LRequest).Status);
  CheckTrue(Pos('application/x-www-form-urlencoded', FServer.Header('Content-Type')) = 1,
    FServer.Header('Content-Type'));
  CheckEquals('grant_type=refresh_token&refresh_token=a%20b%26%3D%2B%25',
    AbbyUtf8Decode(FServer.Body));
end;

procedure TestTransportContract.TestMultipart;
var
  LRequest: TAbbyHttpRequest;
  LFile: TBytesStream;
  LBytes, LBody: TBytes;
  I: Integer;
begin
  SetLength(LBytes, 256);
  for I := 0 to 255 do
    LBytes[I] := I;
  LFile := TBytesStream.Create(LBytes);
  try
    LRequest := TAbbyHttpRequest.Create('POST', FServer.URL('/file_attachments'));
    LRequest.AddPart(TAbbyHttpPart.Field('filename', 'facture-' + Utf8Text([$C3, $A9]) + '.pdf'));
    LRequest.AddPart(TAbbyHttpPart.FilePart('file', 'invoice.pdf', 'application/pdf', LFile));
    CheckEquals(200, FTransport.Execute(LRequest).Status);
  finally
    LFile.Free;
  end;
  CheckTrue(Pos('multipart/form-data; boundary=', FServer.Header('Content-Type')) = 1,
    FServer.Header('Content-Type'));
  LBody := FServer.Body;
  CheckTrue(BytesContain(LBody, AbbyUtf8Encode('name="filename"')), 'Text part');
  CheckTrue(BytesContain(LBody, AbbyUtf8Encode('facture-' + Utf8Text([$C3, $A9]) + '.pdf')),
    'Text part in UTF-8');
  CheckTrue(BytesContain(LBody, AbbyUtf8Encode('name="file"; filename="invoice.pdf"')), 'File part');
  CheckTrue(BytesContain(LBody, AbbyUtf8Encode('Content-Type: application/pdf')), 'MIME type');
  CheckTrue(BytesContain(LBody, LBytes), 'The 256 byte values arrive intact');
end;

procedure TestTransportContract.TestRedirectNotFollowed;
var
  LResponse: IAbbyHttpResponse;
  LLocation: string;
begin
  LResponse := FTransport.Execute(TAbbyHttpRequest.Create('GET', FServer.URL('/redirect')));
  CheckEquals(302, LResponse.Status, 'The redirect comes back, not followed');
  LLocation := LResponse.Header('Location');
  CheckEquals('/target', Copy(LLocation, Length(LLocation) - Length('/target') + 1, MaxInt), LLocation);
end;

procedure TestTransportContract.TestNetworkFailure;
var
  LClosed: TTestServer;
  LURL: string;
begin
  // A port freed a moment ago: the connection is refused.
  LClosed := TTestServer.Create;
  LURL := LClosed.URL('/echo');
  LClosed.Free;
  try
    FTransport.Execute(TAbbyHttpRequest.Create('GET', LURL));
    Fail('A refused connection must raise EAbbyTransport');
  except
    on E: EAbbyTransport do
      CheckNotEquals('', E.Cause, 'The client''s exception class is kept');
  end;
end;

procedure TestTransportContract.TestTimeout;
var
  LRequest: TAbbyHttpRequest;
  LClock: IAbbyClock;
  LStart: Int64;
  LStatus: Integer;
begin
  LClock := TAbbySystemClock.Create;
  LRequest := TAbbyHttpRequest.Create('GET', FServer.URL('/slow'));
  LRequest.TimeoutMs := 300;
  LStart := LClock.TickMs;
  try
    LStatus := FTransport.Execute(LRequest).Status;
    Fail(Format('An exceeded deadline must raise EAbbyTransport: status %d after %d ms',
      [LStatus, LClock.TickMs - LStart]));
  except
    on E: EAbbyTransport do
      CheckTrue(LClock.TickMs - LStart < 1400,
        Format('Abandoned before the server answered: %d ms', [LClock.TickMs - LStart]));
  end;
end;

{ TestDelphiTransport }

{$IFNDEF FPC}
function TestDelphiTransport.CreateTransport: IAbbyHttpTransport;
begin
  Result := TAbbyDelphiTransport.Create;
end;

function TestIndyTransport.CreateTransport: IAbbyHttpTransport;
begin
  Result := TAbbyIndyTransport.Create;
end;
{$ENDIF}

{ TestFpcTransport }

{$IFDEF FPC}
function TestFpcTransport.CreateTransport: IAbbyHttpTransport;
begin
  Result := TAbbyFpcTransport.Create;
end;
{$ENDIF}

initialization
{$IFDEF FPC}
  RegisterAbbyTest('Transport', TestFpcTransport);
{$ELSE}
  RegisterAbbyTest('Transport', TestDelphiTransport);
  RegisterAbbyTest('Transport', TestIndyTransport);
{$ENDIF}

end.
