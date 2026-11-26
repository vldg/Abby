unit Test.Abby.ThemeAssets;

{
  The two-step upload of a theme image: the API call that returns a signed
  URL, then the PUT of the bytes to it, which must not carry the API key.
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
  Abby.Types, Abby.Models.ThemeAssets, Test.Abby.ApiCase;

type
  TestThemeAssets = class(TApiTestCase)
  published
    procedure TestUploadFile;
    procedure TestUploadRetriedFromStart;
    procedure TestOtherFilesRefused;
    procedure TestMockS3Refused;
  end;

implementation

uses
  Test.Abby.Support;

const
  cSignedUrl = 'https://abby-uploads.s3.eu-west-3.amazonaws.com/as-1.png?X-Amz-Signature=abc';

function UploadJson(AMock: Boolean): string;
const
  cBool: array[Boolean] of string = ('false', 'true');
begin
  Result := '{"asset":{"category":"logo","source":"upload","id":"as-1",'
    + '"url":"https://cdn.example.test/as-1.png","thumbnailUrl":"https://cdn.example.test/as-1-t.png"},'
    + '"signedUrl":"' + cSignedUrl + '","isMockS3":' + cBool[AMock] + '}';
end;

procedure TestThemeAssets.TestUploadFile;
var
  LStream: TBytesStream;
  LAsset: TAbbyThemeAsset;
begin
  FSimulated.Plan('POST', Url('/v2/billing/theme/assets/upload'), 201, UploadJson(False));
  FSimulated.Plan('PUT', cSignedUrl, 200, '');
  LStream := TBytesStream.Create(BytesOf([9, 9, $89, $50, $4E, $47]));
  try
    LStream.Position := 2;
    LAsset := FApi.ThemeAssets.UploadFile('C:\Images\Logo.PNG', cAbbyThemeAssetCategoryLogo, LStream);
  finally
    LStream.Free;
  end;
  CheckEquals('as-1', LAsset.Id);
  CheckEquals(cAbbyThemeAssetSourceUpload, LAsset.Source);
  CheckEquals(2, RequestCount);
  CheckBody(0, '{"name":"Logo.PNG","mimeType":"image/png","extension":"png","category":"logo"}');
  CheckEquals('PUT', Request(1).Method);
  CheckEquals(cSignedUrl, Request(1).URL);
  CheckEquals('image/png', Request(1).Header('Content-Type'));
  CheckEquals('', Request(1).Header('Authorization'), 'The API key never goes to S3');
  CheckEquals(4, Length(Request(1).Body), 'The bytes from the stream position');
  CheckEquals($89, Request(1).Body[0]);
end;

procedure TestThemeAssets.TestUploadRetriedFromStart;
var
  LStream: TBytesStream;
begin
  FSimulated.Plan('POST', Url('/v2/billing/theme/assets/upload'), 201, UploadJson(False));
  FSimulated.Plan('PUT', cSignedUrl, 503, '');
  FSimulated.Plan('PUT', cSignedUrl, 200, '');
  LStream := TBytesStream.Create(BytesOf([1, 2, 3]));
  try
    FApi.ThemeAssets.UploadFile('banner.jpeg', cAbbyThemeAssetCategoryDecoration, LStream);
  finally
    LStream.Free;
  end;
  CheckEquals(3, RequestCount, 'A PUT is resent after a 503');
  CheckEquals('image/jpeg', Request(2).Header('Content-Type'));
  CheckEquals(3, Length(Request(2).Body), 'The whole body again');
end;

procedure TestThemeAssets.TestOtherFilesRefused;
var
  LStream: TBytesStream;
begin
  LStream := TBytesStream.Create(BytesOf([1]));
  try
    try
      FApi.ThemeAssets.UploadFile('logo.gif', cAbbyThemeAssetCategoryLogo, LStream);
      Fail('A gif');
    except
      on E: EAbby do
        CheckTrue(TextContains(E.Message, '.png'), E.Message);
    end;
    try
      FApi.ThemeAssets.UploadFile('logo', cAbbyThemeAssetCategoryLogo, LStream);
      Fail('No extension');
    except
      on EAbby do
        ;
    end;
  finally
    LStream.Free;
  end;
  CheckEquals(0, RequestCount, 'Nothing was sent');
end;

procedure TestThemeAssets.TestMockS3Refused;
var
  LStream: TBytesStream;
begin
  FSimulated.Plan('POST', Url('/v2/billing/theme/assets/upload'), 201, UploadJson(True));
  LStream := TBytesStream.Create(BytesOf([1]));
  try
    try
      FApi.ThemeAssets.UploadFile('logo.jpg', cAbbyThemeAssetCategoryFooterLogo, LStream);
      Fail('A mock S3 URL');
    except
      on E: EAbby do
        CheckTrue(TextContains(E.Message, 'as-1'), 'It names the asset left without its image');
    end;
  finally
    LStream.Free;
  end;
  CheckEquals(1, RequestCount);
end;

initialization
  RegisterAbbyTest('Resources', TestThemeAssets);

end.
