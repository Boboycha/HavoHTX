unit Weather.Scene;

// Сцена погоды: слои эффектов поверх экрана с общим ветром и «землёй»
// (панелью задач). Каждый слой плавно набирает и сбрасывает интенсивность,
// так погоды сменяют друг друга без рывков. Слой с нулевой интенсивностью
// не считается и не рисуется. Накопленное на земле (Cover) — общее для слоёв.

interface

uses
  System.Types, System.Generics.Collections, System.Skia, Weather.Ground;

type
  TWeatherScene = class;

  TWeatherLayer = class abstract
  public const
    DefaultFps = 30;
  private
    FScene: TWeatherScene;
    FIntensity: Single;
    FTarget: Single;
    FFadeRate: Single;     // единиц интенсивности в секунду
    procedure Fade(const ADeltaTime: Single);
  protected
    procedure DoViewport(const AWidth, AHeight: Single); virtual;
    procedure DoGround(const AGround: TRectF); virtual;
    /// APaused: пауза из трея — частицы стоят, но могут «жить» на месте
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); virtual; abstract;
    procedure DoDraw(const ACanvas: ISkCanvas); virtual; abstract;
  public
    constructor Create(const AIntensity: Single = 1);
    /// Плавно перейти к интенсивности 0..1 за ASeconds (0 — сразу)
    procedure FadeTo(const AIntensity: Single; const ASeconds: Single = 2);
    /// Слой считается и рисуется; наследник может доживать после затухания
    function Active: Boolean; virtual;
    /// Сколько кадров в секунду нужно слою; медленным эффектам хватает 15–20
    function PreferredFps: Integer; virtual;
    /// Сплошной слой (туман, смог, иней): у курсора в нём прорезается мягкая «дырка»
    function CutsHoleAtCursor: Boolean; virtual;
    property Scene: TWeatherScene read FScene;
    property Intensity: Single read FIntensity;
    property TargetIntensity: Single read FTarget;
  end;

  TWeatherScene = class
  public const
    MaxWind = 120;         // px/s
  private
    FLayers: TObjectList<TWeatherLayer>;
    FWidth, FHeight: Single;
    FGround: TRectF;
    FCover: TGroundCover;
    FWind, FWindTarget, FWindTimer: Single;
    FWindScale: Single;
    FAqi: Integer;
    FTemperature: Single;
    FCursor: TPointF;
    FCursorRadius: Single;
    FHolePaint: ISkPaint;
    procedure SetWindScale(const AValue: Single);
    procedure UpdateWind(const ADeltaTime: Single);
  public
    constructor Create;
    destructor Destroy; override;
    /// Слои рисуются в порядке добавления; сцена владеет ими
    function Add<T: TWeatherLayer>(const ALayer: T): T;
    procedure SetViewport(const AWidth, AHeight: Single);
    /// Пустой прямоугольник — земли нет
    procedure SetGround(const AGround: TRectF);
    procedure Update(const ADeltaTime: Single; const APaused: Boolean);
    procedure Draw(const ACanvas: ISkCanvas);
    /// Наибольшая частота среди активных слоёв; 0 — рисовать нечего
    function PreferredFps: Integer;
    property Width: Single read FWidth;
    property Height: Single read FHeight;
    property Ground: TRectF read FGround;
    /// Что лежит на земле (сугроб, капли). Рисуется под всеми слоями
    property Cover: TGroundCover read FCover;
    /// Общий ветер, px/s: плюс — вправо
    property Wind: Single read FWind;
    /// Сила порывов: 1 — обычный ветер, 0 — штиль, 2–3 — метель
    property WindScale: Single read FWindScale write SetWindScale;
    /// Индекс качества воздуха (US AQI) для смога и индикатора; -1 — неизвестен
    property Aqi: Integer read FAqi write FAqi;
    /// Температура воздуха, °C; NaN — неизвестна
    property Temperature: Single read FTemperature write FTemperature;
    /// Курсор в координатах сцены; радиус 0 — очистка у мыши выключена
    procedure SetCursor(const APos: TPointF; const ARadius: Single);
    property Cursor: TPointF read FCursor;
    property CursorRadius: Single read FCursorRadius;
  end;

implementation

uses
  System.Math;

{ TWeatherLayer }

constructor TWeatherLayer.Create(const AIntensity: Single);
begin
  inherited Create;
  FIntensity := EnsureRange(AIntensity, 0, 1);
  FTarget := FIntensity;
end;

function TWeatherLayer.Active: Boolean;
begin
  Result := (FIntensity > 0) or (FTarget > 0);
end;

procedure TWeatherLayer.DoGround(const AGround: TRectF);
begin
end;

procedure TWeatherLayer.DoViewport(const AWidth, AHeight: Single);
begin
end;

procedure TWeatherLayer.Fade(const ADeltaTime: Single);
begin
  if FIntensity < FTarget then
    FIntensity := Min(FTarget, FIntensity + FFadeRate * ADeltaTime)
  else if FIntensity > FTarget then
    FIntensity := Max(FTarget, FIntensity - FFadeRate * ADeltaTime);
end;

procedure TWeatherLayer.FadeTo(const AIntensity, ASeconds: Single);
begin
  FTarget := EnsureRange(AIntensity, 0, 1);
  if ASeconds <= 0 then
    FIntensity := FTarget
  else
    FFadeRate := 1 / ASeconds;
end;

function TWeatherLayer.CutsHoleAtCursor: Boolean;
begin
  Result := False;
end;

function TWeatherLayer.PreferredFps: Integer;
begin
  Result := DefaultFps;
end;

{ TWeatherScene }

constructor TWeatherScene.Create;
begin
  inherited Create;
  FLayers := TObjectList<TWeatherLayer>.Create(True);
  FCover := TGroundCover.Create;
  FWindScale := 1;
  FAqi := -1;
  FTemperature := NaN;
  // «Дырка»: единичный радиальный градиент, режим DstOut стирает уже нарисованное.
  // Строится один раз, в кадре только сдвиг и масштаб
  FHolePaint := TSkPaint.Create;
  FHolePaint.Blender := TSkBlender.MakeMode(TSkBlendMode.DestOut);
  FHolePaint.Shader := TSkShader.MakeGradientRadial(PointF(0, 0), 1,
    [$FF000000, $C0000000, $00000000], [0, 0.55, 1]);
end;

destructor TWeatherScene.Destroy;
begin
  FLayers.Free;
  FCover.Free;
  inherited;
end;

function TWeatherScene.Add<T>(const ALayer: T): T;
begin
  ALayer.FScene := Self;
  FLayers.Add(ALayer);
  if FWidth > 0 then
    ALayer.DoViewport(FWidth, FHeight);
  ALayer.DoGround(FGround);
  Result := ALayer;
end;

procedure TWeatherScene.SetViewport(const AWidth, AHeight: Single);
begin
  if SameValue(AWidth, FWidth) and SameValue(AHeight, FHeight) then
    Exit;
  FWidth := AWidth;
  FHeight := AHeight;
  for var Layer in FLayers do
    Layer.DoViewport(FWidth, FHeight);
end;

procedure TWeatherScene.SetGround(const AGround: TRectF);
begin
  if AGround = FGround then
    Exit;
  FGround := AGround;
  FCover.SetGround(FGround);
  for var Layer in FLayers do
    Layer.DoGround(FGround);
end;

procedure TWeatherScene.SetWindScale(const AValue: Single);
begin
  if SameValue(AValue, FWindScale) then
    Exit;
  FWindScale := Max(0, AValue);
  FWindTimer := 0; // новый порыв сразу, ветер тянется к нему плавно
end;

procedure TWeatherScene.UpdateWind(const ADeltaTime: Single);
begin
  // Порывы: новая цель раз в 3–9 с, ветер тянется к ней плавно
  FWindTimer := FWindTimer - ADeltaTime;
  if FWindTimer <= 0 then
  begin
    FWindTarget := (Random * 2 - 1) * MaxWind * FWindScale;
    FWindTimer := 3 + Random * 6;
  end;
  FWind := FWind + (FWindTarget - FWind) * Min(1, ADeltaTime * 0.7);
end;

procedure TWeatherScene.Update(const ADeltaTime: Single; const APaused: Boolean);
begin
  if FWidth <= 0 then
    Exit;
  if not APaused then
  begin
    UpdateWind(ADeltaTime);
    FCover.Update(ADeltaTime);
  end;
  for var Layer in FLayers do
  begin
    Layer.Fade(ADeltaTime);
    if Layer.Active then
      Layer.DoUpdate(ADeltaTime, APaused);
  end;
end;

procedure TWeatherScene.Draw(const ACanvas: ISkCanvas);
begin
  FCover.Draw(ACanvas);
  for var Layer in FLayers do
    if Layer.Active then
      Layer.DoDraw(ACanvas);
  if FCursorRadius > 0 then
    for var Layer in FLayers do
      if Layer.Active and Layer.CutsHoleAtCursor then
      begin
        ACanvas.Save;
        ACanvas.Translate(FCursor.X, FCursor.Y);
        ACanvas.Scale(FCursorRadius, FCursorRadius);
        ACanvas.DrawCircle(PointF(0, 0), 1, FHolePaint);
        ACanvas.Restore;
        Break; // одна дырка на всё, что под ней
      end;
end;

procedure TWeatherScene.SetCursor(const APos: TPointF; const ARadius: Single);
begin
  FCursor := APos;
  FCursorRadius := Max(0, ARadius);
end;

function TWeatherScene.PreferredFps: Integer;
begin
  Result := 0;
  for var Layer in FLayers do
    if Layer.Active then
      Result := Max(Result, Layer.PreferredFps);
  // Тающий сугроб и стекающие капли тоже движутся
  if (Result < TWeatherLayer.DefaultFps) and not FCover.IsEmpty then
    Result := TWeatherLayer.DefaultFps;
end;

end.
