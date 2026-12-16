unit Weather.Presets;

// Готовые погоды и что они значат для слоёв. Без зависимостей:
// модуль нужен и настройкам, и трею, и сцене.
// Онлайн-режим (этап 6) приводит отчёт о погоде к той же погоде:
// PresetFromReport; новые эффекты добавляют сюда свои погоды и коды.

interface

type
  /// Оффлайн — погоду выбирает пользователь (или демо); онлайн — провайдер погоды
  TWeatherMode = (wmOffline, wmOnline);

  TWeatherPreset = (wpClear, wpCloudy, wpFog, wpLightSnow, wpSnow, wpBlizzard, wpFrost,
    wpAurora, wpHeat, wpDust, wpSmog, wpRain, wpStorm, wpHail, wpSleet);

  /// Слои, которыми управляют погоды; новый эффект — новый вид здесь
  /// Добавки поверх любой погоды: смог и сияние бывают и в снег, и в дождь
  TWeatherOverlay = (woSmog, woAurora);
  TWeatherOverlays = set of TWeatherOverlay;

  TLayerKind = (lkSnow, lkHaze, lkDust, lkSun, lkVignette, lkSweat, lkSmog, lkParticles,
    lkRain, lkLightning, lkHail, lkFog, lkClouds, lkFrost, lkAurora);

  TPresetParams = record
    Layers: array[TLayerKind] of Single; // сила каждого слоя 0..1
    Wind: Single;          // сила порывов, см. TWeatherScene.WindScale
    Melt: Single;          // множитель таяния сугроба, см. TGroundCover.MeltRate
    Aqi: Integer;          // ИКВ погоды в оффлайне (индикатор, цвет смога)
    Temperature: Single;   // °C погоды в оффлайне (табличка)
  end;

  /// Отчёт провайдера погоды (этап 6). Коды — WMO, как у Open-Meteo.
  TWeatherReport = record
    WeatherCode: Integer;
    WindSpeed: Single;     // км/ч
    Temperature: Single;   // °C
    Aqi: Integer;          // US AQI, -1 — нет данных
    Pm25, Pm10, Dust: Single; // мкг/м³, -1 — нет данных (не NaN: сравнения с NaN в Delphi ненадёжны)
    IsDay: Boolean;
    Time: TDateTime;       // когда получен, местное время
  end;

const
  PresetNames: array[TWeatherPreset] of string = (
    'Ясно', 'Облачно', 'Туман', 'Лёгкий снег', 'Снегопад', 'Метель', 'Мороз',
    'Северное сияние', 'Жара', 'Пыльная мгла', 'Смог',
    'Дождь', 'Гроза', 'Град', 'Мокрый снег');

/// Сила слоёв, ветер, таяние и ИКВ погоды (таблица — в initialization)
function PresetParams(const APreset: TWeatherPreset): TPresetParams;

function PresetFromReport(const AReport: TWeatherReport): TWeatherPreset;
/// Сила порывов по реальному ветру
function WindScaleFromReport(const AReport: TWeatherReport): Single;

implementation

uses
  System.Math;

type
  TLayerValue = record
    Kind: TLayerKind;
    Value: Single;
  end;

var
  GParams: array[TWeatherPreset] of TPresetParams;

function LV(const AKind: TLayerKind; const AValue: Single): TLayerValue;
begin
  Result.Kind := AKind;
  Result.Value := AValue;
end;

// Погода перечисляет только свои слои; остальные — ноль
procedure Define(const APreset: TWeatherPreset; const AWind, AMelt: Single; const AAqi: Integer;
  const ATemperature: Single; const ALayers: array of TLayerValue);
begin
  FillChar(GParams[APreset], SizeOf(TPresetParams), 0);
  GParams[APreset].Wind := AWind;
  GParams[APreset].Melt := AMelt;
  GParams[APreset].Aqi := AAqi;
  GParams[APreset].Temperature := ATemperature;
  for var L in ALayers do
    GParams[APreset].Layers[L.Kind] := L.Value;
end;

function PresetParams(const APreset: TWeatherPreset): TPresetParams;
begin
  Result := GParams[APreset];
end;

function PresetFromReport(const AReport: TWeatherReport): TWeatherPreset;
const
  StormWind = 40;          // км/ч: сильный снег при таком ветре — метель
  HotDay = 35;             // °C: ясный день жарче — жара
  FrostDay = -10;          // °C: ясный день холоднее — мороз
  DustStorm = 150;         // мкг/м³ пыли: пыльная мгла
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
    51..55, 61..65, 80..82: // морось, дождь, ливень
      Result := wpRain;
    56, 57, 66, 67:        // ледяная морось, ледяной дождь
      Result := wpSleet;
    95:                    // гроза
      Result := wpStorm;
    96, 99:                // гроза с градом
      Result := wpHail;
    45, 48:                // туман, изморозь
      Result := wpFog;
    0..3:                  // ясно или облачно
      if (AReport.Dust >= DustStorm) or (AReport.Pm10 >= DustStorm * 2) then
        Result := wpDust
      else if AReport.Temperature >= HotDay then
        Result := wpHeat
      else if AReport.Temperature <= FrostDay then
        Result := wpFrost
      else if AReport.WeatherCode >= 2 then
        Result := wpCloudy
      else
        Result := wpClear;
  else
    Result := wpClear;
  end;
end;

function WindScaleFromReport(const AReport: TWeatherReport): Single;
begin
  Result := EnsureRange(AReport.WindSpeed / 15, 0.2, 3);
end;

initialization
  //     погода          ветер таяние ИКВ  °C     слои
  Define(wpClear,        0.3,  1,     35,   18,  []);
  Define(wpCloudy,       0.6,  1,     35,   12,  [LV(lkClouds, 1)]);
  Define(wpFog,          0.1,  1,     45,    4,  [LV(lkFog, 1), LV(lkClouds, 0.5)]);
  Define(wpLightSnow,    0.5,  1,     30,   -2,  [LV(lkSnow, 0.3), LV(lkClouds, 0.5)]);
  Define(wpSnow,         1,    1,     25,   -5,  [LV(lkSnow, 1), LV(lkClouds, 0.8)]);
  Define(wpBlizzard,     2.8,  1,     20,  -12,  [LV(lkSnow, 1), LV(lkClouds, 1)]);
  Define(wpFrost,        0.2,  0.2,   40,  -20,  [LV(lkFrost, 1), LV(lkSnow, 0.12)]);
  Define(wpAurora,       0.3,  0.5,   20,  -25,  [LV(lkAurora, 1), LV(lkSnow, 0.1)]);
  Define(wpHeat,         0.2,  8,     75,   42,  [LV(lkHaze, 1), LV(lkSun, 1), LV(lkVignette, 1), LV(lkSweat, 1)]);
  Define(wpDust,         1.3,  3,     165,   33,  [LV(lkDust, 1), LV(lkHaze, 0.5), LV(lkSun, 0.4),
                                            LV(lkVignette, 0.5), LV(lkSmog, 0.3), LV(lkParticles, 0.5)]);
  Define(wpSmog,         0.1,  1,     185,    6,  [LV(lkSmog, 1), LV(lkParticles, 1), LV(lkSun, 0.2)]);
  Define(wpRain,         0.6,  6,     20,   10,  [LV(lkRain, 0.7), LV(lkClouds, 0.9)]);
  Define(wpStorm,        1.6,  6,     20,   22,  [LV(lkRain, 1), LV(lkLightning, 1), LV(lkClouds, 1)]);
  Define(wpHail,         1.2,  2,     20,   16,  [LV(lkHail, 1), LV(lkRain, 0.4), LV(lkLightning, 0.5), LV(lkClouds, 1)]);
  Define(wpSleet,        0.8,  4,     25,    1,  [LV(lkSnow, 0.45), LV(lkRain, 0.45), LV(lkClouds, 0.9)]);

end.
