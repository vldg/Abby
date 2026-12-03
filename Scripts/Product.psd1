# Product settings of the store scripts (TMS Smart Setup, DPM, GetIt). Everything
# product-specific lives here: BuildTools.ps1 and the Build-*.ps1 scripts are the
# generic ones of the delphi-store-publishing skill, unchanged. The product ids and the
# version are not repeated here: they come from version.txt (Smart Setup id and
# version) and hvsoft.Abby.dspec (DPM id).
@{
    # --- Store listings (GetIt JSON; the convention check compares License with
    # tmsbuild.yaml and the .dspec) ---------------------------------------------------
    Description = 'Delphi SDK for the Abby Public API, with a pluggable HTTP transport and a TAbby component.'
    Vendor      = 'hvsoft'
    VendorUrl   = 'https://www.hvsoft.eu'
    ProjectUrl  = 'https://github.com/vldg/Abby'
    License     = 'MIT'
    LicenseFile = 'LICENSE'

    # --- Packages ------------------------------------------------------------------
    SourceFolder     = 'Source'
    RuntimePackage   = 'AbbyRT'
    DesignPackage    = 'AbbyDT'
    RuntimeFramework = 'rtl'
    DesignFramework  = 'vcl'
    # Package\<nnn> per Delphi release (270, 280, 290, 370), written by the generator
    # (Tools); LIBSUFFIX pinned to the folder name.
    PackageFolder    = '{Package}'
    LibSuffix        = 'Pinned'

    DelphiVersions = @('10.4', '11', '12', '13')
    Platforms      = @('Win32', 'Win64')
    TmsExcludedPlatforms = @()

    # The units each build must produce as .dcu (runtime package), and the design
    # package's unit (checked for Win32).
    RuntimeUnits = @('Abby.Types', 'Abby.Json', 'Abby.Query', 'Abby.Http', 'Abby.Http.Delphi', 'Abby.Client',
        'Abby.Api', 'Abby.Models.Common', 'Abby.Component', 'Abby.Webhooks')
    DesignUnits  = @('Abby.Reg')
    UnitsNotOn   = @{}

    # The User-Agent version must equal version.txt.
    VersionConstants = @(
        @{ File = 'Source\Abby.Client.pas'; Pattern = "cAbbySdkVersion\s*=\s*'([^']*)'" }
    )

    UnitScopes = 'System;Xml;Data;Datasnap;Web;Soap;Winapi;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell'

    # --- Icons -----------------------------------------------------------------------
    # Abby keeps its own Scripts\Build-ComponentIcons.ps1, which draws the original TAbby
    # artwork (an invoice sheet with a check mark, not the template's monogram), writes
    # Source\Abby.Reg.rc and compiles Source\Abby.Reg.dcr.
    RegistrationUnit = 'Abby.Reg'
    Components  = @(
        @{ Class = 'TAbby' }
    )
    IconColor   = '#1A5DB7'
    # The 128-pixel image of the DPM icon and the GetIt image.
    ProductIcon = 'Resources\ComponentIcons\png\Abby-128.png'

    # --- GetIt (local packages need RAD Studio 11 or later) ----------------------------
    GetItDelphiVersions = @('11', '12', '13')
    GetItContent = @('Source/', 'Package/', 'Doc/', 'Resources/ComponentIcons/png', 'LICENSE', 'README.md', 'version.txt')

    # --- Distribution --------------------------------------------------------------------
    # The Smart Setup zipfile registry (tms server-add hvsoft ...) and the DPM folder
    # source name given to consumers.
    RegistryName  = 'hvsoft'
    DpmSourceName = 'hvsoft'
}
