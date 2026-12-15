unit Weather.Presets;

// Готовые погоды и что они значат для слоёв. Без зависимостей:
// модуль нужен и настройкам, и трею, и сцене.
// Онлайн-режим (этап 6) приводит отчёт о погоде к той же погоде:
// PresetFromReport; новые эффекты добавляют сюда свои погоды и коды.

interface

type
  /// Оффлайн — погоду выбирает пользователь (или демо); онлайн — провайдер погоды
  TWeatherMode = (wmOffline, wmOnline);

  TWeatherPreset = (wpClear, wpLightSnow, wpSnow, wpBlizzard, wpHeat, wpDust, wpSmog,
    wpRain, wpStorm, wpHail, wpSleet);

  /// Слои, которыми управляют погоды; новый эффект — новый вид здесь
  TLayerKind = (lkSnow, lkHaze, lkDust, lkSun, lkVignette, lkSweat, lkSmog, lkParticles,
    lkRain, lkLightning, lkHail);

  TPresetParams = record
    Layers: array[TLayerKind] of Single; // сила каждого слоя 0..1
    Wind: Single;          // сила порывов, см. TWeatherScene.WindScale
    Melt: Single;          // множитель таяния сугроба, см. TGroundCover.MeltRate
    Aqi: Integer;          // ИКВ погоды в оффлайне (индикатор, цвет смога)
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
    'Ясно', 'Лёгкий снег', 'Снегопад', 'Метель', 'Жара', 'Пыльная мгла', 'Смог',
    'Дождь', 'Гроза', 'Град', 'Мокрый снег');

  //                       снег марево пыль солнце виньетка пот смог взвесь дождь молния град
  PresetParams: array[TWeatherPreset] of TPresetParams = (
    (Layers: (0,   0,   0,   0,   0,   0,  0,   0,   0,   0,   0); Wind: 0.3; Melt: 1; Aqi: 35),
    (Layers: (0.3, 0,   0,   0,   0,   0,  0,   0,   0,   0,   0); Wind: 0.5; Melt: 1; Aqi: 30),
    (Layers: (1,   0,   0,   0,   0,   0,  0,   0,   0,   0,   0); Wind: 1;   Melt: 1; Aqi: 25),
    (Layers: (1,   0,   0,   0,   0,   0,  0,   0,   0,   0,   0); Wind: 2.8; Melt: 1; Aqi: 20),
    (Layers: (0,   1,   0,   1,   1,   1,  0,   0,   0,   0,   0); Wind: 0.2; Melt: 8; Aqi: 75),
    (Layers: (0,   0.5, 1,   0.4, 0.5, 0,  0.3, 0.5, 0,   0,   0); Wind: 1.3; Melt: 3; Aqi: 165),
    (Layers: (0,   0,   0,   0.2, 0,   0,  1,   1,   0,   0,   0); Wind: 0.1; Melt: 1; Aqi: 185),
    (Layers: (0,   0,   0,   0,   0,   0,  0,   0,   0.7, 0,   0); Wind: 0.6; Melt: 6; Aqi: 20),
    (Layers: (0,   0,   0,   0,   0,   0,  0,   0,   1,   1,   0); Wind: 1.6; Melt: 6; Aqi: 20),
    (Layers: (0,   0,   0,   0,   0,   0,  0,   0,   0.4, 0.5, 1); Wind: 1.2; Melt: 2; Aqi: 20),
    (Layers: (0.45,0,   0,   0,   0,   0,  0,   0,   0.45,0,   0); Wind: 0.8; Melt: 4; Aqi: 25));

function PresetFromReport(const AReport: TWeatherReport): TWeatherPreset;
/// Сила порывов по реальному ветру
function WindScaleFromReport(const AReport: TWeatherReport): Single;

implementation

uses
  System.Math;

function PresetFromReport(const AReport: TWeatherReport): TWeatherPreset;
const
  StormWind = 40;          // км/ч: сильный снег при таком ветре — метель
  HotDay = 35;             // °C: ясный день жарче — жара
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
    51..65, 80..82:        // морось, дождь, ливень
      Result := wpRain;
    66, 67:                // ледяной дождь
      Result := wpSleet;
    95:                    // гроза
      Result := wpStorm;
    96, 99:                // гроза с градом
      Result := wpHail;
    0..3:                  // ясно или облачно
      if AReport.Temperature >= HotDay then
        Result := wpHeat
      else
        Result := wpClear;
  else
    Result := wpClear;     // туман — когда появится его слой
  end;
end;

function WindScaleFromReport(const AReport: TWeatherReport): Single;
begin
  Result := EnsureRange(AReport.WindSpeed / 15, 0.2, 3);
end;

end.
