unit Test.Abby.Async;

{
  Tests of Abby.Async. The runner here is a console program: the main
  thread pumps CheckSynchronize itself to let the deliveries through, which
  proves they reach whatever pumps the queue, UI loop or not.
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
  Abby.Types, Abby.Async;

type
  TestAsync = class(TTestCase)
  private
    FDoneOnMainThread: Boolean;
    FDoneCount: Integer;
    FErrorMessage: string;
    FErrorClass: string;
    FWorkThreadId: TThreadID;
    procedure WorkOk;
    procedure WorkFails;
    procedure Done(ASender: TObject; const AError: EAbby);
    procedure PumpUntilDone;
  public
    procedure SetUp; override;
  published
    procedure TestDeliversOnMainThread;
    procedure TestWorkRunsOnAnotherThread;
    procedure TestErrorReachesTheHandler;
    procedure TestTwoCallsInARow;
  end;

implementation

uses
  Test.Abby.Support;

procedure TestAsync.SetUp;
begin
  FDoneOnMainThread := False;
  FDoneCount := 0;
  FErrorMessage := '';
  FErrorClass := '';
  FWorkThreadId := 0;
end;

procedure TestAsync.WorkOk;
begin
  FWorkThreadId := TThread.CurrentThread.ThreadID;
end;

procedure TestAsync.WorkFails;
begin
  raise EAbby.Create('the call failed on purpose');
end;

procedure TestAsync.Done(ASender: TObject; const AError: EAbby);
begin
  Inc(FDoneCount);
  FDoneOnMainThread := TThread.CurrentThread.ThreadID = MainThreadID;
  if AError <> nil then
    FErrorMessage := AError.Message
  else
    FErrorMessage := '';
  FErrorClass := AError.ClassName;
end;

procedure TestAsync.PumpUntilDone;
var
  LDeadline: Int64;
begin
  // The console runner has no message loop, so the queue is pumped by hand.
  LDeadline := UptimeMs + 5000;
  while (FDoneCount = 0) and (UptimeMs < LDeadline) do
  begin
    {$IFDEF FPC}
    CheckSynchronize(25);
    {$ELSE}
    CheckSynchronize;
    Sleep(25);
    {$ENDIF}
  end;
  if FDoneCount = 0 then
    Fail('The async call never delivered its outcome');
end;

procedure TestAsync.TestDeliversOnMainThread;
begin
  TAbbyAsync.Run(WorkOk, Done);
  PumpUntilDone;
  CheckTrue(FDoneOnMainThread, 'The outcome lands on the main thread');
  CheckEquals('', FErrorMessage, 'No error when the work went through');
  CheckEquals(1, FDoneCount, 'The handler ran once');
end;

procedure TestAsync.TestWorkRunsOnAnotherThread;
begin
  TAbbyAsync.Run(WorkOk, Done);
  PumpUntilDone;
  CheckTrue(FWorkThreadId <> MainThreadID, 'The work ran in the background');
  CheckTrue(FWorkThreadId <> TThreadID(0), 'The work ran somewhere');
end;

procedure TestAsync.TestErrorReachesTheHandler;
begin
  TAbbyAsync.Run(WorkFails, Done);
  PumpUntilDone;
  CheckTrue(FDoneOnMainThread, 'Also an error reaches the main thread');
  CheckEquals('EAbby', FErrorClass, 'The EAbby class came through');
  CheckEquals('the call failed on purpose', FErrorMessage);
end;

procedure TestAsync.TestTwoCallsInARow;
var
  I: Integer;
begin
  for I := 1 to 2 do
  begin
    FDoneCount := 0;
    TAbbyAsync.Run(WorkOk, Done);
    PumpUntilDone;
    CheckEquals(1, FDoneCount, 'Call ' + IntToStr(I) + ' delivered once');
  end;
end;

initialization
  RegisterAbbyTest('Async', TestAsync);

end.
