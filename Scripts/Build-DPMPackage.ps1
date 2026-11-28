[CmdletBinding()]
param(
    [string]$DpmExe,
    # The release whose package is installed in the private cache; the newest by default.
    [string]$DelphiVersion,
    [string[]]$Platforms,
    [string]$OutputDirectory,
    # A folder source (local folder or network share) that receives the packages.
    [string]$PublishDirectory,
    [System.Collections.Generic.List[object]]$Results
)

# Packs the repository with DPM, as its author publishes it, then installs the
# package from a private folder source into a private package cache, where DPM
# compiles it with MSBuild as it does on a user's machine. Only the files git would
# publish are packed. The DPM configuration, source and cache all live in the output
# directory: %APPDATA%\.dpm\dpm.config.yaml, its package cache, the IDE and its DPM
# integration are not used. DPM still records the package's trust state (unsigned) in
# %APPDATA%\.dpm\trust-state.yaml, whatever the configuration. -PublishDirectory then
# pushes the packages to a folder source.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BuildTools.ps1')
$DelphiVersion = Resolve-DelphiVersion $DelphiVersion
$settings = Get-DelphiSettings $DelphiVersion
$Platforms = Resolve-Platforms $settings $Platforms
$repository = Split-Path -Parent $PSScriptRoot
$DpmExe = Resolve-DpmExecutable $DpmExe
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $repository 'Output\DPM' }
$root = [IO.Path]::GetFullPath($OutputDirectory)

Invoke-LoggedCheck 'Package project conventions' { Test-PackageProjectConventions $repository } -Results $Results

$package = Get-DpmPackage $repository
$source = Join-Path $root 'Source'
$packages = Join-Path $root 'Packages'
$feed = Join-Path $root 'Feed'
$cache = Join-Path $root 'Cache'
$config = Join-Path $root 'dpm.config.yaml'
$sourceName = 'validation'
$publishName = 'publish'
# DPM 1.0.363 is not long-path aware: its longest cache path, a temporary hash file beside
# the downloaded package, must stay within MAX_PATH (259 characters).
$compilerFolder = "delphi$($settings.DpmCompiler)"
$longest = Join-Path $cache ("$compilerFolder\$($package.Id)\$($package.Id)-$compilerFolder-0000000000000000-" +
    "$($package.Version).dpkg.sha256.tmp-$([Guid]::Empty)")
if ($longest.Length -gt 259) {
    throw "DPM would need $($longest.Length)-character paths in $cache, over MAX_PATH. Pass a shorter -OutputDirectory."
}

Invoke-LoggedCheck 'DPM source copy' {
    Copy-PublishableFiles $repository $source
    foreach ($directory in $packages, $feed, $cache) {
        if (Test-Path -LiteralPath $directory) { Remove-Item -LiteralPath $directory -Recurse -Force }
        $null = New-Item -ItemType Directory -Path $directory -Force
    }
    $sources = [ordered]@{ $sourceName = $feed }
    if ($PublishDirectory) {
        $null = New-Item -ItemType Directory -Path $PublishDirectory -Force
        $sources[$publishName] = [IO.Path]::GetFullPath($PublishDirectory)
    }
    Write-DpmConfiguration $config $cache $sources
} -Results $Results

Invoke-LoggedTool -Name 'dpm pack' -FilePath $DpmExe `
    -Arguments @('pack', (Join-Path $source $package.Spec), "-outputFolder=$packages", "-configFile=$config") `
    -LogPath (Join-Path $root 'dpm-pack.log') -Results $Results

$packageFiles = @()
Invoke-LoggedCheck 'DPM packages' {
    # One .dpkg per compiler of the .dspec, holding every platform of that compiler.
    $missing = [System.Collections.Generic.List[string]]::new()
    $script:packageFiles = @(Get-ChildItem -LiteralPath $packages -Filter "$($package.Id)-*-$($package.Version).dpkg" -File)
    $releases = (Get-Product).DelphiVersions
    foreach ($delphi in $releases) {
        $compiler = "delphi$((Get-DelphiSettings $delphi).DpmCompiler)"
        $files = @($script:packageFiles | Where-Object { $_.Name -like "$($package.Id)-$compiler-*" })
        if ($files.Count -ne 1) { $missing.Add("$($package.Id)-$compiler-*-$($package.Version).dpkg ($($files.Count) found)") }
    }
    if ($missing.Count -gt 0 -or $script:packageFiles.Count -ne $releases.Count) {
        throw "dpm pack must write one package per Delphi release in ${packages}:$([Environment]::NewLine)$($missing -join [Environment]::NewLine)"
    }
    $script:packageFiles | ForEach-Object { Write-Host $_.Name }
} -Results $Results

# A folder source is filled with dpm push, which writes each package's SHA-256 beside it.
foreach ($file in $packageFiles) {
    Invoke-LoggedTool -Name "dpm push $($file.Name)" -FilePath $DpmExe `
        -Arguments @('push', $file.FullName, "-source=$sourceName", "-configFile=$config") `
        -LogPath (Join-Path $root "dpm-push-$($file.BaseName).log") -Results $Results
}

# DPM compiles every platform the package declares for that compiler and the IDE has an SDK for.
Invoke-LoggedTool -Name "dpm cache install Delphi $DelphiVersion" -FilePath $DpmExe `
    -Arguments @('cache', 'install', $package.Id, "-compiler=$($settings.DpmCompiler)", "-version=$($package.Version)",
        "-sources=$sourceName", "-configFile=$config") `
    -LogPath (Join-Path $root 'dpm-cache-install.log') -Results $Results

Invoke-LoggedCheck "DPM outputs Delphi $DelphiVersion" {
    $installed = Test-DpmOutputs $settings $Platforms $cache $package
    Write-Host "Package built in $installed"
} -Results $Results

if ($PublishDirectory) {
    foreach ($file in $packageFiles) {
        Invoke-LoggedTool -Name "dpm push $($file.Name) to $PublishDirectory" -FilePath $DpmExe `
            -Arguments @('push', $file.FullName, "-source=$publishName", "-configFile=$config") `
            -LogPath (Join-Path $root "dpm-publish-$($file.BaseName).log") -Results $Results
    }
}
$consumerSource = (Get-Product).DpmSourceName
if (-not $consumerSource) { $consumerSource = '<source name>' }
Write-Host "DPM package $($package.Id) $($package.Version) packed and built with Delphi $DelphiVersion."
Write-Host "Consumers add the folder source with: dpm sources add -name=$consumerSource -source=<folder holding the .dpkg files>"
