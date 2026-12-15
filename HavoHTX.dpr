program HavoHTX;

uses
  System.StartUpCopy,
  FMX.Forms,
  FMX.Skia,
  Weather.Scene in 'Weather.Scene.pas',
  Snowfall.Engine in 'Snowfall.Engine.pas',
  Weather.Ground in 'Weather.Ground.pas',
  Snowfall.Taskbar in 'Snowfall.Taskbar.pas',
  Snowfall.Tray in 'Snowfall.Tray.pas',
  Snowfall.Power in 'Snowfall.Power.pas',
  Havo.Settings in 'Havo.Settings.pas',
  Havo.SettingsForm in 'Havo.SettingsForm.pas',
  frmMainUnit in 'frmMainUnit.pas' {frmMain};

{$R *.res}

begin
  GlobalUseSkia := True;
  Application.Initialize;
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
