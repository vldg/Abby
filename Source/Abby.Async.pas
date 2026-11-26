unit Abby.Async;

{
  Background calls for the Abby SDK.
  ----------------------------------
  A UI thread must never wait for the API. TAbbyAsync takes the work
  (a request, or several) in a method of object, runs it on its own thread,
  and delivers the outcome on the main thread: nil when it went through, the
  EAbby (or its descendant) when it did not. No anonymous method, so the
  same unit serves Delphi and FreePascal 3.2: the work is a plain method of
  object, chosen by the application.

  Run returns the call itself; it frees itself after OnDone returns. OnDone
  runs on the MAIN THREAD, either pumped normally (a UI loop) or by
  CheckSynchronize in a console program.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Classes, Abby.Types;

type
  /// <summary>The request(s) to run in the background. Raising reports a failure.</summary>
  TAbbyWorkMethod = procedure of object;
  /// <summary>
  ///   The outcome, on the main thread. AError is nil on success. ASender
  ///   frees itself right after the handler returns: keep nothing of it.
  /// </summary>
  TAbbyWorkDoneEvent = procedure(ASender: TObject;
    const AError: EAbby) of object;

  /// <summary>One background call; created by Run, never instantiated by hand.</summary>
  TAbbyAsync = class(TThread)
  private
    FWork: TAbbyWorkMethod;
    FOnDone: TAbbyWorkDoneEvent;
    FError: EAbby;
    procedure Deliver;
  protected
    procedure Execute; override;
  public
    /// <summary>
    ///   Runs AWork on a background thread and calls AOnDone with the
    ///   outcome on the main thread.
    /// </summary>
    class function Run(const AWork: TAbbyWorkMethod;
      const AOnDone: TAbbyWorkDoneEvent): TAbbyAsync; static;
  end;

implementation

{ TAbbyAsync }

class function TAbbyAsync.Run(const AWork: TAbbyWorkMethod;
  const AOnDone: TAbbyWorkDoneEvent): TAbbyAsync;
begin
  // FreeOnTerminate after Execute returns, so the queued Synchronize above
  // ran before anything is freed, and no hanging reference survives.
  Result := TAbbyAsync.Create(True);
  Result.FreeOnTerminate := True;
  Result.FWork := AWork;
  Result.FOnDone := AOnDone;
  Result.Start;
end;

procedure TAbbyAsync.Deliver;
begin
  if Assigned(FOnDone) then
    FOnDone(Self, FError);
  FError.Free;
  FError := nil;
end;

procedure TAbbyAsync.Execute;
var
  LCaught: TObject;
begin
  // The exception is acquired, not swallowed: the handler below would free
  // it, and the main thread still has to see it through Deliver.
  FError := nil;
  try
    FWork();
  except
    on E: EAbby do
    begin
      LCaught := AcquireExceptionObject;
      FError := EAbby(LCaught);
    end;
  end;
  // Deliver runs on the main thread while this thread waits; FreeOnTerminate
  // then ends the call after Deliver returned.
  Synchronize(Deliver);
end;

end.
