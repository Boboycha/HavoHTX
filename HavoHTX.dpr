program HavoHTX;

uses
  System.StartUpCopy,
  FMX.Forms,
  FMX.Skia,
  Weather.Presets in 'Weather.Presets.pas',
  Weather.Scene in 'Weather.Scene.pas',
  Weather.Director in 'Weather.Director.pas',
  Snowfall.Engine in 'Snowfall.Engine.pas',
  Weather.Ground in 'Weather.Ground.pas',
  Weather.Heat in 'Weather.Heat.pas',
  Weather.Air in 'Weather.Air.pas',
  Weather.Rain in 'Weather.Rain.pas',
  Weather.Sky in 'Weather.Sky.pas',
  Weather.Sound in 'Weather.Sound.pas',
  Weather.Online in 'Weather.Online.pas',
  Havo.Audio.Wasapi in 'Havo.Audio.Wasapi.pas',
  Havo.Audio in 'Havo.Audio.pas',
  Snowfall.Taskbar in 'Snowfall.Taskbar.pas',
  Snowfall.Tray in 'Snowfall.Tray.pas',
  Snowfall.Power in 'Snowfall.Power.pas',
  Havo.Instance in 'Havo.Instance.pas',
  Havo.Settings in 'Havo.Settings.pas',
  Havo.SettingsForm in 'Havo.SettingsForm.pas',
  frmMainUnit in 'frmMainUnit.pas' {frmMain};

{$R *.res}

begin
  {$IFDEF MSWINDOWS}
  // Уже запущены — первый экземпляр покажет настройки
  if not AcquireSingleInstance then
    Exit;
  {$ENDIF}
  GlobalUseSkia := True;
  Application.Initialize;
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
