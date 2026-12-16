# HavoHTX (бывш. FmxSnowfall до v1.0, TEffectsTest)

Погодные эффекты поверх рабочего стола Windows: прозрачное окно на весь экран,
пропускающее клики, рисует снег (а дальше жару, ИКВ, дождь…) через Skia.
Начат 2022-12-21, с декабря 2026 развивается как HavoHTX. План — в [TODO.md](TODO.md).

## Окружение
- RAD Studio 37.0: `D:\Progs\Embarcadero\Studio\37.0` (исходники RTL/FMX/Skia в `source\`).
- Delphi FMX + Skia (`GlobalUseSkia := True` в .dpr). Основная цель — Win64.
- Git: ветка `main`, приватный репозиторий `TimHait/HavoHTX` (история FmxSnowfall — до метки `v1.0`), `gh` авторизован.

## Сборка
Полная (перегенерирует .res с иконкой), через `cmd`:
```bat
call "D:\Progs\Embarcadero\Studio\37.0\bin\rsvars.bat"
msbuild HavoHTX.dproj /t:Build /p:Config=Release /p:Platform=Win64 /v:minimal /nologo
```
Быстрая проверка компиляции из Git Bash (вывод в scratchpad):
```sh
MSYS_NO_PATHCONV=1 "/d/Progs/Embarcadero/Studio/37.0/bin/dcc64.exe" -B -Q \
  "-NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;FMX" "-E<win-path>" "-NU<win-path>" HavoHTX.dpr
```
Без `MSYS_NO_PATHCONV=1` Git Bash портит пути `-E`/`-NU`.

## Релиз
- `powershell -ExecutionPolicy Bypass -File Packaging\make-release.ps1 -Version X.Y.Z` → `dist\HavoHTX-X.Y.Z-win64.zip`
  (exe + `sk4d.dll` из `Redist\win64` + `Packaging\README.txt`). Версию поднять и в `VerInfo_Keys` .dproj.
- **`sk4d.dll` обязательна рядом с exe**: здесь она находится только через PATH (bin64 RAD Studio).
  Проверять релиз распакованным, с PATH без Embarcadero.
- Данные Open-Meteo — CC BY 4.0: подпись источника в настройках и README не убирать.

## Проверка
- Запуск exe, ожидание 3 с, затем замер `TotalProcessorTime` за 5 с (PowerShell) и скриншот
- `HavoHTX.exe -settings` сразу открывает окно настроек (меню трея из скрипта не открыть: не слать нажатия клавиш вслепую).
  через `System.Drawing.Graphics.CopyFromScreen`. Закрыть процесс после проверки.
- **Нагрузка на процессор — жёсткое требование.** После каждой функции — замер «было/стало».
  База (15.12.2026, 1920×1080, 48 снежинок + сугроб, 30 кадров/с): ~20% одного ядра, ~50 МБ;
  окно скрыто (автопауза): <1%. До ограничения (60 кадров/с) было ~50% и ~70 МБ. Почти всё —
  пересылка прозрачного окна на весь экран каждый кадр, а не расчёт частиц: нагрузка ≈ частоте кадров.
- `System.Drawing.Icon` (.NET Framework) не читает PNG-кадры в .ico — проверять через WPF `IconBitmapDecoder`.

## Кодировки и файлы
- `.pas`, `.dpr`: UTF-8 **с BOM**, CRLF. `.fmx`, `.dproj`, `.deployproj`: CRLF.
- `sed -i` в Git Bash теряет CR, а повторная вставка BOM даёт двойной BOM
  (компилятор тогда не узнаёт `program`). Править через Edit/Write или `perl -pi`,
  после правки проверять `file <имя>`.
- Новый модуль: добавить в `uses` .dpr (`Unit in 'Unit.pas'`) и `<DCCReference Include=.../>` в .dproj.
- Пользователь может держать проект открытым в IDE: после внешних правок предупредить,
  что проект нужно перезагрузить, а не сохранять поверх.

## Правила кода
- **Без TTimer** и без `Application.OnIdle`: кадры даёт `TSkAnimatedPaintBox`, время — `TStopwatch` (`dt`).
  Частота кадров — `GlobalPreferredFramesPerSecond` (меняется на лету); такт, идущий и при
  скрытом окне, — подписка на `IFMXDisplayLinkService`.
- Без `with`. Комментарии — по-русски, коротко, про «почему».
- В цикле кадра ничего не создавать и не удалять: пулы объектов, кэш спрайтов
  (свечение и формы строятся один раз).
- Шейдеры SkSL считаются на процессоре (окно рисуется программно): никаких
  шейдеров на весь экран каждый кадр — только узкие полосы, пониженное разрешение, редкое обновление.
- Сплошное на весь экран (виньетка, дымка) строить один раз в полном разрешении и в кадре копировать 1:1
  (`DrawImage`, без масштаба); растягивание маленькой картинки на экран каждый кадр — втрое дороже
  (мгла: 96% → 31%). Прозрачные области не рисовать вовсе.
- Код только для Windows — в модулях с `{$IFDEF MSWINDOWS}` внутри interface и implementation,
  чтобы проект собирался и под другие платформы.
- Не перехватывать клавиатуру и не следить за кареткой ввода (решено: отменено).
- Картинки не скачивать (лицензии): всё рисуется процедурно, иконки — `Tools\IconGen`.

## Устройство
| Модуль | Роль |
|---|---|
| `frmMainUnit` | форма на весь экран, `WS_EX_TRANSPARENT`; кадр: `dt` → земля → `Scene.Update` → `Scene.Draw` |
| `Weather.Presets` | погоды (`TWeatherPreset`) и сила каждого слоя (`TLayerKind`), ветер, таяние; `TWeatherReport` и коды WMO → погода для режима Онлайн |
| `Weather.Scene` | `TWeatherLayer` (интенсивность 0..1, плавное затухание, `PreferredFps`) и `TWeatherScene`: слои, общий ветер, «земля» и `Cover`, курсор (`SetCursor`) и мягкая «дырка» у него |
| `Weather.Director` | кто задаёт погоду: оффлайн — выбор или демо (каждые 20 с), онлайн — `ApplyReport`; плавные переходы |
| `Snowfall.Engine` | слой снега `TSnowfall`: пул (интенсивность = доля живых снежинок), процедурные спрайты, приземление в `Scene.Cover` |
| `Weather.Ground` | `TGroundCover` — накопление на земле (карта высот над панелью задач), таяние с множителем `MeltRate`, капли; общее для слоёв, принадлежит сцене |
| `Weather.Heat` | жара и пыль: `THeatHaze` (марево), `TDustHaze` (мгла), `TSunLayer`, `TVignette`, `TSweatLayer` («пот») |
| `Weather.Air` | ИКВ: `TSmogLayer` (цвет по категории US AQI), `TParticlesLayer` (PM), `TAqiIndicator` (табличка в углу: ИКВ и температура, по настройке) |
| `Weather.Rain` | осадки: `TRainLayer` (штрихи и брызги), `TLightningLayer` (молния и вспышка), `THailLayer` (град) |
| `Weather.Sky` | небо и холод: `TFogLayer`, `TCloudsLayer`, `TFrostLayer` (иней из углов), `TAuroraLayer` (сияние) |
| `Havo.Audio` | микшер готовых петель (без блокировок между потоками), сменный вывод `TAudioOutput` |
| `Havo.Audio.Wasapi` | вывод через WASAPI напрямую: свой поток, длинный буфер, переоткрытие при смене устройства |
| `Weather.Sound` | синтез звуков погоды и громкости по силе слоёв; гром — по счётчику разрядов молнии |
| `Weather.Online` | Open-Meteo: погода, воздух, поиск города; фоновое обновление `TWeatherUpdater`; кэш `report.ini` |
| `Snowfall.Taskbar` | положение панели задач (`SHAppBarMessage`) в логических px |
| `Snowfall.Tray` | значок в трее и меню: погода сейчас (онлайн), Оффлайн/Онлайн, Погода, Менять по кругу, Растопить сугроб, Пауза, Настройки, Выход |
| `Havo.Instance` | один экземпляр (второй запуск открывает настройки первого), автозапуск через HKCU\...\Run |
| `Snowfall.Power` | автопауза и батарея: блокировка, экран, питание — события Windows; полноэкранное приложение — опрос раз в 1 с |
| `Havo.Settings` | `TSettings`: режим, эффекты, интенсивность, частота кадров, мышь, звук; `%APPDATA%\HavoHTX\settings.ini` |
| `Havo.SettingsForm` | окно настроек (строится в коде, без .fmx): применяет сразу, пишет файл при закрытии |
| `Tools\IconGen` | генератор всех иконок и заставок: `IconGen build 7 Icons` (seed 7) |

Пауза по замыслу автора: снег стоит, снежинки вращаются на месте.

## Git
- Сообщения коммитов на английском, в конце строка `Co-Authored-By`.
- Папки сборки в `.gitignore` привязаны к корню (`/Win64/`…), иначе игнорируется `Icons/Android`.
