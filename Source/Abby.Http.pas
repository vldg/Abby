unit Abby.Http;

{
  HTTP transport contract of the Abby SDK.
  ----------------------------------------
  One operation, Execute(request) -> response, which each HTTP client
  implements in its own unit:
    - Abby.Http.Delphi     THTTPClient, Delphi only
    - Abby.Http.Simulated  planned answers, for tests
  Authentication, throttling, retries, error decoding and logging are written
  once above it, in Abby.Client, whatever the client.

  The contract: a transport never raises on an HTTP status. 2xx, 4xx and 5xx
  all come back as responses. Only a network or TLS failure, or an exceeded
  TimeoutMs, raises EAbbyTransport. Redirects are not followed, so that
  every transport returns the same thing.

  Ported from DARVA's Interf.Darva.Http. Portable: Delphi and FreePascal, RTL
  only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Classes, Abby.Types;

type
  /// <summary>A header, or a form field: name and value.</summary>
  TAbbyHttpHeader = record
    Name: string;
    Value: string;
    class function Create(const AName, AValue: string): TAbbyHttpHeader; static;
  end;

  TAbbyHttpHeaderArray = array of TAbbyHttpHeader;

  /// <summary>
  ///   One part of a multipart/form-data body: a text field, or a file.
  /// </summary>
  TAbbyHttpPart = record
    Name: string;
    /// <summary>Empty for a text field.</summary>
    FileName: string;
    /// <summary>Empty: no Content-Type header for a text field.</summary>
    ContentType: string;
    /// <summary>Content of a text field, written in UTF-8.</summary>
    Text: string;
    /// <summary>Content of a file, read from its position; it stays the caller's.</summary>
    Stream: TStream;
    class function Field(const AName, AText: string;
      const AContentType: string = ''): TAbbyHttpPart; static;
    class function FilePart(const AName, AFileName, AContentType: string;
      AStream: TStream): TAbbyHttpPart; static;
    function IsFile: Boolean;
  end;

  TAbbyHttpPartArray = array of TAbbyHttpPart;

  /// <summary>
  ///   A request. One body at a time: the parts (multipart), else the form
  ///   (x-www-form-urlencoded), else the raw body.
  /// </summary>
  TAbbyHttpRequest = record
    Method: string;
    URL: string;
    Headers: TAbbyHttpHeaderArray;
    /// <summary>Raw body, read from its position; it stays the caller's.</summary>
    Body: TStream;
    Form: TAbbyHttpHeaderArray;
    Parts: TAbbyHttpPartArray;
    /// <summary>Deadline for the whole request; 0 keeps the client's own timeouts.</summary>
    TimeoutMs: Integer;
    class function Create(const AMethod, AURL: string): TAbbyHttpRequest; static;
    procedure AddHeader(const AName, AValue: string);
    /// <summary>Replaces every header of that name, ignoring case.</summary>
    procedure SetHeader(const AName, AValue: string);
    procedure AddFormField(const AName, AValue: string);
    procedure AddPart(const APart: TAbbyHttpPart);
    /// <summary>Value of a request header, ignoring case; empty when absent.</summary>
    function Header(const AName: string): string;
  end;

  IAbbyHttpResponse = interface
    ['{BB154464-EB68-4A50-AB59-432CF34200CF}']
    function Status: Integer;
    /// <summary>
    ///   Value of a header, ignoring case; empty when absent. A repeated
    ///   header returns its values joined by ", ".
    /// </summary>
    function Header(const AName: string): string;
    function Headers: TAbbyHttpHeaderArray;
    function Body: TBytes;
    /// <summary>The body read as UTF-8, the encoding of the API's JSON.</summary>
    function BodyText: string;
  end;

  IAbbyHttpTransport = interface
    ['{FB15C27C-C487-42D6-A1D2-BD1CAA00E2B6}']
    /// <summary>
    ///   Executes the request and returns the response as the server sent
    ///   it, without following redirects.
    /// </summary>
    /// <exception cref="EAbbyTransport">Network or TLS failure, or timeout; never a status.</exception>
    function Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
  end;

  /// <summary>Network or TLS failure, or timeout: the request got no response.</summary>
  /// <remarks>
  ///   The server may still have received it. OutcomeUnknown says so for a
  ///   request that is not idempotent, such as a POST that creates an invoice:
  ///   do not resend it blindly.
  /// </remarks>
  EAbbyTransport = class(EAbby)
  private
    FCause: string;
    FOutcomeUnknown: Boolean;
  public
    constructor CreateCause(const AMessage, ACause: string);
    /// <summary>Class of the HTTP client's exception, for the log.</summary>
    property Cause: string read FCause;
    /// <summary>True when the request may have been applied: set by TAbbyClient.</summary>
    property OutcomeUnknown: Boolean read FOutcomeUnknown write FOutcomeUnknown;
  end;

  /// <summary>The response shared by every transport.</summary>
  TAbbyHttpResponse = class(TInterfacedObject, IAbbyHttpResponse)
  private
    FStatus: Integer;
    FHeaders: TAbbyHttpHeaderArray;
    FBody: TBytes;
  public
    constructor Create(AStatus: Integer; const AHeaders: TAbbyHttpHeaderArray;
      const ABody: TBytes);
    function Status: Integer;
    function Header(const AName: string): string;
    function Headers: TAbbyHttpHeaderArray;
    function Body: TBytes;
    function BodyText: string;
  end;

  TAbbyTransportFactory = function: IAbbyHttpTransport;

  /// <summary>
  ///   Registry of the transports. Each adapter registers itself in its unit's
  ///   initialization, so the core references no HTTP client and an
  ///   application links only the ones it uses.
  /// </summary>
  TAbbyHttpTransports = class
  public
    class procedure RegisterTransport(const AName: string;
      AFactory: TAbbyTransportFactory); static;
    class function IsAvailable(const AName: string): Boolean; static;
    /// <exception cref="EAbby">No transport of that name is linked.</exception>
    class function CreateTransport(const AName: string): IAbbyHttpTransport; static;
    /// <summary>
    ///   The compiler's native transport when linked, else the first one
    ///   registered.
    /// </summary>
    /// <exception cref="EAbby">No transport is linked at all.</exception>
    class function CreateDefault: IAbbyHttpTransport; static;
    class function Names: TAbbyStringArray; static;
  end;

const
  cAbbyTransportDelphi = 'delphi';
  cAbbyTransportFpc = 'fpc';
  cAbbyTransportIndy = 'indy';

/// <summary>
///   Encodes an x-www-form-urlencoded body: UTF-8, and every byte outside
///   A-Z, a-z, 0-9 and "-._~" written %XX, space included.
/// </summary>
function AbbyEncodeForm(const AFields: TAbbyHttpHeaderArray): string;

procedure AbbyAddHeader(var AHeaders: TAbbyHttpHeaderArray; const AName, AValue: string);
/// <summary>Value of a header in a list, ignoring case; repeated values joined by ", ".</summary>
function AbbyFindHeader(const AHeaders: TAbbyHttpHeaderArray; const AName: string): string;

implementation

type
  TRegisteredTransport = record
    Name: string;
    Factory: TAbbyTransportFactory;
  end;

var
  GTransports: array of TRegisteredTransport;

procedure AbbyAddHeader(var AHeaders: TAbbyHttpHeaderArray; const AName, AValue: string);
begin
  SetLength(AHeaders, Length(AHeaders) + 1);
  AHeaders[High(AHeaders)] := TAbbyHttpHeader.Create(AName, AValue);
end;

function AbbyFindHeader(const AHeaders: TAbbyHttpHeaderArray; const AName: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(AHeaders) do
    if SameText(AHeaders[I].Name, AName) then
      if Result = '' then
        Result := AHeaders[I].Value
      else
        Result := Result + ', ' + AHeaders[I].Value;
end;

{ TAbbyHttpHeader }

class function TAbbyHttpHeader.Create(const AName, AValue: string): TAbbyHttpHeader;
begin
  Result.Name := AName;
  Result.Value := AValue;
end;

{ TAbbyHttpPart }

class function TAbbyHttpPart.Field(const AName, AText, AContentType: string): TAbbyHttpPart;
begin
  Result := Default(TAbbyHttpPart);
  Result.Name := AName;
  Result.Text := AText;
  Result.ContentType := AContentType;
end;

class function TAbbyHttpPart.FilePart(const AName, AFileName, AContentType: string;
  AStream: TStream): TAbbyHttpPart;
begin
  Result := Default(TAbbyHttpPart);
  Result.Name := AName;
  Result.FileName := AFileName;
  Result.ContentType := AContentType;
  Result.Stream := AStream;
end;

function TAbbyHttpPart.IsFile: Boolean;
begin
  Result := Assigned(Stream);
end;

{ TAbbyHttpRequest }

class function TAbbyHttpRequest.Create(const AMethod, AURL: string): TAbbyHttpRequest;
begin
  Result := Default(TAbbyHttpRequest);
  Result.Method := AMethod;
  Result.URL := AURL;
end;

procedure TAbbyHttpRequest.AddHeader(const AName, AValue: string);
begin
  AbbyAddHeader(Headers, AName, AValue);
end;

procedure TAbbyHttpRequest.SetHeader(const AName, AValue: string);
var
  LKept: TAbbyHttpHeaderArray;
  I: Integer;
begin
  LKept := nil;
  for I := 0 to High(Headers) do
    if not SameText(Headers[I].Name, AName) then
      AbbyAddHeader(LKept, Headers[I].Name, Headers[I].Value);
  AbbyAddHeader(LKept, AName, AValue);
  Headers := LKept;
end;

procedure TAbbyHttpRequest.AddFormField(const AName, AValue: string);
begin
  AbbyAddHeader(Form, AName, AValue);
end;

procedure TAbbyHttpRequest.AddPart(const APart: TAbbyHttpPart);
begin
  SetLength(Parts, Length(Parts) + 1);
  Parts[High(Parts)] := APart;
end;

function TAbbyHttpRequest.Header(const AName: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Headers) do
    if SameText(Headers[I].Name, AName) then
      Exit(Headers[I].Value);
end;

{ EAbbyTransport }

constructor EAbbyTransport.CreateCause(const AMessage, ACause: string);
begin
  inherited Create(AMessage);
  FCause := ACause;
end;

{ TAbbyHttpResponse }

constructor TAbbyHttpResponse.Create(AStatus: Integer;
  const AHeaders: TAbbyHttpHeaderArray; const ABody: TBytes);
begin
  inherited Create;
  FStatus := AStatus;
  FHeaders := Copy(AHeaders);
  FBody := Copy(ABody);
end;

function TAbbyHttpResponse.Status: Integer;
begin
  Result := FStatus;
end;

function TAbbyHttpResponse.Header(const AName: string): string;
begin
  Result := AbbyFindHeader(FHeaders, AName);
end;

function TAbbyHttpResponse.Headers: TAbbyHttpHeaderArray;
begin
  Result := Copy(FHeaders);
end;

function TAbbyHttpResponse.Body: TBytes;
begin
  Result := Copy(FBody);
end;

function TAbbyHttpResponse.BodyText: string;
begin
  Result := AbbyUtf8Decode(FBody);
end;

{ TAbbyHttpTransports }

function IndexOfTransport(const AName: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(GTransports) do
    if SameText(GTransports[I].Name, AName) then
      Exit(I);
  Result := -1;
end;

class procedure TAbbyHttpTransports.RegisterTransport(const AName: string;
  AFactory: TAbbyTransportFactory);
var
  LIndex: Integer;
begin
  LIndex := IndexOfTransport(AName);
  if LIndex < 0 then
  begin
    SetLength(GTransports, Length(GTransports) + 1);
    LIndex := High(GTransports);
  end;
  GTransports[LIndex].Name := AName;
  GTransports[LIndex].Factory := AFactory;
end;

class function TAbbyHttpTransports.IsAvailable(const AName: string): Boolean;
begin
  Result := IndexOfTransport(AName) >= 0;
end;

class function TAbbyHttpTransports.CreateTransport(const AName: string): IAbbyHttpTransport;
var
  LIndex: Integer;
begin
  LIndex := IndexOfTransport(AName);
  if LIndex < 0 then
    raise EAbby.CreateFmt(
      'HTTP transport "%s" is not available: its unit is not linked to the application', [AName]);
  Result := GTransports[LIndex].Factory();
end;

class function TAbbyHttpTransports.CreateDefault: IAbbyHttpTransport;
const
  {$IFDEF FPC}
  cNative = cAbbyTransportFpc;
  {$ELSE}
  cNative = cAbbyTransportDelphi;
  {$ENDIF}
begin
  if IsAvailable(cNative) then
    Result := CreateTransport(cNative)
  else if Length(GTransports) > 0 then
    Result := GTransports[0].Factory()
  else
    raise EAbby.Create('No HTTP transport is linked: add Abby.Http.Delphi '
      + '(or another Abby.Http.* unit) to the uses clause');
end;

class function TAbbyHttpTransports.Names: TAbbyStringArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(GTransports));
  for I := 0 to High(GTransports) do
    Result[I] := GTransports[I].Name;
end;

function AbbyEncodeForm(const AFields: TAbbyHttpHeaderArray): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(AFields) do
  begin
    if I > 0 then
      Result := Result + '&';
    Result := Result + AbbyUrlEncode(AFields[I].Name) + '=' + AbbyUrlEncode(AFields[I].Value);
  end;
end;

end.
