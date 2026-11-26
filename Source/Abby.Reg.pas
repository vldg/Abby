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

procedure Register;

implementation

uses
  Classes, Abby.Component;

procedure Register;
begin
  RegisterComponents('Abby', [TAbby]);
end;

end.
