unit Abby.Query;

{
  Query strings of the Abby API.
  ------------------------------
  List endpoints are paginated by page number:
    - page   from 1.
    - limit  the page size; at most 100 where the docs state a maximum.
  The docs list both as optional on some routes that refuse a request
  without them (/contacts), so a list call always sends both.

  Other parameters follow the API's own conventions, which TAbbyPageQuery
  writes:
    - An array repeats its key: state=draft&state=finalized (AddValues).
    - A date range is two YYYY-MM-DD dates under "range", read in the
      Europe/Paris time zone, and is ignored unless "rangeType" names the
      date it filters on (SetRange).
    - Booleans are written "true" or "false" (AddBoolean).
  Every name and value is percent-encoded.

  Records with value semantics: copying a query copies its parameters.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types;

type
  TAbbyQueryParam = record
    Name: string;
    Value: string;
  end;

  TAbbyQueryParamArray = array of TAbbyQueryParam;

  /// <summary>
  ///   The query of an operation: the page and the page size of a list, and
  ///   any other parameter the operation documents.
  /// </summary>
  TAbbyPageQuery = record
  private
    FParams: TAbbyQueryParamArray;
    procedure Append(const AName, AValue: string);
  public
    /// <summary>The page to read, from 1; 0 leaves it out.</summary>
    Page: Integer;
    /// <summary>The page size; 0 leaves it out.</summary>
    Limit: Integer;
    /// <summary>A query with no page, limit or parameter.</summary>
    class function Empty: TAbbyPageQuery; static;
    /// <summary>The first page, of ALimit items.</summary>
    class function First(ALimit: Integer): TAbbyPageQuery; static;
    /// <summary>A query on page APage, of ALimit items.</summary>
    class function Make(APage, ALimit: Integer): TAbbyPageQuery; static;
    /// <summary>The same query on the next page.</summary>
    function Next: TAbbyPageQuery;
    /// <summary>Adds a parameter; adding a name again repeats its key.</summary>
    procedure AddParam(const AName, AValue: string);
    procedure AddInt64(const AName: string; AValue: Int64);
    /// <summary>Written "true" or "false".</summary>
    procedure AddBoolean(const AName: string; AValue: Boolean);
    /// <summary>Written YYYY-MM-DD.</summary>
    procedure AddDate(const AName: string; ADate: TDateTime);
    /// <summary>One key per value: state=draft&amp;state=finalized.</summary>
    procedure AddValues(const AName: string; const AValues: array of string);
    /// <summary>Replaces every parameter of that name with one.</summary>
    procedure SetParam(const AName, AValue: string);
    /// <summary>Removes every parameter of that name.</summary>
    procedure RemoveParam(const AName: string);
    /// <summary>
    ///   range=AFrom&amp;range=ATo&amp;rangeType=ARangeType, both bounds
    ///   included. Replaces an earlier range.
    /// </summary>
    procedure SetRange(const ARangeType: string; AFrom, ATo: TDateTime);
    function HasParam(const AName: string): Boolean;
    /// <summary>The first value of a parameter; empty when absent.</summary>
    function Param(const AName: string): string;
    function Params: TAbbyQueryParamArray;
    /// <summary>
    ///   The query string, without the leading "?": page, limit, then the
    ///   other parameters in the order they were added, each name and value
    ///   percent-encoded.
    /// </summary>
    /// <exception cref="EAbby">A negative page or limit.</exception>
    function ToQueryString: string;
  end;

implementation

{ TAbbyPageQuery }

class function TAbbyPageQuery.Empty: TAbbyPageQuery;
begin
  Result.Page := 0;
  Result.Limit := 0;
  Result.FParams := nil;
end;

class function TAbbyPageQuery.First(ALimit: Integer): TAbbyPageQuery;
begin
  Result := Make(1, ALimit);
end;

class function TAbbyPageQuery.Make(APage, ALimit: Integer): TAbbyPageQuery;
begin
  Result := Empty;
  Result.Page := APage;
  Result.Limit := ALimit;
end;

function TAbbyPageQuery.Next: TAbbyPageQuery;
begin
  Result := Self;
  if Result.Page < 1 then
    Result.Page := 2
  else
    Inc(Result.Page);
end;

procedure TAbbyPageQuery.Append(const AName, AValue: string);
var
  LParams: TAbbyQueryParamArray;
begin
  // A new array each time: a copy of this record keeps its own parameters.
  LParams := Copy(FParams);
  SetLength(LParams, Length(LParams) + 1);
  LParams[High(LParams)].Name := AName;
  LParams[High(LParams)].Value := AValue;
  FParams := LParams;
end;

procedure TAbbyPageQuery.AddParam(const AName, AValue: string);
begin
  if AName = '' then
    raise EAbby.Create('A query parameter needs a name');
  Append(AName, AValue);
end;

procedure TAbbyPageQuery.AddInt64(const AName: string; AValue: Int64);
begin
  AddParam(AName, IntToStr(AValue));
end;

procedure TAbbyPageQuery.AddBoolean(const AName: string; AValue: Boolean);
begin
  if AValue then
    AddParam(AName, 'true')
  else
    AddParam(AName, 'false');
end;

procedure TAbbyPageQuery.AddDate(const AName: string; ADate: TDateTime);
begin
  AddParam(AName, AbbyDateToStr(ADate));
end;

procedure TAbbyPageQuery.AddValues(const AName: string; const AValues: array of string);
var
  I: Integer;
begin
  for I := 0 to High(AValues) do
    AddParam(AName, AValues[I]);
end;

procedure TAbbyPageQuery.RemoveParam(const AName: string);
var
  LParams: TAbbyQueryParamArray;
  I, LCount: Integer;
begin
  LParams := nil;
  SetLength(LParams, Length(FParams));
  LCount := 0;
  for I := 0 to High(FParams) do
    if FParams[I].Name <> AName then
    begin
      LParams[LCount] := FParams[I];
      Inc(LCount);
    end;
  SetLength(LParams, LCount);
  FParams := LParams;
end;

procedure TAbbyPageQuery.SetParam(const AName, AValue: string);
begin
  RemoveParam(AName);
  AddParam(AName, AValue);
end;

procedure TAbbyPageQuery.SetRange(const ARangeType: string; AFrom, ATo: TDateTime);
begin
  if Trunc(ATo) < Trunc(AFrom) then
    raise EAbby.CreateFmt('Range %s to %s ends before it starts',
      [AbbyDateToStr(AFrom), AbbyDateToStr(ATo)]);
  RemoveParam('range');
  RemoveParam('rangeType');
  AddDate('range', AFrom);
  AddDate('range', ATo);
  AddParam('rangeType', ARangeType);
end;

function TAbbyPageQuery.HasParam(const AName: string): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(FParams) do
    if FParams[I].Name = AName then
      Exit(True);
  Result := False;
end;

function TAbbyPageQuery.Param(const AName: string): string;
var
  I: Integer;
begin
  for I := 0 to High(FParams) do
    if FParams[I].Name = AName then
      Exit(FParams[I].Value);
  Result := '';
end;

function TAbbyPageQuery.Params: TAbbyQueryParamArray;
begin
  Result := Copy(FParams);
end;

function TAbbyPageQuery.ToQueryString: string;
var
  LQuery: string;
  I: Integer;

  procedure AddParameter(const AName, AValue: string);
  begin
    if LQuery <> '' then
      LQuery := LQuery + '&';
    LQuery := LQuery + AbbyUrlEncode(AName) + '=' + AbbyUrlEncode(AValue);
  end;

begin
  LQuery := '';
  if Page < 0 then
    raise EAbby.CreateFmt('Page %d is negative', [Page]);
  if Limit < 0 then
    raise EAbby.CreateFmt('Limit %d is negative', [Limit]);
  if Page > 0 then
    AddParameter('page', IntToStr(Page));
  if Limit > 0 then
    AddParameter('limit', IntToStr(Limit));
  for I := 0 to High(FParams) do
    AddParameter(FParams[I].Name, FParams[I].Value);
  Result := LQuery;
end;

end.
