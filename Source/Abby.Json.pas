unit Abby.Json;

{
  JSON document of the Abby SDK.
  ------------------------------
  A small DOM with a parser and a writer, written once for Delphi and
  FreePascal instead of wrapping System.JSON and fpjson, whose APIs and
  number handling differ.

  - One interface, IAbbyJson, for every kind of value. Values are
    reference-counted: nothing to free.
  - Numbers keep their text ("1.10" stays "1.10", a 20-digit id stays whole):
    nothing goes through a float. Abby sends amounts as JSON numbers, most
    of them integer cents.
  - The parser reads UTF-8 bytes and is strict (RFC 8259): no comments, no
    trailing commas, no lone surrogates. A repeated member name keeps the
    last value. Nesting is limited to 512 levels.
  - The writer writes compact UTF-8, escaping only '"', '\' and control
    characters; members keep their order.
  - Scalar readers are lenient where the API is inconsistent: AsString reads
    a number's text, AsInt64 and AsBoolean read a string holding one.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types;

type
  TAbbyJsonKind = (ajkNull, ajkBoolean, ajkNumber, ajkString, ajkArray, ajkObject);

  /// <summary>Invalid JSON text, or a value read as the wrong kind.</summary>
  EAbbyJson = class(EAbby);

  IAbbyJson = interface
    ['{F9295A39-8025-42EB-A8C5-E5263DD9D49F}']
    function Kind: TAbbyJsonKind;
    function IsNull: Boolean;
    function IsObject: Boolean;
    function IsArray: Boolean;

    /// <summary>A string, a number's text, "true" or "false"; empty for null.</summary>
    /// <exception cref="EAbbyJson">An array or an object.</exception>
    function AsString: string;
    /// <summary>A boolean, or a string "true" / "false".</summary>
    function AsBoolean: Boolean;
    /// <summary>An integer number, or a string holding one.</summary>
    function AsInt64: Int64;
    function AsInteger: Integer;
    /// <summary>A string or a number; TAbbyDecimal.Null for null.</summary>
    function AsDecimal: TAbbyDecimal;

    /// <summary>Number of elements or members; 0 for a scalar.</summary>
    function Count: Integer;
    /// <summary>Element of an array, or value of an object's member.</summary>
    function Item(AIndex: Integer): IAbbyJson;
    /// <summary>Name of an object's member.</summary>
    function Name(AIndex: Integer): string;

    /// <summary>The member's value, or nil when absent. Names are case-sensitive.</summary>
    /// <exception cref="EAbbyJson">Not an object.</exception>
    function Find(const AName: string): IAbbyJson;
    function Has(const AName: string): Boolean;
    /// <exception cref="EAbbyJson">Absent member, or not an object.</exception>
    function Get(const AName: string): IAbbyJson;

    // Member readers: an absent member or a null gives the default.
    function GetString(const AName: string; const ADefault: string = ''): string;
    function GetInt64(const AName: string; ADefault: Int64 = 0): Int64;
    function GetInteger(const AName: string; ADefault: Integer = 0): Integer;
    function GetBoolean(const AName: string; ADefault: Boolean = False): Boolean;
    function GetDecimal(const AName: string): TAbbyDecimal;
    /// <summary>The object, or nil when absent or null.</summary>
    /// <exception cref="EAbbyJson">Present but not an object.</exception>
    function GetObject(const AName: string): IAbbyJson;
    /// <summary>The array, or nil when absent or null.</summary>
    /// <exception cref="EAbbyJson">Present but not an array.</exception>
    function GetArray(const AName: string): IAbbyJson;
    /// <summary>An array of scalars as strings; empty when absent or null.</summary>
    function GetStrings(const AName: string): TAbbyStringArray;

    // Object builders: each replaces a member of the same name, and returns
    // the object itself, so calls chain.
    function Put(const AName: string; const AValue: IAbbyJson): IAbbyJson;
    function PutString(const AName, AValue: string): IAbbyJson;
    function PutInt64(const AName: string; AValue: Int64): IAbbyJson;
    function PutBoolean(const AName: string; AValue: Boolean): IAbbyJson;
    /// <summary>Written as a JSON number, as the API expects; null when null.</summary>
    function PutDecimal(const AName: string; const AValue: TAbbyDecimal): IAbbyJson;
    function PutNull(const AName: string): IAbbyJson;
    function Remove(const AName: string): Boolean;

    // Array builders: each returns the array itself.
    function Add(const AValue: IAbbyJson): IAbbyJson;
    function AddString(const AValue: string): IAbbyJson;
    function AddInt64(AValue: Int64): IAbbyJson;

    function ToJson: string;
    function ToUtf8: TBytes;
  end;

  TAbbyJson = class
  public
    /// <exception cref="EAbbyJson">Invalid JSON; the message gives the byte offset.</exception>
    class function Parse(const AText: string): IAbbyJson; static;
    /// <summary>Parses UTF-8 bytes; a leading BOM is skipped.</summary>
    class function ParseUtf8(const ABytes: TBytes): IAbbyJson; static;
    class function NewObject: IAbbyJson; static;
    class function NewArray: IAbbyJson; static;
    class function NewString(const AValue: string): IAbbyJson; static;
    /// <exception cref="EAbbyJson">AText is not a JSON number.</exception>
    class function NewNumber(const AText: string): IAbbyJson; static;
    class function NewInt64(AValue: Int64): IAbbyJson; static;
    class function NewBoolean(AValue: Boolean): IAbbyJson; static;
    /// <summary>A JSON number holding the decimal, normalized ("7.50" gives 7.5), or null when it is null.</summary>
    class function NewDecimal(const AValue: TAbbyDecimal): IAbbyJson; static;
    class function NewNull: IAbbyJson; static;
    class function IsNumberText(const AText: string): Boolean; static;
  end;

implementation

const
  cMaxDepth = 512;
  cKindNames: array[TAbbyJsonKind] of string =
    ('null', 'boolean', 'number', 'string', 'array', 'object');
  cHexDigits = '0123456789abcdef';

type
  TJsonNode = class(TInterfacedObject, IAbbyJson)
  private
    FKind: TAbbyJsonKind;
    FText: string;
    FBoolean: Boolean;
    FNames: array of string;
    FValues: array of IAbbyJson;
    FCount: Integer;
    function IndexOf(const AName: string): Integer;
    procedure Append(const AName: string; const AValue: IAbbyJson);
    procedure RequireKind(AKind: TAbbyJsonKind; const AOperation: string);
    function Member(const AName: string): IAbbyJson;
  public
    constructor Create(AKind: TAbbyJsonKind);
    function Kind: TAbbyJsonKind;
    function IsNull: Boolean;
    function IsObject: Boolean;
    function IsArray: Boolean;
    function AsString: string;
    function AsBoolean: Boolean;
    function AsInt64: Int64;
    function AsInteger: Integer;
    function AsDecimal: TAbbyDecimal;
    function Count: Integer;
    function Item(AIndex: Integer): IAbbyJson;
    function Name(AIndex: Integer): string;
    function Find(const AName: string): IAbbyJson;
    function Has(const AName: string): Boolean;
    function Get(const AName: string): IAbbyJson;
    function GetString(const AName: string; const ADefault: string = ''): string;
    function GetInt64(const AName: string; ADefault: Int64 = 0): Int64;
    function GetInteger(const AName: string; ADefault: Integer = 0): Integer;
    function GetBoolean(const AName: string; ADefault: Boolean = False): Boolean;
    function GetDecimal(const AName: string): TAbbyDecimal;
    function GetObject(const AName: string): IAbbyJson;
    function GetArray(const AName: string): IAbbyJson;
    function GetStrings(const AName: string): TAbbyStringArray;
    function Put(const AName: string; const AValue: IAbbyJson): IAbbyJson;
    function PutString(const AName, AValue: string): IAbbyJson;
    function PutInt64(const AName: string; AValue: Int64): IAbbyJson;
    function PutBoolean(const AName: string; AValue: Boolean): IAbbyJson;
    function PutDecimal(const AName: string; const AValue: TAbbyDecimal): IAbbyJson;
    function PutNull(const AName: string): IAbbyJson;
    function Remove(const AName: string): Boolean;
    function Add(const AValue: IAbbyJson): IAbbyJson;
    function AddString(const AValue: string): IAbbyJson;
    function AddInt64(AValue: Int64): IAbbyJson;
    function ToJson: string;
    function ToUtf8: TBytes;
  end;

  /// <summary>A growable byte buffer.</summary>
  TByteBuffer = class
  private
    FData: TBytes;
    FLength: Integer;
    procedure Reserve(ACount: Integer);
  public
    procedure AddByte(AByte: Byte);
    procedure AddSlice(const ABytes: TBytes; AStart, ACount: Integer);
    procedure AddBytes(const ABytes: TBytes);
    /// <summary>Appends text known to be ASCII, one byte per character.</summary>
    procedure AddAscii(const AText: string);
    function ToBytes: TBytes;
  end;

  TJsonParser = class
  private
    FData: TBytes;
    FPosition: Integer;
    FLength: Integer;
    FDepth: Integer;
    procedure RaiseError(const AMessage: string);
    procedure SkipWhitespace;
    function Peek: Integer;
    function ParseValue: IAbbyJson;
    function ParseObject: IAbbyJson;
    function ParseArray: IAbbyJson;
    function ParseString: string;
    function ParseNumber: IAbbyJson;
    function ParseHex4: Cardinal;
    procedure ExpectLiteral(const ALiteral: string);
  public
    constructor Create(const AData: TBytes);
    function Parse: IAbbyJson;
  end;

function NewNode(AKind: TAbbyJsonKind): TJsonNode;
begin
  Result := TJsonNode.Create(AKind);
end;

{ TByteBuffer }

procedure TByteBuffer.Reserve(ACount: Integer);
var
  LCapacity: Integer;
begin
  if FLength + ACount <= Length(FData) then
    Exit;
  LCapacity := Length(FData) * 2;
  if LCapacity < 64 then
    LCapacity := 64;
  while LCapacity < FLength + ACount do
    LCapacity := LCapacity * 2;
  SetLength(FData, LCapacity);
end;

procedure TByteBuffer.AddByte(AByte: Byte);
begin
  Reserve(1);
  FData[FLength] := AByte;
  Inc(FLength);
end;

procedure TByteBuffer.AddSlice(const ABytes: TBytes; AStart, ACount: Integer);
begin
  if ACount <= 0 then
    Exit;
  Reserve(ACount);
  Move(ABytes[AStart], FData[FLength], ACount);
  Inc(FLength, ACount);
end;

procedure TByteBuffer.AddBytes(const ABytes: TBytes);
begin
  AddSlice(ABytes, 0, Length(ABytes));
end;

procedure TByteBuffer.AddAscii(const AText: string);
var
  I: Integer;
begin
  Reserve(Length(AText));
  for I := 1 to Length(AText) do
  begin
    FData[FLength] := Byte(Ord(AText[I]));
    Inc(FLength);
  end;
end;

function TByteBuffer.ToBytes: TBytes;
begin
  Result := Copy(FData, 0, FLength);
end;

{ Writer }

procedure WriteString(ABuffer: TByteBuffer; const AText: string);
var
  LBytes: TBytes;
  LByte: Byte;
begin
  ABuffer.AddByte(Ord('"'));
  LBytes := AbbyUtf8Encode(AText);
  for LByte in LBytes do
    case LByte of
      Ord('"'): ABuffer.AddAscii('\"');
      Ord('\'): ABuffer.AddAscii('\\');
      8: ABuffer.AddAscii('\b');
      9: ABuffer.AddAscii('\t');
      10: ABuffer.AddAscii('\n');
      12: ABuffer.AddAscii('\f');
      13: ABuffer.AddAscii('\r');
      0..7, 11, 14..31:
        ABuffer.AddAscii('\u00' + cHexDigits[(LByte shr 4) + 1] + cHexDigits[(LByte and 15) + 1]);
    else
      ABuffer.AddByte(LByte);
    end;
  ABuffer.AddByte(Ord('"'));
end;

procedure WriteValue(ABuffer: TByteBuffer; const AValue: IAbbyJson);
var
  I: Integer;
begin
  case AValue.Kind of
    ajkNull:
      ABuffer.AddAscii('null');
    ajkBoolean:
      if AValue.AsBoolean then
        ABuffer.AddAscii('true')
      else
        ABuffer.AddAscii('false');
    ajkNumber:
      ABuffer.AddAscii(AValue.AsString);
    ajkString:
      WriteString(ABuffer, AValue.AsString);
    ajkArray:
      begin
        ABuffer.AddByte(Ord('['));
        for I := 0 to AValue.Count - 1 do
        begin
          if I > 0 then
            ABuffer.AddByte(Ord(','));
          WriteValue(ABuffer, AValue.Item(I));
        end;
        ABuffer.AddByte(Ord(']'));
      end;
    ajkObject:
      begin
        ABuffer.AddByte(Ord('{'));
        for I := 0 to AValue.Count - 1 do
        begin
          if I > 0 then
            ABuffer.AddByte(Ord(','));
          WriteString(ABuffer, AValue.Name(I));
          ABuffer.AddByte(Ord(':'));
          WriteValue(ABuffer, AValue.Item(I));
        end;
        ABuffer.AddByte(Ord('}'));
      end;
  end;
end;

{ TJsonNode }

constructor TJsonNode.Create(AKind: TAbbyJsonKind);
begin
  inherited Create;
  FKind := AKind;
end;

function TJsonNode.IndexOf(const AName: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FCount - 1 do
    if FNames[I] = AName then
      Exit(I);
  Result := -1;
end;

procedure TJsonNode.Append(const AName: string; const AValue: IAbbyJson);
var
  LCapacity: Integer;
begin
  if FCount = Length(FValues) then
  begin
    LCapacity := FCount * 2;
    if LCapacity < 4 then
      LCapacity := 4;
    SetLength(FValues, LCapacity);
    if FKind = ajkObject then
      SetLength(FNames, LCapacity);
  end;
  if FKind = ajkObject then
    FNames[FCount] := AName;
  FValues[FCount] := AValue;
  Inc(FCount);
end;

procedure TJsonNode.RequireKind(AKind: TAbbyJsonKind; const AOperation: string);
begin
  if FKind <> AKind then
    raise EAbbyJson.CreateFmt('%s needs a JSON %s, not a JSON %s',
      [AOperation, cKindNames[AKind], cKindNames[FKind]]);
end;

function TJsonNode.Member(const AName: string): IAbbyJson;
begin
  Result := Find(AName);
  if Assigned(Result) and Result.IsNull then
    Result := nil;
end;

function TJsonNode.Kind: TAbbyJsonKind;
begin
  Result := FKind;
end;

function TJsonNode.IsNull: Boolean;
begin
  Result := FKind = ajkNull;
end;

function TJsonNode.IsObject: Boolean;
begin
  Result := FKind = ajkObject;
end;

function TJsonNode.IsArray: Boolean;
begin
  Result := FKind = ajkArray;
end;

function TJsonNode.AsString: string;
begin
  case FKind of
    ajkNull:
      Result := '';
    ajkBoolean:
      if FBoolean then
        Result := 'true'
      else
        Result := 'false';
    ajkNumber, ajkString:
      Result := FText;
  else
    raise EAbbyJson.CreateFmt('A JSON %s has no string value', [cKindNames[FKind]]);
  end;
end;

function TJsonNode.AsBoolean: Boolean;
begin
  if FKind = ajkBoolean then
    Exit(FBoolean);
  if FKind = ajkString then
  begin
    if SameText(FText, 'true') then
      Exit(True);
    if SameText(FText, 'false') then
      Exit(False);
  end;
  raise EAbbyJson.CreateFmt('A JSON %s is not a boolean', [cKindNames[FKind]]);
end;

function TJsonNode.AsInt64: Int64;
begin
  if not (FKind in [ajkNumber, ajkString]) or not TryStrToInt64(FText, Result)
    or (Pos('$', FText) > 0) or (Pos('x', LowerCase(FText)) > 0) then
    raise EAbbyJson.CreateFmt('A JSON %s "%s" is not an integer',
      [cKindNames[FKind], FText]);
end;

function TJsonNode.AsInteger: Integer;
var
  LValue: Int64;
begin
  LValue := AsInt64;
  if (LValue < Low(Integer)) or (LValue > High(Integer)) then
    raise EAbbyJson.CreateFmt('%d does not fit an Integer', [LValue]);
  Result := Integer(LValue);
end;

function TJsonNode.AsDecimal: TAbbyDecimal;
begin
  case FKind of
    ajkNull:
      Result := TAbbyDecimal.Null;
    ajkNumber, ajkString:
      if not TAbbyDecimal.TryFromString(FText, Result) then
        raise EAbbyJson.CreateFmt('"%s" is not a decimal number', [FText]);
  else
    raise EAbbyJson.CreateFmt('A JSON %s is not a decimal number', [cKindNames[FKind]]);
  end;
end;

function TJsonNode.Count: Integer;
begin
  if FKind in [ajkArray, ajkObject] then
    Result := FCount
  else
    Result := 0;
end;

function TJsonNode.Item(AIndex: Integer): IAbbyJson;
begin
  if not (FKind in [ajkArray, ajkObject]) then
    raise EAbbyJson.CreateFmt('A JSON %s has no items', [cKindNames[FKind]]);
  if (AIndex < 0) or (AIndex >= FCount) then
    raise EAbbyJson.CreateFmt('Index %d out of range 0..%d', [AIndex, FCount - 1]);
  Result := FValues[AIndex];
end;

function TJsonNode.Name(AIndex: Integer): string;
begin
  RequireKind(ajkObject, 'Name');
  if (AIndex < 0) or (AIndex >= FCount) then
    raise EAbbyJson.CreateFmt('Index %d out of range 0..%d', [AIndex, FCount - 1]);
  Result := FNames[AIndex];
end;

function TJsonNode.Find(const AName: string): IAbbyJson;
var
  LIndex: Integer;
begin
  RequireKind(ajkObject, 'Find');
  LIndex := IndexOf(AName);
  if LIndex >= 0 then
    Result := FValues[LIndex]
  else
    Result := nil;
end;

function TJsonNode.Has(const AName: string): Boolean;
begin
  Result := Assigned(Find(AName));
end;

function TJsonNode.Get(const AName: string): IAbbyJson;
begin
  Result := Find(AName);
  if not Assigned(Result) then
    raise EAbbyJson.CreateFmt('Member "%s" is missing', [AName]);
end;

function TJsonNode.GetString(const AName: string; const ADefault: string): string;
var
  LValue: IAbbyJson;
begin
  LValue := Member(AName);
  if Assigned(LValue) then
    Result := LValue.AsString
  else
    Result := ADefault;
end;

function TJsonNode.GetInt64(const AName: string; ADefault: Int64): Int64;
var
  LValue: IAbbyJson;
begin
  LValue := Member(AName);
  if Assigned(LValue) then
    Result := LValue.AsInt64
  else
    Result := ADefault;
end;

function TJsonNode.GetInteger(const AName: string; ADefault: Integer): Integer;
var
  LValue: IAbbyJson;
begin
  LValue := Member(AName);
  if Assigned(LValue) then
    Result := LValue.AsInteger
  else
    Result := ADefault;
end;

function TJsonNode.GetBoolean(const AName: string; ADefault: Boolean): Boolean;
var
  LValue: IAbbyJson;
begin
  LValue := Member(AName);
  if Assigned(LValue) then
    Result := LValue.AsBoolean
  else
    Result := ADefault;
end;

function TJsonNode.GetDecimal(const AName: string): TAbbyDecimal;
var
  LValue: IAbbyJson;
begin
  LValue := Member(AName);
  if Assigned(LValue) then
    Result := LValue.AsDecimal
  else
    Result := TAbbyDecimal.Null;
end;

function TJsonNode.GetObject(const AName: string): IAbbyJson;
begin
  Result := Member(AName);
  if Assigned(Result) and not Result.IsObject then
    raise EAbbyJson.CreateFmt('Member "%s" is a JSON %s, not an object',
      [AName, cKindNames[Result.Kind]]);
end;

function TJsonNode.GetArray(const AName: string): IAbbyJson;
begin
  Result := Member(AName);
  if Assigned(Result) and not Result.IsArray then
    raise EAbbyJson.CreateFmt('Member "%s" is a JSON %s, not an array',
      [AName, cKindNames[Result.Kind]]);
end;

function TJsonNode.GetStrings(const AName: string): TAbbyStringArray;
var
  LArray: IAbbyJson;
  I: Integer;
begin
  Result := nil;
  LArray := GetArray(AName);
  if not Assigned(LArray) then
    Exit;
  SetLength(Result, LArray.Count);
  for I := 0 to LArray.Count - 1 do
    Result[I] := LArray.Item(I).AsString;
end;

function TJsonNode.Put(const AName: string; const AValue: IAbbyJson): IAbbyJson;
var
  LIndex: Integer;
  LValue: IAbbyJson;
begin
  RequireKind(ajkObject, 'Put');
  LValue := AValue;
  if not Assigned(LValue) then
    LValue := NewNode(ajkNull);
  LIndex := IndexOf(AName);
  if LIndex >= 0 then
    FValues[LIndex] := LValue
  else
    Append(AName, LValue);
  Result := Self;
end;

function TJsonNode.PutString(const AName, AValue: string): IAbbyJson;
begin
  Result := Put(AName, TAbbyJson.NewString(AValue));
end;

function TJsonNode.PutInt64(const AName: string; AValue: Int64): IAbbyJson;
begin
  Result := Put(AName, TAbbyJson.NewInt64(AValue));
end;

function TJsonNode.PutBoolean(const AName: string; AValue: Boolean): IAbbyJson;
begin
  Result := Put(AName, TAbbyJson.NewBoolean(AValue));
end;

function TJsonNode.PutDecimal(const AName: string; const AValue: TAbbyDecimal): IAbbyJson;
begin
  Result := Put(AName, TAbbyJson.NewDecimal(AValue));
end;

function TJsonNode.PutNull(const AName: string): IAbbyJson;
begin
  Result := Put(AName, TAbbyJson.NewNull);
end;

function TJsonNode.Remove(const AName: string): Boolean;
var
  LIndex, I: Integer;
begin
  RequireKind(ajkObject, 'Remove');
  LIndex := IndexOf(AName);
  Result := LIndex >= 0;
  if not Result then
    Exit;
  for I := LIndex to FCount - 2 do
  begin
    FNames[I] := FNames[I + 1];
    FValues[I] := FValues[I + 1];
  end;
  Dec(FCount);
  FNames[FCount] := '';
  FValues[FCount] := nil;
end;

function TJsonNode.Add(const AValue: IAbbyJson): IAbbyJson;
begin
  RequireKind(ajkArray, 'Add');
  if Assigned(AValue) then
    Append('', AValue)
  else
    Append('', NewNode(ajkNull));
  Result := Self;
end;

function TJsonNode.AddString(const AValue: string): IAbbyJson;
begin
  Result := Add(TAbbyJson.NewString(AValue));
end;

function TJsonNode.AddInt64(AValue: Int64): IAbbyJson;
begin
  Result := Add(TAbbyJson.NewInt64(AValue));
end;

function TJsonNode.ToUtf8: TBytes;
var
  LBuffer: TByteBuffer;
begin
  LBuffer := TByteBuffer.Create;
  try
    WriteValue(LBuffer, Self);
    Result := LBuffer.ToBytes;
  finally
    LBuffer.Free;
  end;
end;

function TJsonNode.ToJson: string;
begin
  Result := AbbyUtf8Decode(ToUtf8);
end;

{ TJsonParser }

constructor TJsonParser.Create(const AData: TBytes);
begin
  inherited Create;
  FData := AData;
  FLength := Length(AData);
end;

procedure TJsonParser.RaiseError(const AMessage: string);
begin
  raise EAbbyJson.CreateFmt('Invalid JSON at offset %d: %s', [FPosition, AMessage]);
end;

function TJsonParser.Peek: Integer;
begin
  if FPosition < FLength then
    Result := FData[FPosition]
  else
    Result := -1;
end;

procedure TJsonParser.SkipWhitespace;
begin
  while (FPosition < FLength) and (FData[FPosition] in [9, 10, 13, 32]) do
    Inc(FPosition);
end;

function TJsonParser.Parse: IAbbyJson;
begin
  FPosition := 0;
  if (FLength >= 3) and (FData[0] = $EF) and (FData[1] = $BB) and (FData[2] = $BF) then
    FPosition := 3;
  SkipWhitespace;
  if FPosition >= FLength then
    RaiseError('empty document');
  Result := ParseValue;
  SkipWhitespace;
  if FPosition < FLength then
    RaiseError('unexpected data after the value');
end;

function TJsonParser.ParseValue: IAbbyJson;
var
  LNode: TJsonNode;
begin
  Result := nil;
  case Peek of
    Ord('{'):
      Result := ParseObject;
    Ord('['):
      Result := ParseArray;
    Ord('"'):
      begin
        LNode := NewNode(ajkString);
        Result := LNode;
        LNode.FText := ParseString;
      end;
    Ord('-'), Ord('0')..Ord('9'):
      Result := ParseNumber;
    Ord('t'):
      begin
        ExpectLiteral('true');
        Result := TAbbyJson.NewBoolean(True);
      end;
    Ord('f'):
      begin
        ExpectLiteral('false');
        Result := TAbbyJson.NewBoolean(False);
      end;
    Ord('n'):
      begin
        ExpectLiteral('null');
        Result := TAbbyJson.NewNull;
      end;
    -1:
      RaiseError('value expected, end of data found');
  else
    RaiseError('value expected');
  end;
end;

procedure TJsonParser.ExpectLiteral(const ALiteral: string);
var
  I: Integer;
begin
  for I := 1 to Length(ALiteral) do
  begin
    if (FPosition >= FLength) or (FData[FPosition] <> Ord(ALiteral[I])) then
      RaiseError('"' + ALiteral + '" expected');
    Inc(FPosition);
  end;
end;

function TJsonParser.ParseObject: IAbbyJson;
var
  LName: string;
  LValue: IAbbyJson;
begin
  Inc(FDepth);
  if FDepth > cMaxDepth then
    RaiseError('nesting deeper than 512 levels');
  Result := NewNode(ajkObject);
  Inc(FPosition);
  SkipWhitespace;
  if Peek = Ord('}') then
  begin
    Inc(FPosition);
    Dec(FDepth);
    Exit;
  end;
  while True do
  begin
    SkipWhitespace;
    if Peek <> Ord('"') then
      RaiseError('member name expected');
    LName := ParseString;
    SkipWhitespace;
    if Peek <> Ord(':') then
      RaiseError('":" expected');
    Inc(FPosition);
    SkipWhitespace;
    LValue := ParseValue;
    Result.Put(LName, LValue);
    SkipWhitespace;
    case Peek of
      Ord(','):
        Inc(FPosition);
      Ord('}'):
        begin
          Inc(FPosition);
          Break;
        end;
    else
      RaiseError('"," or "}" expected');
    end;
  end;
  Dec(FDepth);
end;

function TJsonParser.ParseArray: IAbbyJson;
begin
  Inc(FDepth);
  if FDepth > cMaxDepth then
    RaiseError('nesting deeper than 512 levels');
  Result := NewNode(ajkArray);
  Inc(FPosition);
  SkipWhitespace;
  if Peek = Ord(']') then
  begin
    Inc(FPosition);
    Dec(FDepth);
    Exit;
  end;
  while True do
  begin
    SkipWhitespace;
    Result.Add(ParseValue);
    SkipWhitespace;
    case Peek of
      Ord(','):
        Inc(FPosition);
      Ord(']'):
        begin
          Inc(FPosition);
          Break;
        end;
    else
      RaiseError('"," or "]" expected');
    end;
  end;
  Dec(FDepth);
end;

function TJsonParser.ParseHex4: Cardinal;
var
  I, LDigit: Integer;
  LByte: Byte;
begin
  Result := 0;
  for I := 1 to 4 do
  begin
    if FPosition >= FLength then
      RaiseError('unterminated \u escape');
    LByte := FData[FPosition];
    case LByte of
      Ord('0')..Ord('9'): LDigit := LByte - Ord('0');
      Ord('a')..Ord('f'): LDigit := LByte - Ord('a') + 10;
      Ord('A')..Ord('F'): LDigit := LByte - Ord('A') + 10;
    else
      LDigit := 0;
      RaiseError('hexadecimal digit expected');
    end;
    Result := Result * 16 + Cardinal(LDigit);
    Inc(FPosition);
  end;
end;

procedure AddCodePoint(ABuffer: TByteBuffer; ACode: Cardinal);
begin
  if ACode < $80 then
    ABuffer.AddByte(Byte(ACode))
  else if ACode < $800 then
  begin
    ABuffer.AddByte(Byte($C0 or (ACode shr 6)));
    ABuffer.AddByte(Byte($80 or (ACode and $3F)));
  end
  else if ACode < $10000 then
  begin
    ABuffer.AddByte(Byte($E0 or (ACode shr 12)));
    ABuffer.AddByte(Byte($80 or ((ACode shr 6) and $3F)));
    ABuffer.AddByte(Byte($80 or (ACode and $3F)));
  end
  else
  begin
    ABuffer.AddByte(Byte($F0 or (ACode shr 18)));
    ABuffer.AddByte(Byte($80 or ((ACode shr 12) and $3F)));
    ABuffer.AddByte(Byte($80 or ((ACode shr 6) and $3F)));
    ABuffer.AddByte(Byte($80 or (ACode and $3F)));
  end;
end;

function TJsonParser.ParseString: string;
var
  LStart: Integer;
  LBuffer: TByteBuffer;
  LByte: Byte;
  LCode, LLow: Cardinal;
begin
  Result := '';
  Inc(FPosition);
  LStart := FPosition;
  // Fast path: no escape, the bytes are the string's UTF-8 as they are.
  while (FPosition < FLength) and (FData[FPosition] <> Ord('"')) and (FData[FPosition] <> Ord('\')) do
  begin
    if FData[FPosition] < 32 then
      RaiseError('control character in a string');
    Inc(FPosition);
  end;
  if FPosition >= FLength then
    RaiseError('unterminated string');
  if FData[FPosition] = Ord('"') then
  begin
    Result := AbbyUtf8Decode(FData, LStart, FPosition - LStart);
    Inc(FPosition);
    Exit;
  end;

  LBuffer := TByteBuffer.Create;
  try
    LBuffer.AddSlice(FData, LStart, FPosition - LStart);
    while True do
    begin
      if FPosition >= FLength then
        RaiseError('unterminated string');
      LByte := FData[FPosition];
      if LByte = Ord('"') then
      begin
        Inc(FPosition);
        Break;
      end;
      if LByte < 32 then
        RaiseError('control character in a string');
      Inc(FPosition);
      if LByte <> Ord('\') then
      begin
        LBuffer.AddByte(LByte);
        Continue;
      end;
      if FPosition >= FLength then
        RaiseError('unterminated escape');
      LByte := FData[FPosition];
      Inc(FPosition);
      case LByte of
        Ord('"'), Ord('\'), Ord('/'): LBuffer.AddByte(LByte);
        Ord('b'): LBuffer.AddByte(8);
        Ord('f'): LBuffer.AddByte(12);
        Ord('n'): LBuffer.AddByte(10);
        Ord('r'): LBuffer.AddByte(13);
        Ord('t'): LBuffer.AddByte(9);
        Ord('u'):
          begin
            LCode := ParseHex4;
            if (LCode >= $D800) and (LCode <= $DBFF) then
            begin
              if (FPosition + 1 < FLength) and (FData[FPosition] = Ord('\'))
                and (FData[FPosition + 1] = Ord('u')) then
              begin
                Inc(FPosition, 2);
                LLow := ParseHex4;
                if (LLow < $DC00) or (LLow > $DFFF) then
                  RaiseError('invalid surrogate pair');
                LCode := $10000 + ((LCode - $D800) shl 10) + (LLow - $DC00);
              end
              else
                RaiseError('lone high surrogate');
            end
            else if (LCode >= $DC00) and (LCode <= $DFFF) then
              RaiseError('lone low surrogate');
            AddCodePoint(LBuffer, LCode);
          end;
      else
        RaiseError('invalid escape');
      end;
    end;
    Result := AbbyUtf8Decode(LBuffer.ToBytes);
  finally
    LBuffer.Free;
  end;
end;

function TJsonParser.ParseNumber: IAbbyJson;
var
  LStart: Integer;
  LNode: TJsonNode;

  function IsDigitAt(APosition: Integer): Boolean;
  begin
    Result := (APosition < FLength) and (FData[APosition] >= Ord('0')) and (FData[APosition] <= Ord('9'));
  end;

  procedure Digits;
  begin
    if not IsDigitAt(FPosition) then
      RaiseError('digit expected');
    while IsDigitAt(FPosition) do
      Inc(FPosition);
  end;

begin
  LStart := FPosition;
  if Peek = Ord('-') then
    Inc(FPosition);
  if Peek = Ord('0') then
  begin
    Inc(FPosition);
    if IsDigitAt(FPosition) then
      RaiseError('leading zero');
  end
  else
    Digits;
  if Peek = Ord('.') then
  begin
    Inc(FPosition);
    Digits;
  end;
  if (Peek = Ord('e')) or (Peek = Ord('E')) then
  begin
    Inc(FPosition);
    if (Peek = Ord('+')) or (Peek = Ord('-')) then
      Inc(FPosition);
    Digits;
  end;
  LNode := NewNode(ajkNumber);
  Result := LNode;
  LNode.FText := AbbyUtf8Decode(FData, LStart, FPosition - LStart);
end;

{ TAbbyJson }

class function TAbbyJson.Parse(const AText: string): IAbbyJson;
begin
  Result := ParseUtf8(AbbyUtf8Encode(AText));
end;

class function TAbbyJson.ParseUtf8(const ABytes: TBytes): IAbbyJson;
var
  LParser: TJsonParser;
begin
  LParser := TJsonParser.Create(ABytes);
  try
    Result := LParser.Parse;
  finally
    LParser.Free;
  end;
end;

class function TAbbyJson.NewObject: IAbbyJson;
begin
  Result := NewNode(ajkObject);
end;

class function TAbbyJson.NewArray: IAbbyJson;
begin
  Result := NewNode(ajkArray);
end;

class function TAbbyJson.NewString(const AValue: string): IAbbyJson;
var
  LNode: TJsonNode;
begin
  LNode := NewNode(ajkString);
  Result := LNode;
  LNode.FText := AValue;
end;

class function TAbbyJson.IsNumberText(const AText: string): Boolean;
var
  I, LLength: Integer;

  function IsDigitAt(APosition: Integer): Boolean;
  begin
    Result := (APosition <= LLength) and (AText[APosition] >= '0') and (AText[APosition] <= '9');
  end;

  function Digits: Boolean;
  begin
    Result := IsDigitAt(I);
    while IsDigitAt(I) do
      Inc(I);
  end;

begin
  Result := False;
  LLength := Length(AText);
  I := 1;
  if (I <= LLength) and (AText[I] = '-') then
    Inc(I);
  if (I <= LLength) and (AText[I] = '0') then
  begin
    Inc(I);
    if IsDigitAt(I) then
      Exit;
  end
  else if not Digits then
    Exit;
  if (I <= LLength) and (AText[I] = '.') then
  begin
    Inc(I);
    if not Digits then
      Exit;
  end;
  if (I <= LLength) and ((AText[I] = 'e') or (AText[I] = 'E')) then
  begin
    Inc(I);
    if (I <= LLength) and ((AText[I] = '+') or (AText[I] = '-')) then
      Inc(I);
    if not Digits then
      Exit;
  end;
  Result := I > LLength;
end;

class function TAbbyJson.NewNumber(const AText: string): IAbbyJson;
var
  LNode: TJsonNode;
begin
  if not IsNumberText(AText) then
    raise EAbbyJson.CreateFmt('"%s" is not a JSON number', [AText]);
  LNode := NewNode(ajkNumber);
  Result := LNode;
  LNode.FText := AText;
end;

class function TAbbyJson.NewInt64(AValue: Int64): IAbbyJson;
var
  LNode: TJsonNode;
begin
  LNode := NewNode(ajkNumber);
  Result := LNode;
  LNode.FText := IntToStr(AValue);
end;

class function TAbbyJson.NewBoolean(AValue: Boolean): IAbbyJson;
var
  LNode: TJsonNode;
begin
  LNode := NewNode(ajkBoolean);
  Result := LNode;
  LNode.FBoolean := AValue;
end;

class function TAbbyJson.NewDecimal(const AValue: TAbbyDecimal): IAbbyJson;
begin
  if AValue.IsNull then
    Result := NewNull
  else
    Result := NewNumber(AValue.Normalized);
end;

class function TAbbyJson.NewNull: IAbbyJson;
begin
  Result := NewNode(ajkNull);
end;

end.
