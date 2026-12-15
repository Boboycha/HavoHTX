unit Weather.Air;

// Качество воздуха (ИКВ, US AQI): смог гуще у низа экрана, взвешенные
// частицы (PM) и индикатор ИКВ в углу. Смог — картинка во весь экран,
// строится один раз и заново только при смене категории ИКВ (цвет).

interface

uses
  System.Types, System.UITypes, System.Skia, Weather.Scene;

type
  TAqiCategory = (acGood, acModerate, acSensitive, acUnhealthy, acVeryUnhealthy, acHazardous);

  /// Смог: дымка по уровню ИКВ, внизу плотнее
  TSmogLayer = class(TWeatherLayer)
  private
    FWidth, FHeight: Single;
    FImage: ISkImage;
    FCategory: TAqiCategory;
    FPaint: ISkPaint;
    procedure Build;
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function PreferredFps: Integer; override;
    function CutsHoleAtCursor: Boolean; override;
  end;

  /// Взвешенные частицы: мелкая серая взвесь, медленно блуждает
  TParticlesLayer = class(TWeatherLayer)
  private type
    TSpeck = record
      X, Y, Radius, Phase, Freq: Single;
    end;
  private const
    SpeckCount = 220;
  private
    FWidth, FHeight: Single;
    FSpecks: array[0..SpeckCount - 1] of TSpeck;
    FPaint: ISkPaint;
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function PreferredFps: Integer; override;
  end;

  /// Индикатор ИКВ в левом нижнем углу над панелью задач.
  /// Включается в настройках; значение — Scene.Aqi
  TAqiIndicator = class(TWeatherLayer)
  private
    FHeight: Single;
    FFont, FSmallFont: ISkFont;
    FBackPaint, FTextPaint: ISkPaint;
    FShownAqi: Integer;
    FText: string;
    FShownTemp: Integer;   // округлённая; Low(Integer)+1 — неизвестна
    FTempText: string;
    FTempColor: TAlphaColor;
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function PreferredFps: Integer; override;
  end;

function AqiCategory(const AAqi: Integer): TAqiCategory;
/// Цвет шкалы US AQI: зелёный, жёлтый, оранжевый, красный, фиолетовый, бордовый
function AqiColor(const AAqi: Integer): TAlphaColor;

implementation

uses
  System.SysUtils, System.Math;

function AqiCategory(const AAqi: Integer): TAqiCategory;
begin
  if AAqi <= 50 then
    Result := acGood
  else if AAqi <= 100 then
    Result := acModerate
  else if AAqi <= 150 then
    Result := acSensitive
  else if AAqi <= 200 then
    Result := acUnhealthy
  else if AAqi <= 300 then
    Result := acVeryUnhealthy
  else
    Result := acHazardous;
end;

function AqiColor(const AAqi: Integer): TAlphaColor;
const
  Colors: array[TAqiCategory] of TAlphaColor = (
    $FF00E400, $FFFFFF00, $FFFF7E00, $FFFF0000, $FF8F3F97, $FF7E0023);
begin
  Result := Colors[AqiCategory(AAqi)];
end;

{ TSmogLayer }

constructor TSmogLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FPaint := TSkPaint.Create;
end;

function TSmogLayer.CutsHoleAtCursor: Boolean;
begin
  Result := True;
end;

function TSmogLayer.PreferredFps: Integer;
begin
  Result := 10;            // дымка неподвижна, кадры нужны только переходам
end;

procedure TSmogLayer.Build;
const
  // Чем хуже воздух, тем грязнее и темнее дымка
  Tints: array[TAqiCategory] of TAlphaColor = (
    $00B8C8D8, $00C8C8B8, $00C0B498, $00A89C80, $00908068, $00786450);
var
  Surface: ISkSurface;
  Paint: ISkPaint;
  Tint: TAlphaColor;
begin
  if FWidth <= 0 then
    Exit;
  Tint := Tints[FCategory];
  Surface := TSkSurface.MakeRaster(Max(1, Round(FWidth)), Max(1, Round(FHeight)));
  Paint := TSkPaint.Create;
  Paint.Shader := TSkShader.MakeGradientLinear(PointF(0, 0), PointF(0, FHeight),
    [Tint or $18000000, Tint or $40000000, Tint or $90000000], [0, 0.55, 1]);
  Surface.Canvas.DrawPaint(Paint);
  FImage := Surface.MakeImageSnapshot;
end;

procedure TSmogLayer.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
  FHeight := AHeight;
  FImage := nil; // строится при первом показе: неиспользуемый смог не держит память
end;

procedure TSmogLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
var
  Category: TAqiCategory;
begin
  Category := AqiCategory(Max(0, Scene.Aqi));
  if (FImage = nil) or (Category <> FCategory) then
  begin
    FCategory := Category;
    Build;                 // редко: первый показ или смена категории
  end;
end;

procedure TSmogLayer.DoDraw(const ACanvas: ISkCanvas);
begin
  if FImage = nil then
    Exit;
  FPaint.Alpha := Round(255 * Intensity);
  ACanvas.DrawImage(FImage, 0, 0, TSkSamplingOptions.Create(TSkFilterMode.Nearest,
    TSkMipmapMode.None), FPaint);
end;

{ TParticlesLayer }

constructor TParticlesLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FPaint := TSkPaint.Create;
  FPaint.AntiAlias := True;
  FPaint.Color := $A0807870;
end;

function TParticlesLayer.PreferredFps: Integer;
begin
  Result := 15;
end;

procedure TParticlesLayer.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
  FHeight := AHeight;
  for var I := 0 to SpeckCount - 1 do
  begin
    FSpecks[I].X := Random * FWidth;
    FSpecks[I].Y := Random * FHeight;
    FSpecks[I].Radius := 0.6 + Random * 1.2;
    FSpecks[I].Phase := Random * 2 * Pi;
    FSpecks[I].Freq := 0.2 + Random * 0.6;
  end;
end;

procedure TParticlesLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
var
  Wind: Single;
begin
  if APaused or (FWidth <= 0) then
    Exit;
  Wind := Scene.Wind * 0.25;  // взвесь едва чувствует ветер
  for var I := 0 to SpeckCount - 1 do
  begin
    FSpecks[I].Phase := FSpecks[I].Phase + FSpecks[I].Freq * ADeltaTime;
    FSpecks[I].X := FSpecks[I].X + (Wind + Sin(FSpecks[I].Phase) * 6) * ADeltaTime;
    FSpecks[I].Y := FSpecks[I].Y + Cos(FSpecks[I].Phase * 1.3) * 5 * ADeltaTime;
    if FSpecks[I].X > FWidth + 2 then
      FSpecks[I].X := -2
    else if FSpecks[I].X < -2 then
      FSpecks[I].X := FWidth + 2;
    if FSpecks[I].Y > FHeight + 2 then
      FSpecks[I].Y := -2
    else if FSpecks[I].Y < -2 then
      FSpecks[I].Y := FHeight + 2;
  end;
end;

procedure TParticlesLayer.DoDraw(const ACanvas: ISkCanvas);
begin
  for var I := 0 to Round(SpeckCount * Intensity) - 1 do
    ACanvas.DrawCircle(PointF(FSpecks[I].X, FSpecks[I].Y), FSpecks[I].Radius, FPaint);
end;

{ TAqiIndicator }

// Цвет температуры: синий в мороз, белый около +10, оранжево-красный в жару
function TemperatureColor(const ACelsius: Single): TAlphaColor;
begin
  if ACelsius <= 10 then
    Result := TAlphaColorF.Create(
      0.45 + 0.55 * EnsureRange((ACelsius + 20) / 30, 0, 1),
      0.70 + 0.30 * EnsureRange((ACelsius + 20) / 30, 0, 1), 1).ToAlphaColor
  else
    Result := TAlphaColorF.Create(1,
      1 - 0.65 * EnsureRange((ACelsius - 10) / 30, 0, 1),
      1 - 0.85 * EnsureRange((ACelsius - 10) / 30, 0, 1)).ToAlphaColor;
end;

constructor TAqiIndicator.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FFont := TSkFont.Create(TSkTypeface.MakeFromName('Segoe UI', TSkFontStyle.Bold), 22);
  FSmallFont := TSkFont.Create(TSkTypeface.MakeFromName('Segoe UI', TSkFontStyle.Normal), 11);
  FBackPaint := TSkPaint.Create;
  FBackPaint.AntiAlias := True;
  FTextPaint := TSkPaint.Create;
  FTextPaint.AntiAlias := True;
  FShownAqi := -2;
  FShownTemp := Low(Integer);
end;

function TAqiIndicator.PreferredFps: Integer;
begin
  Result := 2;             // табличка неподвижна
end;

procedure TAqiIndicator.DoViewport(const AWidth, AHeight: Single);
begin
  FHeight := AHeight;
end;

procedure TAqiIndicator.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
var
  Temp: Integer;
begin
  // Строки пересобираем только при смене значений
  if Scene.Aqi <> FShownAqi then
  begin
    FShownAqi := Scene.Aqi;
    if FShownAqi < 0 then
      FText := '—'
    else
      FText := IntToStr(FShownAqi);
  end;
  if IsNan(Scene.Temperature) then
    Temp := Low(Integer) + 1
  else
    Temp := Round(Scene.Temperature);
  if Temp <> FShownTemp then
  begin
    FShownTemp := Temp;
    if IsNan(Scene.Temperature) then
    begin
      FTempText := '—';
      FTempColor := TAlphaColors.Gray;
    end
    else
    begin
      if Temp > 0 then
        FTempText := '+' + IntToStr(Temp) + '°'
      else if Temp < 0 then
        FTempText := '−' + IntToStr(-Temp) + '°'   // настоящий минус, не дефис
      else
        FTempText := '0°';
      FTempColor := TemperatureColor(Temp);
    end;
  end;
end;

procedure TAqiIndicator.DoDraw(const ACanvas: ISkCanvas);
const
  ColW = 86;               // колонка ИКВ; температура — вторая колонка
  BoxW = ColW * 2;
  BoxH = 52;
var
  Ground: TRectF;
  Box: TRectF;
  Color: TAlphaColor;
  Alpha: Byte;
  X: Single;
begin
  Ground := Scene.Ground;
  if Ground.IsEmpty then
    Box := TRectF.Create(16, FHeight - 16 - BoxH, 16 + BoxW, FHeight - 16)
  else
    Box := TRectF.Create(Ground.Left + 16, Ground.Top - 16 - BoxH, Ground.Left + 16 + BoxW, Ground.Top - 16);
  Alpha := Round(255 * Intensity);
  if FShownAqi < 0 then
    Color := TAlphaColors.Gray
  else
    Color := AqiColor(FShownAqi);
  FBackPaint.Color := $C0202020;
  FBackPaint.Alpha := Round($C0 * Intensity);
  ACanvas.DrawRoundRect(Box, 10, 10, FBackPaint);
  // Цветная полоска категории слева
  FBackPaint.Color := Color;
  FBackPaint.Alpha := Alpha;
  ACanvas.DrawRoundRect(TRectF.Create(Box.Left + 6, Box.Top + 8, Box.Left + 12, Box.Bottom - 8), 3, 3, FBackPaint);
  // Разделитель колонок
  FBackPaint.Color := $40FFFFFF;
  FBackPaint.Alpha := Round($40 * Intensity);
  ACanvas.DrawRect(TRectF.Create(Box.Left + ColW, Box.Top + 10, Box.Left + ColW + 1, Box.Bottom - 10), FBackPaint);
  FTextPaint.Color := TAlphaColors.White;
  FTextPaint.Alpha := Alpha;
  ACanvas.DrawSimpleText('ИКВ', Box.Left + 20, Box.Top + 17, FSmallFont, FTextPaint);
  X := Box.Left + ColW + 12;
  FTextPaint.Alpha := Alpha;
  ACanvas.DrawSimpleText('Температура', X, Box.Top + 17, FSmallFont, FTextPaint);
  FTextPaint.Color := Color;
  FTextPaint.Alpha := Alpha;
  ACanvas.DrawSimpleText(FText, Box.Left + 20, Box.Bottom - 10, FFont, FTextPaint);
  FTextPaint.Color := FTempColor;
  FTextPaint.Alpha := Alpha;
  ACanvas.DrawSimpleText(FTempText, X, Box.Bottom - 10, FFont, FTextPaint);
end;

end.
