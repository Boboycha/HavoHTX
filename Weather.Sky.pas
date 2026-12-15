unit Weather.Sky;

// Небо и холод: туман, облака по верхнему краю, иней из углов, северное
// сияние. Сплошное (туман) строится один раз в полном разрешении и
// копируется 1:1; облака и иней — готовые спрайты; живое поле только
// у сияния — шум в маленькой поверхности, 10 раз в секунду.

interface

uses
  System.Types, System.UITypes, System.Skia, Weather.Scene;

type
  /// Туман: белёсая пелена с неровной плотностью, гуще внизу
  TFogLayer = class(TWeatherLayer)
  private
    FWidth, FHeight: Single;
    FImage: ISkImage;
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

  /// Облака вдоль верхнего края, плывут по ветру
  TCloudsLayer = class(TWeatherLayer)
  private type
    TCloud = record
      X, Y, Speed: Single;
      Sprite: Integer;
      Alpha: Byte;
    end;
  private const
    SpriteCount = 4;
    CloudCount = 9;
  private
    FWidth: Single;
    FSprites: array[0..SpriteCount - 1] of ISkImage;
    FClouds: array[0..CloudCount - 1] of TCloud;
    FPaint: ISkPaint;
    procedure BuildSprites;
    procedure Place(var ACloud: TCloud; const AAnywhere: Boolean);
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function PreferredFps: Integer; override;
  end;

  /// Иней: ледяные ветви растут из углов экрана (медленно, ~20 с)
  TFrostLayer = class(TWeatherLayer)
  private const
    SpriteSize = 420;
    GrowTime = 20;         // с до полного роста
  private
    FWidth, FHeight: Single;
    FSprite: ISkImage;
    FPaint: ISkPaint;
    FGrowth: Single;
    procedure BuildSprite;
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function Active: Boolean; override;
    function PreferredFps: Integer; override;
    function CutsHoleAtCursor: Boolean; override;
  end;

  /// Северное сияние: занавеси зелёного и сиреневого света вверху экрана
  TAuroraLayer = class(TWeatherLayer)
  private const
    BandShare = 0.42;      // доля высоты экрана
    Downscale = 8;
    RenderRate = 6;
  private
    FWidth, FHeight: Single;
    FBand: TRectF;
    FSurface: ISkSurface;
    FBig: ISkSurface;      // полоса в полном разрешении: в кадре копия 1:1
    FImage: ISkImage;
    FNoisePaint, FFadePaint, FDrawPaint: ISkPaint;
    FTime, FRenderTimer: Single;
    procedure Render;
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function PreferredFps: Integer; override;
  end;

implementation

uses
  System.Math;

function Sampling(const AMode: TSkFilterMode): TSkSamplingOptions; inline;
begin
  Result := TSkSamplingOptions.Create(AMode, TSkMipmapMode.None);
end;

{ TFogLayer }

constructor TFogLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FPaint := TSkPaint.Create;
end;

function TFogLayer.CutsHoleAtCursor: Boolean;
begin
  Result := True;
end;

function TFogLayer.PreferredFps: Integer;
begin
  Result := 10;
end;

procedure TFogLayer.Build;
const
  Low = 8;                 // шум плотности строится в 8 раз грубее и растягивается один раз
var
  Small, Surface: ISkSurface;
  Paint: ISkPaint;
  W, H: Integer;
begin
  W := Max(1, Round(FWidth));
  H := Max(1, Round(FHeight));
  // Неровная плотность: крупный шум в маленькой поверхности
  Small := TSkSurface.MakeRaster(Max(1, W div Low), Max(1, H div Low));
  Paint := TSkPaint.Create;
  Paint.Shader := TSkShader.MakePerlinNoiseFractalNoise(0.02, 0.035, 3, Random * 100);
  Paint.ColorFilter := TSkColorFilter.MakeMatrix(TSkColorMatrix.Create(
    0, 0, 0, 0, 0.93,
    0, 0, 0, 0, 0.95,
    0, 0, 0, 0, 0.97,
    1.3, 0, 0, 0, -0.15));
  Small.Canvas.DrawPaint(Paint);
  // Внизу гуще: градиент поверх шума
  Paint := TSkPaint.Create;
  Paint.Shader := TSkShader.MakeGradientLinear(PointF(0, 0), PointF(0, H div Low),
    [$30EEF1F4, $00EEF1F4, $70EEF1F4], [0, 0.4, 1]);
  Small.Canvas.DrawPaint(Paint);
  // Полное разрешение — один раз; в кадре копия 1:1
  Surface := TSkSurface.MakeRaster(W, H);
  Surface.Canvas.DrawImageRect(Small.MakeImageSnapshot, TRectF.Create(0, 0, W, H),
    Sampling(TSkFilterMode.Linear));
  FImage := Surface.MakeImageSnapshot;
end;

procedure TFogLayer.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
  FHeight := AHeight;
  FImage := nil;           // строится при первом показе
end;

procedure TFogLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
begin
  if (FImage = nil) and (FWidth > 0) then
    Build;
end;

procedure TFogLayer.DoDraw(const ACanvas: ISkCanvas);
begin
  if FImage = nil then
    Exit;
  FPaint.Alpha := Round(230 * Intensity);
  ACanvas.DrawImage(FImage, 0, 0, Sampling(TSkFilterMode.Nearest), FPaint);
end;

{ TCloudsLayer }

constructor TCloudsLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FPaint := TSkPaint.Create;
  BuildSprites;
end;

procedure TCloudsLayer.BuildSprites;
var
  Surface: ISkSurface;
  Paint: ISkPaint;
  W, H: Integer;
  R: Single;
begin
  // Облако — пучок размытых кругов: плоское снизу, кучевое сверху
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.ImageFilter := TSkImageFilter.MakeBlur(10, 10);
  for var S := 0 to SpriteCount - 1 do
  begin
    W := 300 + S * 60;
    H := 150;
    Surface := TSkSurface.MakeRaster(W, H);
    Surface.Canvas.Clear(TAlphaColors.Null);
    for var I := 0 to 7 + S do
    begin
      R := 25 + Random * 35;
      if Random < 0.5 then
        Paint.Color := $F0FFFFFF
      else
        Paint.Color := $E8E6EBF0;
      Surface.Canvas.DrawCircle(PointF(40 + R + Random * (W - 80 - 2 * R),
        H - 30 - R * (0.4 + Random * 0.9)), R, Paint);
    end;
    FSprites[S] := Surface.MakeImageSnapshot;
  end;
end;

procedure TCloudsLayer.Place(var ACloud: TCloud; const AAnywhere: Boolean);
begin
  ACloud.Sprite := Random(SpriteCount);
  ACloud.Y := -70 + Random * 60;
  ACloud.Speed := 6 + Random * 10;
  ACloud.Alpha := 150 + Random(90);
  if AAnywhere then
    ACloud.X := Random * FWidth - 200
  else
    ACloud.X := -FSprites[ACloud.Sprite].Width;
end;

function TCloudsLayer.PreferredFps: Integer;
begin
  Result := 15;
end;

procedure TCloudsLayer.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
  for var I := 0 to CloudCount - 1 do
    Place(FClouds[I], True);
end;

procedure TCloudsLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
var
  W: Integer;
begin
  if APaused then
    Exit;
  for var I := 0 to CloudCount - 1 do
  begin
    // Облака плывут по ветру, но всегда хоть немного движутся
    FClouds[I].X := FClouds[I].X + (FClouds[I].Speed + Abs(Scene.Wind) * 0.3) * Sign(Scene.Wind + 0.01) * ADeltaTime;
    W := FSprites[FClouds[I].Sprite].Width;
    if FClouds[I].X > FWidth + 10 then
    begin
      Place(FClouds[I], False);
      FClouds[I].X := -W;
    end
    else if FClouds[I].X < -W - 10 then
    begin
      Place(FClouds[I], False);
      FClouds[I].X := FWidth;
    end;
  end;
end;

procedure TCloudsLayer.DoDraw(const ACanvas: ISkCanvas);
begin
  for var I := 0 to Round(CloudCount * Intensity) - 1 do
  begin
    FPaint.Alpha := Round(FClouds[I].Alpha * Min(1, Intensity * 1.5));
    // Целые координаты и копия 1:1: без фильтрации
    ACanvas.DrawImage(FSprites[FClouds[I].Sprite], Round(FClouds[I].X), Round(FClouds[I].Y),
      Sampling(TSkFilterMode.Nearest), FPaint);
  end;
end;

{ TFrostLayer }

constructor TFrostLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FPaint := TSkPaint.Create;
  BuildSprite;
end;

procedure TFrostLayer.BuildSprite;
var
  Surface: ISkSurface;
  Paint: ISkPaint;

  // Ледяная ветвь: прямой отрезок, от него под ~60° отходят меньшие
  procedure Branch(const AX, AY, AAngle, ALength: Single; const ALevel: Integer);
  var
    EX, EY: Single;
  begin
    if (ALevel > 4) or (ALength < 6) then
      Exit;
    EX := AX + Cos(AAngle) * ALength;
    EY := AY + Sin(AAngle) * ALength;
    Paint.StrokeWidth := Max(0.6, 2.2 - ALevel * 0.45);
    Surface.Canvas.DrawLine(PointF(AX, AY), PointF(EX, EY), Paint);
    for var I := 1 to 3 do
    begin
      Branch(AX + Cos(AAngle) * ALength * I / 4, AY + Sin(AAngle) * ALength * I / 4,
        AAngle + Pi / 3 * (1 - 2 * (I mod 2)) + (Random - 0.5) * 0.3,
        ALength * (0.3 + Random * 0.2), ALevel + 1);
    end;
  end;

begin
  // Спрайт для левого верхнего угла; остальные углы — зеркала
  Surface := TSkSurface.MakeRaster(SpriteSize, SpriteSize);
  Surface.Canvas.Clear(TAlphaColors.Null);
  Paint := TSkPaint.Create;
  Paint.Shader := TSkShader.MakeGradientRadial(PointF(0, 0), SpriteSize,
    [$C0F4FAFF, $50E8F4FF, $00E8F4FF], [0, 0.45, 1]);
  Surface.Canvas.DrawPaint(Paint);
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Style := TSkPaintStyle.Stroke;
  Paint.StrokeCap := TSkStrokeCap.Round;
  Paint.Color := $E0FFFFFF;
  for var I := 0 to 6 do
    Branch(0, 0, Pi / 2 * (I + 0.5) / 7 + (Random - 0.5) * 0.1, SpriteSize * (0.45 + Random * 0.4), 0);
  FSprite := Surface.MakeImageSnapshot;
end;

function TFrostLayer.Active: Boolean;
begin
  Result := inherited or (FGrowth > 0.005);
end;

function TFrostLayer.CutsHoleAtCursor: Boolean;
begin
  Result := True;
end;

function TFrostLayer.PreferredFps: Integer;
begin
  Result := 10;
end;

procedure TFrostLayer.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
  FHeight := AHeight;
end;

procedure TFrostLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
begin
  // Иней нарастает медленно и тает чуть быстрее
  if FGrowth < Intensity then
    FGrowth := Min(Intensity, FGrowth + ADeltaTime / GrowTime)
  else
    FGrowth := Max(Intensity, FGrowth - ADeltaTime / (GrowTime / 2));
end;

procedure TFrostLayer.DoDraw(const ACanvas: ISkCanvas);
var
  S: Single;

  procedure Corner(const AX, AY, ASX, ASY: Single);
  begin
    ACanvas.Save;
    ACanvas.Translate(AX, AY);
    ACanvas.Scale(ASX * S, ASY * S);
    ACanvas.DrawImage(FSprite, 0, 0, Sampling(TSkFilterMode.Linear), FPaint);
    ACanvas.Restore;
  end;

begin
  // Рост — масштаб от угла, прозрачность догоняет
  S := 0.25 + 0.75 * FGrowth;
  FPaint.Alpha := Round(255 * Min(1, FGrowth * 1.6));
  Corner(0, 0, 1, 1);
  Corner(FWidth, 0, -1, 1);
  Corner(0, FHeight, 1, -1);
  Corner(FWidth, FHeight, -1, -1);
end;

{ TAuroraLayer }

constructor TAuroraLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  // Вертикальные занавеси: шум частый по X, редкий по Y
  FNoisePaint := TSkPaint.Create;
  FNoisePaint.Shader := TSkShader.MakePerlinNoiseFractalNoise(0.05, 0.004, 2, Random * 100);
  // Цвет: зелёный, где шум в G выше, с сиреневым отливом от B
  FNoisePaint.ColorFilter := TSkColorFilter.MakeMatrix(TSkColorMatrix.Create(
    0, 0, 1.3, 0, -0.5,
    0, 2.2, 0, 0, -0.35,
    0, 0, 1.6, 0, -0.45,
    4.5, 0, 0, 0, -1.7));
  FFadePaint := TSkPaint.Create;
  FFadePaint.Blender := TSkBlender.MakeMode(TSkBlendMode.DestIn);
  FDrawPaint := TSkPaint.Create;
end;

function TAuroraLayer.PreferredFps: Integer;
begin
  Result := RenderRate;
end;

procedure TAuroraLayer.DoViewport(const AWidth, AHeight: Single);
var
  W, H: Integer;
begin
  FWidth := AWidth;
  FHeight := AHeight;
  FBand := TRectF.Create(0, 0, AWidth, AHeight * BandShare);
  W := Max(1, Ceil(FBand.Width / Downscale));
  H := Max(1, Ceil(FBand.Height / Downscale));
  FSurface := TSkSurface.MakeRaster(W, H);
  FBig := nil;
  // Занавесь гаснет к верху и к низу полосы
  FFadePaint.Shader := TSkShader.MakeGradientLinear(PointF(0, 0), PointF(0, H),
    [$00000000, $FF000000, $C0000000, $00000000], [0, 0.25, 0.6, 1]);
  FImage := nil;          // строится при первом показе
end;

procedure TAuroraLayer.Render;
begin
  if FSurface = nil then
    Exit;
  FSurface.Canvas.Clear(TAlphaColors.Null);
  FSurface.Canvas.Save;
  FSurface.Canvas.Translate(-FTime * 1.5, Sin(FTime * 0.2) * 1.5);
  FSurface.Canvas.DrawPaint(FNoisePaint);
  FSurface.Canvas.Restore;
  FSurface.Canvas.DrawPaint(FFadePaint);
  // Растяжка на всю полосу — только здесь, RenderRate раз в секунду:
  // растягивать маленький снимок в каждом кадре втрое дороже
  if FBig = nil then
    FBig := TSkSurface.MakeRaster(Max(1, Round(FBand.Width)), Max(1, Round(FBand.Height)));
  FBig.Canvas.Clear(TAlphaColors.Null);
  FBig.Canvas.DrawImageRect(FSurface.MakeImageSnapshot, TRectF.Create(0, 0, Round(FBand.Width), Round(FBand.Height)),
    Sampling(TSkFilterMode.Linear));
  FImage := FBig.MakeImageSnapshot;
end;

procedure TAuroraLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
begin
  if APaused or (Intensity <= 0) then
    Exit;
  FTime := FTime + ADeltaTime;
  FRenderTimer := FRenderTimer - ADeltaTime;
  if FRenderTimer <= 0 then
  begin
    FRenderTimer := 1 / RenderRate;
    Render;
  end;
end;

procedure TAuroraLayer.DoDraw(const ACanvas: ISkCanvas);
begin
  if FImage = nil then
    Exit;
  FDrawPaint.Alpha := Round(200 * Intensity);
  ACanvas.DrawImage(FImage, 0, 0, Sampling(TSkFilterMode.Nearest), FDrawPaint);
end;

end.
