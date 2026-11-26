unit Test.Abby.Runner;

{
  Console runner of AbbyTests (Delphi).
  -------------------------------------
  TextTestRunner's behaviour (text output, exit code = errors + failures),
  plus a filter:

    --suite=<text>    runs only the tests whose path contains this text;
                      repeatable, one match is enough.
    --exclude=<text>  removes the tests whose path contains this text;
                      repeatable, and wins over --suite.
    --list            writes the selected paths without running them.
    --live            adds the live tests, read-only, against the real API
                      (Test.Abby.Live); --live-write adds its writes too.

  A test's path is "Suite\Class\Method", compared ignoring case, for
  example --suite=Client\TestClient\Test429Backoff.

  Ported from DARVA's Test.Darva.Lanceur.
}

interface

/// <summary>Runs the registered tests as the command line says.</summary>
/// <remarks>Ends the process with errors + failures as exit code.</remarks>
procedure RunConsoleTests;

implementation

uses
  System.SysUtils, System.Classes, TestFramework, TextTestRunner;

type
  TRunnerOptions = record
    Suites: TArray<string>;
    Exclusions: TArray<string>;
    List: Boolean;
  end;

function ReadOptions: TRunnerOptions;
const
  cSuite = '--suite=';
  cExclude = '--exclude=';
var
  I: Integer;
  LArgument: string;
begin
  Result := Default(TRunnerOptions);
  for I := 1 to ParamCount do
  begin
    LArgument := ParamStr(I);
    if LArgument.StartsWith(cSuite, True) then
      Result.Suites := Result.Suites + [LArgument.Substring(Length(cSuite)).ToLower]
    else if LArgument.StartsWith(cExclude, True) then
      Result.Exclusions := Result.Exclusions + [LArgument.Substring(Length(cExclude)).ToLower]
    else if SameText(LArgument, '--list') then
      Result.List := True
    else if SameText(LArgument, '--live') or SameText(LArgument, '--live-write') then
      // Read by Test.Abby.Live, which registers the live tests.
    else
    begin
      Writeln(ErrOutput, 'Unknown argument: ', LArgument);
      Writeln(ErrOutput, 'Usage: AbbyTests [--suite=<text>]... [--exclude=<text>]... [--list] [--live | --live-write]');
      Halt(2);
    end;
  end;
end;

function IsSelected(const APath: string; const AOptions: TRunnerOptions): Boolean;
var
  LPath, LText: string;
begin
  LPath := APath.ToLower;
  for LText in AOptions.Exclusions do
    if LPath.Contains(LText) then
      Exit(False);
  if Length(AOptions.Suites) = 0 then
    Exit(True);
  for LText in AOptions.Suites do
    if LPath.Contains(LText) then
      Exit(True);
  Result := False;
end;

/// <summary>Applies the filter to the leaves; returns how many tests are selected.</summary>
function ApplyFilter(const ATest: ITest; const APath: string; const AOptions: TRunnerOptions;
  const AList: TStrings): Integer;
var
  LChildren: IInterfaceList;
  LPath: string;
  I: Integer;
begin
  LChildren := ATest.Tests;
  if LChildren.Count = 0 then
  begin
    ATest.Enabled := IsSelected(APath, AOptions);
    if ATest.Enabled then
    begin
      AList.Add(APath);
      Exit(1);
    end;
    Exit(0);
  end;

  Result := 0;
  for I := 0 to LChildren.Count - 1 do
  begin
    LPath := (LChildren[I] as ITest).Name;
    if APath <> '' then
      LPath := APath + '\' + LPath;
    Inc(Result, ApplyFilter(LChildren[I] as ITest, LPath, AOptions, AList));
  end;
  ATest.Enabled := Result > 0;
end;

procedure RunConsoleTests;
var
  LOptions: TRunnerOptions;
  LPaths: TStringList;
  LRoot: ITest;
  LCount, LCode: Integer;
  LResult: TTestResult;
begin
  LOptions := ReadOptions;
  LRoot := RegisteredTests;
  LPaths := TStringList.Create;
  try
    LCount := ApplyFilter(LRoot, '', LOptions, LPaths);
    if LOptions.List then
    begin
      Writeln(LPaths.Text);
      Writeln(LCount, ' test(s) selected.');
      Exit;
    end;
  finally
    LPaths.Free;
  end;

  if LCount = 0 then
  begin
    Writeln(ErrOutput, 'No test matches the filter.');
    Halt(2);
  end;

  LResult := TestFramework.RunTest(LRoot, [TTextTestListener.Create]);
  try
    LCode := LResult.ErrorCount + LResult.FailureCount;
  finally
    LResult.Free;
  end;
  if LCode <> 0 then
    Halt(LCode);
end;

end.
