# Shared by the store scripts (TMS Smart Setup, DPM, GetIt) and the package builds:
# release and platform tables, the product settings of Product.psd1, logging, the
# convention check, and the helpers of each store. Nothing here names a product:
# product values live in Product.psd1, product-specific checks in the optional
# Product.Checks.ps1 (a Test-ProductConventions function returning problem lines).
# Compatible with Windows PowerShell 5.1.
Set-StrictMode -Version 2.0
$script:ProductSettings = $null

# === Product settings ================================================================

function Get-Product {
    # Product.psd1 beside this file, checked and completed with defaults once per run.
    param([string]$Path = (Join-Path $PSScriptRoot 'Product.psd1'))
    if ($null -ne $script:ProductSettings) { return $script:ProductSettings }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Product settings not found: $Path" }
    if ([IO.File]::ReadAllText($Path) -match '\{\{\w+\}\}') {
        throw "$Path still holds the template placeholder $($Matches[0]): fill it in first."
    }
    $data = Import-PowerShellDataFile -LiteralPath $Path
    $defaults = [ordered]@{
        Description = ''; Vendor = ''; VendorUrl = ''; ProjectUrl = ''; License = ''; LicenseFile = 'LICENSE'
        SourceFolder = 'Source'; RuntimePackage = ''; DesignPackage = ''
        RuntimeFramework = 'rtl'; DesignFramework = 'vcl'; PackageFolder = '{Package}'; LibSuffix = 'Pinned'
        DelphiVersions = @(); Platforms = @('Win32', 'Win64'); TmsExcludedPlatforms = @()
        RuntimeUnits = @(); DesignUnits = @(); UnitsNotOn = @{}; VersionConstants = @()
        UnitScopes = 'System;Xml;Data;Datasnap;Web;Soap;Winapi;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell'
        RegistrationUnit = ''; Components = @(); IconColor = '#2F6DB5'; ProductIcon = ''
        GetItDelphiVersions = @(); GetItContent = @('Source/', 'Package/', 'LICENSE', 'README.md', 'version.txt')
        RegistryName = ''; DpmSourceName = ''
    }
    $unknown = @($data.Keys | Where-Object { -not $defaults.Contains($_) })
    if ($unknown.Count -gt 0) { throw "$Path has unknown settings: $($unknown -join ', ')" }
    $settings = [ordered]@{}
    foreach ($key in $defaults.Keys) { $settings[$key] = if ($data.ContainsKey($key)) { $data[$key] } else { $defaults[$key] } }
    foreach ($key in 'DelphiVersions', 'Platforms', 'TmsExcludedPlatforms', 'RuntimeUnits', 'DesignUnits',
        'VersionConstants', 'Components', 'GetItDelphiVersions', 'GetItContent') {
        $settings[$key] = @($settings[$key])
    }
    if (-not $settings.RuntimePackage) { throw "$Path must name the RuntimePackage." }
    if ($settings.DelphiVersions.Count -eq 0) { throw "$Path must list the DelphiVersions that have a package folder." }
    $table = Get-ReleaseTable
    $unknownReleases = @($settings.DelphiVersions | Where-Object { -not $table.Contains($_) })
    if ($unknownReleases.Count -gt 0) {
        throw "$Path lists unknown Delphi releases $($unknownReleases -join ', '): add them to Get-ReleaseTable."
    }
    # Oldest first, as the release table orders them.
    $settings.DelphiVersions = @($table.Keys | Where-Object { $settings.DelphiVersions -contains $_ })
    $known = @((Get-PlatformTable).Keys)
    foreach ($platform in @($settings.Platforms) + @($settings.TmsExcludedPlatforms) + @($settings.UnitsNotOn.Keys)) {
        if ($known -notcontains $platform) { throw "$Path names unknown platform $platform (known: $($known -join ', '))." }
    }
    if ($settings.DesignPackage -and $settings.Platforms -notcontains 'Win32') {
        throw "$Path must list Win32: the design package is built for the 32-bit IDE."
    }
    if (@('Pinned', 'Auto') -notcontains $settings.LibSuffix) { throw "$Path LibSuffix must be 'Pinned' or 'Auto'." }
    if ($settings.GetItDelphiVersions.Count -eq 0) {
        # GetIt local packages exist from RAD Studio 11.
        $settings.GetItDelphiVersions = @($settings.DelphiVersions | Where-Object { [int]$table[$_][2] -ge 280 })
    }
    if (-not $settings.DpmSourceName) { $settings.DpmSourceName = $settings.RegistryName }
    if (-not $settings.ProductIcon -and $settings.Components.Count -gt 0) {
        $settings.ProductIcon = "Resources\ComponentIcons\png\$(Get-IconBaseName $settings.Components[0].Class)-128.png"
    }
    $script:ProductSettings = [pscustomobject]$settings
    $script:ProductSettings
}

function Get-IconBaseName([string]$Class) {
    # TWidget -> Widget: the file names of a component's PNG icons.
    if ($Class -cmatch '^T[A-Z]') { $Class.Substring(1) } else { $Class }
}

# === Releases and platforms ==========================================================

function Get-ReleaseTable {
    # Delphi release -> Studio/ProductVersion, CompilerVersion, package version, Smart
    # Setup IDE name, DPM compiler, and the non-Windows compilers it ships. A new
    # Delphi release is one line here (then a package folder, a tmsbuild.yaml line and
    # a .dspec entry, and its name in Product.psd1).
    [ordered]@{
        '10.4' = @('21.0', '34.0', '270', 'delphisydney', '10.4', @('OSX64', 'Linux64'))
        '11'   = @('22.0', '35.0', '280', 'delphi11', '11.0', @('OSX64', 'OSXARM64', 'Linux64'))
        '12'   = @('23.0', '36.0', '290', 'delphi12', '12.0', @('OSX64', 'OSXARM64', 'Linux64'))
        '13'   = @('37.0', '37.0', '370', 'delphi13', '13.0', @('OSX64', 'OSXARM64', 'Linux64'))
    }
}

function Get-PlatformTable {
    # Platform -> compiler, Smart Setup name, DPM name, TargetedPlatforms bit, package
    # file prefix and extension.
    [ordered]@{
        Win32    = @('dcc32.exe', 'win32intel', 'Win32', 0x1, '', '.bpl')
        Win64    = @('dcc64.exe', 'win64intel', 'Win64', 0x2, '', '.bpl')
        OSX64    = @('dccosx64.exe', 'macos64intel', 'MacOS64', 0x1000, 'bpl', '.dylib')
        OSXARM64 = @('dccosxarm64.exe', 'macos64arm', 'MacOSARM64', 0x20000, 'bpl', '.dylib')
        Linux64  = @('dcclinux64.exe', 'linux64', 'Linux64', 0x80, 'bpl', '.so')
    }
}

function Get-DelphiSettings {
    param([string]$Version, [string]$BinDirectory)
    $table = Get-ReleaseTable
    if (-not $table.Contains($Version)) { throw "Unknown Delphi release: $Version (known: $(@($table.Keys) -join ', '))" }
    $row = $table[$Version]
    if (-not $BinDirectory) {
        $BinDirectory = Join-Path ${env:ProgramFiles(x86)} "Embarcadero\Studio\$($row[0])\bin"
    }
    $product = Get-Product
    $folder = $product.PackageFolder.Replace('{Package}', $row[2]).Replace('{Delphi}', $Version)
    [pscustomobject]@{
        Delphi = $Version; Bin = $BinDirectory; ProductVersion = $row[0]; CompilerVersion = $row[1]
        PackageVersion = $row[2]; Package = $folder; LibSuffix = $row[2]
        TmsIde = $row[3]; DpmCompiler = $row[4]; CrossPlatforms = @($row[5])
    }
}

function Get-PlatformInfo {
    # Compiler, package manager names, platform id, package file name parts, and the
    # units a build for that platform must (Units) and must not (MissingUnits) produce.
    param([string]$Platform)
    $table = Get-PlatformTable
    if (-not $table.Contains($Platform)) { throw "Unsupported platform: $Platform" }
    $info = $table[$Platform]
    $product = Get-Product
    $missing = if ($product.UnitsNotOn.ContainsKey($Platform)) { @($product.UnitsNotOn[$Platform]) } else { @() }
    $units = @($product.RuntimeUnits | Where-Object { $missing -notcontains $_ })
    if ($Platform -eq 'Win32' -and $product.DesignPackage) { $units += @($product.DesignUnits) }
    [pscustomobject]@{
        Name = $Platform; Compiler = $info[0]; Tms = $info[1]; Dpm = $info[2]; Pid = $info[3]
        Windows = ($Platform -like 'Win*'); PackagePrefix = $info[4]; PackageExtension = $info[5]
        Units = $units; MissingUnits = $missing
    }
}

function Get-ReleasePlatforms {
    # The product's platforms that this release has a compiler for, in Product.psd1 order.
    param($Settings)
    @((Get-Product).Platforms | Where-Object { $_ -like 'Win*' -or $Settings.CrossPlatforms -contains $_ })
}

function Get-PackageProjects {
    # The packages built for a platform: the runtime one, and the design one for Win32.
    param([string]$Platform)
    $product = Get-Product
    $packages = @($product.RuntimePackage)
    if ($Platform -eq 'Win32' -and $product.DesignPackage) { $packages += $product.DesignPackage }
    $packages
}

function Resolve-DelphiVersion {
    # A -DelphiVersion parameter: the newest release of Product.psd1 when empty.
    param([string]$DelphiVersion, [string[]]$Allowed)
    if (-not $Allowed) { $Allowed = (Get-Product).DelphiVersions }
    if (-not $DelphiVersion) { return $Allowed[-1] }
    if ($Allowed -notcontains $DelphiVersion) {
        throw "Delphi $DelphiVersion is not among the releases of this product ($($Allowed -join ', '))."
    }
    $DelphiVersion
}

function Resolve-Platforms {
    # A -Platforms parameter: the Windows platforms of the product when empty; every
    # platform must be one of the product's that the release has a compiler for.
    param($Settings, [string[]]$Platforms)
    $available = Get-ReleasePlatforms $Settings
    if (-not $Platforms -or $Platforms.Count -eq 0) { return @($available | Where-Object { $_ -like 'Win*' }) }
    $unsupported = @($Platforms | Where-Object { $available -notcontains $_ })
    if ($unsupported.Count -gt 0) {
        throw "Delphi $($Settings.Delphi) builds this product for $($available -join ', '), not $($unsupported -join ', ')."
    }
    @($Platforms)
}

function Get-PackageFileName {
    # <name><suffix>.bpl on Windows, bpl<name><suffix>.dylib on macOS, .so on Linux.
    param([string]$Package, [string]$LibSuffix, [string]$Platform)
    $info = Get-PlatformInfo $Platform
    "$($info.PackagePrefix)$Package$LibSuffix$($info.PackageExtension)"
}

# === Logging =========================================================================

function Invoke-LoggedTool {
    param(
        [string]$Name, [string]$FilePath, [string[]]$Arguments,
        [string]$LogPath, [string]$SuccessMarker,
        [System.Collections.Generic.List[object]]$Results
    )
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $failure = $null
    $exitCode = $null
    try {
        if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { throw "Tool not found: $FilePath" }
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $LogPath) -Force
        Write-Host "[$Name]"
        # Windows PowerShell treats native stderr as ErrorRecord even on exit 0.
        # Inspect the exit code and marker ourselves after collecting both streams.
        $ErrorActionPreference = 'Continue'
        $output = & $FilePath @Arguments 2>&1
        $exitCode = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        $outputText = ($output | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
        [IO.File]::WriteAllText($LogPath, $outputText, [Text.UTF8Encoding]::new($false))
        if (($exitCode -ne 0) -or ($SuccessMarker -and $outputText -notmatch [regex]::Escape($SuccessMarker))) {
            [Console]::WriteLine($outputText)
            throw "$Name failed (exit $exitCode). See $LogPath"
        }
    } catch {
        $failure = $_.Exception.Message
        throw
    } finally {
        $timer.Stop()
        if ($null -ne $Results) {
            $Results.Add([pscustomobject]@{
                Name = $Name; Passed = ($null -eq $failure); ExitCode = $exitCode
                Seconds = [Math]::Round($timer.Elapsed.TotalSeconds, 3)
                Log = $LogPath; Error = $failure
            })
        }
    }
}

function Invoke-LoggedCheck {
    # Records a script-level check in the same result format as Invoke-LoggedTool.
    param([string]$Name, [scriptblock]$Check, [System.Collections.Generic.List[object]]$Results)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $failure = $null
    try {
        Write-Host "[$Name]"
        & $Check
    } catch {
        $failure = $_.Exception.Message
        throw
    } finally {
        $timer.Stop()
        if ($null -ne $Results) {
            $Results.Add([pscustomobject]@{
                Name = $Name; Passed = ($null -eq $failure); ExitCode = $null
                Seconds = [Math]::Round($timer.Elapsed.TotalSeconds, 3)
                Log = $null; Error = $failure
            })
        }
    }
}

# === Versions ========================================================================

function Get-ProductVersionLine {
    # "<product id>: X.Y.Z" from version.txt, checked.
    param([string]$Repository)
    $versionLine = @([IO.File]::ReadAllLines((Join-Path $Repository 'version.txt')))[0]
    if ($versionLine -notmatch '^([^:]+):\s*(\d+)\.(\d+)\.(\d+)\s*$') {
        throw "version.txt must start with '<product id>: X.Y.Z', found '$versionLine'"
    }
    [pscustomobject]@{
        Id = $Matches[1].Trim()
        Major = $Matches[2]; Minor = $Matches[3]; Release = $Matches[4]
        Version = "$($Matches[2]).$($Matches[3]).$($Matches[4])"
        FullVersion = "$($Matches[2]).$($Matches[3]).$($Matches[4]).0"
    }
}

function Get-ResourceFileVersion {
    # The fixed file version (VS_FIXEDFILEINFO) of a compiled resource file, as
    # "X.Y.Z.W", or '' when it holds no version resource.
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    $bytes = [IO.File]::ReadAllBytes($Path)
    for ($i = 0; $i -le $bytes.Length - 16; $i++) {
        if ($bytes[$i] -eq 0xBD -and $bytes[$i + 1] -eq 0x04 -and $bytes[$i + 2] -eq 0xEF -and $bytes[$i + 3] -eq 0xFE) {
            $high = [BitConverter]::ToUInt32($bytes, $i + 8)
            $low = [BitConverter]::ToUInt32($bytes, $i + 12)
            return '{0}.{1}.{2}.{3}' -f ($high -shr 16), ($high -band 0xFFFF), ($low -shr 16), ($low -band 0xFFFF)
        }
    }
    ''
}

# === Convention check ================================================================

function Get-YamlBlock {
    # The indented lines under "<indent><key>:" of a simple YAML text.
    param([string]$Text, [string]$Key, [int]$Indent)
    $pad = ' ' * $Indent
    $inner = ' ' * ($Indent + 2)
    if ($Text -match "(?m)^$pad$([regex]::Escape($Key)):[ \t]*\r?\n((?:$inner[^\r\n]*\r?\n?|[ \t]*\r?\n)*)") { $Matches[1] } else { '' }
}

function Test-PackageProjectConventions {
    # Static checks of what TMS Smart Setup, DPM and GetIt rely on, over every release
    # folder of Product.psd1 (installed compilers or not): version.txt, tmsbuild.yaml,
    # the .dspec, each .dpk/.dproj/.res, and the version constants of the sources.
    # -SkipResourceVersions leaves out the version held by each .res: for the build
    # that writes it after a version bump (Build-PackageProjects.ps1 -KeepResources).
    param([string]$Repository, [switch]$SkipResourceVersions)
    $problems = [System.Collections.Generic.List[string]]::new()
    $product = Get-Product
    $line = Get-ProductVersionLine $Repository
    $version = $line.FullVersion
    $releaseVersion = $line.Version
    $releases = @($product.DelphiVersions | ForEach-Object { Get-DelphiSettings $_ })
    $runtime = $product.RuntimePackage
    $design = $product.DesignPackage
    $packages = @($runtime)
    if ($design) { $packages += $design }
    $windows = @($product.Platforms | Where-Object { $_ -like 'Win*' })

    # TMS Smart Setup: same id, the packages and frameworks, one folder line per release.
    $tmsPath = Join-Path $Repository 'tmsbuild.yaml'
    if (-not (Test-Path -LiteralPath $tmsPath -PathType Leaf)) {
        $problems.Add('tmsbuild.yaml is missing at the repository root')
    } else {
        $tmsBuild = [IO.File]::ReadAllText($tmsPath)
        if ($tmsBuild -notmatch "(?m)^\s+id:\s*$([regex]::Escape($line.Id))\s*$") {
            $problems.Add("tmsbuild.yaml application id must be $($line.Id), as in version.txt")
        }
        if ($tmsBuild -notmatch '(?m)^\s+version file:\s*version\.txt\s*$') {
            $problems.Add('tmsbuild.yaml must read version.txt')
        }
        if ($product.License -and $tmsBuild -notmatch "(?m)^\s+license:\s*$([regex]::Escape($product.License))\s*$") {
            $problems.Add("tmsbuild.yaml license must be $($product.License), as in Product.psd1")
        }
        $entries = @("$($runtime): [runtime, $($product.RuntimeFramework)]")
        if ($design) { $entries += "$($design): [design, $($product.DesignFramework)]" }
        foreach ($entry in $entries) {
            if ($tmsBuild -notmatch "(?m)^\s+- $([regex]::Escape($entry))\s*$") { $problems.Add("tmsbuild.yaml must list $entry") }
        }
        # The runtime framework lists the product's platforms but those Smart Setup cannot
        # build; the design framework (VCL or FMX in the IDE) the Windows ones.
        $frameworks = [ordered]@{}
        $frameworks[$product.RuntimeFramework] = @($product.Platforms | Where-Object { $product.TmsExcludedPlatforms -notcontains $_ })
        if ($design -and $product.DesignFramework -ne $product.RuntimeFramework) { $frameworks[$product.DesignFramework] = $windows }
        $frameworksBlock = Get-YamlBlock $tmsBuild 'supported frameworks' 0
        foreach ($framework in $frameworks.Keys) {
            $block = Get-YamlBlock $frameworksBlock $framework 2
            $listed = @([regex]::Matches($block, '(?m)^      - (\S+)\s*$') | ForEach-Object { $_.Groups[1].Value })
            $wanted = @($frameworks[$framework] | ForEach-Object { (Get-PlatformInfo $_).Tms })
            if ($listed.Count -eq 0 -or @(Compare-Object $listed $wanted).Count -gt 0) {
                $problems.Add("tmsbuild.yaml framework $framework must list $($wanted -join ', '), found $($listed -join ', ')")
            }
            if ($block -notmatch "(?m)^    ide since:\s*$($releases[0].TmsIde)\s*$") {
                $problems.Add("tmsbuild.yaml framework $framework must say ide since: $($releases[0].TmsIde), the oldest release")
            }
        }
        foreach ($settings in $releases) {
            if ($tmsBuild -notmatch "(?m)^\s+$($settings.TmsIde):\s*$([regex]::Escape($settings.Package))\s*$") {
                $problems.Add("tmsbuild.yaml package folders must map $($settings.TmsIde) to $($settings.Package)")
            }
        }
        # Smart Setup 3.5 stops on "homepage" (a later key), and one such entry in a
        # zipfile registry fails the whole server; "delphi13+" overflows its release list.
        if ($tmsBuild -match '(?m)^\s+homepage:') { $problems.Add('tmsbuild.yaml must not set homepage: Smart Setup 3.5 rejects it') }
        if ($tmsBuild -match '(?m)^\s+delphi\d+\+:') { $problems.Add('tmsbuild.yaml package folders need one line per release: Smart Setup 3.5 fails on "delphiNN+"') }
    }

    # DPM: one <id>.dspec with the same id (DPM ids ignore case) and version, one entry
    # per release with its platforms and package folder, the runtime and design projects.
    $specs = @(Get-ChildItem -LiteralPath $Repository -Filter '*.dspec' -File)
    if ($specs.Count -ne 1) {
        $problems.Add("The repository root must hold exactly one .dspec file, found $($specs.Count)")
    } else {
        $name = $specs[0].Name
        $spec = [IO.File]::ReadAllText($specs[0].FullName)
        $specId = if ($spec -match '(?m)^  id:\s*(\S+)\s*$') { $Matches[1] } else { '' }
        # -ne ignores case, -cne does not.
        if ($specId -ne $line.Id) { $problems.Add("$name metadata id must be $($line.Id), as in version.txt (case aside)") }
        elseif ($specs[0].BaseName -cne $specId) { $problems.Add("$name must be named $specId.dspec") }
        $specVersion = if ($spec -match '(?m)^  version:\s*(\S+)\s*$') { $Matches[1] } else { '' }
        if ($specVersion -ne $releaseVersion) { $problems.Add("$name metadata version $specVersion differs from version.txt ($releaseVersion)") }
        if ($product.License -and $spec -notmatch "(?m)^  license:\s*$([regex]::Escape($product.License))\s*$") {
            $problems.Add("$name license must be $($product.License), as in Product.psd1")
        }
        if ($spec -match '(?m)^  icon:\s*(\S+)\s*$' -and -not (Test-Path -LiteralPath (Join-Path $Repository ($Matches[1] -replace '^\./', '')) -PathType Leaf)) {
            $problems.Add("$name icon $($Matches[1]) does not exist")
        }
        $targets = @{}
        foreach ($match in [regex]::Matches($spec, '(?m)^  - compiler:\s*(\S+)\s*\r?\n    platforms:\s*\[([^\]]*)\]\s*\r?\n    variables:\s*\r?\n      packageFolder:\s*(\S+)\s*$')) {
            $targets[$match.Groups[1].Value] = [pscustomobject]@{
                Platforms = @($match.Groups[2].Value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                Folder = $match.Groups[3].Value.Trim([char[]]@("'", '"'))
            }
        }
        foreach ($settings in $releases) {
            $wanted = @(Get-ReleasePlatforms $settings | ForEach-Object { (Get-PlatformInfo $_).Dpm })
            $target = if ($targets.ContainsKey($settings.DpmCompiler)) { $targets[$settings.DpmCompiler] } else { $null }
            if ($null -eq $target -or $target.Folder -ne $settings.Package -or $target.Platforms.Count -eq 0 -or
                @(Compare-Object $target.Platforms $wanted).Count -gt 0) {
                $problems.Add("$name must target compiler $($settings.DpmCompiler) on [$($wanted -join ', ')] with packageFolder $($settings.Package) (inline platform list)")
            }
        }
        foreach ($compiler in $targets.Keys) {
            if (@($releases | Where-Object { $_.DpmCompiler -eq $compiler }).Count -eq 0) {
                $problems.Add("$name targets compiler $compiler, which Product.psd1 does not list")
            }
        }
        $build = "(?m)^    build:\r?\n      - project: \./Package/\`$packageFolder\`$/$([regex]::Escape($runtime))\.dproj\s*$"
        if ($spec -notmatch $build) { $problems.Add("$name must build Package/`$packageFolder`$/$runtime.dproj") }
        if ($design) {
            $designPattern = "(?m)^      - project: \./Package/\`$packageFolder\`$/$([regex]::Escape($design))\.dproj\r?\n        platforms: \[Win32\]\s*$"
            if ($spec -notmatch $designPattern) { $problems.Add("$name must build Package/`$packageFolder`$/$design.dproj as a Win32 design package") }
        }
    }

    # Version constants of the sources.
    foreach ($constant in $product.VersionConstants) {
        $path = Join-Path $Repository $constant.File
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { $problems.Add("$($constant.File) is missing (VersionConstants)"); continue }
        $found = if ([IO.File]::ReadAllText($path) -match $constant.Pattern) { $Matches[1] } else { '' }
        if ($found -ne $releaseVersion) {
            $problems.Add("$($constant.File) version '$found' ($($constant.Pattern)) differs from version.txt ($releaseVersion)")
        }
    }

    # The package projects of each release.
    $defaultNumbers = [ordered]@{ MajorVer = '1'; MinorVer = '0'; Release = '0'; Build = '0' }
    $expectedNumbers = [ordered]@{ MajorVer = $line.Major; MinorVer = $line.Minor; Release = $line.Release; Build = '0' }
    foreach ($settings in $releases) {
        $folder = Join-Path $Repository "Package\$($settings.Package)"
        $suffix = $settings.LibSuffix
        # Literal per folder: a command-line MSBuild evaluates the project before
        # CodeGear.Common.Targets defines $(ProductVersion), which is then empty.
        $dcuOutput = "..\..\Lib\$($settings.ProductVersion)\`$(Platform)\`$(Config)"
        foreach ($package in $packages) {
            $label = "$($settings.Package)\$package"
            $projectPath = Join-Path $folder "$package.dproj"
            $sourcePath = Join-Path $folder "$package.dpk"
            if (-not (Test-Path -LiteralPath $projectPath -PathType Leaf) -or -not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
                $problems.Add("$label.dpk and $label.dproj must both exist")
                continue
            }
            $project = [IO.File]::ReadAllText($projectPath)
            $source = [IO.File]::ReadAllText($sourcePath)
            if ($project -match 'BDSVERLIB' -or $source -match 'BDSVERLIB') { $problems.Add("$label references BDSVERLIB") }
            $outputs = @([regex]::Matches($project, '<DCC_DcuOutput>([^<]*)</DCC_DcuOutput>') | ForEach-Object { $_.Groups[1].Value })
            if ($outputs.Count -eq 0 -or @($outputs | Where-Object { $_ -ne $dcuOutput }).Count -gt 0) {
                $problems.Add("$label.dproj DCU output must be $dcuOutput")
            }
            foreach ($config in 'Release', 'Debug') {
                if ($project -notmatch "<BuildConfiguration Include=""$config"">") { $problems.Add("$label.dproj has no $config configuration") }
            }
            # LIBSUFFIX: pinned to the package version, or AUTO from Delphi 11 (10.4 has no AUTO).
            $libSuffix = if ($source -match '\{\$LIBSUFFIX\s+([^}]*)\}') { $Matches[1].Trim() } else { '' }
            $dllSuffixes = @([regex]::Matches($project, '<DllSuffix>([^<]*)</DllSuffix>') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
            $dllSuffix = if ($dllSuffixes.Count -eq 1) { $dllSuffixes[0] } else { $dllSuffixes -join ', ' }
            $pinned = ($libSuffix -eq "'$suffix'") -and ($dllSuffix -eq $suffix)
            $automatic = ($libSuffix -eq 'AUTO') -and ($dllSuffix -eq '$(Auto)')
            if ($product.LibSuffix -eq 'Auto' -and [int]$suffix -ge 280) {
                if (-not $automatic) { $problems.Add("$label LIBSUFFIX $libSuffix / DllSuffix $dllSuffix must be AUTO / `$(Auto)") }
            } elseif (-not $pinned) {
                $problems.Add("$label LIBSUFFIX $libSuffix / DllSuffix $dllSuffix must be pinned to '$suffix' / $suffix")
            }
            $versions = @([regex]::Matches($project, '(?:FileVersion|ProductVersion)(?:=|">)(\d+(?:\.\d+){3})') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
            if ($versions.Count -ne 1 -or $versions[0] -ne $version) {
                $problems.Add("$label.dproj FileVersion/ProductVersion $($versions -join ', ') differ from version.txt ($version)")
            }
            # The numbers the IDE shows and saves; an absent one is the IDE default (1.0.0.0).
            foreach ($field in $expectedNumbers.Keys) {
                $pattern = "<VerInfo_$field>(\d+)</VerInfo_$field>|<VersionInfo Name=""$field"">(\d+)</VersionInfo>"
                $values = @([regex]::Matches($project, $pattern) | ForEach-Object { "$($_.Groups[1].Value)$($_.Groups[2].Value)" })
                if ($values.Count -eq 0) { $values = @($defaultNumbers[$field]) }
                if (@($values | Where-Object { $_ -ne $expectedNumbers[$field] }).Count -gt 0) {
                    $problems.Add("$label.dproj VerInfo_$field $($values -join ', ') differs from version.txt ($($expectedNumbers[$field]))")
                }
            }
            # The version resource: MSBuild writes it into <package>.res from the FileVersion
            # of VerInfo_Keys, and the .dpk links that file; dcc builds link the committed one.
            if ($project -notmatch '<VerInfo_IncludeVerInfo>true</VerInfo_IncludeVerInfo>') {
                $problems.Add("$label.dproj must set VerInfo_IncludeVerInfo, or the package carries no version")
            }
            if ($source -notmatch '(?m)^\{\$R \*\.res\}') { $problems.Add("$label.dpk must link {`$R *.res}, the version resource") }
            $resource = Get-ResourceFileVersion (Join-Path $folder "$package.res")
            if (-not $SkipResourceVersions -and $resource -ne $version) {
                $problems.Add("$label.res holds version '$resource', not ${version}: run Build-PackageProjects.ps1 -KeepResources and commit the .res")
            }
            $bundleVersions = @([regex]::Matches($project, 'CFBundle(?:Short)?(?:Version|VersionString)=([\d.]+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
            if (@($bundleVersions | Where-Object { $_ -ne $releaseVersion }).Count -gt 0) {
                $problems.Add("$label.dproj macOS bundle version $($bundleVersions -join ', ') differs from version.txt ($releaseVersion)")
            }
            if ($package -eq $runtime) {
                # The IDE offers the components for the platforms of TargetedPlatforms, and
                # Smart Setup reads the list.
                $targeted = if ($project -match '<TargetedPlatforms>(\d+)</TargetedPlatforms>') { [int64]$Matches[1] } else { 0 }
                foreach ($platform in Get-ReleasePlatforms $settings) {
                    $info = Get-PlatformInfo $platform
                    if (($targeted -band $info.Pid) -eq 0) { $problems.Add("$label.dproj TargetedPlatforms lacks $platform") }
                    if ($project -notmatch "<Platform value=""$platform"">True</Platform>") { $problems.Add("$label.dproj does not enable $platform") }
                    if (-not $info.Windows -and $project -notmatch "<Base_$platform>true</Base_$platform>") {
                        $problems.Add("$label.dproj has no Base_$platform configuration")
                    }
                }
            } elseif ($project -notmatch '<Platform value="Win32">True</Platform>') {
                $problems.Add("$label.dproj does not enable Win32")
            }
        }
    }

    if (Get-Command 'Test-ProductConventions' -CommandType Function -ErrorAction SilentlyContinue) {
        foreach ($problem in @(Test-ProductConventions $Repository $product)) { if ($problem) { $problems.Add([string]$problem) } }
    }
    if ($problems.Count -gt 0) { throw ($problems -join [Environment]::NewLine) }
}

# === Files ===========================================================================

function Copy-PublishableFiles {
    # Copies what git would publish (tracked and new files, ignored ones excluded,
    # deleted ones skipped) so package managers see the repository as users get it.
    param([string]$Repository, [string]$Destination)
    if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Recurse -Force }
    $ErrorActionPreference = 'Continue'
    $listed = @(& git -C $Repository -c core.quotepath=false ls-files --cached --others --exclude-standard)
    $listExit = $LASTEXITCODE
    $deleted = @(& git -C $Repository -c core.quotepath=false ls-files --deleted)
    $deletedExit = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($listExit -ne 0 -or $deletedExit -ne 0 -or $listed.Count -eq 0) {
        throw "git could not list the files of $Repository"
    }
    $files = @($listed | Where-Object { $deleted -notcontains $_ } | Sort-Object -Unique)
    foreach ($file in $files) {
        $source = Join-Path $Repository $file
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Listed file not found: $source" }
        $target = Join-Path $Destination $file
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force
        [IO.File]::Copy($source, $target, $true)
    }
    Write-Host "$($files.Count) files copied to $Destination"
}

function Get-MissingPackageOutputs {
    # What a package build left out: the platform's units and each package's .dcp in
    # $UnitDirectory, the packages in $PackageDirectory; and the units the platform
    # must not have (UnitsNotOn) that it has.
    param([string]$UnitDirectory, [string]$PackageDirectory, [string[]]$Packages, [string]$LibSuffix, [string]$Platform)
    $info = Get-PlatformInfo $Platform
    $expected = @($info.Units | ForEach-Object { Join-Path $UnitDirectory "$_.dcu" })
    foreach ($package in $Packages) {
        $expected += Join-Path $UnitDirectory "$package.dcp"
        $expected += Join-Path $PackageDirectory (Get-PackageFileName $package $LibSuffix $Platform)
    }
    @($expected | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) } | ForEach-Object { "missing $_" })
    foreach ($unit in $info.MissingUnits) {
        $path = Join-Path $UnitDirectory "$unit.dcu"
        if (Test-Path -LiteralPath $path -PathType Leaf) { "unexpected $path" }
    }
}

# === RAD Studio and compilers ========================================================

function Get-DefaultPlatformSdk {
    # The SDK the IDE's SDK Manager selects for a platform, or nothing: TMS Smart Setup
    # and DPM can only build macOS and Linux when the IDE has one.
    param($Settings, [string]$Platform)
    $key = "HKCU:\Software\Embarcadero\BDS\$($Settings.ProductVersion)\PlatformSDKs"
    $value = Get-ItemProperty -LiteralPath $key -Name "Default_$Platform" -ErrorAction SilentlyContinue
    if ($value) { $value."Default_$Platform" } else { $null }
}

function Get-RadStudioEnvironment {
    # The variables rsvars.bat sets for MSBuild, read without running cmd.exe.
    param($Settings)
    $rsvars = Join-Path $Settings.Bin 'rsvars.bat'
    if (-not (Test-Path -LiteralPath $rsvars -PathType Leaf)) { throw "rsvars.bat not found: $rsvars" }
    $variables = [ordered]@{}
    foreach ($line in [IO.File]::ReadAllLines($rsvars)) {
        if ($line -notmatch '^\s*@?SET\s+([^=]+)=(.*)$') { continue }
        $name = $Matches[1].Trim()
        $variables[$name] = [regex]::Replace($Matches[2], '%([^%]+)%', {
            param($match)
            $key = $match.Groups[1].Value
            if ($variables.Contains($key)) { $variables[$key] } else { [Environment]::GetEnvironmentVariable($key) }
        })
    }
    foreach ($required in 'BDS', 'FrameworkDir') {
        if (-not $variables.Contains($required) -or -not $variables[$required]) { throw "rsvars.bat does not define $required" }
    }
    $variables
}

function Set-ProcessEnvironment {
    # Applies the variables (empty removes) and returns the previous values for restoring.
    param([System.Collections.IDictionary]$Variables)
    $previous = [ordered]@{}
    foreach ($name in @($Variables.Keys)) {
        $previous[$name] = [Environment]::GetEnvironmentVariable($name)
        $value = $Variables[$name]
        if ([string]::IsNullOrEmpty($value)) { $value = $null }
        [Environment]::SetEnvironmentVariable($name, $value)
    }
    $previous
}

function Test-DelphiCompiler {
    # Proves that the compiler of $Settings is the expected release, and returns its path.
    param($Settings, [string]$Platform, [string]$BuildDirectory,
          [System.Collections.Generic.List[object]]$Results)
    $info = Get-PlatformInfo $Platform
    $compiler = Join-Path $Settings.Bin $info.Compiler
    $null = New-Item -ItemType Directory -Path $BuildDirectory -Force
    $guard = "{`$IF CompilerVersion <> $($Settings.CompilerVersion)}`r`n" +
        "{`$MESSAGE FATAL 'Wrong Delphi compiler for the selected package version'}`r`n{`$IFEND}`r`n"
    if (-not $info.Windows) {
        # A macOS or Linux executable cannot run here: compiling a unit is enough to prove
        # the compiler version, and needs no SDK.
        $probe = Join-Path $BuildDirectory 'CompilerProbeUnit.pas'
        [IO.File]::WriteAllText($probe, "unit CompilerProbeUnit;`r`ninterface`r`n$guard" + "implementation`r`nend.`r`n",
            [Text.UTF8Encoding]::new($false))
        Invoke-LoggedTool "Compiler $Platform ($($Settings.CompilerVersion))" $compiler `
            @('-B', '-Q', "-N0$BuildDirectory", $probe) (Join-Path $BuildDirectory 'compiler.log') -Results $Results
        return $compiler
    }
    $probe = Join-Path $BuildDirectory 'CompilerProbe.dpr'
    [IO.File]::WriteAllText($probe, "program CompilerProbe;`r`n{`$APPTYPE CONSOLE}`r`n$guard" +
        "begin Writeln('COMPILER_PROBE_OK'); end.`r`n", [Text.UTF8Encoding]::new($false))
    Invoke-LoggedTool "Compiler $Platform ($($Settings.CompilerVersion))" $compiler `
        @('-B', '-Q', "-E$BuildDirectory", "-N0$BuildDirectory", $probe) `
        (Join-Path $BuildDirectory 'compiler.log') -Results $Results
    Invoke-LoggedTool "Compiler probe $Platform" (Join-Path $BuildDirectory 'CompilerProbe.exe') `
        @() (Join-Path $BuildDirectory 'compiler-probe.log') 'COMPILER_PROBE_OK' -Results $Results
    return $compiler
}

# === TMS Smart Setup =================================================================

function Resolve-TmsExecutable {
    param([string]$TmsExe)
    if ($TmsExe) { return $TmsExe }
    $command = Get-Command 'tms.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $command) { throw 'tms.exe is not on PATH. Pass -TmsExe with the Smart Setup executable.' }
    $command.Source
}

function Get-TmsProduct {
    # Product id and version from version.txt, display name from tmsbuild.yaml.
    param([string]$Repository)
    $line = Get-ProductVersionLine $Repository
    $definition = [IO.File]::ReadAllText((Join-Path $Repository 'tmsbuild.yaml'))
    if ($definition -notmatch '(?m)^\s+name:\s*(.+?)\s*$') { throw 'tmsbuild.yaml has no application name.' }
    [pscustomobject]@{ Id = $line.Id; Version = $line.Version; Name = $Matches[1]; Definition = $definition }
}

function Set-TmsRegistryEntry {
    # Adds or replaces one product of a zipfile registry, keeping the others: removes
    # every entry under <id>/ (or <id>\, as Compress-Archive names them; ids ignore
    # case), then writes <id>/tmsbuild.yaml. The zip is created when missing and
    # rewritten through a temporary copy, so a failure leaves it as it was.
    param([string]$RegistryZip, [string]$ProductId, [string]$Definition)
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $temporary = "$RegistryZip.tmp"
    if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
    if (Test-Path -LiteralPath $RegistryZip -PathType Leaf) {
        Copy-Item -LiteralPath $RegistryZip -Destination $temporary
    } else {
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $RegistryZip) -Force
    }
    # Update mode creates a missing zip and, unlike Create mode, lists its entries.
    $archive = [IO.Compression.ZipFile]::Open($temporary, [IO.Compression.ZipArchiveMode]::Update)
    try {
        $prefixes = "$ProductId/", "$ProductId\"
        foreach ($entry in @($archive.Entries | Where-Object {
                    $name = $_.FullName
                    @($prefixes | Where-Object { $name.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0 })) {
            $entry.Delete()
        }
        $writer = New-Object IO.StreamWriter($archive.CreateEntry("$ProductId/tmsbuild.yaml").Open(), [Text.UTF8Encoding]::new($false))
        try { $writer.Write($Definition) } finally { $writer.Dispose() }
    } finally {
        $archive.Dispose()
    }
    Move-Item -LiteralPath $temporary -Destination $RegistryZip -Force
}

function Get-TmsRegistryProducts {
    # The product folders a zipfile registry lists.
    param([string]$RegistryZip)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($RegistryZip)
    try {
        @($archive.Entries | ForEach-Object { ($_.FullName -split '[/\\]')[0] } | Sort-Object -Unique)
    } finally {
        $archive.Dispose()
    }
}

function Write-TmsConfiguration {
    # Private Smart Setup root: strict (a skipped IDE or platform fails), no IDE
    # registration, built-in servers disabled, optionally one zipfile registry.
    param([string]$Path, $Settings, [string[]]$Platforms, [string]$RegistryName, [string]$RegistryUrl)
    $lines = @(
        '# Private Smart Setup root written by the store validation scripts: no IDE registration.'
        'tms smart setup options:'
        '  build cores: 0'
        '  prevent sleep: false'
        '  error if skipped: true'
        '  servers:'
        '    tms:'
        '      enabled: false'
        '    community:'
        '      enabled: false'
    )
    if ($RegistryUrl) {
        $lines += @("    ${RegistryName}:", '      type: zipfile', "      url: $RegistryUrl", '      enabled: true')
    }
    $lines += @('', 'configuration for all products:', '  options:', '    verbosity: info', '    skip register: true',
        '  delphi versions:', "    - $($Settings.TmsIde)", '  platforms:')
    $lines += @($Platforms | ForEach-Object { "    - $((Get-PlatformInfo $_).Tms)" })
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force
    [IO.File]::WriteAllLines($Path, [string[]]$lines, [Text.UTF8Encoding]::new($false))
}

function Assert-TmsPlatforms {
    # Smart Setup cannot build the platforms Product.psd1 leaves out of tmsbuild.yaml.
    param([string[]]$Platforms)
    $excluded = @($Platforms | Where-Object { (Get-Product).TmsExcludedPlatforms -contains $_ })
    if ($excluded.Count -gt 0) { throw "tmsbuild.yaml leaves out $($excluded -join ', ') (TmsExcludedPlatforms in Product.psd1)." }
}

function Test-TmsOutputs {
    # Smart Setup ignores the project output paths and builds into
    # <package folder>\<platform>\<config>; skip register must leave no registration link.
    param($Settings, [string[]]$Platforms, [string]$Bundle, [string]$Root)
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($platform in $Platforms) {
        foreach ($config in 'Release', 'Debug') {
            $directory = Join-Path $Bundle "Package\$($Settings.Package)\$platform\$config"
            $missing.AddRange([string[]]@(Get-MissingPackageOutputs $directory $directory (Get-PackageProjects $platform) $Settings.LibSuffix $platform))
        }
    }
    if ($missing.Count -gt 0) { throw "Smart Setup did not produce as expected:$([Environment]::NewLine)$($missing -join [Environment]::NewLine)" }
    if (Test-Path -LiteralPath (Join-Path $Root '.tmssetup\build\bpl')) {
        throw 'Smart Setup created registration links despite skip register.'
    }
}

# === DPM =============================================================================

function Resolve-DpmExecutable {
    # The installer's default folders ("me only", then everyone) are used when dpm.exe is not on PATH.
    param([string]$DpmExe)
    if ($DpmExe) { return $DpmExe }
    $command = Get-Command 'dpm.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    foreach ($folder in @($env:LOCALAPPDATA, 'Programs'), @(${env:ProgramFiles(x86)}, ''), @($env:ProgramFiles, '')) {
        if (-not $folder[0]) { continue }
        $installed = Join-Path (Join-Path $folder[0] $folder[1]) 'DPM Package Manager\dpm.exe'
        if (Test-Path -LiteralPath $installed -PathType Leaf) { return $installed }
    }
    throw 'dpm.exe is not on PATH or in its default folders. Pass -DpmExe with the DPM command-line executable.'
}

function Get-DpmPackage {
    # Package id and version from the repository's single .dspec file.
    param([string]$Repository)
    $specs = @(Get-ChildItem -LiteralPath $Repository -Filter '*.dspec' -File)
    if ($specs.Count -ne 1) { throw "Expected one .dspec file in $Repository, found $($specs.Count)." }
    $spec = [IO.File]::ReadAllText($specs[0].FullName)
    if ($spec -notmatch '(?m)^  id:\s*(\S+)\s*$') { throw "$($specs[0].Name) has no metadata id." }
    $id = $Matches[1]
    if ($spec -notmatch '(?m)^  version:\s*(\S+)\s*$') { throw "$($specs[0].Name) has no metadata version." }
    [pscustomobject]@{ Id = $id; Version = $Matches[1]; Spec = $specs[0].Name }
}

function Write-DpmConfiguration {
    # Private DPM configuration: its own package cache and only the given folder sources
    # (name = folder). dpm push 1.0.363 accepts a configured source name, not a bare folder.
    param([string]$Path, [string]$CacheDirectory, [System.Collections.IDictionary]$Sources)
    $quote = { param($value) "'" + ($value -replace "'", "''") + "'" }
    $lines = @(
        '# Private DPM configuration written by the store validation scripts.'
        "packageCacheLocation: $(& $quote $CacheDirectory)"
        'packageSources:'
    )
    foreach ($name in $Sources.Keys) {
        $lines += @("  - name: $name", "    source: $(& $quote $Sources[$name])", '    type: Folder', '    enabled: true')
    }
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force
    [IO.File]::WriteAllLines($Path, [string[]]$lines, [Text.UTF8Encoding]::new($false))
}

function Test-DpmOutputs {
    # DPM builds into <cache>\<compiler>\<id>\<version>: units and dcp in lib\<platform>,
    # packages in bpl\<platform>; the design package exists for Win32 only.
    param($Settings, [string[]]$Platforms, [string]$CacheDirectory, $Package)
    $folders = @(Get-ChildItem -LiteralPath $CacheDirectory -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        Join-Path $_.FullName "$($Package.Id)\$($Package.Version)" } | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
    if ($folders.Count -ne 1) { throw "Expected one $($Package.Id) $($Package.Version) folder in $CacheDirectory, found $($folders.Count)." }
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($platform in $Platforms) {
        $missing.AddRange([string[]]@(Get-MissingPackageOutputs (Join-Path $folders[0] "lib\$platform") `
            (Join-Path $folders[0] "bpl\$platform") (Get-PackageProjects $platform) $Settings.LibSuffix $platform))
    }
    if ($missing.Count -gt 0) { throw "DPM did not produce as expected:$([Environment]::NewLine)$($missing -join [Environment]::NewLine)" }
    $folders[0]
}

# Product-specific checks, when the product has some.
$productChecks = Join-Path $PSScriptRoot 'Product.Checks.ps1'
if (Test-Path -LiteralPath $productChecks -PathType Leaf) { . $productChecks }
Remove-Variable productChecks
