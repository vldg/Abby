# The TAbby component icon

One original drawing at four sizes: a white invoice sheet with two text lines and
a green check mark, on an Abby blue rounded square. The 16, 24 and 32-pixel PNGs
and the 128-pixel one (previews, DPM and GetIt metadata) carry real alpha; the
24-pixel bitmap `bmp/TAbby.bmp` is the palette resource, whose fuchsia lower-left
pixel gives the transparent color, as the IDE expects.

`Scripts/Build-ComponentIcons.ps1` draws all of them with System.Drawing, writes
`Source/Abby.Reg.rc` and compiles it with `brcc32` into `Source/Abby.Reg.dcr`,
which `Abby.Reg.pas` includes with `{$R Abby.Reg.dcr}` (Delphi only: Lazarus takes
its palette icon from the `.lpk`). The runtime package holds no graphic resource.
