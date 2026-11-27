[CmdletBinding()]
param(
    [ValidateSet('13')][string[]]$DelphiVersions = @('13'),
    [ValidateSet('Win32', 'Win64')][string[]]$Platforms = @('Win32', 'Win64'),
    [string]$OutputDirectory,
    [System.Collections.Generic.List[object]]$Results
)

# Builds a local GetIt package: one zip with the sources and package projects, the MIT
# license, an image, and one JSON definition per Delphi release, which the IDE loads with
# Tools > GetIt Package Manager > Load Local Package (it needs an active Update
# Subscription). The format is the one of the DocWiki "GetIt Local Files" guide:
# - after download (event 2): compile the runtime package for -Platforms in Debug, then
#   Release, whose BPL and DCP replace the Debug ones in the shared IDE folders, and the
#   design package for Win32 in Release;
# - after install (event 4): install the design package in the 32-bit IDE and add the
#   library, debug DCU and browsing paths of each platform;
# - before uninstall (event 5): the reverse, then clean the compiled outputs.
# Packages compile into the IDE's default BPL and DCP folders ($(BDSCOMMONDIR)), as a
# manual installation does: remove hand-installed Abby packages first.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BuildTools.ps1')
$repository = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $repository 'Output\GetIt' }
$root = [IO.Path]::GetFullPath($OutputDirectory)
if ($Platforms -notcontains 'Win32') { throw 'Win32 is required: the design package and the IDE are 32-bit.' }

Invoke-LoggedCheck 'Package project conventions' { Test-PackageProjectConventions $repository } -Results $Results

$product = Get-TmsProduct $repository
$version = $product.Version
# Only letters and digits are allowed in a GetIt id.
$idBase = ($product.Id -replace '[^A-Za-z0-9]', '')
$zipName = "Abby-$version.zip"
$licenseName = 'LICENSE.txt'
$imageName = 'Abby.png'
$modified = (git -C $repository log -1 --format=%cd --date=format:'%Y-%m-%d %H:%M:%S')
# The package content: what the GetIt actions compile and what the IDE paths point to.
$content = @('Source/', 'Package/', 'Doc/', 'Resources/ComponentIcons/png', 'LICENSE', 'README.md', 'version.txt')
$actionIds = @{ AddOptionPath = 1; RemoveOptionPath = 2; CompileProject = 6; InstallPackage = 7; UninstallPackage = 8; CleanProject = 29 }

function ConvertTo-JsonString([string]$Value) {
    # JSON string with "/" escaped, as the GetIt guide asks for URLs and paths.
    $escaped = $Value.Replace('\', '\\').Replace('"', '\"').Replace('/', '\/')
    "`"$escaped`""
}

function New-Action([int]$Id, [string]$Name, [int]$Type, [string[]]$Parameters, [string]$Description) {
    $parameterText = ($Parameters | ForEach-Object { "        { `"Parameter`": $(ConvertTo-JsonString $_) }" }) -join ",`r`n"
    @(
        '    {'
        "      `"Id`": `"$Id`","
        "      `"ActionId`": `"$($actionIds[$Name])`","
        "      `"Type`": `"$Type`","
        '      "RequireElevation": "0",'
        "      `"Parameter`": [`r`n$parameterText`r`n      ],"
        "      `"ActionName`": `"$Name`","
        "      `"Description`": $(ConvertTo-JsonString $Description)"
        '    }'
    ) -join "`r`n"
}

$staging = Join-Path $root 'staging'
Invoke-LoggedCheck 'GetIt package content' {
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
    Copy-PublishableFiles $repository (Join-Path $staging 'all')
    $selected = Join-Path $staging 'zip'
    foreach ($entry in $content) {
        $source = Join-Path (Join-Path $staging 'all') $entry
        if (-not (Test-Path -LiteralPath $source)) { throw "Missing package content: $entry" }
        $target = Join-Path $selected $entry
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $target.TrimEnd('/', '\')) -Force
        Copy-Item -LiteralPath $source -Destination $target.TrimEnd('/', '\') -Recurse
    }
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    # Entries at the zip root: the action paths are relative to the extracted package
    # folder. Named with forward slashes, as the zip format wants: under Windows
    # PowerShell 5.1, ZipFile.CreateFromDirectory would store backslashes.
    $archive = [IO.Compression.ZipFile]::Open((Join-Path $root $zipName), [IO.Compression.ZipArchiveMode]::Create)
    try {
        $prefix = $selected.TrimEnd('\') + '\'
        foreach ($file in Get-ChildItem -LiteralPath $selected -Recurse -File | Sort-Object FullName) {
            $entryName = $file.FullName.Substring($prefix.Length).Replace('\', '/')
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file.FullName, $entryName,
                [IO.Compression.CompressionLevel]::Optimal)
        }
    } finally {
        $archive.Dispose()
    }
    Copy-Item -LiteralPath (Join-Path $repository 'LICENSE') -Destination (Join-Path $root $licenseName)
    Copy-Item -LiteralPath (Join-Path $repository 'Resources\ComponentIcons\png\Abby-128.png') -Destination (Join-Path $root $imageName)
    Remove-Item -LiteralPath $staging -Recurse -Force
    Write-Host "$zipName, $licenseName and $imageName written to $root"
} -Results $Results

$definitions = @()
foreach ($delphi in $DelphiVersions) {
    $settings = Get-DelphiSettings $delphi
    $suffix = Get-LibSuffix
    $folder = "Package\$($settings.Package)"
    $runtime = "$folder\AbbyRT.dproj"
    $design = "$folder\AbbyDT.dproj"
    $designBpl = "`$(BDSCOMMONDIR)\Bpl\AbbyDT$suffix.bpl"
    $platformList = $Platforms -join ';'
    $actions = [System.Collections.Generic.List[string]]::new()
    $next = 1
    $actions.Add((New-Action ($next++) 'CompileProject' 2 @($runtime, $platformList, 'Debug;Release') 'Compile the Abby runtime package'))
    $actions.Add((New-Action ($next++) 'CompileProject' 2 @($design, 'Win32', 'Release') 'Compile the Abby design package'))
    $actions.Add((New-Action ($next++) 'InstallPackage' 4 @($designBpl) 'Install the Abby components in the IDE'))
    $paths = @()
    foreach ($platform in $Platforms) {
        $lib = "Lib\$($settings.ProductVersion)\$platform"
        $paths += , @("$lib\Release", 'cPasLibraryPath', $platform)
        $paths += , @("$lib\Debug", 'cPasDebugDCUPath', $platform)
        $paths += , @('Source', 'cPasBrowsingPath', $platform)
    }
    foreach ($path in $paths) {
        $actions.Add((New-Action ($next++) 'AddOptionPath' 4 @($path[0], $path[1], 'Delphi.Personality', $path[2]) "Add $($path[0]) to the $($path[2]) $($path[1])"))
    }
    $actions.Add((New-Action ($next++) 'UninstallPackage' 5 @($designBpl) 'Remove the Abby components from the IDE'))
    foreach ($path in $paths) {
        $actions.Add((New-Action ($next++) 'RemoveOptionPath' 5 @($path[0], $path[1], 'Delphi.Personality', $path[2]) "Remove $($path[0]) from the $($path[2]) $($path[1])"))
    }
    $actions.Add((New-Action ($next++) 'CleanProject' 5 @($design, 'Win32', 'Release') 'Delete the compiled design package'))
    $actions.Add((New-Action ($next++) 'CleanProject' 5 @($runtime, $platformList, 'Debug;Release') 'Delete the compiled runtime package'))

    $json = @(
        '{'
        "  `"Id`": `"${idBase}D$($delphi)`","
        "  `"Name`": `"Abby`","
        "  `"Version`": $(ConvertTo-JsonString $version),"
        "  `"Description`": $(ConvertTo-JsonString "Delphi SDK for the Abby Public API, with a pluggable HTTP transport and a TAbby component. For Delphi $delphi."),"
        "  `"Vendor`": `"hvsoft`","
        '  "VendorUrl": "https://www.hvsoft.eu",'
        '  "ProjectUrl": "https://github.com/vldg/Abby",'
        "  `"Image`": $(ConvertTo-JsonString $imageName),"
        "  `"License`": $(ConvertTo-JsonString $licenseName),"
        '  "LicenseName": "MIT",'
        "  `"Url`": $(ConvertTo-JsonString $zipName),"
        "  `"Modified`": $(ConvertTo-JsonString $modified),"
        '  "RequireElevation": "0",'
        '  "AllUsers": "0",'
        "  `"Actions`": [`r`n$($actions -join ",`r`n")`r`n  ]"
        '}'
    ) -join "`r`n"
    $jsonPath = Join-Path $root "Abby-Delphi$delphi.json"
    [IO.File]::WriteAllText($jsonPath, $json + "`r`n", [Text.UTF8Encoding]::new($false))
    $definitions += [pscustomobject]@{ Delphi = $delphi; Path = $jsonPath; Runtime = $runtime; Design = $design; Settings = $settings }
}

Invoke-LoggedCheck 'GetIt package definitions' {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $root $zipName))
    try { $names = @($archive.Entries | ForEach-Object { $_.FullName }) } finally { $archive.Dispose() }
    $problems = [System.Collections.Generic.List[string]]::new()
    $backslashed = @($names | Where-Object { $_.Contains('\') })
    if ($backslashed.Count -gt 0) { $problems.Add("$zipName names $($backslashed.Count) entries with backslashes, such as $($backslashed[0])") }
    $entries = @($names | ForEach-Object { $_.Replace('/', '\') })
    $ids = @{}
    foreach ($definition in $definitions) {
        $name = Split-Path -Leaf $definition.Path
        $item = Get-Content -LiteralPath $definition.Path -Raw | ConvertFrom-Json
        if ($item.Id -notmatch '^[A-Za-z0-9]+$') { $problems.Add("$name Id '$($item.Id)' must hold letters and digits only") }
        if ($ids.ContainsKey($item.Id)) { $problems.Add("$name repeats the Id of $($ids[$item.Id])") } else { $ids[$item.Id] = $name }
        foreach ($file in $item.Url, $item.License, $item.Image) {
            if (-not (Test-Path -LiteralPath (Join-Path $root $file) -PathType Leaf)) { $problems.Add("$name references missing $file") }
        }
        $actionNumbers = @($item.Actions | ForEach-Object { [int]$_.Id })
        if (@($actionNumbers | Sort-Object -Unique).Count -ne $actionNumbers.Count) { $problems.Add("$name repeats an action Id") }
        foreach ($action in $item.Actions) {
            if ([int]$action.ActionId -ne $actionIds[$action.ActionName]) { $problems.Add("$name action $($action.Id): ActionId $($action.ActionId) is not $($action.ActionName)") }
            if (@('2', '4', '5') -notcontains $action.Type) { $problems.Add("$name action $($action.Id) has unexpected event $($action.Type)") }
            if (@('CompileProject', 'CleanProject') -contains $action.ActionName -and $entries -notcontains $action.Parameter[0].Parameter) {
                $problems.Add("$name action $($action.Id): $($action.Parameter[0].Parameter) is not in $zipName")
            }
        }
        foreach ($project in $definition.Runtime, $definition.Design) {
            $dproj = [IO.File]::ReadAllText((Join-Path $repository $project))
            foreach ($platform in $(if ($project -eq $definition.Design) { @('Win32') } else { $Platforms })) {
                if ($dproj -notmatch "<Platform value=""$platform"">True</Platform>") { $problems.Add("$project does not enable $platform") }
            }
        }
        $libRoot = "..\..\Lib\$($definition.Settings.ProductVersion)\`$(Platform)\`$(Config)"
        if ([IO.File]::ReadAllText((Join-Path $repository $definition.Runtime)) -notmatch [regex]::Escape($libRoot)) {
            $problems.Add("$($definition.Runtime) DCU output is not $libRoot, which the library paths assume")
        }
        Write-Host "$name : $(@($item.Actions).Count) actions for $($Platforms -join ', ')"
    }
    if ($problems.Count -gt 0) { throw ($problems -join [Environment]::NewLine) }
} -Results $Results
Write-Host "GetIt local package written to $root. In the IDE: Tools > GetIt Package Manager > Load Local Package, then pick Abby-Delphi<version>.json."
