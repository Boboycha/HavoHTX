program FmxSnowfall;

uses
  System.StartUpCopy,
  FMX.Forms,
  FMX.Skia,
  Snowfall.Engine in 'Snowfall.Engine.pas',
  Snowfall.Drift in 'Snowfall.Drift.pas',
  Snowfall.Taskbar in 'Snowfall.Taskbar.pas',
  Snowfall.Tray in 'Snowfall.Tray.pas',
  frmMainUnit in 'frmMainUnit.pas' {frmMain};

{$R *.res}

begin
  GlobalUseSkia := True;
  Application.Initialize;
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
