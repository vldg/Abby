[CmdletBinding()]
param(
    [string]$TmsExe,
    [string]$DpmExe,
    # A release of Product.psd1; the newest by default.
    [string]$DelphiVersion,
    [string[]]$Platforms,
    # Steps to leave out.
    [ValidateSet('PackageProjects', 'TMS', 'DPM', 'GetIt')][string[]]$Skip = @(),
    # Skips the stores whose tool is missing instead of failing.
    [switch]$SkipMissingTools
)

# Runs every validation in order and writes Output\results.json: the convention check,
# the MSBuild package builds, the Smart Setup bundle, the DPM package and the GetIt
# package. Each step is isolated (see each script); DPM still records the package's
# trust state in %APPDATA%\.dpm\trust-state.yaml. Exits 1 when a step fails.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BuildTools.ps1')
$repository = Split-Path -Parent $PSScriptRoot
$results = [System.Collections.Generic.List[object]]::new()
$common = @{ Results = $results }
if ($DelphiVersion) { $common.DelphiVersion = $DelphiVersion }
if ($Platforms) { $common.Platforms = $Platforms }

$steps = [System.Collections.Generic.List[object]]::new()
$steps.Add(@('Package project conventions', { Invoke-LoggedCheck 'Package project conventions' { Test-PackageProjectConventions $repository } -Results $results }))
if ($Skip -notcontains 'PackageProjects') {
    $steps.Add(@('MSBuild package projects', { & (Join-Path $PSScriptRoot 'Build-PackageProjects.ps1') @common }))
}
$tms = $null
if ($Skip -notcontains 'TMS') { try { $tms = Resolve-TmsExecutable $TmsExe } catch { if (-not $SkipMissingTools) { throw } } }
if ($tms) {
    $steps.Add(@('TMS Smart Setup bundle', { & (Join-Path $PSScriptRoot 'Build-TMSBundle.ps1') -TmsExe $tms @common }))
} elseif ($Skip -notcontains 'TMS') { Write-Warning 'tms.exe not found: Smart Setup skipped.' }
$dpm = $null
if ($Skip -notcontains 'DPM') { try { $dpm = Resolve-DpmExecutable $DpmExe } catch { if (-not $SkipMissingTools) { throw } } }
if ($dpm) {
    $steps.Add(@('DPM package', { & (Join-Path $PSScriptRoot 'Build-DPMPackage.ps1') -DpmExe $dpm @common }))
} elseif ($Skip -notcontains 'DPM') { Write-Warning 'dpm.exe not found: DPM skipped.' }
$getIt = @{ Results = $results }
if ($Platforms) { $getIt.Platforms = $Platforms }
if ($DelphiVersion -and (Get-Product).GetItDelphiVersions -contains $DelphiVersion) { $getIt.DelphiVersions = @($DelphiVersion) }
if ($Skip -notcontains 'GetIt' -and (Get-Product).GetItDelphiVersions.Count -gt 0) {
    $steps.Add(@('GetIt local package', { & (Join-Path $PSScriptRoot 'Build-GetItPackage.ps1') @getIt }))
}

$failed = @()
foreach ($step in $steps) {
    try { & $step[1] } catch {
        $failed += $step[0]
        Write-Host "FAILED $($step[0]): $($_.Exception.Message)" -ForegroundColor Red
    }
}
$output = Join-Path $repository 'Output'
$null = New-Item -ItemType Directory -Path $output -Force
$json = ConvertTo-Json -InputObject @($results) -Depth 4
[IO.File]::WriteAllText((Join-Path $output 'results.json'), $json, [Text.UTF8Encoding]::new($false))
$results | Format-Table Name, Passed, Seconds -AutoSize | Out-String | Write-Host
if ($failed.Count -gt 0) {
    Write-Host "Failed: $($failed -join ', '). Details in Output\results.json and the logs it names." -ForegroundColor Red
    exit 1
}
Write-Host 'Every validation passed.'
