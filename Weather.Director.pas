unit Weather.Director;

// Кто решает, какая сейчас погода. Оффлайн: выбор пользователя или демо
// (погоды сменяют друг друга по кругу). Онлайн (этап 6): ApplyReport
// с данными провайдера. Переходы плавные: слои затухают и набирают силу.

interface

uses
  System.SysUtils, Weather.Presets, Weather.Scene;

type
  TWeatherDirector = class
  public const
    DemoPeriod = 20;       // с на одну погоду в демо
    DemoFade = 4;          // с на переход в демо
  private
    FScene: TWeatherScene;
    FLayers: array[TLayerKind] of TWeatherLayer;
    FMode: TWeatherMode;
    FPreset: TWeatherPreset;
    FIntensity: Single;
    FOverlays: TWeatherOverlays;
    FReport: TWeatherReport;
    FHasReport: Boolean;
    FDemo: Boolean;
    FDemoTimer: Single;
    FOnChange: TProc;
    procedure Apply(const AFadeSeconds: Single);
    procedure SetDemo(const AValue: Boolean);
    procedure Changed;
  public
    constructor Create(const AScene: TWeatherScene);
    /// Слой этого вида; погоды задают ему силу. Слой принадлежит сцене
    function Register<T: TWeatherLayer>(const AKind: TLayerKind; const ALayer: T): T;
    procedure SetPreset(const APreset: TWeatherPreset; const AFadeSeconds: Single = 3);
    /// Общий множитель силы погоды из настроек, 0..1
    procedure SetIntensity(const AValue: Single; const AFadeSeconds: Single = 1);
    /// Смог и сияние поверх выбранной погоды
    procedure SetOverlays(const AValue: TWeatherOverlays; const AFadeSeconds: Single = 3);
    /// Онлайн: погода и ветер по отчёту провайдера (этап 6)
    procedure ApplyReport(const AReport: TWeatherReport);
    /// Другой город: прежний отчёт не годится
    procedure ForgetReport;
    /// Раз в кадр, кроме паузы: ведёт демо
    procedure Update(const ADeltaTime: Single);
    /// Слой погоды по виду; nil — не зарегистрирован
    function Layer(const AKind: TLayerKind): TWeatherLayer;
    property Mode: TWeatherMode read FMode write FMode;
    property Preset: TWeatherPreset read FPreset;
    property Demo: Boolean read FDemo write SetDemo;
    property Overlays: TWeatherOverlays read FOverlays;
    /// Погода сменилась сама (демо, онлайн): обновить трей и настройки
    property OnChange: TProc read FOnChange write FOnChange;
  end;

implementation

uses
  System.Math;

constructor TWeatherDirector.Create(const AScene: TWeatherScene);
begin
  inherited Create;
  FScene := AScene;
  FIntensity := 1;
  FPreset := wpSnow;
end;

procedure TWeatherDirector.Apply(const AFadeSeconds: Single);
var
  Params: TPresetParams;
  Online: Boolean;
begin
  Params := PresetParams(FPreset);
  Online := (FMode = wmOnline) and FHasReport;
  // Онлайн: настоящие ветер, температура и ИКВ вместо типичных для погоды
  if Online then
  begin
    Params.Wind := WindScaleFromReport(FReport);
    Params.Temperature := FReport.Temperature;
    // Тепло топит сугроб: чем теплее, тем быстрее; в мороз — как обычно
    Params.Melt := EnsureRange(1 + Max(0, FReport.Temperature) * 0.4, 1, 8);
    if FReport.Aqi >= 0 then
    begin
      // Реальный ИКВ задаёт плотность смога и взвеси сверх погоды
      Params.Aqi := FReport.Aqi;
      Params.Layers[lkSmog] := Max(Params.Layers[lkSmog], EnsureRange((FReport.Aqi - 50) / 150, 0, 1));
      Params.Layers[lkParticles] := Max(Params.Layers[lkParticles], EnsureRange((FReport.Aqi - 50) / 150, 0, 1));
    end;
  end;
  // Добавки не ослабляют погоду: берётся большее из двух.
  // Смог-добавка в онлайне не нужна: его плотность знает настоящий ИКВ
  if (woSmog in FOverlays) and not (Online and (FReport.Aqi >= 0)) then
  begin
    Params.Layers[lkSmog] := Max(Params.Layers[lkSmog], 1);
    Params.Layers[lkParticles] := Max(Params.Layers[lkParticles], 0.8);
    Params.Aqi := Max(Params.Aqi, 185);
  end;
  if woAurora in FOverlays then
    Params.Layers[lkAurora] := Max(Params.Layers[lkAurora], 1);
  for var Kind := Low(TLayerKind) to High(TLayerKind) do
    if FLayers[Kind] <> nil then
      FLayers[Kind].FadeTo(Params.Layers[Kind] * FIntensity, AFadeSeconds);
  FScene.WindScale := Params.Wind;
  FScene.Cover.MeltRate := Params.Melt;
  FScene.Aqi := Params.Aqi;
  FScene.Temperature := Params.Temperature;
end;

function TWeatherDirector.Register<T>(const AKind: TLayerKind; const ALayer: T): T;
begin
  FLayers[AKind] := ALayer;
  Result := ALayer;
end;

procedure TWeatherDirector.Changed;
begin
  if Assigned(FOnChange) then
    FOnChange();
end;

procedure TWeatherDirector.SetPreset(const APreset: TWeatherPreset; const AFadeSeconds: Single);
begin
  FPreset := APreset;
  Apply(AFadeSeconds);
end;

procedure TWeatherDirector.SetIntensity(const AValue, AFadeSeconds: Single);
begin
  FIntensity := EnsureRange(AValue, 0, 1);
  Apply(AFadeSeconds);
end;

procedure TWeatherDirector.SetOverlays(const AValue: TWeatherOverlays; const AFadeSeconds: Single);
begin
  FOverlays := AValue;
  Apply(AFadeSeconds);
end;

procedure TWeatherDirector.SetDemo(const AValue: Boolean);
begin
  FDemo := AValue;
  FDemoTimer := 0;
end;

procedure TWeatherDirector.ForgetReport;
begin
  FHasReport := False;
end;

procedure TWeatherDirector.ApplyReport(const AReport: TWeatherReport);
begin
  // Отчёт запоминаем и в оффлайне: при переходе в онлайн погода сразу настоящая
  FReport := AReport;
  FHasReport := True;
  if FMode <> wmOnline then
    Exit;
  FPreset := PresetFromReport(AReport);
  Apply(DemoFade);
  Changed;
end;

function TWeatherDirector.Layer(const AKind: TLayerKind): TWeatherLayer;
begin
  Result := FLayers[AKind];
end;

procedure TWeatherDirector.Update(const ADeltaTime: Single);
begin
  if not FDemo or (FMode <> wmOffline) then
    Exit;
  FDemoTimer := FDemoTimer + ADeltaTime;
  if FDemoTimer < DemoPeriod then
    Exit;
  FDemoTimer := 0;
  if FPreset = High(TWeatherPreset) then
    SetPreset(Low(TWeatherPreset), DemoFade)
  else
    SetPreset(Succ(FPreset), DemoFade);
  Changed;
end;

end.
