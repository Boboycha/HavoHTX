unit Snowfall.Engine;

{ Движок снегопада на Skia.
  Все снежинки рисуются за один проход на одном ISkCanvas.
  Объекты не создаются и не удаляются во время анимации: пул TSnowflake
  переиспользуется. Спрайты (сама снежинка и её свечение) строятся
  процедурно один раз при старте. }

interface

uses
  System.Types, System.UITypes, System.Generics.Collections, System.Skia,
  Weather.Scene, Weather.Ground;

type
  TSnowflake = class
  public
    X, Y: Single;          // центр, px
    Size: Single;          // диаметр без свечения, px
    Depth: Single;         // 0 = дальняя (мелкая), 1 = ближняя (крупная)
    FallSpeed: Single;     // px/s
    Angle: Single;         // градусы
    Spin: Single;          // градусы/s
    SwayPhase: Single;     // рад
    SwayFreq: Single;      // рад/s
    SwayAmp: Single;       // px/s
    Color: TAlphaColor;    // цвет свечения
    GlowFilter: ISkColorFilter;
    Variant: Integer;      // индекс спрайта
    Alive: Boolean;        // false — ждёт в пуле, пока интенсивность не вырастет
    function Margin: Single; inline;
  end;

  /// Слой снега. Интенсивность — доля живых снежинок пула: при спаде лишние
  /// долетают до земли и уходят в пул, при росте возвращаются сверху.
  TSnowfall = class(TWeatherLayer)
  public const
    MinSize = 12;
    MaxSize = 48;
    SpriteSize = 96;       // разрешение спрайта, px
    GlowScale = 1.8;       // во сколько раз спрайт свечения больше снежинки
    CursorPush = 900;      // px/s у самого курсора
  private
    FFlakes: TObjectList<TSnowflake>;
    FAliveCount: Integer;
    FCores: TArray<ISkImage>;
    FGlows: TArray<ISkImage>;
    FPaint: ISkPaint;
    FSampling: TSkSamplingOptions;
    FWidth, FHeight: Single;
    procedure BuildSprites(const ACount: Integer);
    class function RandomGlowColor: TAlphaColor; static;
    procedure Respawn(const AFlake: TSnowflake);
    function WantedCount: Integer; inline;
    procedure Retire(const AFlake: TSnowflake);
    procedure ReviveOne;
    procedure Update(const ADeltaTime: Single; const AFalling, ASpinning: Boolean);
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    /// Контур снежинки с центром в (0,0). Форма зависит от Random:
    /// задайте RandSeed, чтобы получить одну и ту же снежинку (см. Tools\IconGen).
    class function MakeFlakePath(const ARadius: Single): ISkPath; static;
    constructor Create(const AFlakeCount, AVariantCount: Integer);
    destructor Destroy; override;
    /// Добавить снежинку в пул: появляется над верхним краем.
    procedure AddFlake;
    /// Снег кончился, но в воздухе ещё есть снежинки
    function Active: Boolean; override;
  end;

implementation

uses
  System.Math, System.UIConsts;

{ TSnowflake }

function TSnowflake.Margin: Single;
begin
  // Половина спрайта свечения: снежинка целиком за краем, когда центр дальше этого
  Result := Size * TSnowfall.GlowScale / 2;
end;

{ TSnowfall }

constructor TSnowfall.Create(const AFlakeCount, AVariantCount: Integer);
begin
  inherited Create;
  FFlakes := TObjectList<TSnowflake>.Create(True);
  FPaint := TSkPaint.Create;
  FPaint.AntiAlias := True;
  FSampling := TSkSamplingOptions.Medium; // линейная + mipmap: чисто при уменьшении
  BuildSprites(AVariantCount);
  for var I := 1 to AFlakeCount do
    AddFlake;
end;

destructor TSnowfall.Destroy;
begin
  FFlakes.Free;
  inherited;
end;

procedure TSnowfall.AddFlake;
var
  Flake: TSnowflake;
begin
  Flake := TSnowflake.Create;
  FFlakes.Add(Flake);
  Respawn(Flake);
  Flake.Alive := True;
  Inc(FAliveCount);
end;

function TSnowfall.Active: Boolean;
begin
  Result := inherited or (FAliveCount > 0);
end;

function TSnowfall.WantedCount: Integer;
begin
  Result := Round(Intensity * FFlakes.Count);
end;

procedure TSnowfall.Retire(const AFlake: TSnowflake);
begin
  AFlake.Alive := False;
  Dec(FAliveCount);
end;

procedure TSnowfall.ReviveOne;
begin
  for var Flake in FFlakes do
    if not Flake.Alive then
    begin
      Respawn(Flake);
      Flake.Alive := True;
      Inc(FAliveCount);
      Exit;
    end;
end;

procedure TSnowfall.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
begin
  // Задумано так: в обычном режиме снег падает, на паузе снежинки вращаются на месте
  Update(ADeltaTime, not APaused, APaused);
end;

procedure TSnowfall.DoViewport(const AWidth, AHeight: Single);
var
  FirstTime: Boolean;
begin
  FirstTime := (FWidth <= 0) and (AWidth > 0);
  FWidth := AWidth;
  FHeight := AHeight;
  if not FirstTime then
    Exit;
  // Стартовая раскладка: по всей высоте, а не одной линией сверху;
  // живых — сколько велит интенсивность, остальные сразу в пул
  FAliveCount := 0;
  for var Flake in FFlakes do
  begin
    Flake.X := Random * FWidth;
    Flake.Y := Random * (FHeight + 2 * Flake.Margin) - Flake.Margin;
    Flake.Alive := FAliveCount < WantedCount;
    if Flake.Alive then
      Inc(FAliveCount);
  end;
end;

procedure TSnowfall.Respawn(const AFlake: TSnowflake);
begin
  AFlake.Size := MinSize + Random * (MaxSize - MinSize);
  AFlake.Depth := (AFlake.Size - MinSize) / (MaxSize - MinSize);
  // Ближние (крупные) падают быстрее: эффект параллакса
  AFlake.FallSpeed := (40 + 120 * AFlake.Depth) * (0.85 + Random * 0.3);
  AFlake.Spin := (20 + Random * 100) * IfThen(Random(2) = 0, 1, -1);
  AFlake.Angle := Random * 360;
  AFlake.SwayPhase := Random * 2 * Pi;
  AFlake.SwayFreq := 0.5 + Random * 1.5;
  AFlake.SwayAmp := 10 + Random * 25;
  AFlake.Color := RandomGlowColor;
  AFlake.GlowFilter := TSkColorFilter.MakeBlend(AFlake.Color, TSkBlendMode.SrcIn);
  AFlake.Variant := Random(Length(FCores));
  // Появляется целиком за верхним краем и плавно въезжает в кадр
  AFlake.X := Random * FWidth;
  AFlake.Y := -AFlake.Margin;
end;

class function TSnowfall.RandomGlowColor: TAlphaColor;
begin
  // HSL с высокой светлотой: тёмных «грязных» оттенков не бывает
  if Random < 0.1 then
    Result := HSLtoRGB((40 + Random * 15) / 360, 0.9, 0.6)                    // изредка золото
  else
    Result := HSLtoRGB((160 + Random * 100) / 360, 0.6 + Random * 0.4, 0.6 + Random * 0.2); // холодная гамма
end;

procedure TSnowfall.Update(const ADeltaTime: Single; const AFalling, ASpinning: Boolean);
var
  KeepY, Surface, Wind: Single;
  Cover: TGroundCover;
  Cur: TPointF;
  CurR, DX, DY, Dist2, Push: Single;
begin
  if FWidth <= 0 then
    Exit;
  if AFalling then
  begin
    // По одной за кадр: снегопад густеет постепенно
    if FAliveCount < WantedCount then
      ReviveOne;
  end;
  Wind := Scene.Wind;
  Cover := Scene.Cover;
  Cur := Scene.Cursor;
  CurR := Scene.CursorRadius;

  for var Flake in FFlakes do
  begin
    if not Flake.Alive then
      Continue;
    if ASpinning then
      Flake.Angle := FMod(Flake.Angle + Flake.Spin * ADeltaTime, 360);

    if not AFalling then
      Continue;

    Flake.SwayPhase := Flake.SwayPhase + Flake.SwayFreq * ADeltaTime;
    Flake.X := Flake.X + (Wind * (0.4 + 0.6 * Flake.Depth) + Sin(Flake.SwayPhase) * Flake.SwayAmp) * ADeltaTime;
    Flake.Y := Flake.Y + Flake.FallSpeed * ADeltaTime;

    // Курсор расталкивает: сильнее у центра, на краю круга ноль.
    // Падающие сверху копятся на «зонтике» — там толчок равен падению
    if CurR > 0 then
    begin
      DX := Flake.X - Cur.X;
      DY := Flake.Y - Cur.Y;
      Dist2 := DX * DX + DY * DY;
      if (Dist2 < CurR * CurR) and (Dist2 > 0.01) then
      begin
        Push := CursorPush * (1 - Sqrt(Dist2) / CurR) * ADeltaTime / Sqrt(Dist2);
        Flake.X := Flake.X + DX * Push;
        Flake.Y := Flake.Y + DY * Push;
      end;
    end;

    Surface := Cover.SurfaceAt(Flake.X);
    if not IsNan(Surface) and (Flake.Y + Flake.Size * 0.3 >= Surface) then
    begin                                  // легла на сугроб: добавляет снега, новая сверху
      Cover.Deposit(Flake.X, Flake.Size);
      Respawn(Flake);
      if FAliveCount > WantedCount then    // снег стихает: в пул
        Retire(Flake);
    end
    else if Flake.Y - Flake.Margin > FHeight then
    begin                                  // упала: новая сверху или в пул
      Respawn(Flake);
      if FAliveCount > WantedCount then
        Retire(Flake);
    end
    else if Flake.X < -Flake.Margin then
    begin                                  // ушла влево: появляется справа на той же высоте
      KeepY := Flake.Y;
      Respawn(Flake);
      Flake.Y := KeepY;
      Flake.X := FWidth + Flake.Margin;
    end
    else if Flake.X > FWidth + Flake.Margin then
    begin                                  // ушла вправо: появляется слева на той же высоте
      KeepY := Flake.Y;
      Respawn(Flake);
      Flake.Y := KeepY;
      Flake.X := -Flake.Margin;
    end;
  end;
end;

procedure TSnowfall.DoDraw(const ACanvas: ISkCanvas);
var
  G, H: Single;
begin
  for var Flake in FFlakes do
  begin
    if not Flake.Alive then
      Continue;
    ACanvas.Save;
    try
      ACanvas.Translate(Flake.X, Flake.Y);
      ACanvas.Rotate(Flake.Angle);
      // Свечение: белый размытый спрайт, перекрашенный в цвет снежинки
      G := Flake.Size * GlowScale / 2;
      FPaint.ColorFilter := Flake.GlowFilter;
      FPaint.Alpha := 230;
      ACanvas.DrawImageRect(FGlows[Flake.Variant], TRectF.Create(-G, -G, G, G), FSampling, FPaint);
      // Сама снежинка: белая
      H := Flake.Size / 2;
      FPaint.ColorFilter := nil;
      FPaint.Alpha := 255;
      ACanvas.DrawImageRect(FCores[Flake.Variant], TRectF.Create(-H, -H, H, H), FSampling, FPaint);
    finally
      ACanvas.Restore;
    end;
  end;
end;

class function TSnowfall.MakeFlakePath(const ARadius: Single): ISkPath;
type
  TTwig = record
    T, Len, Angle: Single;
  end;
var
  Builder: ISkPathBuilder;
  Twigs: TArray<TTwig>;
  RingR, ForkLen: Single;
  HasRing, HasFork: Boolean;

  procedure Segment(const ARot: Single; const AX1, AY1, AX2, AY2: Single);
  var
    S, C: Single;
  begin
    SinCos(ARot, S, C);
    Builder.MoveTo(AX1 * C - AY1 * S, AX1 * S + AY1 * C);
    Builder.LineTo(AX2 * C - AY2 * S, AX2 * S + AY2 * C);
  end;

begin
  // Один «луч» со случайными отростками, затем 6 поворотов на 60°
  SetLength(Twigs, 2 + Random(3));
  for var J := 0 to High(Twigs) do
  begin
    Twigs[J].T := 0.25 + (J + Random * 0.6) / Length(Twigs) * 0.6;
    Twigs[J].Len := ARadius * (1 - Twigs[J].T) * (0.45 + Random * 0.4);
    Twigs[J].Angle := DegToRad(50 + Random * 20);
  end;
  HasRing := Random < 0.5;
  RingR := ARadius * (0.12 + Random * 0.12);
  HasFork := Random < 0.4;
  ForkLen := ARadius * (0.12 + Random * 0.08);

  Builder := TSkPathBuilder.Create;
  for var Arm := 0 to 5 do
  begin
    var Rot: Single := Arm * Pi / 3;
    // Луч направлен вверх (отрицательный Y)
    Segment(Rot, 0, 0, 0, -ARadius);
    for var Twig in Twigs do
    begin
      var BaseY: Single := -Twig.T * ARadius;
      var DX: Single := Twig.Len * Sin(Twig.Angle);
      var DY: Single := -Twig.Len * Cos(Twig.Angle);
      Segment(Rot, 0, BaseY, DX, BaseY + DY);
      Segment(Rot, 0, BaseY, -DX, BaseY + DY);
    end;
    if HasFork then
    begin
      Segment(Rot, 0, -ARadius, ForkLen * 0.5, -ARadius - ForkLen * 0.6);
      Segment(Rot, 0, -ARadius, -ForkLen * 0.5, -ARadius - ForkLen * 0.6);
    end;
    if HasRing then
      // Сторона шестиугольника в центре: от этого луча к следующему
      Segment(Rot, 0, -RingR, RingR * Sin(Pi / 3), -RingR * Cos(Pi / 3));
  end;
  Result := Builder.Detach;
end;

procedure TSnowfall.BuildSprites(const ACount: Integer);
var
  Path: ISkPath;
  Surface: ISkSurface;
  Paint: ISkPaint;
  GlowSize: Integer;
  StrokeWidth: Single;
begin
  SetLength(FCores, ACount);
  SetLength(FGlows, ACount);
  GlowSize := Round(SpriteSize * GlowScale);

  Paint := TSkPaint.Create(TSkPaintStyle.Stroke);
  Paint.AntiAlias := True;
  Paint.Color := TAlphaColors.White;
  Paint.StrokeCap := TSkStrokeCap.Round;
  Paint.StrokeJoin := TSkStrokeJoin.Round;

  for var I := 0 to ACount - 1 do
  begin
    // Радиус 0.36 от спрайта: остаётся место под толщину линии и «вилку» на концах
    Path := MakeFlakePath(SpriteSize * 0.36);
    StrokeWidth := SpriteSize * (0.035 + Random * 0.025);

    // Снежинка
    Surface := TSkSurface.MakeRaster(SpriteSize, SpriteSize);
    Surface.Canvas.Clear(TAlphaColors.Null);
    Surface.Canvas.Translate(SpriteSize / 2, SpriteSize / 2);
    Paint.StrokeWidth := StrokeWidth;
    Paint.ImageFilter := nil;
    Surface.Canvas.DrawPath(Path, Paint);
    FCores[I] := Surface.MakeImageSnapshot;

    // Свечение: та же форма, толще и размыта; один раз, а не каждый кадр
    Surface := TSkSurface.MakeRaster(GlowSize, GlowSize);
    Surface.Canvas.Clear(TAlphaColors.Null);
    Surface.Canvas.Translate(GlowSize / 2, GlowSize / 2);
    Paint.StrokeWidth := StrokeWidth * 2.5;
    Paint.ImageFilter := TSkImageFilter.MakeBlur(SpriteSize * 0.07, SpriteSize * 0.07);
    Surface.Canvas.DrawPath(Path, Paint);
    Surface.Canvas.DrawPath(Path, Paint); // второй проход: свечение плотнее
    FGlows[I] := Surface.MakeImageSnapshot;
  end;
end;

end.
