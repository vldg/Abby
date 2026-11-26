{ This file was automatically created by Lazarus. Do not edit!
  This source is only used to compile and install the package.
 }

unit abby_dt;

{$warn 5023 off : no warning about unused units}
interface

uses
  Abby.Reg, LazarusPackageIntf;

implementation

procedure Register;
begin
  RegisterUnit('Abby.Reg', @Abby.Reg.Register);
end;

initialization
  RegisterPackage('abby_dt', @Register);
end.
