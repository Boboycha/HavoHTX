unit Weather.Heat;

// Жара и пыль: марево над панелью задач, пыльная мгла, солнце в углу,
// тёплая виньетка, «пот» на панели задач.
// Окно прозрачное и рисуется процессором, поэтому всё сплошное строится
// в пониженном разрешении один раз (виньетка, мгла, спрайты солнца),
// а единственное живое поле — шум марева — считается в маленькой
// поверхности не чаще 15 раз в секунду и растягивается на полосу.

interface

uses
  System.Types, System.UITypes, System.Skia, Weather.Scene;

type
  /// Марево: дрожащие тёплые струи над панелью задач
  THeatHaze = class(TWeatherLayer)
  private const
    StripHeight = 90;      // px над землёй
    Downscale = 6;         // во сколько раз шум грубее экрана
    RenderRate = 15;       // перерисовок шума в секунду
  private
    FWidth, FHeight: Single;
    FGround: TRectF;
    FStrip: TRectF;
    FSurface: ISkSurface;
    FImage: ISkImage;
    FNoisePaint: ISkPaint;
    FFadePaint: ISkPaint;
    FDrawPaint: ISkPaint;
    FTime, FRenderTimer: Single;
    procedure Layout;
    procedure Render;
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoGround(const AGround: TRectF); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function PreferredFps: Integer; override;
  end;

  /// Пыльная мгла: желтоватая дымка (гуще внизу) и пылинки по ветру
  TDustHaze = class(TWeatherLayer)
  private type
    TMote = record
      X, Y, Radius, Depth, Phase, Freq: Single;
    end;
  private const
    MoteCount = 140;
  private
    FWidth, FHeight: Single;
    FMotes: array[0..MoteCount - 1] of TMote;
    FTint: ISkImage;
    FTintPaint: ISkPaint;
    FMotePaint: ISkPaint;
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function PreferredFps: Integer; override;
    function CutsHoleAtCursor: Boolean; override;
  end;

  /// Солнце в правом верхнем углу: свечение и медленно вращающиеся лучи
  TSunLayer = class(TWeatherLayer)
  private const
    GlowSize = 320;
    RaysSize = 640;
    Margin = 110;          // px от угла до центра
    RaysSpeed = 2.5;       // градусов в секунду
  private
    FWidth: Single;
    FGlow, FRays: ISkImage;
    FPaint: ISkPaint;
    FAngle: Single;
    procedure BuildSprites;
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function PreferredFps: Integer; override;
  end;

  /// Тёплая виньетка по краям экрана
  TVignette = class(TWeatherLayer)
  private
    FInner: TRectF;
    FWidth, FHeight: Single;
    FImage: ISkImage;
    FPaint: ISkPaint;
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function PreferredFps: Integer; override;
  end;

  /// «Пот» на панели задач: капли выступают, затем испаряются паром
  TSweatLayer = class(TWeatherLayer)
  private type
    TDrop = record
      X, Radius, MaxRadius: Single;
      SteamY, SteamAlpha: Single;
      Evaporating, Alive: Boolean;
    end;
  private const
    MaxDrops = 32;
    SpawnRate = 3;         // капель в секунду при полной силе
  private
    FDrops: array[0..MaxDrops - 1] of TDrop;
    FAliveCount: Integer;
    FSpawn: Single;
    FDropPaint, FShinePaint, FSteamPaint: ISkPaint;
    procedure Spawn;
  protected
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    function Active: Boolean; override;
    function PreferredFps: Integer; override;
  end;

implementation

uses
  System.Math;

function LinearSampling: TSkSamplingOptions; inline;
begin
  Result := TSkSamplingOptions.Create(TSkFilterMode.Linear, TSkMipmapMode.None);
end;

function NearestSampling: TSkSamplingOptions; inline;
begin
  Result := TSkSamplingOptions.Create(TSkFilterMode.Nearest, TSkMipmapMode.None);
end;

{ THeatHaze }

constructor THeatHaze.Create(const AIntensity: Single);
var
  H: Single;
begin
  inherited Create(AIntensity);
  // Шум: светлые струи там, где он выше среднего; цвет — тёплый белый
  FNoisePaint := TSkPaint.Create;
  FNoisePaint.Shader := TSkShader.MakePerlinNoiseFractalNoise(0.13, 0.4, 2, Random * 100);
  FNoisePaint.ColorFilter := TSkColorFilter.MakeMatrix(TSkColorMatrix.Create(
    0, 0, 0, 0, 1,
    0, 0, 0, 0, 0.93,
    0, 0, 0, 0, 0.82,
    2.2, 0, 0, 0, -0.95));
  // Сверху марево сходит на нет
  H := Ceil(StripHeight / Downscale);
  FFadePaint := TSkPaint.Create;
  FFadePaint.Blender := TSkBlender.MakeMode(TSkBlendMode.DestIn);
  FFadePaint.Shader := TSkShader.MakeGradientLinear(PointF(0, 0), PointF(0, H),
    [$00000000, $FF000000], [0, 1]);
  FDrawPaint := TSkPaint.Create;
end;

function THeatHaze.PreferredFps: Integer;
begin
  Result := RenderRate;
end;

procedure THeatHaze.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
  FHeight := AHeight;
  Layout;
end;

procedure THeatHaze.DoGround(const AGround: TRectF);
begin
  FGround := AGround;
  Layout;
end;

procedure THeatHaze.Layout;
var
  W, H: Integer;
begin
  if FWidth <= 0 then
    Exit;
  if FGround.IsEmpty then
    FStrip := TRectF.Create(0, FHeight - StripHeight, FWidth, FHeight)
  else
    FStrip := TRectF.Create(FGround.Left, FGround.Top - StripHeight, FGround.Right, FGround.Top);
  W := Ceil(FStrip.Width / Downscale);
  H := Ceil(StripHeight / Downscale);
  if (FSurface = nil) or (FImage = nil) or (FImage.Width <> W) then
  begin
    FSurface := TSkSurface.MakeRaster(W, H);
    Render;
  end;
end;

procedure THeatHaze.Render;
begin
  if FSurface = nil then
    Exit;
  FSurface.Canvas.Clear(TAlphaColors.Null);
  FSurface.Canvas.Save;
  // Струи поднимаются и чуть качаются
  FSurface.Canvas.Translate(Sin(FTime * 0.6) * 2, FTime * 5);
  FSurface.Canvas.DrawPaint(FNoisePaint);
  FSurface.Canvas.Restore;
  FSurface.Canvas.DrawPaint(FFadePaint);
  // Сознательное исключение из «ничего не создавать в кадре»: снимок
  // крошечной поверхности (~300×15 px) не чаще RenderRate раз в секунду
  FImage := FSurface.MakeImageSnapshot;
end;

procedure THeatHaze.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
begin
  if APaused then
    Exit;
  FTime := FTime + ADeltaTime;
  FRenderTimer := FRenderTimer - ADeltaTime;
  if FRenderTimer <= 0 then
  begin
    FRenderTimer := 1 / RenderRate;
    Render;
  end;
end;

procedure THeatHaze.DoDraw(const ACanvas: ISkCanvas);
begin
  if FImage = nil then
    Exit;
  FDrawPaint.Alpha := Round(255 * 0.5 * Intensity);
  ACanvas.DrawImageRect(FImage, FStrip, LinearSampling, FDrawPaint);
end;

{ TDustHaze }

constructor TDustHaze.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FTintPaint := TSkPaint.Create;
  FMotePaint := TSkPaint.Create;
  FMotePaint.AntiAlias := True;
  FMotePaint.Color := $FFC4A068;
end;

function TDustHaze.CutsHoleAtCursor: Boolean;
begin
  Result := True;
end;

function TDustHaze.PreferredFps: Integer;
begin
  Result := 20;
end;

procedure TDustHaze.DoViewport(const AWidth, AHeight: Single);
var
  Surface: ISkSurface;
  Paint: ISkPaint;
begin
  FWidth := AWidth;
  FHeight := AHeight;
  // Дымка в полном разрешении, один раз: в кадре — копия 1:1 без фильтрации
  Surface := TSkSurface.MakeRaster(Max(1, Round(AWidth)), Max(1, Round(AHeight)));
  Paint := TSkPaint.Create;
  Paint.Shader := TSkShader.MakeGradientLinear(PointF(0, 0), PointF(0, AHeight),
    [$00D8B070, $38C8A060, $78B08040], [0, 0.5, 1]);
  Surface.Canvas.DrawPaint(Paint);
  FTint := Surface.MakeImageSnapshot;
  for var I := 0 to MoteCount - 1 do
  begin
    FMotes[I].X := Random * FWidth;
    FMotes[I].Y := Random * FHeight;
    FMotes[I].Depth := Random;
    FMotes[I].Radius := 0.8 + FMotes[I].Depth * 2.2;
    FMotes[I].Phase := Random * 2 * Pi;
    FMotes[I].Freq := 0.3 + Random * 0.8;
  end;
end;

procedure TDustHaze.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
var
  Wind: Single;
begin
  if APaused or (FWidth <= 0) then
    Exit;
  Wind := Scene.Wind;
  for var I := 0 to MoteCount - 1 do
  begin
    FMotes[I].Phase := FMotes[I].Phase + FMotes[I].Freq * ADeltaTime;
    // Пыль несёт ветром быстрее снега, ближние — быстрее дальних
    FMotes[I].X := FMotes[I].X + (Wind * (0.6 + FMotes[I].Depth) + 15
      + Sin(FMotes[I].Phase) * 10) * ADeltaTime;
    FMotes[I].Y := FMotes[I].Y + (Cos(FMotes[I].Phase * 0.7) * 8 + 3) * ADeltaTime;
    if FMotes[I].X > FWidth + 4 then
      FMotes[I].X := -4
    else if FMotes[I].X < -4 then
      FMotes[I].X := FWidth + 4;
    if FMotes[I].Y > FHeight + 4 then
      FMotes[I].Y := -4;
  end;
end;

procedure TDustHaze.DoDraw(const ACanvas: ISkCanvas);
var
  Count: Integer;
begin
  if FTint = nil then
    Exit;
  FTintPaint.Alpha := Round(255 * Intensity);
  ACanvas.DrawImage(FTint, 0, 0, NearestSampling, FTintPaint);
  Count := Round(MoteCount * Intensity);
  for var I := 0 to Count - 1 do
  begin
    FMotePaint.Alpha := Round(90 + 120 * FMotes[I].Depth);
    ACanvas.DrawCircle(PointF(FMotes[I].X, FMotes[I].Y), FMotes[I].Radius, FMotePaint);
  end;
end;

{ TSunLayer }

constructor TSunLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FPaint := TSkPaint.Create;
  BuildSprites;
end;

procedure TSunLayer.BuildSprites;
const
  RayCount = 14;
var
  Surface: ISkSurface;
  Paint: ISkPaint;
  Builder: ISkPathBuilder;
  C, A, W: Single;
begin
  // Свечение: белое ядро, жёлто-оранжевый ореол
  Surface := TSkSurface.MakeRaster(GlowSize, GlowSize);
  Surface.Canvas.Clear(TAlphaColors.Null);
  Paint := TSkPaint.Create;
  C := GlowSize / 2;
  Paint.Shader := TSkShader.MakeGradientRadial(PointF(C, C), C,
    [$FFFFFFF4, $F0FFF0B0, $80FFC860, $30FFA040, $00FF9030], [0, 0.18, 0.35, 0.6, 1]);
  Surface.Canvas.DrawPaint(Paint);
  FGlow := Surface.MakeImageSnapshot;

  // Лучи: узкие клинья, гаснут к краю
  Surface := TSkSurface.MakeRaster(RaysSize, RaysSize);
  Surface.Canvas.Clear(TAlphaColors.Null);
  C := RaysSize / 2;
  Builder := TSkPathBuilder.Create;
  for var I := 0 to RayCount - 1 do
  begin
    A := I * 2 * Pi / RayCount;
    W := IfThen(Odd(I), 0.035, 0.06); // через один — тоньше
    Builder.MoveTo(C, C);
    Builder.LineTo(C + Cos(A - W) * C, C + Sin(A - W) * C);
    Builder.LineTo(C + Cos(A + W) * C, C + Sin(A + W) * C);
    Builder.Close;
  end;
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Shader := TSkShader.MakeGradientRadial(PointF(C, C), C,
    [$90FFF4C0, $40FFD080, $00FFB050], [0.1, 0.5, 1]);
  Surface.Canvas.DrawPath(Builder.Detach, Paint);
  FRays := Surface.MakeImageSnapshot;
end;

function TSunLayer.PreferredFps: Integer;
begin
  Result := 15;
end;

procedure TSunLayer.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
end;

procedure TSunLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
begin
  if not APaused then
    FAngle := FMod(FAngle + RaysSpeed * ADeltaTime, 360);
end;

procedure TSunLayer.DoDraw(const ACanvas: ISkCanvas);
var
  R: Single;
begin
  FPaint.Alpha := Round(255 * Intensity);
  ACanvas.Save;
  try
    ACanvas.Translate(FWidth - Margin, Margin);
    ACanvas.Rotate(FAngle);
    R := RaysSize / 2;
    ACanvas.DrawImageRect(FRays, TRectF.Create(-R, -R, R, R), LinearSampling, FPaint);
    ACanvas.Rotate(-FAngle);
    R := GlowSize / 2;
    ACanvas.DrawImageRect(FGlow, TRectF.Create(-R, -R, R, R), LinearSampling, FPaint);
  finally
    ACanvas.Restore;
  end;
end;

{ TVignette }

constructor TVignette.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FPaint := TSkPaint.Create;
end;

function TVignette.PreferredFps: Integer;
begin
  Result := 15;
end;

procedure TVignette.DoViewport(const AWidth, AHeight: Single);
const
  Clear = 0.55;            // доля радиуса, где виньетка ещё прозрачна
  Radius = 0.72;           // радиус градиента в долях высоты
var
  Surface: ISkSurface;
  Paint: ISkPaint;
  W, H: Integer;
  HalfW, HalfH: Single;
begin
  FWidth := AWidth;
  FHeight := AHeight;
  // Полное разрешение, строится один раз: в кадре — копия 1:1 без фильтрации.
  // Растягивать маленькую картинку на весь экран каждый кадр втрое дороже
  W := Max(1, Round(AWidth));
  H := Max(1, Round(AHeight));
  Surface := TSkSurface.MakeRaster(W, H);
  Paint := TSkPaint.Create;
  // Эллипс по форме экрана: круглый градиент, растянутый по горизонтали
  Surface.Canvas.Save;
  Surface.Canvas.Translate(W / 2, H / 2);
  Surface.Canvas.Scale(W / H, 1);
  Surface.Canvas.Translate(-W / 2, -H / 2);
  Paint.Shader := TSkShader.MakeGradientRadial(PointF(W / 2, H / 2), H * Radius,
    [$00FF8A30, $00FF8A30, $50FF7020, $A0D04A10], [0, Clear, 0.85, 1]);
  Surface.Canvas.DrawPaint(Paint);
  Surface.Canvas.Restore;
  FImage := Surface.MakeImageSnapshot;
  // Прямоугольник внутри прозрачного эллипса: его не рисуем вовсе
  HalfW := W * Clear * Radius / Sqrt(2) * 0.98;
  HalfH := H * Clear * Radius / Sqrt(2) * 0.98;
  FInner := TRectF.Create(W / 2 - HalfW, H / 2 - HalfH, W / 2 + HalfW, H / 2 + HalfH);
end;

procedure TVignette.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
begin
end;

procedure TVignette.DoDraw(const ACanvas: ISkCanvas);

  procedure Band(const ARect: TRectF);
  begin
    ACanvas.DrawImageRect(FImage, ARect, ARect, NearestSampling, FPaint);
  end;

begin
  if FImage = nil then
    Exit;
  FPaint.Alpha := Round(255 * Intensity);
  Band(TRectF.Create(0, 0, FImage.Width, FInner.Top));
  Band(TRectF.Create(0, FInner.Bottom, FImage.Width, FImage.Height));
  Band(TRectF.Create(0, FInner.Top, FInner.Left, FInner.Bottom));
  Band(TRectF.Create(FInner.Right, FInner.Top, FImage.Width, FInner.Bottom));
end;

{ TSweatLayer }

constructor TSweatLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FDropPaint := TSkPaint.Create;
  FDropPaint.AntiAlias := True;
  FDropPaint.Color := $C8CFEFFF;
  FShinePaint := TSkPaint.Create;
  FShinePaint.AntiAlias := True;
  FShinePaint.Color := $F0FFFFFF;
  FSteamPaint := TSkPaint.Create;
  FSteamPaint.AntiAlias := True;
  FSteamPaint.Color := TAlphaColors.White;
  FSteamPaint.ImageFilter := TSkImageFilter.MakeBlur(2, 2);
end;

function TSweatLayer.Active: Boolean;
begin
  Result := inherited or (FAliveCount > 0);
end;

function TSweatLayer.PreferredFps: Integer;
begin
  Result := 20;
end;

procedure TSweatLayer.Spawn;
var
  Ground: TRectF;
begin
  Ground := Scene.Ground;
  for var I := 0 to MaxDrops - 1 do
    if not FDrops[I].Alive then
    begin
      FDrops[I].X := Ground.Left + 8 + Random * (Ground.Width - 16);
      FDrops[I].Radius := 0;
      FDrops[I].MaxRadius := 2.5 + Random * 3;
      FDrops[I].SteamY := 0;
      FDrops[I].SteamAlpha := 0;
      FDrops[I].Evaporating := False;
      FDrops[I].Alive := True;
      Inc(FAliveCount);
      Exit;
    end;
end;

procedure TSweatLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
begin
  if APaused then
    Exit;
  if not Scene.Ground.IsEmpty then
  begin
    FSpawn := FSpawn + ADeltaTime * SpawnRate * Intensity;
    while FSpawn >= 1 do
    begin
      FSpawn := FSpawn - 1;
      Spawn;
    end;
  end;
  for var I := 0 to MaxDrops - 1 do
    if FDrops[I].Alive then
      if not FDrops[I].Evaporating then
      begin
        // Выступает медленно, потом испаряется облачком пара
        FDrops[I].Radius := FDrops[I].Radius + ADeltaTime * 1.2;
        if FDrops[I].Radius >= FDrops[I].MaxRadius then
        begin
          FDrops[I].Evaporating := True;
          FDrops[I].SteamAlpha := 1;
        end;
      end
      else
      begin
        FDrops[I].Radius := Max(0, FDrops[I].Radius - ADeltaTime * 0.9);
        FDrops[I].SteamY := FDrops[I].SteamY + ADeltaTime * 16;
        FDrops[I].SteamAlpha := Max(0, FDrops[I].SteamAlpha - ADeltaTime * 0.45);
        if (FDrops[I].Radius <= 0) and (FDrops[I].SteamAlpha <= 0) then
        begin
          FDrops[I].Alive := False;
          Dec(FAliveCount);
        end;
      end;
end;

procedure TSweatLayer.DoDraw(const ACanvas: ISkCanvas);
var
  Ground: TRectF;
  Y, R: Single;
begin
  Ground := Scene.Ground;
  if Ground.IsEmpty then
    Exit;
  for var I := 0 to MaxDrops - 1 do
    if FDrops[I].Alive then
    begin
      R := FDrops[I].Radius;
      Y := Ground.Top + 4 + R;
      if R > 0.3 then
      begin
        ACanvas.DrawCircle(PointF(FDrops[I].X, Y), R, FDropPaint);
        ACanvas.DrawCircle(PointF(FDrops[I].X - R * 0.35, Y - R * 0.35), R * 0.3, FShinePaint);
      end;
      if FDrops[I].SteamAlpha > 0 then
      begin
        FSteamPaint.Alpha := Round(110 * FDrops[I].SteamAlpha);
        ACanvas.DrawCircle(PointF(FDrops[I].X + Sin(FDrops[I].SteamY * 0.15) * 3,
          Y - FDrops[I].SteamY), 2 + FDrops[I].SteamY * 0.25, FSteamPaint);
      end;
    end;
end;

end.
