unit Abby.Http.Fpc;

{
  Native FreePascal transport: TFPHTTPClient, from fcl-web.
  ---------------------------------------------------------
  One TFPHTTPClient per request, so the transport can serve several threads.
  Redirects are not followed, and every status comes back as a response:
  HTTPMethod is called with an empty list of allowed codes, which accepts
  them all. Linking this unit registers it as cAbbyTransportFpc.

  HTTPS goes through OpenSSL (opensslsockets): its libraries must ship with
  the application on Windows, as for Indy.

  TimeoutMs bounds the connection and each read, not the whole request:
  TFPHTTPClient applies it as ConnectTimeout and IOTimeout of a blocking
  socket. A server that answers slowly but steadily can take longer.

  The multipart body is written here, since TFPHTTPClient only posts one
  file at a time: text parts in UTF-8 without Content-Type unless one is
  given, file parts with their name and type.

  FreePascal only: Delphi uses Abby.Http.Delphi.
}

{$IFNDEF FPC}
  {$MESSAGE FATAL 'Abby.Http.Fpc is for FreePascal only: use Abby.Http.Delphi under Delphi.'}
{$ENDIF}

{$I Abby.inc}

interface

uses
  Abby.Http;

type
  TAbbyFpcTransport = class(TInterfacedObject, IAbbyHttpTransport)
  public
    function Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
  end;

implementation

uses
  SysUtils, Classes, fphttpclient, opensslsockets, Abby.Types;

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

function TAbbyFpcTransport.Execute(const ARequest: TAbbyHttpRequest): IAbbyHttpResponse;
var
  LClient: TFPHTTPClient;
  LBody: TMemoryStream;
  LReceived: TBytesStream;
  LHeaders: TAbbyHttpHeaderArray;
  LLine, LBoundary: string;
  LColon, I: Integer;
  LCopy: Int64;
begin
  LBody := nil;
  LReceived := TBytesStream.Create;
  LClient := TFPHTTPClient.Create(nil);
  try
    try
      LClient.AllowRedirect := False;
      LClient.KeepConnection := False;
      if ARequest.TimeoutMs > 0 then
      begin
        LClient.ConnectTimeout := ARequest.TimeoutMs;
        LClient.IOTimeout := ARequest.TimeoutMs;
      end;
      for I := 0 to High(ARequest.Headers) do
        LClient.AddHeader(ARequest.Headers[I].Name, ARequest.Headers[I].Value);

      if Length(ARequest.Parts) > 0 then
      begin
        LBody := TMemoryStream.Create;
        LBoundary := NewBoundary;
        WriteMultipart(LBody, ARequest.Parts, LBoundary);
        LClient.AddHeader('Content-Type', 'multipart/form-data; boundary=' + LBoundary);
      end
      else if Length(ARequest.Form) > 0 then
      begin
        LBody := TMemoryStream.Create;
        WriteText(LBody, AbbyEncodeForm(ARequest.Form));
        if ARequest.Header('Content-Type') = '' then
          LClient.AddHeader('Content-Type', 'application/x-www-form-urlencoded');
      end
      else if Assigned(ARequest.Body) then
      begin
        // A copy from the caller's position: TFPHTTPClient sends a body whole.
        LBody := TMemoryStream.Create;
        LCopy := ARequest.Body.Size - ARequest.Body.Position;
        if LCopy > 0 then
          LBody.CopyFrom(ARequest.Body, LCopy);
      end;
      if Assigned(LBody) then
      begin
        LBody.Position := 0;
        LClient.RequestBody := LBody;
      end;

      LClient.HTTPMethod(ARequest.Method, ARequest.URL, LReceived, []);

      LHeaders := nil;
      for I := 0 to LClient.ResponseHeaders.Count - 1 do
      begin
        LLine := LClient.ResponseHeaders[I];
        LColon := Pos(':', LLine);
        if LColon > 0 then
          AbbyAddHeader(LHeaders, Trim(Copy(LLine, 1, LColon - 1)), Trim(Copy(LLine, LColon + 1, MaxInt)));
      end;
      Result := TAbbyHttpResponse.Create(LClient.ResponseStatusCode, LHeaders,
        Copy(LReceived.Bytes, 0, LReceived.Size));
    except
      // Socket, TLS and protocol failures; never a status, which HTTPMethod accepts.
      on E: EAbby do
        raise;
      on E: Exception do
        raise EAbbyTransport.CreateCause(Format('%s %s: %s', [ARequest.Method, ARequest.URL,
          E.Message]), E.ClassName);
    end;
  finally
    LClient.RequestBody := nil;
    LClient.Free;
    LBody.Free;
    LReceived.Free;
  end;
end;

function CreateFpcTransport: IAbbyHttpTransport;
begin
  Result := TAbbyFpcTransport.Create;
end;

initialization
  TAbbyHttpTransports.RegisterTransport(cAbbyTransportFpc, CreateFpcTransport);

end.
