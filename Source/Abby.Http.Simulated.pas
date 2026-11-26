unit Abby.Http.Simulated;

{
  Simulated HTTP transport, for tests.
  ------------------------------------
  Returns, in order, the responses a test planned for a method and a URL, or
  the failures it planned, and keeps a copy of each request received: body,
  form and parts are copied, since their streams stay the caller's. A request
  with nothing planned raises EAbbySimulation, which does not descend
  from EAbbyTransport: it is the test's fault, and no retry logic must
  take it for a network failure.

  Usable from several threads: access is locked.

  Ported from DARVA's Interf.Darva.Http.Simule. Portable: Delphi and
  FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Classes, SyncObjs, Abby.Http;

type
  /// <summary>A part received, with its content copied.</summary>
  TAbbyReceivedPart = record
    Name: string;
    FileName: string;
    ContentType: string;
    Content: TBytes;
  end;

  TAbbyReceivedPartArray = array of TAbbyReceivedPart;

  /// <summary>A request received, copied at the time of the call.</summary>
  TAbbyReceivedRequest = record
    Method: string;
    URL: string;
    Headers: TAbbyHttpHeaderArray;
    Form: TAbbyHttpHeaderArray;
    Parts: TAbbyReceivedPartArray;
    /// <summary>The raw body, copied; empty for a form or parts.</summary>
    Body: TBytes;
    TimeoutMs: Integer;
    function Header(const AName: string): string;
    function FormField(const AName: string): string;
    function BodyText: string;
  end;

  TAbbyReceivedRequestArray = array of TAbbyReceivedRequest;

  /// <summary>Nothing planned for this request: the test's fault.</summary>
  EAbbySimulation = class(Exception);

  TAbbySimulatedTransport = class(TInterfacedObject, IAbbyHttpTransport)
  private type
    TPlanned = record
      Method: string;
      URL: string;
      Status: Integer;
      Headers: TAbbyHttpHeaderArray;
      Body: TBytes;
      Failure: string;
    end;
  private
    FLock: TCriticalSection;
    FPlanned: array of TPlanned;
    FReceived: TAbbyReceivedRequestArray;
    class function Matches(const APlanned: TPlanned; const AMethod, AURL: string): Boolean; static;
    function CopyRequest(const ARequest: TAbbyHttpRequest): TAbbyReceivedRequest;
    procedure AddPlanned(const APlanned: TPlanned);
    function GetReceived: TAbbyReceivedRequestArray;
    function GetRemaining: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    /// <summary>
    ///   Plans a response. The URL is exact, or a prefix ending with "*".
    ///   Responses planned for the same request are returned in order, once
    ///   each.
    /// </summary>
    procedure Plan(const AMethod, AURL: string; AStatus: Integer;
      const ABody: string = ''); overload;
    procedure Plan(const AMethod, AURL: string; AStatus: Integer;
      const ABody: string; const AHeaders: TAbbyHttpHeaderArray); overload;
    procedure PlanBytes(const AMethod, AURL: string; AStatus: Integer;
      const ABody: TBytes; const AHeaders: TAbbyHttpHeaderArray);
    /// <summary>Plans a failure: the request will raise EAbbyTransport.</summary>
    procedure PlanFailure(const AMethod, AURL, AMessage: string);
    function Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
    /// <summary>Copies of the requests received, in order.</summary>
    property Received: TAbbyReceivedRequestArray read GetReceived;
    /// <summary>Planned responses and failures not returned yet.</summary>
    property Remaining: Integer read GetRemaining;
  end;

/// <summary>Builds a header list from name, value pairs: ['Retry-After', '2'].</summary>
function AbbyHeaders(const ANamesAndValues: array of string): TAbbyHttpHeaderArray;

implementation

uses
  Abby.Types;

function AbbyHeaders(const ANamesAndValues: array of string): TAbbyHttpHeaderArray;
var
  I: Integer;
begin
  Result := nil;
  I := 0;
  while I < High(ANamesAndValues) do
  begin
    AbbyAddHeader(Result, ANamesAndValues[I], ANamesAndValues[I + 1]);
    Inc(I, 2);
  end;
end;

function CopyStream(AStream: TStream): TBytes;
var
  LPosition: Int64;
begin
  Result := nil;
  if not Assigned(AStream) then
    Exit;
  // Read from its position, as a real transport would, then put back: the
  // test can read the same stream again.
  LPosition := AStream.Position;
  SetLength(Result, AStream.Size - LPosition);
  if Length(Result) > 0 then
    AStream.ReadBuffer(Result[0], Length(Result));
  AStream.Position := LPosition;
end;

{ TAbbyReceivedRequest }

function TAbbyReceivedRequest.Header(const AName: string): string;
begin
  Result := AbbyFindHeader(Headers, AName);
end;

function TAbbyReceivedRequest.FormField(const AName: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Form) do
    if Form[I].Name = AName then
      Exit(Form[I].Value);
end;

function TAbbyReceivedRequest.BodyText: string;
begin
  Result := AbbyUtf8Decode(Body);
end;

{ TAbbySimulatedTransport }

constructor TAbbySimulatedTransport.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TAbbySimulatedTransport.Destroy;
begin
  FLock.Free;
  inherited;
end;

class function TAbbySimulatedTransport.Matches(const APlanned: TPlanned;
  const AMethod, AURL: string): Boolean;
var
  LPrefix: string;
begin
  Result := SameText(APlanned.Method, AMethod);
  if not Result then
    Exit;
  if (APlanned.URL <> '') and (APlanned.URL[Length(APlanned.URL)] = '*') then
  begin
    LPrefix := Copy(APlanned.URL, 1, Length(APlanned.URL) - 1);
    Result := Copy(AURL, 1, Length(LPrefix)) = LPrefix;
  end
  else
    Result := AURL = APlanned.URL;
end;

function TAbbySimulatedTransport.CopyRequest(
  const ARequest: TAbbyHttpRequest): TAbbyReceivedRequest;
var
  I: Integer;
  LPart: TAbbyReceivedPart;
begin
  Result := Default(TAbbyReceivedRequest);
  Result.Method := ARequest.Method;
  Result.URL := ARequest.URL;
  Result.Headers := Copy(ARequest.Headers);
  Result.Form := Copy(ARequest.Form);
  Result.TimeoutMs := ARequest.TimeoutMs;
  for I := 0 to High(ARequest.Parts) do
  begin
    LPart := Default(TAbbyReceivedPart);
    LPart.Name := ARequest.Parts[I].Name;
    LPart.FileName := ARequest.Parts[I].FileName;
    LPart.ContentType := ARequest.Parts[I].ContentType;
    if ARequest.Parts[I].IsFile then
      LPart.Content := CopyStream(ARequest.Parts[I].Stream)
    else
      LPart.Content := AbbyUtf8Encode(ARequest.Parts[I].Text);
    SetLength(Result.Parts, Length(Result.Parts) + 1);
    Result.Parts[High(Result.Parts)] := LPart;
  end;
  if (Length(ARequest.Parts) = 0) and (Length(ARequest.Form) = 0) then
    Result.Body := CopyStream(ARequest.Body);
end;

procedure TAbbySimulatedTransport.AddPlanned(const APlanned: TPlanned);
begin
  FLock.Enter;
  try
    SetLength(FPlanned, Length(FPlanned) + 1);
    FPlanned[High(FPlanned)] := APlanned;
  finally
    FLock.Leave;
  end;
end;

procedure TAbbySimulatedTransport.Plan(const AMethod, AURL: string; AStatus: Integer;
  const ABody: string);
begin
  PlanBytes(AMethod, AURL, AStatus, AbbyUtf8Encode(ABody), nil);
end;

procedure TAbbySimulatedTransport.Plan(const AMethod, AURL: string; AStatus: Integer;
  const ABody: string; const AHeaders: TAbbyHttpHeaderArray);
begin
  PlanBytes(AMethod, AURL, AStatus, AbbyUtf8Encode(ABody), AHeaders);
end;

procedure TAbbySimulatedTransport.PlanBytes(const AMethod, AURL: string; AStatus: Integer;
  const ABody: TBytes; const AHeaders: TAbbyHttpHeaderArray);
var
  LPlanned: TPlanned;
begin
  LPlanned := Default(TPlanned);
  LPlanned.Method := AMethod;
  LPlanned.URL := AURL;
  LPlanned.Status := AStatus;
  LPlanned.Headers := Copy(AHeaders);
  LPlanned.Body := Copy(ABody);
  AddPlanned(LPlanned);
end;

procedure TAbbySimulatedTransport.PlanFailure(const AMethod, AURL, AMessage: string);
var
  LPlanned: TPlanned;
begin
  LPlanned := Default(TPlanned);
  LPlanned.Method := AMethod;
  LPlanned.URL := AURL;
  LPlanned.Failure := AMessage;
  AddPlanned(LPlanned);
end;

function TAbbySimulatedTransport.Execute(
  const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
var
  I, J: Integer;
  LPlanned: TPlanned;
  LFound: Boolean;
begin
  LPlanned := Default(TPlanned);
  LFound := False;
  FLock.Enter;
  try
    SetLength(FReceived, Length(FReceived) + 1);
    FReceived[High(FReceived)] := CopyRequest(ARequest);
    for I := 0 to High(FPlanned) do
      if Matches(FPlanned[I], ARequest.Method, ARequest.URL) then
      begin
        LPlanned := FPlanned[I];
        for J := I to High(FPlanned) - 1 do
          FPlanned[J] := FPlanned[J + 1];
        SetLength(FPlanned, Length(FPlanned) - 1);
        LFound := True;
        Break;
      end;
  finally
    FLock.Leave;
  end;
  if not LFound then
    raise EAbbySimulation.CreateFmt('No simulated response for %s %s',
      [ARequest.Method, ARequest.URL]);
  if LPlanned.Failure <> '' then
    raise EAbbyTransport.CreateCause(Format('%s %s: %s', [ARequest.Method, ARequest.URL,
      LPlanned.Failure]), 'simulation');
  Result := TAbbyHttpResponse.Create(LPlanned.Status, LPlanned.Headers, LPlanned.Body);
end;

function TAbbySimulatedTransport.GetReceived: TAbbyReceivedRequestArray;
begin
  FLock.Enter;
  try
    Result := Copy(FReceived);
  finally
    FLock.Leave;
  end;
end;

function TAbbySimulatedTransport.GetRemaining: Integer;
begin
  FLock.Enter;
  try
    Result := Length(FPlanned);
  finally
    FLock.Leave;
  end;
end;

end.
