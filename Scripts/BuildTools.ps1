# Shared by the local packaging builds (TMS Smart Setup, DPM, GetIt).
# Compatible with PowerShell 5.1.
Set-StrictMode -Version 2.0

function Get-DelphiSettings {
    param([string]$Version, [string]$BinDirectory)
    $versions = @{
        '13' = @('37.0', '37.0', '370', 'delphi13', '13.0')
    }
    if (-not $versions.ContainsKey($Version)) { throw "Unsupported Delphi version: $Version" }
    $settings = $versions[$Version]
    if (-not $BinDirectory) {
        $BinDirectory = Join-Path ${env:ProgramFiles(x86)} "Embarcadero\Studio\$($settings[0])\bin"
    }
    # Only Windows is supported today: Package\370 declares no cross-platform folder.
    [pscustomobject]@{
        Bin = $BinDirectory; ProductVersion = $settings[0]; CompilerVersion = $settings[1]; Package = $settings[2]
        TmsIde = $settings[3]; DpmCompiler = $settings[4]; CrossPlatforms = @()
    }
}

function Get-PlatformInfo {
    # Compiler, package manager names, platform id and package file name of a target platform.
    param([string]$Platform)
    $platforms = @{
        Win32 = @('dcc32.exe', 'win32intel', 'Win32', 0x1, '', '.bpl')
        Win64 = @('dcc64.exe', 'win64intel', 'Win64', 0x2, '', '.bpl')
    }
    if (-not $platforms.ContainsKey($Platform)) { throw "Unsupported platform: $Platform" }
    $info = $platforms[$Platform]
    # A representative subset of the runtime package's units, checked as .dcu outputs.
    $units = @('Abby.Types', 'Abby.Json', 'Abby.Query', 'Abby.Http', 'Abby.Http.Delphi', 'Abby.Client',
        'Abby.Api', 'Abby.Models.Common', 'Abby.Component', 'Abby.Webhooks')
    if ($Platform -eq 'Win32') { $units += 'Abby.Reg' }
    [pscustomobject]@{
        Name = $Platform; Compiler = $info[0]; Tms = $info[1]; Dpm = $info[2]; Pid = $info[3]
        Windows = $true; PackagePrefix = $info[4]; PackageExtension = $info[5]; Units = $units
    }
}

function Get-LibSuffix {
    # The packages pin LIBSUFFIX 370, as their Package\370 folder: AbbyRT370.bpl.
    '370'
}

function Get-PackageFileName {
    param([string]$Package, [string]$LibSuffix, [string]$Platform)
    $info = Get-PlatformInfo $Platform
    "$($info.PackagePrefix)$Package$LibSuffix$($info.PackageExtension)"
}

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

function Get-ProductVersionLine {
    # "hvsoft.abby: 1.0.0" from version.txt, checked.
    param([string]$Repository)
    $versionLine = @([IO.File]::ReadAllLines((Join-Path $Repository 'version.txt')))[0]
    if ($versionLine -notmatch '^([^:]+):\s*(\d+)\.(\d+)\.(\d+)\s*$') {
        throw "version.txt must start with 'name: X.Y.Z', found '$versionLine'"
    }
    [pscustomobject]@{
        Id = $Matches[1].Trim()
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

function Test-PackageProjectConventions {
    # Static checks over the package folder and the two definition files, what
    # TMS Smart Setup, DPM and GetIt rely on.
    param([string]$Repository)
    $problems = [System.Collections.Generic.List[string]]::new()
    $product = Get-ProductVersionLine $Repository
    $version = $product.FullVersion
    $releaseVersion = $product.Version

    # TMS Smart Setup: same product id, framework platforms, and every version folder mapped.
    $tmsBuild = [IO.File]::ReadAllText((Join-Path $Repository 'tmsbuild.yaml'))
    if ($tmsBuild -notmatch "(?m)^\s+id:\s*$([regex]::Escape($product.Id))\s*$") {
        $problems.Add("tmsbuild.yaml application id must be $($product.Id), as in version.txt")
    }
    if ($tmsBuild -notmatch '(?m)^\s+version file:\s*version\.txt\s*$') {
        $problems.Add('tmsbuild.yaml must read version.txt')
    }
    foreach ($package in 'AbbyRT: \[runtime, rtl\]', 'AbbyDT: \[design, vcl\]') {
        if ($tmsBuild -notmatch "(?m)^\s+- $package\s*$") {
            $problems.Add("tmsbuild.yaml must list $($package -replace '\\', '')")
        }
    }
    foreach ($framework in 'rtl', 'vcl') {
        $block = if ($tmsBuild -match "(?m)^  $($framework):\r?\n((?:    [^\r\n]*\r?\n)*)") { $Matches[1] } else { '' }
        $listed = @([regex]::Matches($block, '(?m)^      - (\S+)\s*$') | ForEach-Object { $_.Groups[1].Value })
        $wanted = @('Win32', 'Win64') | ForEach-Object { (Get-PlatformInfo $_).Tms }
        if ($listed.Count -eq 0 -or @(Compare-Object $listed $wanted).Count -gt 0) {
            $problems.Add("tmsbuild.yaml framework $framework must list $($wanted -join ', '), found $($listed -join ', ')")
        }
    }
    foreach ($ide in 'delphi13') {
        if ($tmsBuild -notmatch "(?m)^\s+${ide}:\s*370\s*$") {
            $problems.Add('tmsbuild.yaml package folders must map delphi13 to 370')
        }
    }
    # Smart Setup 3.5 stops on "homepage" (a later key), and one such entry in a
    # zipfile registry fails the whole server; "delphi13+" overflows its release list.
    if ($tmsBuild -match '(?m)^\s+homepage:') { $problems.Add('tmsbuild.yaml must not set homepage: Smart Setup 3.5 rejects it') }
    if ($tmsBuild -match '(?m)^\s+delphi\d+\+:') { $problems.Add('tmsbuild.yaml package folders need one line per release: Smart Setup 3.5 fails on "delphiNN+"') }

    # DPM: one <id>.dspec with the same id (DPM ids ignore case) and version, the
    # same package folder per compiler, and the runtime and Win32 design projects.
    $specs = @(Get-ChildItem -LiteralPath $Repository -Filter '*.dspec' -File)
    if ($specs.Count -ne 1) {
        $problems.Add("The repository root must hold exactly one .dspec file, found $($specs.Count)")
    } else {
        $spec = [IO.File]::ReadAllText($specs[0].FullName)
        $specId = if ($spec -match '(?m)^  id:\s*(\S+)\s*$') { $Matches[1] } else { '' }
        # -ne ignores case, -cne does not.
        if ($specId -ne $product.Id) { $problems.Add("$($specs[0].Name) metadata id must be $($product.Id), as in version.txt (case aside)") }
        elseif ($specs[0].BaseName -cne $specId) { $problems.Add("$($specs[0].Name) must be named $specId.dspec") }
        $specVersion = if ($spec -match '(?m)^  version:\s*(\S+)\s*$') { $Matches[1] } else { '' }
        if ($specVersion -ne $releaseVersion) {
            $problems.Add("$($specs[0].Name) metadata version $specVersion differs from version.txt ($releaseVersion)")
        }
        $platformList = (@('Win32', 'Win64') | ForEach-Object { (Get-PlatformInfo $_).Dpm }) -join ', '
        $entry = "(?m)^  - compiler: 13\.0\r?\n    platforms: \[$platformList\]\r?\n" +
            "    variables:\r?\n      packageFolder: 370\s*$"
        if ($spec -notmatch $entry) {
            $problems.Add("$($specs[0].Name) must target 13.0 on $platformList with packageFolder 370")
        }
        $projects = '(?m)^    build:\r?\n      - project: \./Package/\$packageFolder\$/AbbyRT\.dproj\s*$'
        if ($spec -notmatch $projects) { $problems.Add("$($specs[0].Name) must build Package/`$packageFolder`$/AbbyRT.dproj") }
        $design = '(?m)^      - project: \./Package/\$packageFolder\$/AbbyDT\.dproj\r?\n        platforms: \[Win32\]\s*$'
        if ($spec -notmatch $design) { $problems.Add("$($specs[0].Name) must build Package/`$packageFolder`$/AbbyDT.dproj as a Win32 design package") }
    }

    # The SDK announces its version in the User-Agent.
    $client = [IO.File]::ReadAllText((Join-Path $Repository 'Source\Abby.Client.pas'))
    $sdkVersion = if ($client -match "cAbbySdkVersion\s*=\s*'([^']*)'") { $Matches[1] } else { '' }
    if ($sdkVersion -ne $releaseVersion) {
        $problems.Add("Source\Abby.Client.pas cAbbySdkVersion '$sdkVersion' differs from version.txt ($releaseVersion)")
    }

    $folder = Join-Path $Repository 'Package\370'
    # The packages pin LIBSUFFIX 370: AbbyRT370.bpl, AbbyDT370.bpl.
    foreach ($package in 'AbbyRT', 'AbbyDT') {
        $label = "370\$package"
        $project = [IO.File]::ReadAllText((Join-Path $folder "$package.dproj"))
        $source = [IO.File]::ReadAllText((Join-Path $folder "$package.dpk"))
        if ($project -match 'BDSVERLIB' -or $source -match 'BDSVERLIB') {
            $problems.Add("$label references BDSVERLIB")
        }
        $outputs = @([regex]::Matches($project, '<DCC_DcuOutput>([^<]*)</DCC_DcuOutput>') |
            ForEach-Object { $_.Groups[1].Value })
        $dcuOutput = "..\..\Lib\37.0\`$(Platform)\`$(Config)"
        if ($outputs.Count -eq 0 -or @($outputs | Where-Object { $_ -ne $dcuOutput }).Count -gt 0) {
            $problems.Add("$label.dproj DCU output must be $dcuOutput")
        }
        foreach ($config in 'Release', 'Debug') {
            if ($project -notmatch "<BuildConfiguration Include=""$config"">") {
                $problems.Add("$label.dproj has no $config configuration")
            }
        }
        # LIBSUFFIX is pinned to 370, as the DllSuffix of the project.
        $libSuffix = if ($source -match '\{\$LIBSUFFIX\s+([^}]*)\}') { $Matches[1].Trim() } else { '' }
        $dllSuffixes = @([regex]::Matches($project, '<DllSuffix>([^<]*)</DllSuffix>') |
            ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $dllSuffix = if ($dllSuffixes.Count -eq 1) { $dllSuffixes[0] } else { $dllSuffixes -join ', ' }
        if ($libSuffix -ne "'370'" -or $dllSuffix -ne '370') {
            $problems.Add("$label LIBSUFFIX $libSuffix / DllSuffix $dllSuffix must be pinned to '370' / 370")
        }
        $versions = @([regex]::Matches($project, '(?:FileVersion|ProductVersion)(?:=|">)(\d+(?:\.\d+){3})') |
            ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        if ($versions.Count -ne 1 -or $versions[0] -ne $version) {
            $problems.Add("$label.dproj version $($versions -join ', ') differs from version.txt ($version)")
        }
        # The version resource: MSBuild writes it into <package>.res from the
        # FileVersion of VerInfo_Keys, and the .dpk links that file. The numbers are what
        # the IDE shows and saves; they must agree with the keys.
        if ($project -notmatch '<VerInfo_IncludeVerInfo>true</VerInfo_IncludeVerInfo>') {
            $problems.Add("$label.dproj must set VerInfo_IncludeVerInfo, or the package carries no version")
        }
        $numbers = @('MajorVer', 'MinorVer', 'Release', 'Build' | ForEach-Object {
            if ($project -match "<VerInfo_$_>(\d+)</VerInfo_$_>") { $Matches[1] } else { '?' } }) -join '.'
        if ($numbers -ne $version) {
            $problems.Add("$label.dproj VerInfo_MajorVer/MinorVer/Release/Build $numbers differ from version.txt ($version)")
        }
        if ($source -notmatch '(?m)^\{\$R \*\.res\}') {
            $problems.Add("$label.dpk must link {`$R *.res}, the version resource")
        }
        $resource = Get-ResourceFileVersion (Join-Path $folder "$package.res")
        if ($resource -ne $version) {
            $problems.Add("$label.res holds version '$resource', not ${version}: build the .dproj with MSBuild once and commit the .res")
        }
        if ($package -eq 'AbbyRT') {
            # The IDE enables a component for the platforms in TargetedPlatforms, which
            # the build compiles into the Win32 package; TMS Smart Setup reads the list.
            $targeted = if ($project -match '<TargetedPlatforms>(\d+)</TargetedPlatforms>') { [int64]$Matches[1] } else { 0 }
            foreach ($platform in 'Win32', 'Win64') {
                $info = Get-PlatformInfo $platform
                if (($targeted -band $info.Pid) -eq 0) { $problems.Add("$label.dproj TargetedPlatforms lacks $platform") }
                if ($project -notmatch "<Platform value=""$platform"">True</Platform>") {
                    $problems.Add("$label.dproj does not enable $platform")
                }
            }
        } else {
            if ($project -notmatch '<Platform value="Win32">True</Platform>') {
                $problems.Add("$label.dproj does not enable Win32")
            }
        }
    }
    if ($problems.Count -gt 0) { throw ($problems -join [Environment]::NewLine) }
}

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
    # $UnitDirectory, the packages in $PackageDirectory.
    param([string]$UnitDirectory, [string]$PackageDirectory, [string[]]$Packages, [string]$LibSuffix, [string]$Platform)
    $info = Get-PlatformInfo $Platform
    $expected = @($info.Units | ForEach-Object { Join-Path $UnitDirectory "$_.dcu" })
    foreach ($package in $Packages) {
        $expected += Join-Path $UnitDirectory "$package.dcp"
        $expected += Join-Path $PackageDirectory (Get-PackageFileName $package $LibSuffix $Platform)
    }
    @($expected | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) } | ForEach-Object { "missing $_" })
}

# === TMS Smart Setup ================================================================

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
    $product = Get-ProductVersionLine $Repository
    $definition = [IO.File]::ReadAllText((Join-Path $Repository 'tmsbuild.yaml'))
    if ($definition -notmatch '(?m)^\s+name:\s*(.+?)\s*$') { throw 'tmsbuild.yaml has no application name.' }
    [pscustomobject]@{ Id = $product.Id; Version = $product.Version; Name = $Matches[1]; Definition = $definition }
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
        '# Private Smart Setup root written by the Abby scripts: no IDE registration.'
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

function Test-TmsOutputs {
    # Smart Setup ignores the project output paths and builds into
    # <package folder>\<platform>\<config>; skip register must leave no registration link.
    param($Settings, [string[]]$Platforms, [string]$Bundle, [string]$Root)
    $libSuffix = Get-LibSuffix
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($platform in $Platforms) {
        $packages = @('AbbyRT')
        if ($platform -eq 'Win32') { $packages += 'AbbyDT' }
        foreach ($config in 'Release', 'Debug') {
            $directory = Join-Path $Bundle "Package\$($Settings.Package)\$platform\$config"
            $missing.AddRange([string[]]@(Get-MissingPackageOutputs $directory $directory $packages $libSuffix $platform))
        }
    }
    if ($missing.Count -gt 0) { throw "Smart Setup did not produce as expected:$([Environment]::NewLine)$($missing -join [Environment]::NewLine)" }
    if (Test-Path -LiteralPath (Join-Path $Root '.tmssetup\build\bpl')) {
        throw 'Smart Setup created registration links despite skip register.'
    }
}

# === DPM ============================================================================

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
        '# Private DPM configuration written by the Abby scripts.'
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
    $libSuffix = Get-LibSuffix
    $folders = @(Get-ChildItem -LiteralPath $CacheDirectory -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        Join-Path $_.FullName "$($Package.Id)\$($Package.Version)" } | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
    if ($folders.Count -ne 1) { throw "Expected one $($Package.Id) $($Package.Version) folder in $CacheDirectory, found $($folders.Count)." }
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($platform in $Platforms) {
        $packages = @('AbbyRT')
        if ($platform -eq 'Win32') { $packages += 'AbbyDT' }
        $missing.AddRange([string[]]@(Get-MissingPackageOutputs (Join-Path $folders[0] "lib\$platform") `
            (Join-Path $folders[0] "bpl\$platform") $packages $libSuffix $platform))
    }
    if ($missing.Count -gt 0) { throw "DPM did not produce as expected:$([Environment]::NewLine)$($missing -join [Environment]::NewLine)" }
    $folders[0]
}
