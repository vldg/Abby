program AbbyLazarusDemo;

{$MODE DELPHI}{$H+}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces, // the LCL widget set
  Forms, Demo.Main;

begin
  RequireDerivedFormResource := True;
  Application.Title := 'Abby SDK demo';
  Application.Scaled := True;
  Application.Initialize;
  Application.CreateForm(TFormAbbyDemo, FormAbbyDemo);
  Application.Run;
end.
