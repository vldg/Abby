[CmdletBinding()]
param(
    # A release of Product.psd1; the newest by default.
    [string]$DelphiVersion,
    [string]$DelphiBin,
    # Win32 and/or Win64: the dcc build of the .dpk is a quick Windows check.
    [ValidateSet('Win32', 'Win64')][string[]]$Platforms,
    [string]$OutputDirectory,
    [System.Collections.Generic.List[object]]$Results
)

# Builds the .dpk files with the command-line compiler (dcc32/dcc64): quick, but not
# what the stores run (they build the .dproj with MSBuild: Build-PackageProjects.ps1).
# Every output goes to $OutputDirectory: nothing is written to the IDE's BPL and DCP
# folders, so installed copies of the packages stay untouched.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BuildTools.ps1')
$product = Get-Product
$DelphiVersion = Resolve-DelphiVersion $DelphiVersion
$settings = Get-DelphiSettings $DelphiVersion $DelphiBin
$Platforms = Resolve-Platforms $settings $Platforms
$repository = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $repository 'Output\Packages' }
$sourceDirectory = Join-Path $repository $product.SourceFolder
$packageDirectory = Join-Path $repository "Package\$($settings.Package)"

foreach ($platform in $Platforms) {
    $buildDirectory = [IO.Path]::GetFullPath((Join-Path $OutputDirectory "$DelphiVersion\$platform"))
    $compiler = Test-DelphiCompiler $settings $platform $buildDirectory -Results $Results
    # The .dpk declares the dependencies; a .dproj the IDE created long ago may still
    # reference optional libraries that the shipped packages do not require.
    foreach ($package in Get-PackageProjects $platform) {
        Invoke-LoggedTool "$package Delphi $DelphiVersion $platform" $compiler `
            @('-B', '-Q', "-NS$($product.UnitScopes)",
              "-U$sourceDirectory;$buildDirectory", "-I$sourceDirectory",
              "-LE$buildDirectory", "-LN$buildDirectory", "-N0$buildDirectory",
              (Join-Path $packageDirectory "$package.dpk")) `
            (Join-Path $buildDirectory "$package.log") -Results $Results
        $expected = Join-Path $buildDirectory (Get-PackageFileName $package $settings.LibSuffix $platform)
        if (-not (Test-Path -LiteralPath $expected -PathType Leaf)) {
            throw "The compiler did not produce $expected (check LIBSUFFIX)."
        }
    }
}
Write-Host "Packages built successfully with Delphi $DelphiVersion ($($Platforms -join ', '))."
