unit Abby.Http.Indy;

{
  Indy transport.
  ---------------
  TIdHTTP of Indy 10, shipped with RAD Studio and available for FreePascal.
  One client per request, so the transport can serve several threads.
  Redirects are not followed, and every status comes back as a response:
  hoNoProtocolErrorException keeps none from raising, and
  hoWantProtocolErrorContent keeps the body they carried.

  TimeoutMs bounds the connection and each read: Indy has no deadline for
  the whole request, and a server that answers slowly but steadily can take
  longer. Unlike the Delphi native transport, the call is not asynchronous,
  and the body is copied, as TFPHTTPClient does, so that neither the client
  nor the caller's stream is held after the call returns.

  The multipart body is written here: Indy's TIdMultiPartFormDataStream is
  not used, so that both native adapters send the same shape. Text parts go
  as UTF-8 without Content-Type unless one is given, file parts with their
  name and type.

  HTTPS needs an SSL IOHandler: one is created for an https URL, and its
  OpenSSL libraries must ship with the application, as for the FPC
  transport.

  Checked on Delphi 13 only: this machine has no Indy for FreePascal, so
  the FPC build of this unit stays to be checked once indylaz is installed.
}

{$I Abby.inc}

interface

uses
  Abby.Http;

type
  TAbbyIndyTransport = class(TInterfacedObject, IAbbyHttpTransport)
  public
    function Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
  end;

implementation

uses
  SysUtils, Classes, IdGlobal, IdException, IdBaseComponent, IdComponent,
  IdTCPConnection, IdTCPClient, IdHTTP, IdSSLOpenSSL, Abby.Types;

type
  /// <summary>DoRequest is protected on TIdHTTP: it is the one way to send
  ///   a method TIdHTTP has no wrapper for, so the adapter exposes it.</summary>
  TAbbyIndyHttpClient = class(TIdHTTP)
  public
    procedure Send(const AMethod: string; const AURL: string; ASource, AResponseContent: TStream);
  end;

procedure TAbbyIndyHttpClient.Send(const AMethod: string; const AURL: string;
  ASource, AResponseContent: TStream);
begin
  // No reply is refused: like the other transports, this one answers every
  // status, and TIdHTTP must never raise on one.
  DoRequest(AMethod, AURL, ASource, AResponseContent, []);
end;

/// <summary>Appends text, as UTF-8, to a stream.</summary>
procedure WriteText(AStream: TStream; const AText: string);
var
  LBytes: TBytes;
begin
  LBytes := AbbyUtf8Encode(AText);
  if Length(LBytes) > 0 then
    AStream.WriteBuffer(LBytes[0], Length(LBytes));
end;

function NewBoundary: string;
var
  LGuid: TGUID;
begin
  CreateGUID(LGuid);
  Result := '----AbbyBoundary' + StringReplace(StringReplace(StringReplace(GUIDToString(LGuid),
    '{', '', []), '}', '', []), '-', '', [rfReplaceAll]);
end;

/// <summary>Writes the parts of a request as a multipart/form-data body.</summary>
procedure WriteMultipart(AStream: TStream; const AParts: TAbbyHttpPartArray; const ABoundary: string);
var
  I: Integer;
  LCopy: Int64;
begin
  for I := 0 to High(AParts) do
  begin
    WriteText(AStream, '--' + ABoundary + #13#10);
    if AParts[I].IsFile then
      WriteText(AStream, 'Content-Disposition: form-data; name="' + AParts[I].Name + '"; filename="'
        + AParts[I].FileName + '"' + #13#10)
    else
      WriteText(AStream, 'Content-Disposition: form-data; name="' + AParts[I].Name + '"' + #13#10);
    if AParts[I].ContentType <> '' then
      WriteText(AStream, 'Content-Type: ' + AParts[I].ContentType + #13#10);
    WriteText(AStream, #13#10);
    if AParts[I].IsFile then
    begin
      LCopy := AParts[I].Stream.Size - AParts[I].Stream.Position;
      // CopyFrom with a count of 0 copies the whole stream: never call it so.
      if LCopy > 0 then
        AStream.CopyFrom(AParts[I].Stream, LCopy);
    end
    else
      WriteText(AStream, AParts[I].Text);
    WriteText(AStream, #13#10);
  end;
  WriteText(AStream, '--' + ABoundary + '--' + #13#10);
end;

function TAbbyIndyTransport.Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
var
  LClient: TAbbyIndyHttpClient;
  LSSL: TIdSSLIOHandlerSocketOpenSSL;
  LBody: TMemoryStream;
  LReceived: TBytesStream;
  LHeaders: TAbbyHttpHeaderArray;
  LHeader: TAbbyHttpHeader;
  LLine: string;
  LColon, I: Integer;
  LBoundary: string;
  LCopy: Int64;
begin
  LBody := nil;
  LSSL := nil;
  LReceived := TBytesStream.Create;
  LClient := TAbbyIndyHttpClient.Create(nil);
  try
    try
      LClient.AllowCookies := False;
      LClient.HandleRedirects := False;
      // No status raises, and the body of one comes back all the same.
      LClient.HTTPOptions := LClient.HTTPOptions + [hoNoProtocolErrorException,
        hoWantProtocolErrorContent];
      if ARequest.TimeoutMs > 0 then
      begin
        LClient.ConnectTimeout := ARequest.TimeoutMs;
        LClient.ReadTimeout := ARequest.TimeoutMs;
      end;
      if Pos('https://', ARequest.URL) = 1 then
      begin
        // Without a handler, TIdHTTP refuses https: it has no socket factory.
        // The certificate chain is verified by OpenSSL's defaults.
        LSSL := TIdSSLIOHandlerSocketOpenSSL.Create(LClient);
        LClient.IOHandler := LSSL;
      end;

      if Length(ARequest.Parts) > 0 then
      begin
        LBody := TMemoryStream.Create;
        LBoundary := NewBoundary;
        WriteMultipart(LBody, ARequest.Parts, LBoundary);
        if ARequest.Header('Content-Type') = '' then
          LClient.Request.CustomHeaders.AddValue('Content-Type',
            'multipart/form-data; boundary=' + LBoundary);
      end
      else if Length(ARequest.Form) > 0 then
      begin
        // The form is ASCII built by AbbyEncodeForm.
        LBody := TMemoryStream.Create;
        WriteText(LBody, AbbyEncodeForm(ARequest.Form));
        if ARequest.Header('Content-Type') = '' then
          LClient.Request.CustomHeaders.AddValue('Content-Type',
            'application/x-www-form-urlencoded');
      end
      else if Assigned(ARequest.Body) then
      begin
        // A copy from the caller's position: TIdHTTP sends a body whole.
        LBody := TMemoryStream.Create;
        LCopy := ARequest.Body.Size - ARequest.Body.Position;
        if LCopy > 0 then
          LBody.CopyFrom(ARequest.Body, LCopy);
      end;
      if Assigned(LBody) then
        LBody.Position := 0;

      for LHeader in ARequest.Headers do
        LClient.Request.CustomHeaders.AddValue(LHeader.Name, LHeader.Value);

      LClient.Send(ARequest.Method, ARequest.URL, LBody, LReceived);

      LHeaders := nil;
      // RawHeaders keeps the lines the server sent, name and value joined by ":".
      for I := 0 to LClient.Response.RawHeaders.Count - 1 do
      begin
        LLine := LClient.Response.RawHeaders[I];
        LColon := Pos(':', LLine);
        if LColon > 0 then
          AbbyAddHeader(LHeaders, Trim(Copy(LLine, 1, LColon - 1)),
            Trim(Copy(LLine, LColon + 1, MaxInt)));
      end;
      Result := TAbbyHttpResponse.Create(LClient.Response.ResponseCode, LHeaders,
        Copy(LReceived.Bytes, 0, LReceived.Size));
    except
      // Connection, TLS, protocol and wait failures. No status ever comes
      // here: hoNoProtocolErrorException keeps TIdHTTP from raising on one.
      on E: EIdException do
        raise EAbbyTransport.CreateCause(Format('%s %s: %s', [ARequest.Method, ARequest.URL,
          E.Message]), E.ClassName);
      on E: EAbby do
        raise;
      on E: Exception do
        raise EAbbyTransport.CreateCause(Format('%s %s: %s', [ARequest.Method, ARequest.URL,
          E.Message]), E.ClassName);
    end;
  finally
    LClient.Free;
    LSSL.Free;
    LBody.Free;
    LReceived.Free;
  end;
end;

function CreateIndyTransport: IAbbyHttpTransport;
begin
  Result := TAbbyIndyTransport.Create;
end;

initialization
  TAbbyHttpTransports.RegisterTransport(cAbbyTransportIndy, CreateIndyTransport);

end.
