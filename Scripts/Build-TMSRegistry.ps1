[CmdletBinding()]
param(
    # The git url Smart Setup clones; the origin remote by default.
    [string]$RepositoryUrl,
    # The registry name consumers give to tms server-add; RegistryName of Product.psd1 by default.
    [string]$RegistryName,
    [string]$OutputDirectory,
    # A folder holding the shared <registry>-registry.zip, which gets this product merged in.
    [string]$PublishDirectory,
    [string]$TmsExe,
    [string]$DelphiVersion,
    [string[]]$Platforms,
    [System.Collections.Generic.List[object]]$Results
)

# Builds a private TMS Smart Setup registry: a zip holding <product id>/tmsbuild.yaml,
# the repository definition plus the git url Smart Setup clones (by default the
# origin remote). With -TmsExe (or tms.exe on the PATH), it then installs the product
# from that zip into a private Smart Setup root (only this registry enabled, no IDE
# registration). That clones the pushed default branch: it validates what consumers
# get, not the working tree. -PublishDirectory then merges the product into the
# <registry>-registry.zip of that folder (a local folder or a network share): the
# other products it lists stay, and the zip is created when missing.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BuildTools.ps1')
$DelphiVersion = Resolve-DelphiVersion $DelphiVersion
$settings = Get-DelphiSettings $DelphiVersion
$Platforms = Resolve-Platforms $settings $Platforms
Assert-TmsPlatforms $Platforms
$repository = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $repository 'Output\TMS\Registry' }
$root = [IO.Path]::GetFullPath($OutputDirectory)
if (-not $RegistryName) { $RegistryName = (Get-Product).RegistryName }
if (-not $RegistryName) { throw 'Pass -RegistryName, or set RegistryName in Product.psd1.' }
if ($RegistryName -notmatch '^[A-Za-z0-9_.-]+$') { throw "Invalid registry name: $RegistryName" }
if (-not $RepositoryUrl) {
    $RepositoryUrl = (& git -C $repository remote get-url origin)
    if ($LASTEXITCODE -ne 0 -or -not $RepositoryUrl) { throw 'No origin remote: pass -RepositoryUrl.' }
}
# A local repository path with forward slashes (X:/.../<id>.git), as Smart Setup reads
# registry entries best; git accepts both.
if ($RepositoryUrl -match '^[A-Za-z]:\\' -or $RepositoryUrl -match '^\\\\') { $RepositoryUrl = $RepositoryUrl.Replace('\', '/') }

Invoke-LoggedCheck 'Package project conventions' { Test-PackageProjectConventions $repository } -Results $Results

$product = Get-TmsProduct $repository
$zip = Join-Path $root "$RegistryName-registry.zip"

Invoke-LoggedCheck 'TMS registry zip' {
    if ($product.Definition -match '(?m)^\s+(url|vcs protocol):') {
        throw 'tmsbuild.yaml must not define url or vcs protocol: the registry adds them.'
    }
    $pattern = '(?m)^(  version file: version\.txt)[ \t]*(\r?\n)'
    if ($product.Definition -notmatch $pattern) { throw 'tmsbuild.yaml has no "  version file: version.txt" line.' }
    $definition = [regex]::Replace($product.Definition, $pattern, {
        param($match)
        $newLine = $match.Groups[2].Value
        "$($match.Groups[1].Value)$newLine  url: $RepositoryUrl$newLine  vcs protocol: git$newLine"
    })
    $staging = Join-Path $root "staging\$($product.Id)"
    if (Test-Path -LiteralPath (Split-Path -Parent $staging)) {
        Remove-Item -LiteralPath (Split-Path -Parent $staging) -Recurse -Force
    }
    $null = New-Item -ItemType Directory -Path $staging -Force
    [IO.File]::WriteAllText((Join-Path $staging 'tmsbuild.yaml'), $definition, [Text.UTF8Encoding]::new($false))
    # A registry of this product alone, to validate it; the entry is named with a
    # forward slash (Windows PowerShell's Compress-Archive would store a backslash).
    if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
    Set-TmsRegistryEntry $zip $product.Id $definition
    Write-Host "Registry $zip lists $($product.Id) from $RepositoryUrl"
} -Results $Results

if ($TmsExe -or (Get-Command 'tms.exe' -CommandType Application -ErrorAction SilentlyContinue)) {
    $TmsExe = Resolve-TmsExecutable $TmsExe
    $installRoot = Join-Path $root 'Install'
    if (Test-Path -LiteralPath $installRoot) { Remove-Item -LiteralPath $installRoot -Recurse -Force }
    $configPath = Join-Path $installRoot 'tms.config.yaml'
    Write-TmsConfiguration $configPath $settings $Platforms $RegistryName ([Uri]::new($zip).AbsoluteUri)
    Push-Location -LiteralPath $installRoot
    try {
        Invoke-LoggedTool -Name "tms install from $RegistryName registry" -FilePath $TmsExe `
            -Arguments @('install', $product.Id, "-config:$configPath") -LogPath (Join-Path $root 'tms-install.log') `
            -SuccessMarker "$($product.Name) $($product.Version) -> OK." -Results $Results
    } finally {
        Pop-Location
    }
    $clone = Join-Path $installRoot "Products\$($product.Id)\src"
    Invoke-LoggedCheck "TMS registry install Delphi $DelphiVersion" {
        $ErrorActionPreference = 'Continue'
        $installed = (& git -C $clone rev-parse HEAD)
        $remote = @(& git ls-remote $RepositoryUrl HEAD)
        $ErrorActionPreference = 'Stop'
        $remoteHead = if ($remote.Count -gt 0) { ($remote[0] -split '\s+')[0] } else { '' }
        if (-not $installed -or $installed -ne $remoteHead) {
            throw "Installed commit '$installed' is not the remote default branch head '$remoteHead'."
        }
        Test-TmsOutputs $settings $Platforms $clone $installRoot
        Write-Host "Installed $($product.Id) at $($installed.Substring(0, 7)), the remote default branch head."
    } -Results $Results
} else {
    Write-Warning 'tms.exe not found: the registry was built but not installed. Pass -TmsExe to verify it.'
}

$published = $zip
if ($PublishDirectory) {
    $published = Join-Path ([IO.Path]::GetFullPath($PublishDirectory)) (Split-Path -Leaf $zip)
    Invoke-LoggedCheck "Publish to $published" {
        # Merge, never copy: the shared registry lists other products, which a copy of
        # this one-product zip would drop.
        $definition = [IO.File]::ReadAllText((Join-Path $root "staging\$($product.Id)\tmsbuild.yaml"))
        Set-TmsRegistryEntry $published $product.Id $definition
        Write-Host "Registry $published lists $((Get-TmsRegistryProducts $published) -join ', ')"
    } -Results $Results
}
Write-Host "Consumers add it with: tms server-add $RegistryName zipfile $([Uri]::new($published).AbsoluteUri)"
