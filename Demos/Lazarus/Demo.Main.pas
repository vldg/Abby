unit Demo.Main;

// Lazarus demo of the Abby SDK (FreePascal only).
// ----------------------------------------------
// Type an API key, then each button sends its request in the background
// through TAbby.RunAsync: the company of the key, then one page of
// contacts. Nothing is changed. The results, the SDK's log lines and the
// errors reach the memo on the main thread. A real application would keep
// the key out of the UI and read it from a vault or its configuration.

{$MODE DELPHI}{$H+}

interface

uses
  SysUtils, Classes, SyncObjs, Graphics, Controls, Forms, StdCtrls,
  Abby.Types, Abby.Query, Abby.Async, Abby.Component, Abby.Models.Common, Abby.Models.Company,
  Abby.Models.Contacts;

type
  TFormAbbyDemo = class(TForm)
    lblKey: TLabel;
    edtKey: TEdit;
    btnCompany: TButton;
    btnContacts: TButton;
    memoLog: TMemo;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnCompanyClick(Sender: TObject);
    procedure btnContactsClick(Sender: TObject);
  private
    FAbby: TAbby;
    FApiKey: string;
    FLock: TCriticalSection;
    FPending: TStringList;
    FMe: TAbbyMe;
    FContacts: TAbbyContactPage;
    procedure GiveKey(Sender: TObject; var AApiKey: string);
    procedure LogLine(Sender: TObject; const ALine: string);
    procedure FlushLog;
    procedure TakeError(Sender: TObject; const AError: EAbby);
    procedure FetchCompany;
    procedure ShowCompany;
    procedure FetchContacts;
    procedure ShowContacts;
    procedure Start(const AWork: TAbbyWorkMethod);
    procedure Busy(ABusy: Boolean);
  end;

var
  FormAbbyDemo: TFormAbbyDemo;

implementation

{$R *.lfm}

procedure TFormAbbyDemo.FormCreate(Sender: TObject);
begin
  FLock := TCriticalSection.Create;
  FPending := TStringList.Create;
  FAbby := TAbby.Create(Self);
  FAbby.OnGetApiKey := GiveKey;
  FAbby.OnLog := LogLine;
  FAbby.OnError := TakeError;
  memoLog.Lines.Add('Type an API key above, then pick a button. The requests only read,');
  memoLog.Lines.Add('in the background; the SDK log lines and the results come here.');
end;

procedure TFormAbbyDemo.FormDestroy(Sender: TObject);
begin
  // The component waits for its calls; then no log line may reach a dead form.
  FreeAndNil(FAbby);
  TThread.RemoveQueuedEvents(nil, FlushLog);
  FreeAndNil(FPending);
  FreeAndNil(FLock);
end;

procedure TFormAbbyDemo.GiveKey(Sender: TObject; var AApiKey: string);
begin
  // On the background thread: the key was copied from the edit box before.
  AApiKey := FApiKey;
end;

procedure TFormAbbyDemo.LogLine(Sender: TObject; const ALine: string);
begin
  // On the thread that sent the request: the memo is touched on the main one.
  FLock.Enter;
  try
    FPending.Add(ALine);
  finally
    FLock.Leave;
  end;
  TThread.Queue(nil, FlushLog);
end;

procedure TFormAbbyDemo.FlushLog;
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := 0 to FPending.Count - 1 do
      memoLog.Lines.Add(FPending[I]);
    FPending.Clear;
  finally
    FLock.Leave;
  end;
end;

procedure TFormAbbyDemo.TakeError(Sender: TObject; const AError: EAbby);
begin
  FlushLog;
  memoLog.Lines.Add('Error: ' + AError.Message);
  Busy(False);
end;

procedure TFormAbbyDemo.Busy(ABusy: Boolean);
begin
  btnCompany.Enabled := not ABusy;
  btnContacts.Enabled := not ABusy;
end;

procedure TFormAbbyDemo.Start(const AWork: TAbbyWorkMethod);
begin
  FApiKey := Trim(edtKey.Text);
  Busy(True);
  FAbby.RunAsync(AWork);
end;

procedure TFormAbbyDemo.btnCompanyClick(Sender: TObject);
begin
  Start(FetchCompany);
end;

procedure TFormAbbyDemo.FetchCompany;
begin
  FMe := FAbby.Api.Company.GetMe;
  TThread.Synchronize(nil, ShowCompany);
end;

procedure TFormAbbyDemo.ShowCompany;
begin
  FlushLog;
  if FMe.HasCompany then
  begin
    memoLog.Lines.Add('Company: ' + FMe.Company.CommercialName);
    if FMe.Company.IsInTestMode then
      memoLog.Lines.Add('In test mode: its documents are marked test.')
    else
      memoLog.Lines.Add('Not in test mode: finalized documents are real ones.');
  end;
  Busy(False);
end;

procedure TFormAbbyDemo.btnContactsClick(Sender: TObject);
begin
  Start(FetchContacts);
end;

procedure TFormAbbyDemo.FetchContacts;
begin
  FContacts := FAbby.Api.Contacts.List(TAbbyPageQuery.First(25));
  TThread.Synchronize(nil, ShowContacts);
end;

procedure TFormAbbyDemo.ShowContacts;
var
  I: Integer;
begin
  FlushLog;
  memoLog.Lines.Add(Format('Contacts: %d in all, %d on this page', [FContacts.TotalDocs,
    Length(FContacts.Items)]));
  for I := 0 to High(FContacts.Items) do
    memoLog.Lines.Add('  ' + FContacts.Items[I].FullName);
  Busy(False);
end;

end.
