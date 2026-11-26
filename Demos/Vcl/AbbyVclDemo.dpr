program AbbyVclDemo;

uses
  Vcl.Forms,
  Demo.Main in 'Demo.Main.pas' {FormAbbyDemo};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'Abby SDK demo';
  Application.CreateForm(TFormAbbyDemo, FormAbbyDemo);
  Application.Run;
end.
