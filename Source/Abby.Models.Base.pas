unit Abby.Models.Base;

{
  What every model unit relies on.
  --------------------------------
  Hand-written: the page envelope of the lists, and the readers and writers
  the models call, so that each kind of value the API sends is read one way.

  Conventions of the models (see CLAUDE.md):
    - Billing dates (createdAt, emittedAt, dueAt...) are JSON numbers, Unix
      seconds: they read as a UTC TDateTime (AbbyJsonUnixTime).
    - Other timestamps are ISO 8601 strings: they read as a UTC TDateTime
      too (AbbyJsonTimestamp). Plain dates are YYYY-MM-DD (AbbyJsonDate).
    - A null, absent or unreadable date reads as 0, and its original value
      stays in the record's Json.
    - Amounts in cents read as TAbbyCents. A fraction where cents are
      expected raises, rather than being truncated (AbbyJsonCents).
    - Other numbers that need not be whole read as TAbbyDecimal.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Json;

type
  /// <summary>
  ///   The envelope of a paginated list: docs, totalDocs, limit, page,
  ///   totalPages, hasNextPage, hasPrevPage, nextPage, prevPage and
  ///   countWithoutFilters. Loops test HasNextPage: the docs leave nextPage
  ///   unspecified on the last page.
  /// </summary>
  TAbbyPageInfo = record
    Page: Integer;
    Limit: Integer;
    TotalDocs: Int64;
    TotalPages: Integer;
    HasNextPage: Boolean;
    HasPrevPage: Boolean;
    /// <summary>The number of items before the filters applied.</summary>
    CountWithoutFilters: Int64;
    class function FromJson(const AJson: IAbbyJson): TAbbyPageInfo; static;
  end;

/// <exception cref="EAbbyJson">AJson is nil or not an object.</exception>
function AbbyRequireObject(const AJson: IAbbyJson; const AModel: string): IAbbyJson;
/// <summary>The "docs" array of a page envelope.</summary>
/// <exception cref="EAbbyJson">AJson is not an object, or has no "docs" array.</exception>
function AbbyRequireDocs(const AJson: IAbbyJson; const AModel: string): IAbbyJson;
/// <summary>A plain JSON array, as some lists return.</summary>
/// <exception cref="EAbbyJson">AJson is nil or not an array.</exception>
function AbbyRequireArray(const AJson: IAbbyJson; const AModel: string): IAbbyJson;

// Readers of a member of AObject.

/// <summary>A Unix-seconds member as a UTC TDateTime; 0 when absent, null or unreadable.</summary>
function AbbyJsonUnixTime(const AObject: IAbbyJson; const AName: string): TDateTime;
/// <summary>An ISO 8601 member as a UTC TDateTime; 0 when absent, null or unreadable.</summary>
function AbbyJsonTimestamp(const AObject: IAbbyJson; const AName: string): TDateTime;
/// <summary>
///   A member that the spec and the docs disagree on: a number reads as Unix
///   seconds, a string as ISO 8601. 0 when absent, null or unreadable.
/// </summary>
function AbbyJsonAnyTime(const AObject: IAbbyJson; const AName: string): TDateTime;
/// <summary>A YYYY-MM-DD member; 0 when absent, null or unreadable.</summary>
function AbbyJsonDate(const AObject: IAbbyJson; const AName: string): TDateTime;
/// <summary>An amount in cents; 0 when absent or null.</summary>
/// <exception cref="EAbbyJson">The value is not a whole number.</exception>
function AbbyJsonCents(const AObject: IAbbyJson; const AName: string): TAbbyCents;
/// <summary>An array of integers as strings, or of strings; empty when absent or null.</summary>
function AbbyJsonStrings(const AObject: IAbbyJson; const AName: string): TAbbyStringArray;
/// <summary>A member of any kind, for the fields kept as JSON; nil when absent or null.</summary>
function AbbyJsonMember(const AObject: IAbbyJson; const AName: string): IAbbyJson;

/// <summary>A Pascal open array as a TAbbyStringArray.</summary>
function AbbyStrings(const AValues: array of string): TAbbyStringArray;

// Values to write.

/// <summary>A UTC TDateTime as Unix seconds, or null for 0.</summary>
function AbbyJsonUnixTimeValue(AUtc: TDateTime): IAbbyJson;
/// <summary>A UTC TDateTime as an ISO 8601 string, or null for 0.</summary>
function AbbyJsonTimestampValue(AUtc: TDateTime): IAbbyJson;
/// <summary>A date as YYYY-MM-DD, or null for 0.</summary>
function AbbyJsonDateValue(ADate: TDateTime): IAbbyJson;
function AbbyJsonStringsValue(const AValues: TAbbyStringArray): IAbbyJson;
/// <summary>AValue, or a JSON null when it is nil.</summary>
function AbbyJsonOrNull(const AValue: IAbbyJson): IAbbyJson;

implementation

function AbbyRequireObject(const AJson: IAbbyJson; const AModel: string): IAbbyJson;
begin
  if not Assigned(AJson) or not AJson.IsObject then
    raise EAbbyJson.CreateFmt('%s: a JSON object was expected', [AModel]);
  Result := AJson;
end;

function AbbyRequireDocs(const AJson: IAbbyJson; const AModel: string): IAbbyJson;
begin
  Result := AbbyRequireObject(AJson, AModel).GetArray('docs');
  if not Assigned(Result) then
    raise EAbbyJson.CreateFmt('%s: the page has no "docs" array', [AModel]);
end;

function AbbyRequireArray(const AJson: IAbbyJson; const AModel: string): IAbbyJson;
begin
  if not Assigned(AJson) or not AJson.IsArray then
    raise EAbbyJson.CreateFmt('%s: a JSON array was expected', [AModel]);
  Result := AJson;
end;

/// <summary>The member, or nil when absent or null.</summary>
function Present(const AObject: IAbbyJson; const AName: string): IAbbyJson;
begin
  Result := AObject.Find(AName);
  if Assigned(Result) and Result.IsNull then
    Result := nil;
end;

function AbbyJsonUnixTime(const AObject: IAbbyJson; const AName: string): TDateTime;
var
  LValue: IAbbyJson;
  LSeconds: Int64;
  LDecimal: TAbbyDecimal;
  LText: string;
  LPoint: Integer;
begin
  Result := 0;
  LValue := Present(AObject, AName);
  if not Assigned(LValue) or LValue.IsObject or LValue.IsArray then
    Exit;
  // A whole number of seconds, or one with a fraction that is dropped.
  if not TAbbyDecimal.TryFromString(LValue.AsString, LDecimal) then
    Exit;
  LText := LDecimal.Normalized;
  LPoint := Pos('.', LText);
  if LPoint > 0 then
    LText := Copy(LText, 1, LPoint - 1);
  if TryStrToInt64(LText, LSeconds) then
    Result := AbbyUnixToDateTime(LSeconds);
end;

function AbbyJsonTimestamp(const AObject: IAbbyJson; const AName: string): TDateTime;
var
  LValue: IAbbyJson;
begin
  Result := 0;
  LValue := Present(AObject, AName);
  if Assigned(LValue) and (LValue.Kind = ajkString) then
    if not AbbyTryStrToTimestamp(LValue.AsString, Result) then
      Result := 0;
end;

function AbbyJsonAnyTime(const AObject: IAbbyJson; const AName: string): TDateTime;
var
  LValue: IAbbyJson;
begin
  Result := 0;
  LValue := Present(AObject, AName);
  if Assigned(LValue) and (LValue.Kind = ajkString) then
    Result := AbbyJsonTimestamp(AObject, AName);
  // A number, or a string of digits.
  if Result = 0 then
    Result := AbbyJsonUnixTime(AObject, AName);
end;

function AbbyJsonDate(const AObject: IAbbyJson; const AName: string): TDateTime;
var
  LValue: IAbbyJson;
begin
  Result := 0;
  LValue := Present(AObject, AName);
  if Assigned(LValue) and (LValue.Kind = ajkString) then
    if not AbbyTryStrToDate(Copy(LValue.AsString, 1, 10), Result) then
      Result := 0;
end;

function AbbyJsonCents(const AObject: IAbbyJson; const AName: string): TAbbyCents;
var
  LValue: IAbbyJson;
  LDecimal: TAbbyDecimal;
  LText: string;
begin
  Result := 0;
  LValue := Present(AObject, AName);
  if not Assigned(LValue) then
    Exit;
  if LValue.IsObject or LValue.IsArray
    or not TAbbyDecimal.TryFromString(LValue.AsString, LDecimal) then
    raise EAbbyJson.CreateFmt('"%s" is not an amount in cents', [AName]);
  // 1999 and 1999.0 are cents; 19.99 is not, and is never truncated.
  LText := LDecimal.Normalized;
  if (Pos('.', LText) > 0) or not TryStrToInt64(LText, Result) then
    raise EAbbyJson.CreateFmt('"%s" is %s, not a whole number of cents', [AName, LValue.AsString]);
end;

function AbbyJsonStrings(const AObject: IAbbyJson; const AName: string): TAbbyStringArray;
begin
  Result := AObject.GetStrings(AName);
end;

function AbbyJsonMember(const AObject: IAbbyJson; const AName: string): IAbbyJson;
begin
  Result := Present(AObject, AName);
end;

function AbbyStrings(const AValues: array of string): TAbbyStringArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(AValues));
  for I := 0 to High(AValues) do
    Result[I] := AValues[I];
end;

function AbbyJsonUnixTimeValue(AUtc: TDateTime): IAbbyJson;
begin
  if AUtc = 0 then
    Result := TAbbyJson.NewNull
  else
    Result := TAbbyJson.NewInt64(AbbyDateTimeToUnix(AUtc));
end;

function AbbyJsonTimestampValue(AUtc: TDateTime): IAbbyJson;
begin
  if AUtc = 0 then
    Result := TAbbyJson.NewNull
  else
    Result := TAbbyJson.NewString(AbbyTimestampToStr(AUtc));
end;

function AbbyJsonDateValue(ADate: TDateTime): IAbbyJson;
begin
  if ADate = 0 then
    Result := TAbbyJson.NewNull
  else
    Result := TAbbyJson.NewString(AbbyDateToStr(ADate));
end;

function AbbyJsonStringsValue(const AValues: TAbbyStringArray): IAbbyJson;
var
  I: Integer;
begin
  Result := TAbbyJson.NewArray;
  for I := 0 to High(AValues) do
    Result.AddString(AValues[I]);
end;

function AbbyJsonOrNull(const AValue: IAbbyJson): IAbbyJson;
begin
  if Assigned(AValue) then
    Result := AValue
  else
    Result := TAbbyJson.NewNull;
end;

{ TAbbyPageInfo }

class function TAbbyPageInfo.FromJson(const AJson: IAbbyJson): TAbbyPageInfo;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(AJson, 'TAbbyPageInfo');
  Result.Page := LJson.GetInteger('page');
  Result.Limit := LJson.GetInteger('limit');
  Result.TotalDocs := LJson.GetInt64('totalDocs');
  Result.TotalPages := LJson.GetInteger('totalPages');
  Result.HasNextPage := LJson.GetBoolean('hasNextPage');
  Result.HasPrevPage := LJson.GetBoolean('hasPrevPage');
  Result.CountWithoutFilters := LJson.GetInt64('countWithoutFilters');
end;

end.
