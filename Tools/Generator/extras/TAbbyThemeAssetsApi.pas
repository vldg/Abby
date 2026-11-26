// Extras of TAbbyThemeAssetsApi: the two-step upload.
//#uses
Classes
//#interface
/// <summary>
///   Uploads an image in the two steps the API asks for: Upload declares it
///   and returns a signed URL, then the bytes of AStream, from its current
///   position, go to that URL in a PUT, without the API key. The URL is
///   valid for 5 minutes. Returns the asset, whose Id a theme refers to
///   (Themes.UpdateLogo, UpdateDecoration, UpdateFooter).
/// </summary>
/// <param name="AFileName">Its extension, png, jpg or jpeg, gives the MIME type.</param>
/// <param name="ACategory">One of cAbbyThemeAssetCategory*.</param>
/// <exception cref="EAbby">
///   Not a png or jpeg name; nothing was sent. Or the API gave a mock S3
///   URL (dev and preview environments only), which needs a multipart
///   upload: the asset exists, without its image.
/// </exception>
function UploadFile(const AFileName, ACategory: string; AStream: TStream): TAbbyThemeAsset;
//#implementation-uses
Abby.Http
//#implementation
function TAbbyThemeAssetsApi.UploadFile(const AFileName, ACategory: string; AStream: TStream): TAbbyThemeAsset;
var
  LExtension, LMimeType: string;
  LUpload: TAbbyUploadThemeAsset;
  LRequest: TAbbyHttpRequest;
begin
  if not Assigned(AStream) then
    raise EAbby.Create('UploadFile needs a stream to read from');
  LExtension := LowerCase(Copy(ExtractFileExt(AFileName), 2, MaxInt));
  if LExtension = cAbbyThemeAssetExtensionPng then
    LMimeType := cAbbyThemeAssetMimeTypeImagePng
  else if (LExtension = cAbbyThemeAssetExtensionJpg) or (LExtension = cAbbyThemeAssetExtensionJpeg) then
    LMimeType := cAbbyThemeAssetMimeTypeImageJpeg
  else
    raise EAbby.Create('A theme asset is a .png, .jpg or .jpeg file');
  LUpload := Upload(TAbbyUploadThemeAssetInput.Make(ExtractFileName(AFileName), LMimeType, LExtension,
    ACategory));
  if LUpload.IsMockS3 then
    raise EAbby.CreateFmt('Theme asset %s: the API gave a mock S3 URL, which needs a multipart upload',
      [LUpload.Asset.Id]);
  // Another host: the client sends no API key there.
  LRequest := TAbbyHttpRequest.Create('PUT', LUpload.SignedUrl);
  LRequest.SetHeader('Content-Type', LMimeType);
  LRequest.Body := AStream;
  FClient.Execute(LRequest);
  Result := LUpload.Asset;
end;
