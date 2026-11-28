[CmdletBinding()]
param(
    # A release of Product.psd1; the newest by default.
    [string]$DelphiVersion,
    [string]$DelphiBin,
    # The Windows platforms of the product by default; macOS and Linux need their SDK.
    [string[]]$Platforms,
    [ValidateSet('Release', 'Debug')][string]$Config = 'Release',
    [string]$OutputDirectory,
    [hashtable]$PlatformSdks = @{},
    # Keep the .res files the Windows builds rewrite (after a version bump), instead of
    # restoring them: commit them afterwards.
    [switch]$KeepResources,
    [System.Collections.Generic.List[object]]$Results
)

# Builds the package .dproj files through MSBuild, as the IDE, TMS Smart Setup, DPM
# and GetIt do, with BDSVERLIB removed from the environment. DCU, BPL and DCP outputs
# are redirected to $OutputDirectory: installed packages and the Lib folder stay
# untouched. macOS and Linux link with the SDK the IDE's SDK Manager selects for the
# platform; -PlatformSdks @{ OSXARM64 = 'MacOSX14.2.sdk' } names another imported SDK.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BuildTools.ps1')
$DelphiVersion = Resolve-DelphiVersion $DelphiVersion
$settings = Get-DelphiSettings $DelphiVersion $DelphiBin
$Platforms = Resolve-Platforms $settings $Platforms
$repository = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $repository 'Output\PackageProjects' }
$packageDirectory = Join-Path $repository "Package\$($settings.Package)"

# -KeepResources is the build that writes the new version into the .res files: their
# version is checked once they are written, at the end.
Invoke-LoggedCheck 'Package project conventions' {
    Test-PackageProjectConventions $repository -SkipResourceVersions:$KeepResources
} -Results $Results

$environment = Get-RadStudioEnvironment $settings
$environment['BDSVERLIB'] = $null
$msbuild = Join-Path $environment['FrameworkDir'] 'MSBuild.exe'
# MSBuild rewrites each project's .res in place, as the IDE does (without version info
# for macOS and Linux). Restore them afterwards so builds leave the source tree unchanged;
# -KeepResources keeps what the Windows builds wrote.
$resources = @{}
foreach ($file in @(Get-ChildItem -LiteralPath $packageDirectory -Filter '*.res' -File)) {
    $resources[$file.FullName] = [IO.File]::ReadAllBytes($file.FullName)
}
# The Linux linker also leaves <package>_nonshared.a beside the project, whatever the
# output options; it is removed afterwards.
$archives = @(Get-ChildItem -LiteralPath $packageDirectory -Filter '*_nonshared.a' -File | ForEach-Object { $_.FullName })
$previous = Set-ProcessEnvironment $environment
try {
    foreach ($platform in $Platforms) {
        $buildDirectory = [IO.Path]::GetFullPath((Join-Path $OutputDirectory "$DelphiVersion\$platform"))
        # A fresh folder, so the output check below cannot see units of an earlier build.
        if (Test-Path -LiteralPath $buildDirectory) { Remove-Item -LiteralPath $buildDirectory -Recurse -Force }
        $null = Test-DelphiCompiler $settings $platform $buildDirectory -Results $Results
        $packages = Get-PackageProjects $platform
        $sdk = @()
        if ($PlatformSdks.ContainsKey($platform)) { $sdk = @("/p:PlatformSDK=$($PlatformSdks[$platform])") }
        foreach ($package in $packages) {
            Invoke-LoggedTool "$package.dproj Delphi $DelphiVersion $platform $Config" $msbuild `
                (@((Join-Path $packageDirectory "$package.dproj"), '/t:Build', '/nologo', '/v:minimal',
                  "/p:Config=$Config", "/p:Platform=$platform",
                  "/p:DCC_DcuOutput=$buildDirectory", "/p:DCC_BplOutput=$buildDirectory",
                  "/p:DCC_DcpOutput=$buildDirectory", "/p:DCC_BpiOutput=$buildDirectory",
                  "/p:DCC_ObjOutput=$buildDirectory", "/p:DCC_HppOutput=$buildDirectory",
                  "/p:DCC_ExeOutput=$buildDirectory",
                  "/p:DCC_UnitSearchPath=$buildDirectory") + $sdk) `
                (Join-Path $buildDirectory "$package.msbuild.log") -Results $Results
        }
        if ($KeepResources -and $platform -like 'Win*') {
            foreach ($path in @($resources.Keys)) { $resources[$path] = [IO.File]::ReadAllBytes($path) }
        }
        # The file names also prove that LIBSUFFIX / DllSuffix resolved as expected, and a
        # missing $(BDS)\Bin\CodeGear.Delphi.Targets makes MSBuild succeed without compiling.
        Invoke-LoggedCheck "Package outputs Delphi $DelphiVersion $platform" {
            $problems = @(Get-MissingPackageOutputs $buildDirectory $buildDirectory $packages $settings.LibSuffix $platform)
            if ($problems.Count -gt 0) { throw "MSBuild did not build as expected:$([Environment]::NewLine)$($problems -join [Environment]::NewLine)" }
        } -Results $Results
    }
} finally {
    $null = Set-ProcessEnvironment $previous
    foreach ($path in $resources.Keys) {
        $current = if (Test-Path -LiteralPath $path) { [IO.File]::ReadAllBytes($path) } else { $null }
        if ($null -eq $current -or [Convert]::ToBase64String($current) -ne [Convert]::ToBase64String($resources[$path])) {
            [IO.File]::WriteAllBytes($path, $resources[$path])
        }
    }
    Get-ChildItem -LiteralPath $packageDirectory -Filter '*_nonshared.a' -File |
        Where-Object { $archives -notcontains $_.FullName } | Remove-Item -Force
}
if ($KeepResources) {
    Invoke-LoggedCheck 'Package project conventions (version resources)' { Test-PackageProjectConventions $repository } -Results $Results
}
Write-Host "Package projects built successfully with Delphi $DelphiVersion ($Config, $($Platforms -join ', '))."
