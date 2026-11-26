unit Test.Abby.Support;

{
  Helpers shared by the test units.
  ---------------------------------
  - RegisterAbbyTest hides the one difference between DUnit and fpcunit
    registration.
  - TFakeClock records waits instead of sleeping, and advances by them.
  - TConsumingTransport reads a raw body and the file parts to their end
    before delegating, as a real HTTP client does, so tests can prove that
    retries rewind them.
  - TSizedStream claims a size without holding the bytes, to test limits.
  - Utf8Text builds non-ASCII strings from their UTF-8 bytes: the sources
    stay ASCII, so no compiler has to guess their encoding.

  Portable: Delphi (DUnit) and FreePascal (fpcunit).
}

{$I Abby.inc}

interface

uses
  SysUtils, Classes,
  {$IFDEF FPC}
  fpcunit, testregistry,
  {$ELSE}
  TestFramework,
  {$ENDIF}
  Abby.Types, Abby.Http;

type
  TIntegerArray = array of Integer;

  TFakeClock = class(TInterfacedObject, IAbbyClock)
  private
    FTick: Int64;
    FUnixMs: Int64;
    FSleeps: TIntegerArray;
  public
    /// <summary>Starts on 2026-01-01T00:00:00Z.</summary>
    constructor Create;
    function TickMs: Int64;
    function UnixTimeMs: Int64;
    procedure SleepMs(AMilliseconds: Integer);
    procedure Advance(AMilliseconds: Int64);
    function Sleeps: TIntegerArray;
    function TotalSleptMs: Int64;
    /// <summary>Current Unix time in whole seconds.</summary>
    function UnixSeconds: Int64;
  end;

  TConsumingTransport = class(TInterfacedObject, IAbbyHttpTransport)
  private
    FInner: IAbbyHttpTransport;
  public
    constructor Create(const AInner: IAbbyHttpTransport);
    function Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
  end;

  /// <summary>A stream that claims ASize bytes and reads as zeros, holding none of them.</summary>
  TSizedStream = class(TStream)
  private
    FSize: Int64;
    FPosition: Int64;
  public
    constructor Create(ASize: Int64);
    function Read(var Buffer; Count: Longint): Longint; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;
  end;

procedure RegisterAbbyTest(const ASuite: string; AClass: TTestCaseClass);

function BytesOf(const ABytes: array of Byte): TBytes;
function StringsOf(const AValues: array of string): TAbbyStringArray;
function Utf8Text(const ABytes: array of Byte): string;
function TextContains(const AText, APart: string): Boolean;
function BytesContain(const ABytes, APart: TBytes): Boolean;
/// <summary>"1000,2000": the waits a fake clock recorded.</summary>
function SleepsText(const ASleeps: TIntegerArray): string;
/// <summary>
///   AText reparsed and written with the members of every object sorted by
///   name: two documents that differ only by member order compare equal.
/// </summary>
function CanonicalJson(const AText: string): string;
/// <summary>Monotonic milliseconds for pumping loops, on both compilers.</summary>
function UptimeMs: Int64;

implementation

uses
  Abby.Json;

function UptimeMs: Int64;
begin
  {$IFDEF FPC}
  Result := SysUtils.GetTickCount64;
  {$ELSE}
  // Delphi 32-bit tick count rolls over, but five-second deadlines are safe.
  Result := TThread.GetTickCount;
  {$ENDIF}
end;

function CanonicalOf(const AValue: IAbbyJson): string;
var
  LNames: TAbbyStringArray;
  LName: string;
  I, J: Integer;
begin
  case AValue.Kind of
    ajkObject:
      begin
        SetLength(LNames, AValue.Count);
        for I := 0 to AValue.Count - 1 do
          LNames[I] := AValue.Name(I);
        // Insertion sort: objects are small.
        for I := 1 to High(LNames) do
        begin
          LName := LNames[I];
          J := I - 1;
          while (J >= 0) and (CompareStr(LNames[J], LName) > 0) do
          begin
            LNames[J + 1] := LNames[J];
            Dec(J);
          end;
          LNames[J + 1] := LName;
        end;
        Result := '{';
        for I := 0 to High(LNames) do
        begin
          if I > 0 then
            Result := Result + ',';
          Result := Result + TAbbyJson.NewString(LNames[I]).ToJson + ':'
            + CanonicalOf(AValue.Get(LNames[I]));
        end;
        Result := Result + '}';
      end;
    ajkArray:
      begin
        Result := '[';
        for I := 0 to AValue.Count - 1 do
        begin
          if I > 0 then
            Result := Result + ',';
          Result := Result + CanonicalOf(AValue.Item(I));
        end;
        Result := Result + ']';
      end;
  else
    Result := AValue.ToJson;
  end;
end;

function CanonicalJson(const AText: string): string;
begin
  Result := CanonicalOf(TAbbyJson.Parse(AText));
end;

procedure RegisterAbbyTest(const ASuite: string; AClass: TTestCaseClass);
begin
  {$IFDEF FPC}
  RegisterTest(ASuite, AClass);
  {$ELSE}
  RegisterTest(ASuite, AClass.Suite);
  {$ENDIF}
end;

function BytesOf(const ABytes: array of Byte): TBytes;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(ABytes));
  for I := 0 to High(ABytes) do
    Result[I] := ABytes[I];
end;

function StringsOf(const AValues: array of string): TAbbyStringArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(AValues));
  for I := 0 to High(AValues) do
    Result[I] := AValues[I];
end;

function Utf8Text(const ABytes: array of Byte): string;
begin
  Result := AbbyUtf8Decode(BytesOf(ABytes));
end;

function TextContains(const AText, APart: string): Boolean;
begin
  Result := Pos(APart, AText) > 0;
end;

function BytesContain(const ABytes, APart: TBytes): Boolean;
var
  I, J: Integer;
begin
  for I := 0 to Length(ABytes) - Length(APart) do
  begin
    J := 0;
    while (J < Length(APart)) and (ABytes[I + J] = APart[J]) do
      Inc(J);
    if J = Length(APart) then
      Exit(True);
  end;
  Result := False;
end;

function SleepsText(const ASleeps: TIntegerArray): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(ASleeps) do
  begin
    if I > 0 then
      Result := Result + ',';
    Result := Result + IntToStr(ASleeps[I]);
  end;
end;

{ TFakeClock }

constructor TFakeClock.Create;
begin
  inherited Create;
  FTick := 1000000;
  FUnixMs := 1767225600000;
end;

function TFakeClock.TickMs: Int64;
begin
  Result := FTick;
end;

function TFakeClock.UnixTimeMs: Int64;
begin
  Result := FUnixMs;
end;

procedure TFakeClock.SleepMs(AMilliseconds: Integer);
begin
  SetLength(FSleeps, Length(FSleeps) + 1);
  FSleeps[High(FSleeps)] := AMilliseconds;
  Advance(AMilliseconds);
end;

procedure TFakeClock.Advance(AMilliseconds: Int64);
begin
  Inc(FTick, AMilliseconds);
  Inc(FUnixMs, AMilliseconds);
end;

function TFakeClock.Sleeps: TIntegerArray;
begin
  Result := Copy(FSleeps);
end;

function TFakeClock.TotalSleptMs: Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FSleeps) do
    Inc(Result, FSleeps[I]);
end;

function TFakeClock.UnixSeconds: Int64;
begin
  Result := FUnixMs div 1000;
end;

{ TSizedStream }

constructor TSizedStream.Create(ASize: Int64);
begin
  inherited Create;
  FSize := ASize;
end;

function TSizedStream.Read(var Buffer; Count: Longint): Longint;
begin
  Result := 0;
  if FPosition < FSize then
  begin
    Result := Count;
    if FSize - FPosition < Result then
      Result := Longint(FSize - FPosition);
    FillChar(Buffer, Result, 0);
    Inc(FPosition, Result);
  end;
end;

function TSizedStream.Write(const Buffer; Count: Longint): Longint;
begin
  Result := 0;
end;

function TSizedStream.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
begin
  case Origin of
    soBeginning: FPosition := Offset;
    soCurrent: Inc(FPosition, Offset);
    soEnd: FPosition := FSize + Offset;
  end;
  Result := FPosition;
end;

{ TConsumingTransport }

constructor TConsumingTransport.Create(const AInner: IAbbyHttpTransport);
begin
  inherited Create;
  FInner := AInner;
end;

/// <summary>Reads a stream to its end, as THTTPClient or Indy would, into a new one.</summary>
function Drain(AStream: TStream): TMemoryStream;
begin
  Result := TMemoryStream.Create;
  // CopyFrom with a count of 0 copies the whole stream: never call it so.
  if AStream.Size > AStream.Position then
    Result.CopyFrom(AStream, AStream.Size - AStream.Position);
  Result.Position := 0;
end;

function TConsumingTransport.Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
var
  LCopies: array of TStream;
  LRequest: TAbbyHttpRequest;
  I: Integer;
begin
  LRequest := ARequest;
  LRequest.Parts := Copy(ARequest.Parts);
  LCopies := nil;
  try
    if Assigned(LRequest.Body) then
    begin
      SetLength(LCopies, Length(LCopies) + 1);
      LCopies[High(LCopies)] := Drain(LRequest.Body);
      LRequest.Body := LCopies[High(LCopies)];
    end;
    for I := 0 to High(LRequest.Parts) do
      if LRequest.Parts[I].IsFile then
      begin
        SetLength(LCopies, Length(LCopies) + 1);
        LCopies[High(LCopies)] := Drain(LRequest.Parts[I].Stream);
        LRequest.Parts[I].Stream := LCopies[High(LCopies)];
      end;
    Result := FInner.Execute(LRequest);
  finally
    for I := 0 to High(LCopies) do
      LCopies[I].Free;
  end;
end;

end.
