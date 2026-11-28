[CmdletBinding()]
param(
    [string]$TmsExe,
    # A release of Product.psd1; the newest by default.
    [string]$DelphiVersion,
    # The Windows platforms of the product by default.
    [string[]]$Platforms,
    [string]$OutputDirectory,
    [System.Collections.Generic.List[object]]$Results
)

# Builds the repository as a TMS Smart Setup bundle, as "tms build" does on a user's
# machine, without changing this machine: the files git would publish (tracked and
# new, ignored ones excluded) are copied into a private Smart Setup root whose
# configuration disables every server and the IDE registration. Smart Setup writes
# its outputs inside that copy; the IDE, the Windows PATH, Lib and any existing
# Smart Setup installation stay untouched.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BuildTools.ps1')
$DelphiVersion = Resolve-DelphiVersion $DelphiVersion
$settings = Get-DelphiSettings $DelphiVersion
$Platforms = Resolve-Platforms $settings $Platforms
Assert-TmsPlatforms $Platforms
$repository = Split-Path -Parent $PSScriptRoot
$TmsExe = Resolve-TmsExecutable $TmsExe
# Smart Setup scans every folder under its root: keep this root apart from Output\TMS\Registry.
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $repository 'Output\TMS\Bundle' }
$root = [IO.Path]::GetFullPath($OutputDirectory)

Invoke-LoggedCheck 'Package project conventions' { Test-PackageProjectConventions $repository } -Results $Results

$product = Get-TmsProduct $repository
$bundle = Join-Path $root $product.Id

Invoke-LoggedCheck 'TMS bundle copy' { Copy-PublishableFiles $repository $bundle } -Results $Results

$configPath = Join-Path $root 'tms.config.yaml'
Write-TmsConfiguration $configPath $settings $Platforms

Push-Location -LiteralPath $root
try {
    Invoke-LoggedTool -Name "tms build Delphi $DelphiVersion" -FilePath $TmsExe `
        -Arguments @('build', '-full', "-config:$configPath") -LogPath (Join-Path $root 'tms-build.log') `
        -SuccessMarker "$($product.Name) $($product.Version) -> OK." -Results $Results
} finally {
    Pop-Location
}

Invoke-LoggedCheck "TMS outputs Delphi $DelphiVersion" {
    Test-TmsOutputs $settings $Platforms $bundle $root
} -Results $Results
Write-Host "TMS Smart Setup bundle built successfully with Delphi $DelphiVersion ($($Platforms -join ', '))."
