unit Abby.Http.Delphi;

{
  Native Delphi transport: THTTPClient, the system's own network stack.
  ---------------------------------------------------------------------
  WinHTTP and SChannel on Windows, NSURLSession on macOS and iOS, the Java
  API on Android, libcurl on Linux. No DLL to ship, and the system checks the
  certificate chain.

  One THTTPClient per request, so the transport can serve several threads.
  Redirects are not followed, so that every transport returns the same thing.
  Linking this unit registers it as cAbbyTransportDelphi.

  TimeoutMs is a deadline for the whole request, enforced here. THTTPClient's
  own timeouts are not enough: on Windows it waits for the response headers in
  WinHttpReceiveResponse, which WINHTTP_OPTION_RECEIVE_RESPONSE_TIMEOUT bounds
  (90 s by default), not WinHttpSetTimeouts, which ResponseTimeout sets. With
  a deadline the request therefore runs asynchronously, and cancelling it
  closes its handle, which interrupts the wait. A cancel that lags, as with
  libcurl on Linux, does not hold the call: the request is handed to a thread
  that frees its objects when it really ends, and its raw body is copied, so
  that it never reads the caller's stream after the call returns.

  Ported from DARVA's Interf.Darva.Http.Natif. Delphi only: FreePascal uses
  Abby.Http.Fpc.
}

{$IFDEF FPC}
  {$FATAL Abby.Http.Delphi is for Delphi only: use Abby.Http.Fpc under FreePascal.}
{$ENDIF}

{$I Abby.inc}

interface

uses
  Abby.Http;

type
  TAbbyDelphiTransport = class(TInterfacedObject, IAbbyHttpTransport)
  public
    function Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.Types, System.Net.URLClient, System.Net.HttpClient,
  System.Net.Mime;

const
  /// <summary>Wait, after the cancel, for the request to really end.</summary>
  /// <remarks>
  ///   On Windows the cancel closes the WinHTTP handle and the request stops
  ///   at once. Under Linux (libcurl, WSL 1) DARVA measured 5 to 12 s, once
  ///   18 min. Beyond this delay, FreeWhenDone takes over and the call returns.
  /// </remarks>
  cEndAfterCancelMs = 500;
  cWaitForever = Cardinal($FFFFFFFF);

/// <summary>
///   Hands the client and streams of a cancelled request that is still
///   running to a thread, which frees them when it really stops, never before.
/// </summary>
procedure FreeWhenDone(AAsync: IAsyncResult; ARequest: IHTTPRequest; AClient: THTTPClient;
  AForm: TMultipartFormData; ABody, AReceived: TStream);
begin
  TThread.CreateAnonymousThread(
    procedure
    begin
      AAsync.AsyncWaitEvent.WaitFor(cWaitForever);
      AAsync := nil;
      ARequest := nil;
      AClient.Free;
      AForm.Free;
      ABody.Free;
      AReceived.Free;
    end).Start;
end;

function TAbbyDelphiTransport.Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
var
  LClient: THTTPClient;
  LRequest: IHTTPRequest;
  LResponse: IHTTPResponse;
  LAsync: IAsyncResult;
  LForm: TMultipartFormData;
  LBody: TStream;
  LReceived: TBytesStream;
  LHeader: TAbbyHttpHeader;
  LPart: TAbbyHttpPart;
  LHeaders: TAbbyHttpHeaderArray;
  LNet: TNetHeader;
begin
  LForm := nil;
  LBody := nil;
  LReceived := TBytesStream.Create;
  LClient := THTTPClient.Create;
  try
    try
      LClient.HandleRedirects := False;
      if ARequest.TimeoutMs > 0 then
      begin
        LClient.ConnectionTimeout := ARequest.TimeoutMs;
        LClient.SendTimeout := ARequest.TimeoutMs;
        LClient.ResponseTimeout := ARequest.TimeoutMs;
      end;
      LRequest := LClient.GetRequest(ARequest.Method, ARequest.URL);
      for LHeader in ARequest.Headers do
        LRequest.AddHeader(LHeader.Name, LHeader.Value);

      if Length(ARequest.Parts) > 0 then
      begin
        LForm := TMultipartFormData.Create;
        for LPart in ARequest.Parts do
          if LPart.IsFile then
            LForm.AddStream(LPart.Name, LPart.Stream, False, LPart.FileName, LPart.ContentType)
          else
            LForm.AddField(LPart.Name, LPart.Text, LPart.ContentType);
        LRequest.SourceStream := LForm.Stream;
        LRequest.SetHeaderValue('Content-Type', LForm.MimeTypeHeader);
      end
      else if Length(ARequest.Form) > 0 then
      begin
        LBody := TStringStream.Create(AbbyEncodeForm(ARequest.Form), TEncoding.ASCII);
        LRequest.SourceStream := LBody;
        if ARequest.Header('Content-Type') = '' then
          LRequest.SetHeaderValue('Content-Type', 'application/x-www-form-urlencoded');
      end
      else if Assigned(ARequest.Body) then
      begin
        if ARequest.TimeoutMs > 0 then
        begin
          // A copy: a request abandoned at the deadline may still read its
          // body, and the caller's stream must no longer serve it.
          LBody := TMemoryStream.Create;
          if ARequest.Body.Size > ARequest.Body.Position then
            LBody.CopyFrom(ARequest.Body, ARequest.Body.Size - ARequest.Body.Position);
          LBody.Position := 0;
          LRequest.SourceStream := LBody;
        end
        else
          LRequest.SourceStream := ARequest.Body;
      end;

      if ARequest.TimeoutMs > 0 then
      begin
        LAsync := LClient.BeginExecute(LRequest, LReceived);
        if LAsync.AsyncWaitEvent.WaitFor(ARequest.TimeoutMs) <> TWaitResult.wrSignaled then
        begin
          LAsync.Cancel;
          // The operation must end before the client and streams are freed.
          // If it lags, a thread frees them when it does.
          if LAsync.AsyncWaitEvent.WaitFor(cEndAfterCancelMs) <> TWaitResult.wrSignaled then
          begin
            FreeWhenDone(LAsync, LRequest, LClient, LForm, LBody, LReceived);
            LClient := nil;
            LForm := nil;
            LBody := nil;
            LReceived := nil;
          end;
          raise EAbbyTransport.CreateCause(Format('%s %s: timed out after %d ms',
            [ARequest.Method, ARequest.URL, ARequest.TimeoutMs]), 'timeout');
        end;
        LResponse := THTTPClient.EndAsyncHTTP(LAsync);
      end
      else
        LResponse := LClient.Execute(LRequest, LReceived);

      LHeaders := nil;
      for LNet in LResponse.Headers do
        AbbyAddHeader(LHeaders, LNet.Name, LNet.Value);
      Result := TAbbyHttpResponse.Create(LResponse.StatusCode, LHeaders,
        Copy(LReceived.Bytes, 0, LReceived.Size));
    except
      // Every client failure descends from ENetException, a refused
      // certificate included (ENetHTTPCertificateException). No status raises.
      on E: ENetException do
        raise EAbbyTransport.CreateCause(Format('%s %s: %s', [ARequest.Method, ARequest.URL,
          E.Message]), E.ClassName);
    end;
  finally
    LAsync := nil;
    LRequest := nil;
    LResponse := nil;
    LClient.Free;
    LForm.Free;
    LBody.Free;
    LReceived.Free;
  end;
end;

function CreateDelphiTransport: IAbbyHttpTransport;
begin
  Result := TAbbyDelphiTransport.Create;
end;

initialization
  TAbbyHttpTransports.RegisterTransport(cAbbyTransportDelphi, CreateDelphiTransport);

end.
