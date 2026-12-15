unit Weather.Presets;

// Готовые погоды и что они значат для слоёв. Без зависимостей:
// модуль нужен и настройкам, и трею, и сцене.
// Онлайн-режим (этап 6) приводит отчёт о погоде к той же погоде:
// PresetFromReport; новые эффекты добавляют сюда свои погоды и коды.

interface

type
  /// Оффлайн — погоду выбирает пользователь (или демо); онлайн — провайдер погоды
  TWeatherMode = (wmOffline, wmOnline);

  TWeatherPreset = (wpClear, wpLightSnow, wpSnow, wpBlizzard);

  TPresetParams = record
    Snow: Single;          // доля снежинок 0..1
    Wind: Single;          // сила порывов, см. TWeatherScene.WindScale
  end;

  /// Отчёт провайдера погоды (этап 6). Коды — WMO, как у Open-Meteo.
  TWeatherReport = record
    WeatherCode: Integer;
    WindSpeed: Single;     // км/ч
    Temperature: Single;   // °C
    Aqi: Integer;          // US AQI, -1 — нет данных
  end;

const
  PresetNames: array[TWeatherPreset] of string = (
    'Ясно', 'Лёгкий снег', 'Снегопад', 'Метель');

  PresetParams: array[TWeatherPreset] of TPresetParams = (
    (Snow: 0;    Wind: 0.3),
    (Snow: 0.3;  Wind: 0.5),
    (Snow: 1;    Wind: 1),
    (Snow: 1;    Wind: 2.8));

function PresetFromReport(const AReport: TWeatherReport): TWeatherPreset;
/// Сила порывов по реальному ветру
function WindScaleFromReport(const AReport: TWeatherReport): Single;

implementation

uses
  System.Math;

function PresetFromReport(const AReport: TWeatherReport): TWeatherPreset;
const
  StormWind = 40;          // км/ч: сильный снег при таком ветре — метель
begin
  case AReport.WeatherCode of
    71, 77, 85:            // слабый снег, снежные зёрна, слабый ливневый снег
      Result := wpLightSnow;
    73:                    // умеренный снег
      Result := wpSnow;
    75, 86:                // сильный снег, сильный ливневый снег
      if AReport.WindSpeed >= StormWind then
        Result := wpBlizzard
      else
        Result := wpSnow;
  else
    Result := wpClear;     // дождь, туман, гроза — когда появятся их слои
  end;
end;

function WindScaleFromReport(const AReport: TWeatherReport): Single;
begin
  Result := EnsureRange(AReport.WindSpeed / 15, 0.2, 3);
end;

end.
