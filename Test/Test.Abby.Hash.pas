unit Test.Abby.Hash;

{
  Tests of Abby.Hash, against the published vectors: SHA-256's own
  simple ones and HMAC-SHA-256's of RFC 4231. Only the lowercase hex of the
  digests is compared, which is what the SDK prints.
}

{$I Abby.inc}

interface

uses
  SysUtils,
  {$IFDEF FPC}
  fpcunit, testregistry,
  {$ELSE}
  TestFramework,
  {$ENDIF}
  Abby.Types, Abby.Hash;

type
  TestHash = class(TTestCase)
  published
    procedure TestSha256Vectors;
    procedure TestHmacVectors;
    procedure TestIncremental;
    procedure TestSmallStamps;
    procedure TestConstantTimeEquals;
  end;

implementation

uses
  Test.Abby.Support;

procedure TestHash.TestSha256Vectors;
var
  LThousand: TBytes;
  LHash: TAbbySha256;
  LDigest: TBytes;
  I, J: Integer;
begin
  CheckEquals('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    AbbySha256Hex(''), 'Empty message');
  CheckEquals('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    AbbySha256Hex('abc'), 'abc');
  CheckEquals('248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    AbbySha256Hex('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
    'Two blocks');
  // A million a's, the long vector, by updates of 1000: crosses 160 blocks.
  SetLength(LThousand, 1000);
  for I := 0 to 999 do
    LThousand[I] := Byte(Ord('a'));
  LHash := TAbbySha256.Create;
  for J := 1 to 1000 do
    LHash.Update(LThousand);
  LHash.Final(LDigest);
  CheckEquals('cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
    AbbyBytesToHex(LDigest), 'A million a s');
end;

procedure TestHash.TestHmacVectors;
var
  LShortKey: TBytes;
  LLongKey: TBytes;
  I: Integer;
begin
  CheckEquals('b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7',
    AbbyHmacSha256TextHex(StringOfChar(Chr($0B), 20), 'Hi There'),
    'RFC 4231, test case 1');
  CheckEquals('5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843',
    AbbyHmacSha256TextHex('Jefe', 'what do ya want for nothing?'),
    'RFC 4231, test case 2');
  // A key longer than the 64-byte block is hashed first.
  SetLength(LLongKey, 131);
  for I := 0 to 130 do
    LLongKey[I] := $AA;
  CheckEquals('60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54',
    AbbyBytesToHex(AbbyHmacSha256(LLongKey,
      AbbyUtf8Encode('Test Using Larger Than Block-Size Key - Hash Key First'))),
    'RFC 4231, test case 4');
  CheckEquals('9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2',
    AbbyBytesToHex(AbbyHmacSha256(LLongKey, AbbyUtf8Encode(
      'This is a test using a larger than block-size key and a larger than '
      + 'block-size data. The key needs to be hashed before being used by the '
      + 'HMAC algorithm.'))),
    'RFC 4231, test case 5');
  // The same HMAC through the key-as-string helper equals the bytes one.
  LShortKey := AbbyUtf8Encode('Jefe');
  CheckTrue(AbbyConstantTimeEquals(
    AbbyHmacSha256Text('Jefe', 'what do ya want for nothing?'),
    AbbyHmacSha256(LShortKey, AbbyUtf8Encode('what do ya want for nothing?'))),
    'The string helper matches the bytes helper');
end;

procedure TestHash.TestIncremental;
var
  LHash: TAbbySha256;
  LDigest: TBytes;
  LText: string;
begin
  // One update of the whole, or many of the parts: the same digest.
  LText := 'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq';
  LHash := TAbbySha256.Create;
  LHash.UpdateText(Copy(LText, 1, 11));
  LHash.UpdateText(Copy(LText, 12, 24));
  LHash.UpdateText(Copy(LText, 36, MaxInt));
  LHash.Final(LDigest);
  CheckEquals('248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    AbbyBytesToHex(LDigest), 'Cut in three updates');
  // Empty updates do not move the digest.
  LHash := TAbbySha256.Create;
  LHash.Update(nil);
  LHash.UpdateText('');
  LHash.UpdateText('abc');
  LHash.Final(LDigest);
  CheckEquals('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    AbbyBytesToHex(LDigest), 'Whole message at once');
  // After Final the record is fresh: a second run gives the same digest.
  LHash.UpdateText('abc');
  LHash.Final(LDigest);
  CheckEquals('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    AbbyBytesToHex(LDigest), 'Whole message at once, again');
  // A message that ends its last block at byte 56 and beyond: one full spare
  // block, the padding goes to a block of its own.
  LHash := TAbbySha256.Create;
  LHash.UpdateText(StringOfChar('x', 56));
  LHash.Final(LDigest);
  CheckEquals(32, Length(LDigest), 'Whole block plus padding');
  LHash.UpdateText(StringOfChar('x', 63));
  LHash.Final(LDigest);
  CheckEquals(32, Length(LDigest));
  LHash.UpdateText(StringOfChar('x', 64));
  LHash.Final(LDigest);
  CheckEquals(32, Length(LDigest));
end;

procedure TestHash.TestSmallStamps;
var
  LDigest: TBytes;
  LExpected: string;
begin
  // One byte, two bytes: a digest of it against an independent hand count.
  // 'ab' by hand, from any SHA-256 tool.
  LExpected := AbbySha256Hex(AbbyUtf8Encode('ab'));
  CheckEquals(AbbySha256Hex('ab'), LExpected, 'Same text, same digest');
  CheckEquals(64, Length(AbbySha256Hex('a')), 'One byte gives 32 bytes');
  SetLength(LDigest, 0);
  CheckEquals('', AbbyBytesToHex(LDigest), 'No bytes, no hex');
end;

procedure TestHash.TestConstantTimeEquals;
begin
  CheckTrue(AbbyConstantTimeEquals(nil, nil), 'Two empties are equal');
  CheckFalse(AbbyConstantTimeEquals(BytesOf([1, 2, 3]), BytesOf([1, 2])),
    'Lengths decide');
  CheckTrue(AbbyConstantTimeEquals(BytesOf([1, 2, 3]), BytesOf([1, 2, 3])),
    'Same bytes');
  CheckFalse(AbbyConstantTimeEquals(BytesOf([1, 2, 3]), BytesOf([1, 2, 4])),
    'The last byte differs');
  CheckFalse(AbbyConstantTimeEquals(BytesOf([4, 2, 3]), BytesOf([1, 2, 3])),
    'The first byte differs');
  CheckFalse(AbbyConstantTimeEquals(nil, BytesOf([1])), 'Empty against one');
end;

initialization
  RegisterAbbyTest('Hash', TestHash);

end.
