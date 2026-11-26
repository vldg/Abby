unit Abby.Reg;

{
  Palette registration of the Abby component.
  -------------------------------------------
  The design-time packages link it: AbbyDT.dpk in Delphi, abby_dt.lpk in
  Lazarus. An application never needs it: the unit adds nothing at
  runtime.
}

{$I Abby.inc}

interface

{$IFNDEF FPC}
// The palette icon of TAbby, drawn by Scripts/Build-ComponentIcons.ps1.
{$R Abby.Reg.dcr}
{$ENDIF}

procedure Register;

implementation

uses
  Classes, Abby.Component;

procedure Register;
begin
  RegisterComponents('Abby', [TAbby]);
end;

end.
