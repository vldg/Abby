unit Abby.Webhooks;

{
  Abby webhook deliveries.
  ------------------------
  A webhook of /v2/webhooks (Api.Webhooks.Add) receives a JSON object with
  two members: "type", the event, and "data".

  For opportunity.created and .updated, data is the opportunity
  (TAbbyOpportunity); for task.created and .updated, the task (TAbbyTask);
  for the .deleted events, only the ID, as a string. The docs do not
  describe the data of invoice.paid and advance.paid: read it from Data.
  Api.Webhooks.SendTest sends one webhook.test event.

  Signatures. Abby gives each webhook made through /v2 a secret,
  "whsec_" followed by 32 random bytes in base64url, returned once by
  Webhooks.Add (TAbbyCreatedWebhook.Secret); TAbbyWebhook.IsSigned says
  whether a webhook has one. The docs do not say how deliveries are
  signed. Verify checks the Standard Webhooks scheme
  (https://www.standardwebhooks.com), which the whsec_ prefix suggests:

    webhook-id: <message id>
    webhook-timestamp: <Unix seconds>
    webhook-signature: v1,<base64 HMAC-SHA-256> [v1,<...> ...]

  where the HMAC is over the UTF-8 bytes of "<id>.<timestamp>.<raw body>",
  keyed by the decoded secret. This is not confirmed: check one real
  delivery of SendTest before relying on it. A different scheme makes
  Verify refuse every delivery; it cannot make it accept a forged one.
  Until then, treat a delivery as a notice and read the resource again
  through the API (by ResourceId) before acting on it.

  The raw body must be the exact bytes received, before any decoding or
  JSON reformatting. Deliveries may come twice: deduplicate on the
  webhook-id header.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types, Abby.Json, Abby.Hash, Abby.Http, Abby.Models.Opportunities, Abby.Models.Tasks;

const
  cAbbyWebhookIdHeader = 'webhook-id';
  cAbbyWebhookTimestampHeader = 'webhook-timestamp';
  cAbbyWebhookSignatureHeader = 'webhook-signature';
  /// <summary>
  ///   A delivery stamped more than this before or after the current time is
  ///   refused: a replay, or a clock that is wrong.
  /// </summary>
  cAbbyWebhookToleranceSeconds = 300;
  /// <summary>The event Webhooks.SendTest sends; not in cAbbyWebhookEvent*.</summary>
  cAbbyWebhookEventTest = 'webhook.test';

type
  /// <summary>A missing, stale or wrong signature, or a secret that is not whsec_.</summary>
  EAbbyWebhookSignature = class(EAbby);

  /// <summary>One delivery, as it was sent.</summary>
  TAbbyWebhookEvent = record
    /// <summary>One of cAbbyWebhookEvent*, or cAbbyWebhookEventTest.</summary>
    &Type: string;
    /// <summary>The event's data: an object, an ID string for the .deleted events, or nil.</summary>
    Data: IAbbyJson;
    /// <summary>The ID of the resource: data.id, or data itself when it is a string.</summary>
    ResourceId: string;
    /// <summary>The whole body.</summary>
    Json: IAbbyJson;
    /// <summary>True for opportunity.deleted and task.deleted.</summary>
    function IsDeletion: Boolean;
    /// <summary>The opportunity of an opportunity.created or .updated event.</summary>
    /// <exception cref="EAbbyJson">The data is not an object.</exception>
    function Opportunity: TAbbyOpportunity;
    /// <summary>The task of a task.created or .updated event.</summary>
    /// <exception cref="EAbbyJson">The data is not an object.</exception>
    function Task: TAbbyTask;
  end;

  TAbbyWebhooks = record
  public
    /// <summary>
    ///   Reads a delivery. It checks nothing about who sent it: verify the
    ///   signature first.
    /// </summary>
    /// <exception cref="EAbbyJson">Not a JSON object with a "type".</exception>
    class function ParseEvent(const ARawBody: string): TAbbyWebhookEvent; overload; static;
    class function ParseEvent(const ARawBody: TBytes): TAbbyWebhookEvent; overload; static;
    /// <summary>
    ///   Checks the Standard Webhooks signature of a delivery (see the unit
    ///   header), from the values of its three headers. ANowUnixSeconds is
    ///   the current time.
    /// </summary>
    /// <exception cref="EAbbyWebhookSignature">The delivery is refused.</exception>
    class procedure Verify(const ARawBody: TBytes; const AId, ATimestamp, ASignature, ASecret: string;
      ANowUnixSeconds: Int64); overload; static;
    class procedure Verify(const ARawBody: string; const AId, ATimestamp, ASignature, ASecret: string;
      ANowUnixSeconds: Int64); overload; static;
    /// <summary>
    ///   As Verify, from the delivery's headers (names in any case), at the
    ///   time of AClock, or of the system clock when it is nil.
    /// </summary>
    /// <exception cref="EAbbyWebhookSignature">The delivery is refused.</exception>
    class procedure VerifyRequest(const ARawBody: TBytes; const AHeaders: TAbbyHttpHeaderArray;
      const ASecret: string; const AClock: IAbbyClock = nil); static;
    /// <summary>False where Verify raises.</summary>
    class function IsValid(const ARawBody: TBytes; const AId, ATimestamp, ASignature, ASecret: string;
      ANowUnixSeconds: Int64): Boolean; static;
    /// <summary>
    ///   The "v1,..." signature of a delivery, as Verify expects it: to test
    ///   a receiver without Abby.
    /// </summary>
    /// <exception cref="EAbbyWebhookSignature">ASecret is not a whsec_ secret.</exception>
    class function Sign(const ARawBody: TBytes; const AId: string; ATimestamp: Int64;
      const ASecret: string): string; static;
  end;

implementation

uses
  Abby.Models.Base;

const
  cSecretPrefix = 'whsec_';

/// <summary>The HMAC key of a whsec_ secret; the message never shows the secret.</summary>
function SecretKey(const ASecret: string): TBytes;
begin
  if (Copy(ASecret, 1, Length(cSecretPrefix)) <> cSecretPrefix)
    or not AbbyTryBase64Decode(Copy(ASecret, Length(cSecretPrefix) + 1, MaxInt), Result)
    or (Length(Result) = 0) then
    raise EAbbyWebhookSignature.Create('The webhook secret is not "whsec_" followed by base64');
end;

function Signature(const ARawBody: TBytes; const AId, ATimestamp: string; const AKey: TBytes): TBytes;
var
  LPrefix, LMessage: TBytes;
begin
  LPrefix := AbbyUtf8Encode(AId + '.' + ATimestamp + '.');
  LMessage := nil;
  SetLength(LMessage, Length(LPrefix) + Length(ARawBody));
  if Length(LPrefix) > 0 then
    Move(LPrefix[0], LMessage[0], Length(LPrefix));
  if Length(ARawBody) > 0 then
    Move(ARawBody[0], LMessage[Length(LPrefix)], Length(ARawBody));
  Result := AbbyHmacSha256(AKey, LMessage);
end;

{ TAbbyWebhookEvent }

function TAbbyWebhookEvent.IsDeletion: Boolean;
const
  cSuffix = '.deleted';
begin
  Result := (Length(&Type) > Length(cSuffix))
    and (Copy(&Type, Length(&Type) - Length(cSuffix) + 1, MaxInt) = cSuffix);
end;

function TAbbyWebhookEvent.Opportunity: TAbbyOpportunity;
begin
  Result := TAbbyOpportunity.FromJson(Data);
end;

function TAbbyWebhookEvent.Task: TAbbyTask;
begin
  Result := TAbbyTask.FromJson(Data);
end;

{ TAbbyWebhooks }

class function TAbbyWebhooks.ParseEvent(const ARawBody: string): TAbbyWebhookEvent;
var
  LJson: IAbbyJson;
begin
  LJson := AbbyRequireObject(TAbbyJson.Parse(ARawBody), 'TAbbyWebhookEvent');
  Result := Default(TAbbyWebhookEvent);
  Result.&Type := LJson.GetString('type');
  if Result.&Type = '' then
    raise EAbbyJson.Create('A webhook delivery has a "type"');
  Result.Data := AbbyJsonMember(LJson, 'data');
  if Assigned(Result.Data) then
  begin
    if Result.Data.Kind = ajkString then
      Result.ResourceId := Result.Data.AsString
    else if Result.Data.IsObject then
      Result.ResourceId := Result.Data.GetString('id');
  end;
  Result.Json := LJson;
end;

class function TAbbyWebhooks.ParseEvent(const ARawBody: TBytes): TAbbyWebhookEvent;
begin
  Result := ParseEvent(AbbyUtf8Decode(ARawBody));
end;

class procedure TAbbyWebhooks.Verify(const ARawBody: TBytes; const AId, ATimestamp, ASignature,
  ASecret: string; ANowUnixSeconds: Int64);
var
  LTime: Int64;
  LKey, LExpected, LGiven: TBytes;
  LRest, LEntry: string;
  LSpace: Integer;
begin
  if AId = '' then
    raise EAbbyWebhookSignature.Create('The delivery has no webhook-id');
  if not TryStrToInt64(ATimestamp, LTime) then
    raise EAbbyWebhookSignature.Create('The delivery has no valid webhook-timestamp');
  if Abs(ANowUnixSeconds - LTime) > cAbbyWebhookToleranceSeconds then
    raise EAbbyWebhookSignature.CreateFmt('The delivery is stamped %d s away from now', [ANowUnixSeconds - LTime]);
  LKey := SecretKey(ASecret);
  LExpected := Signature(ARawBody, AId, ATimestamp, LKey);
  // Space-separated "version,signature" entries; only v1 is HMAC-SHA-256.
  LRest := Trim(ASignature);
  while LRest <> '' do
  begin
    LSpace := Pos(' ', LRest);
    if LSpace = 0 then
      LSpace := Length(LRest) + 1;
    LEntry := Copy(LRest, 1, LSpace - 1);
    LRest := Trim(Copy(LRest, LSpace + 1, MaxInt));
    // A header sent twice comes joined by ", ".
    if (LEntry <> '') and (LEntry[Length(LEntry)] = ',') then
      Delete(LEntry, Length(LEntry), 1);
    if (Copy(LEntry, 1, 3) = 'v1,') and AbbyTryBase64Decode(Copy(LEntry, 4, MaxInt), LGiven)
      and AbbyConstantTimeEquals(LExpected, LGiven) then
      Exit;
  end;
  raise EAbbyWebhookSignature.Create('No v1 signature of the webhook-signature header matches the body');
end;

class procedure TAbbyWebhooks.Verify(const ARawBody: string; const AId, ATimestamp, ASignature,
  ASecret: string; ANowUnixSeconds: Int64);
begin
  Verify(AbbyUtf8Encode(ARawBody), AId, ATimestamp, ASignature, ASecret, ANowUnixSeconds);
end;

class procedure TAbbyWebhooks.VerifyRequest(const ARawBody: TBytes; const AHeaders: TAbbyHttpHeaderArray;
  const ASecret: string; const AClock: IAbbyClock);
var
  LClock: IAbbyClock;
begin
  LClock := AClock;
  if not Assigned(LClock) then
    LClock := TAbbySystemClock.Create;
  Verify(ARawBody, AbbyFindHeader(AHeaders, cAbbyWebhookIdHeader),
    AbbyFindHeader(AHeaders, cAbbyWebhookTimestampHeader), AbbyFindHeader(AHeaders, cAbbyWebhookSignatureHeader),
    ASecret, LClock.UnixTimeMs div 1000);
end;

class function TAbbyWebhooks.IsValid(const ARawBody: TBytes; const AId, ATimestamp, ASignature,
  ASecret: string; ANowUnixSeconds: Int64): Boolean;
begin
  try
    Verify(ARawBody, AId, ATimestamp, ASignature, ASecret, ANowUnixSeconds);
    Result := True;
  except
    on EAbbyWebhookSignature do
      Result := False;
  end;
end;

class function TAbbyWebhooks.Sign(const ARawBody: TBytes; const AId: string; ATimestamp: Int64;
  const ASecret: string): string;
begin
  Result := 'v1,' + AbbyBase64Encode(Signature(ARawBody, AId, IntToStr(ATimestamp), SecretKey(ASecret)));
end;

end.
