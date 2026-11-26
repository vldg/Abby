unit Abby.Hash;

{
  Pure-Pascal SHA-256 and HMAC-SHA-256.
  -------------------------------------
  SHA-256 follows FIPS 180-4, HMAC follows RFC 2104. Needed for webhook
  signatures and PKCE challenges without depending on a cryptographic
  library that would differ per compiler.

  No secrets are printed anywhere: the HMAC key, a webhook secret, and tokens
  never reach a message.

  Portable: Delphi and FreePascal, RTL only.
}

{$I Abby.inc}

interface

uses
  SysUtils, Abby.Types;

const
  cAbbySha256Size = 32;

type
  /// <summary>Incremental SHA-256: several Update calls, then Final once.</summary>
  TAbbySha256 = record
  private
    FState: array[0..7] of Cardinal;
    FBuffer: array[0..63] of Byte;
    FBuffered: Integer;
    FMessageBits: Int64;
    procedure FillBlock(const ABlock: array of Byte);
  public
    class function Create: TAbbySha256; static;
    /// <summary>Adds bytes to the digest.</summary>
    procedure Update(const AData: TBytes); overload;
    procedure Update(const AData: TBytes; AOffset, ACount: Integer); overload;
    /// <summary>Adds the UTF-8 bytes of AText.</summary>
    procedure UpdateText(const AText: string);
    /// <summary>Writes the digest and leaves the record ready for a fresh run.</summary>
    procedure Final(var ADigest: TBytes);
  end;

/// <summary>SHA-256 of AMessage.</summary>
function AbbySha256(const AMessage: TBytes): TBytes; overload;
/// <summary>SHA-256 of the UTF-8 bytes of AText.</summary>
function AbbySha256(const AText: string): TBytes; overload;
/// <summary>Lowercase hexadecimal of the SHA-256 of AMessage.</summary>
function AbbySha256Hex(const AMessage: TBytes): string; overload;
/// <summary>Lowercase hexadecimal of the SHA-256 of the UTF-8 bytes of AText.</summary>
function AbbySha256Hex(const AText: string): string; overload;

/// <summary>HMAC-SHA-256 of AMessage under AKey (RFC 2104).</summary>
function AbbyHmacSha256(const AKey, AMessage: TBytes): TBytes;
/// <summary>HMAC-SHA-256 of the UTF-8 bytes of AMessage under those of AKey.</summary>
function AbbyHmacSha256Text(const AKey, AMessage: string): TBytes;
/// <summary>Lowercase hexadecimal of the HMAC-SHA-256.</summary>
function AbbyHmacSha256TextHex(const AKey, AMessage: string): string;

/// <summary>Lowercase hexadecimal of ABytes, two characters per byte.</summary>
function AbbyBytesToHex(const ABytes: TBytes): string;
/// <summary>
///   True when ALeft and ARight hold the same bytes, in a time that does not
///   depend on where they differ first: compare secrets this way.
/// </summary>
function AbbyConstantTimeEquals(const ALeft, ARight: TBytes): Boolean;

implementation

const
  /// <summary>First 32 bits of the fractional parts of the square roots of the
  ///   first 8 primes 2..19 (FIPS 180-4, section 4.2.2).</summary>
  cK: array[0..63] of Cardinal = (
    $428A2F98, $71374491, $B5C0FBCF, $E9B5DBA5, $3956C25B, $59F111F1,
    $923F82A4, $AB1C5ED5, $D807AA98, $12835B01, $243185BE, $550C7DC3,
    $72BE5D74, $80DEB1FE, $9BDC06A7, $C19BF174, $E49B69C1, $EFBE4786,
    $0FC19DC6, $240CA1CC, $2DE92C6F, $4A7484AA, $5CB0A9DC, $76F988DA,
    $983E5152, $A831C66D, $B00327C8, $BF597FC7, $C6E00BF3, $D5A79147,
    $06CA6351, $14292967, $27B70A85, $2E1B2138, $4D2C6DFC, $53380D13,
    $650A7354, $766A0ABB, $81C2C92E, $92722C85, $A2BFE8A1, $A81A664B,
    $C24B8B70, $C76C51A3, $D192E819, $D6990624, $F40E3585, $106AA070,
    $19A4C116, $1E376C08, $2748774C, $34B0BCB5, $391C0CB3, $4ED8AA4A,
    $5B9CCA4F, $682E6FF3, $748F82EE, $78A5636F, $84C87814, $8CC70208,
    $90BEFFFA, $A4506CEB, $BEF9A3F7, $C67178F2);

function RotateRight(const AValue: Cardinal; const AShift: Integer): Cardinal; inline;
begin
  // Cardinals wrap, so the high bits come back on the left.
  Result := (AValue shr AShift) or (AValue shl (32 - AShift));
end;

{ TAbbySha256 }

class function TAbbySha256.Create: TAbbySha256;
begin
  // Initial hash values: first 32 bits of the fractional parts of the square
  // roots of the first 8 primes (FIPS 180-4, section 5.3.3).
  Result.FState[0] := $6A09E667;
  Result.FState[1] := $BB67AE85;
  Result.FState[2] := $3C6EF372;
  Result.FState[3] := $A54FF53A;
  Result.FState[4] := $510E527F;
  Result.FState[5] := $9B05688C;
  Result.FState[6] := $1F83D9AB;
  Result.FState[7] := $5BE0CD19;
  Result.FBuffered := 0;
  Result.FMessageBits := 0;
end;

procedure TAbbySha256.FillBlock(const ABlock: array of Byte);
var
  LW: array[0..63] of Cardinal;
  LA, LB, LC, LD, LE, LF, LG, LH: Cardinal;
  I: Integer;
  LS0, LS1: Cardinal;
  LTemp1, LTemp2: Cardinal;
begin
  // Message schedule (FIPS 180-4, section 6.2.2, step 1).
  for I := 0 to 15 do
    LW[I] := (Cardinal(ABlock[I * 4]) shl 24) or (Cardinal(ABlock[I * 4 + 1]) shl 16)
      or (Cardinal(ABlock[I * 4 + 2]) shl 8) or Cardinal(ABlock[I * 4 + 3]);
  for I := 16 to 63 do
  begin
    LS0 := RotateRight(LW[I - 15], 7) xor RotateRight(LW[I - 15], 18) xor (LW[I - 15] shr 3);
    LS1 := RotateRight(LW[I - 2], 17) xor RotateRight(LW[I - 2], 19) xor (LW[I - 2] shr 10);
    LW[I] := LW[I - 16] + LS0 + LW[I - 7] + LS1;
  end;

  // Compression (FIPS 180-4, section 6.2.2, steps 3 to 6).
  LA := FState[0];
  LB := FState[1];
  LC := FState[2];
  LD := FState[3];
  LE := FState[4];
  LF := FState[5];
  LG := FState[6];
  LH := FState[7];
  for I := 0 to 63 do
  begin
    LS1 := RotateRight(LE, 6) xor RotateRight(LE, 11) xor RotateRight(LE, 25);
    LTemp1 := LH + LS1 + ((LE and LF) xor ((not LE) and LG)) + cK[I] + LW[I];
    LS0 := RotateRight(LA, 2) xor RotateRight(LA, 13) xor RotateRight(LA, 22);
    LTemp2 := LS0 + ((LA and LB) xor (LA and LC) xor (LB and LC));
    LH := LG;
    LG := LF;
    LF := LE;
    LE := LD + LTemp1;
    LD := LC;
    LC := LB;
    LB := LA;
    LA := LTemp1 + LTemp2;
  end;

  FState[0] := FState[0] + LA;
  FState[1] := FState[1] + LB;
  FState[2] := FState[2] + LC;
  FState[3] := FState[3] + LD;
  FState[4] := FState[4] + LE;
  FState[5] := FState[5] + LF;
  FState[6] := FState[6] + LG;
  FState[7] := FState[7] + LH;
end;

procedure TAbbySha256.Update(const AData: TBytes);
begin
  Update(AData, 0, Length(AData));
end;

procedure TAbbySha256.Update(const AData: TBytes; AOffset, ACount: Integer);
var
  LTake: Integer;
begin
  if (AOffset < 0) or (ACount < 0) or (AOffset > Length(AData)) then
    raise EAbby.Create('SHA-256 update out of the data range');
  if AOffset + ACount > Length(AData) then
    ACount := Length(AData) - AOffset;
  FMessageBits := FMessageBits + Int64(ACount) * 8;

  while ACount > 0 do
  begin
    LTake := 64 - FBuffered;
    if LTake > ACount then
      LTake := ACount;
    Move(AData[AOffset], FBuffer[FBuffered], LTake);
    Inc(FBuffered, LTake);
    Inc(AOffset, LTake);
    Dec(ACount, LTake);
    if FBuffered = 64 then
    begin
      FillBlock(FBuffer);
      FBuffered := 0;
    end;
  end;
end;

procedure TAbbySha256.UpdateText(const AText: string);
begin
  Update(AbbyUtf8Encode(AText));
end;

procedure TAbbySha256.Final(var ADigest: TBytes);
var
  LPadded: array[0..63] of Byte;
  I: Integer;
begin
  // Padding: a 1 bit, zeros, then the message length in bits (FIPS 180-4,
  // section 5.1.1). A second spare-block pass handles a message that fills
  // its last block past byte 55.
  FillChar(LPadded, SizeOf(LPadded), 0);
  for I := 0 to FBuffered - 1 do
    LPadded[I] := FBuffer[I];
  LPadded[FBuffered] := $80;
  if FBuffered >= 56 then
  begin
    FillBlock(LPadded);
    FillChar(LPadded, SizeOf(LPadded), 0);
  end;
  LPadded[63] := Byte(FMessageBits and $FF);
  LPadded[62] := Byte((FMessageBits shr 8) and $FF);
  LPadded[61] := Byte((FMessageBits shr 16) and $FF);
  LPadded[60] := Byte((FMessageBits shr 24) and $FF);
  LPadded[59] := Byte((FMessageBits shr 32) and $FF);
  LPadded[58] := Byte((FMessageBits shr 40) and $FF);
  LPadded[57] := Byte((FMessageBits shr 48) and $FF);
  LPadded[56] := Byte((FMessageBits shr 56) and $FF);
  FillBlock(LPadded);

  SetLength(ADigest, cAbbySha256Size);
  for I := 0 to 7 do
  begin
    ADigest[I * 4] := Byte((FState[I] shr 24) and $FF);
    ADigest[I * 4 + 1] := Byte((FState[I] shr 16) and $FF);
    ADigest[I * 4 + 2] := Byte((FState[I] shr 8) and $FF);
    ADigest[I * 4 + 3] := Byte(FState[I] and $FF);
  end;
  // Fresh run on the next Update.
  Self := TAbbySha256.Create;
end;

function AbbySha256(const AMessage: TBytes): TBytes;
var
  LHash: TAbbySha256;
begin
  Result := nil;
  LHash := TAbbySha256.Create;
  LHash.Update(AMessage);
  LHash.Final(Result);
end;

function AbbySha256(const AText: string): TBytes;
var
  LHash: TAbbySha256;
begin
  Result := nil;
  LHash := TAbbySha256.Create;
  LHash.UpdateText(AText);
  LHash.Final(Result);
end;

function AbbySha256Hex(const AMessage: TBytes): string;
begin
  Result := AbbyBytesToHex(AbbySha256(AMessage));
end;

function AbbySha256Hex(const AText: string): string;
begin
  Result := AbbyBytesToHex(AbbySha256(AText));
end;

function AbbyHmacSha256(const AKey, AMessage: TBytes): TBytes;
var
  LBlock: TBytes;
  LInner, LOuter: TAbbySha256;
  I: Integer;
begin
  Result := nil;
  // Keys longer than a block are hashed first (RFC 2104, section 2).
  SetLength(LBlock, 64);
  FillChar(LBlock[0], 64, 0);
  if Length(AKey) > 64 then
  begin
    LBlock := AbbySha256(AKey);
    SetLength(LBlock, 64);
    FillChar(LBlock[32], 32, 0);
  end
  else
    for I := 0 to Length(AKey) - 1 do
      LBlock[I] := AKey[I];

  // ipad: the key XORed, hashed with the message.
  for I := 0 to 63 do
    LBlock[I] := LBlock[I] xor $36;
  LInner := TAbbySha256.Create;
  LInner.Update(LBlock);
  LInner.Update(AMessage);
  LInner.Final(Result);

  // opad: the same key restored and XORed again, hashed with the digest.
  for I := 0 to 63 do
    LBlock[I] := LBlock[I] xor ($36 xor $5C);
  LOuter := TAbbySha256.Create;
  LOuter.Update(LBlock);
  LOuter.Update(Result);
  LOuter.Final(Result);
end;

function AbbyHmacSha256Text(const AKey, AMessage: string): TBytes;
begin
  Result := AbbyHmacSha256(AbbyUtf8Encode(AKey), AbbyUtf8Encode(AMessage));
end;

function AbbyHmacSha256TextHex(const AKey, AMessage: string): string;
begin
  Result := AbbyBytesToHex(AbbyHmacSha256Text(AKey, AMessage));
end;

function AbbyBytesToHex(const ABytes: TBytes): string;
const
  cDigits: array[0..15] of Char = '0123456789abcdef';
var
  I: Integer;
begin
  SetLength(Result, Length(ABytes) * 2);
  for I := 0 to Length(ABytes) - 1 do
  begin
    Result[I * 2 + 1] := cDigits[Cardinal(ABytes[I]) shr 4];
    Result[I * 2 + 2] := cDigits[Cardinal(ABytes[I]) and $F];
  end;
end;

function AbbyConstantTimeEquals(const ALeft, ARight: TBytes): Boolean;
var
  LDifference: Byte;
  I: Integer;
begin
  // Every byte is compared whatever the answer, so the loop takes the same
  // time for equal and unequal keys of the same length. A length difference
  // is decided up front: the length itself is not secret here.
  Result := Length(ALeft) = Length(ARight);
  LDifference := 0;
  for I := 0 to High(ALeft) do
    if I <= High(ARight) then
      LDifference := LDifference or (ALeft[I] xor ARight[I]);
  Result := Result and (LDifference = 0);
end;

end.
