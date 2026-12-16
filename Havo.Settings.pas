unit Havo.Settings;

// Настройки приложения: %APPDATA%\HavoHTX\settings.ini (UTF-8).
// Файл читается при старте и пишется при закрытии окна настроек.

interface

uses
  Weather.Presets;

type
  TSettings = record
    Mode: TWeatherMode;
    Weather: TWeatherPreset; // оффлайн: выбранная погода
    Intensity: Integer;      // %, 0..100: общий множитель силы погоды
    Demo: Boolean;           // оффлайн: погоды сменяются по кругу
    Overlays: TWeatherOverlays; // смог и сияние поверх погоды
    City: string;             // онлайн: название города
    Latitude, Longitude: Double;
    ShowAqi: Boolean;        // индикатор ИКВ в углу
    MaxFps: Integer;         // 15, 20 или 30
    MouseClear: Boolean;     // этап 3
    MouseRadius: Integer;    // px, этап 3
    Sound: Boolean;          // звуки погоды
    Volume: Integer;         // 0..100, %
    class function Default: TSettings; static;
    class function FileName: string; static;
    /// Город для онлайн-режима выбран
    function HasPlace: Boolean;
    procedure Load;
    procedure Save;
  end;

const
  FpsChoices: array[0..2] of Integer = (15, 20, 30);

implementation

uses
  System.SysUtils, System.IOUtils, System.IniFiles, System.Math;

const
  SectionWeather = 'Weather';
  SectionApp = 'App';

class function TSettings.Default: TSettings;
begin
  Result.Mode := wmOffline;
  Result.Weather := wpSnow;
  Result.Intensity := 100;
  Result.Demo := False;
  Result.Overlays := [];
  Result.City := '';
  Result.Latitude := 0;
  Result.Longitude := 0;
  Result.ShowAqi := False;
  Result.MaxFps := 30;
  Result.MouseClear := False;
  Result.MouseRadius := 120;
  Result.Sound := False;
  Result.Volume := 60;
end;

function TSettings.HasPlace: Boolean;
begin
  Result := City <> '';
end;

class function TSettings.FileName: string;
begin
  // GetHomePath на Windows — %APPDATA%
  Result := TPath.Combine(TPath.Combine(TPath.GetHomePath, 'HavoHTX'), 'settings.ini');
end;

procedure TSettings.Load;
var
  Ini: TMemIniFile;
begin
  Self := Default;
  if not TFile.Exists(FileName) then
    Exit;
  Ini := TMemIniFile.Create(FileName, TEncoding.UTF8);
  try
    Mode := TWeatherMode(EnsureRange(Ini.ReadInteger(SectionWeather, 'Mode', Ord(Mode)),
      Ord(Low(TWeatherMode)), Ord(High(TWeatherMode))));
    Weather := TWeatherPreset(EnsureRange(Ini.ReadInteger(SectionWeather, 'Preset', Ord(Weather)),
      Ord(Low(TWeatherPreset)), Ord(High(TWeatherPreset))));
    Intensity := EnsureRange(Ini.ReadInteger(SectionWeather, 'Intensity', Intensity), 0, 100);
    Demo := Ini.ReadBool(SectionWeather, 'Demo', Demo);
    City := Ini.ReadString(SectionWeather, 'City', City);
    Latitude := StrToFloatDef(Ini.ReadString(SectionWeather, 'Latitude', ''), 0, TFormatSettings.Invariant);
    Longitude := StrToFloatDef(Ini.ReadString(SectionWeather, 'Longitude', ''), 0, TFormatSettings.Invariant);
    Overlays := [];
    if Ini.ReadBool(SectionWeather, 'Smog', False) then
      Include(Overlays, woSmog);
    if Ini.ReadBool(SectionWeather, 'Aurora', False) then
      Include(Overlays, woAurora);
    ShowAqi := Ini.ReadBool(SectionWeather, 'ShowAqi', ShowAqi);
    MaxFps := EnsureRange(Ini.ReadInteger(SectionApp, 'MaxFps', MaxFps), FpsChoices[0], FpsChoices[High(FpsChoices)]);
    MouseClear := Ini.ReadBool(SectionApp, 'MouseClear', MouseClear);
    MouseRadius := EnsureRange(Ini.ReadInteger(SectionApp, 'MouseRadius', MouseRadius), 40, 400);
    Sound := Ini.ReadBool(SectionApp, 'Sound', Sound);
    Volume := EnsureRange(Ini.ReadInteger(SectionApp, 'Volume', Volume), 0, 100);
  finally
    Ini.Free;
  end;
end;

procedure TSettings.Save;
var
  Ini: TMemIniFile;
begin
  ForceDirectories(ExtractFilePath(FileName));
  Ini := TMemIniFile.Create(FileName, TEncoding.UTF8);
  try
    Ini.WriteInteger(SectionWeather, 'Mode', Ord(Mode));
    Ini.WriteInteger(SectionWeather, 'Preset', Ord(Weather));
    Ini.WriteInteger(SectionWeather, 'Intensity', Intensity);
    Ini.WriteBool(SectionWeather, 'Demo', Demo);
    Ini.WriteString(SectionWeather, 'City', City);
    // Точка — всегда: запятая русской локали сломала бы файл на другой машине
    Ini.WriteString(SectionWeather, 'Latitude', FloatToStr(Latitude, TFormatSettings.Invariant));
    Ini.WriteString(SectionWeather, 'Longitude', FloatToStr(Longitude, TFormatSettings.Invariant));
    Ini.WriteBool(SectionWeather, 'Smog', woSmog in Overlays);
    Ini.WriteBool(SectionWeather, 'Aurora', woAurora in Overlays);
    Ini.WriteBool(SectionWeather, 'ShowAqi', ShowAqi);
    Ini.WriteInteger(SectionApp, 'MaxFps', MaxFps);
    Ini.WriteBool(SectionApp, 'MouseClear', MouseClear);
    Ini.WriteInteger(SectionApp, 'MouseRadius', MouseRadius);
    Ini.WriteBool(SectionApp, 'Sound', Sound);
    Ini.WriteInteger(SectionApp, 'Volume', Volume);
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
end;

end.
