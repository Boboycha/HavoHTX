unit Weather.Rain;

// Осадки: дождь (штрихи одним вызовом за кадр, брызги на земле),
// гроза (молния делением отрезков и короткая вспышка), град (подпрыгивает
// и копится на земле). Мокрый снег — погода из дождя и снега, без своего слоя.
// Все массивы выделены заранее: в кадре ничего не создаётся.

interface

uses
  System.Types, System.UITypes, System.Skia, Weather.Scene;

type
  TRainLayer = class(TWeatherLayer)
  private type
    TDrop = record
      X, Y, Speed, Length, Depth: Single;
    end;
    TSplash = record
      X, Y, VX, VY, Life: Single;
    end;
  private const
    MaxDrops = 320;
    MaxSplashes = 160;
    Gravity = 900;
  private
    FWidth, FHeight: Single;
    FDrops: array[0..MaxDrops - 1] of TDrop;
    FPoints: TArray<TPointF>;      // пары концов штрихов для DrawPoints
    FSplashes: array[0..MaxSplashes - 1] of TSplash;
    FNextSplash: Integer;
    FStreakPaint, FSplashPaint: ISkPaint;
    procedure Respawn(var ADrop: TDrop; const AAnywhere: Boolean);
    procedure Splash(const AX, AY: Single);
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
  end;

  TLightningLayer = class(TWeatherLayer)
  private const
    Depth = 7;                     // делений: 2^7 отрезков в главном стволе
    MainPoints = 1 shl Depth + 1;
    BranchPoints = 1 shl (Depth - 2) + 1;
    BoltLife = 0.45;               // с, сколько виден разряд
    FlashLife = 0.25;              // с, вспышка неба
  private
    FWidth, FHeight: Single;
    FMain: TArray<TPointF>;
    FBranch: TArray<TPointF>;
    FTimer, FAge: Single;
    FStrikes: Integer;
    FGlowPaint, FCorePaint, FFlashPaint: ISkPaint;
    procedure Strike;
    procedure Displace(var APoints: TArray<TPointF>; const ALo, AHi: Integer; const ASpread: Single);
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
    /// Счётчик разрядов: звук грома следит за ним
    property Strikes: Integer read FStrikes;
  end;

  THailLayer = class(TWeatherLayer)
  private type
    TStone = record
      X, Y, VX, VY, Radius: Single;
      Bounces: Integer;
    end;
  private const
    MaxStones = 110;
    Gravity = 1400;
  private
    FWidth, FHeight: Single;
    FStones: array[0..MaxStones - 1] of TStone;
    FPaint, FShinePaint: ISkPaint;
    procedure Respawn(var AStone: TStone; const AAnywhere: Boolean);
  protected
    procedure DoViewport(const AWidth, AHeight: Single); override;
    procedure DoUpdate(const ADeltaTime: Single; const APaused: Boolean); override;
    procedure DoDraw(const ACanvas: ISkCanvas); override;
  public
    constructor Create(const AIntensity: Single = 0);
  end;

implementation

uses
  System.Math;

const
  Offscreen: TPointF = (X: -100; Y: -100);

// Верх земли под точкой: сугроб, если есть, иначе кромка панели; NaN — земли нет
function GroundTopAt(const AScene: TWeatherScene; const AX: Single): Single;
begin
  Result := AScene.Cover.SurfaceAt(AX);
end;

{ TRainLayer }

constructor TRainLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  SetLength(FPoints, MaxDrops * 2);
  FStreakPaint := TSkPaint.Create;
  FStreakPaint.AntiAlias := True;
  FStreakPaint.Style := TSkPaintStyle.Stroke;
  FStreakPaint.StrokeWidth := 1.3;
  FStreakPaint.StrokeCap := TSkStrokeCap.Round;
  FStreakPaint.Color := $A0C4D6EE;
  FSplashPaint := TSkPaint.Create;
  FSplashPaint.AntiAlias := True;
  FSplashPaint.Color := $C0D8E6F8;
end;

procedure TRainLayer.Respawn(var ADrop: TDrop; const AAnywhere: Boolean);
begin
  ADrop.Depth := Random;
  ADrop.Speed := 750 + 500 * ADrop.Depth;
  ADrop.Length := 10 + 18 * ADrop.Depth;
  ADrop.X := Random * (FWidth + 400) - 200;    // запас под косой ветер
  if AAnywhere then
    ADrop.Y := Random * FHeight
  else
    ADrop.Y := -ADrop.Length - Random * 200;
end;

procedure TRainLayer.Splash(const AX, AY: Single);
begin
  for var I := 1 to 2 + Random(2) do
  begin
    FSplashes[FNextSplash].X := AX;
    FSplashes[FNextSplash].Y := AY;
    FSplashes[FNextSplash].VX := (Random - 0.5) * 140;
    FSplashes[FNextSplash].VY := -(80 + Random * 120);
    FSplashes[FNextSplash].Life := 0.35 + Random * 0.2;
    FNextSplash := (FNextSplash + 1) mod MaxSplashes;  // кольцо: старые вытесняются
  end;
end;

procedure TRainLayer.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
  FHeight := AHeight;
  for var I := 0 to MaxDrops - 1 do
    Respawn(FDrops[I], True);
end;

procedure TRainLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
var
  Count: Integer;
  VX, Top: Single;
begin
  if APaused or (FWidth <= 0) then
    Exit;
  Count := Round(MaxDrops * Intensity);
  VX := Scene.Wind * 2.5;           // дождь ветер клонит сильнее, чем снег
  for var I := 0 to MaxDrops - 1 do
  begin
    if I < Count then
    begin
      FDrops[I].X := FDrops[I].X + VX * (0.6 + 0.4 * FDrops[I].Depth) * ADeltaTime;
      FDrops[I].Y := FDrops[I].Y + FDrops[I].Speed * ADeltaTime;
      Top := GroundTopAt(Scene, FDrops[I].X);
      if not IsNan(Top) and (FDrops[I].Y >= Top) then
      begin
        Splash(FDrops[I].X, Top);
        Respawn(FDrops[I], False);
      end
      else if FDrops[I].Y - FDrops[I].Length > FHeight then
        Respawn(FDrops[I], False);
    end;
    // Штрих — по направлению падения; лишние — за экраном
    if I < Count then
    begin
      FPoints[I * 2] := PointF(FDrops[I].X, FDrops[I].Y);
      FPoints[I * 2 + 1] := PointF(FDrops[I].X - VX / FDrops[I].Speed * FDrops[I].Length,
        FDrops[I].Y - FDrops[I].Length);
    end
    else
    begin
      FPoints[I * 2] := Offscreen;
      FPoints[I * 2 + 1] := Offscreen;
    end;
  end;
  for var I := 0 to MaxSplashes - 1 do
    if FSplashes[I].Life > 0 then
    begin
      FSplashes[I].Life := FSplashes[I].Life - ADeltaTime;
      FSplashes[I].VY := FSplashes[I].VY + Gravity * ADeltaTime;
      FSplashes[I].X := FSplashes[I].X + FSplashes[I].VX * ADeltaTime;
      FSplashes[I].Y := FSplashes[I].Y + FSplashes[I].VY * ADeltaTime;
    end;
end;

procedure TRainLayer.DoDraw(const ACanvas: ISkCanvas);
begin
  FStreakPaint.Alpha := Round($A0 * Min(1, Intensity * 3));
  ACanvas.DrawPoints(TSkDrawPointsMode.Lines, FPoints, FStreakPaint);
  for var I := 0 to MaxSplashes - 1 do
    if FSplashes[I].Life > 0 then
      ACanvas.DrawCircle(PointF(FSplashes[I].X, FSplashes[I].Y), 1.2, FSplashPaint);
end;

{ TLightningLayer }

constructor TLightningLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  SetLength(FMain, MainPoints);
  SetLength(FBranch, BranchPoints);
  FAge := BoltLife;                 // начинаем без разряда
  FTimer := 2;
  FGlowPaint := TSkPaint.Create;
  FGlowPaint.AntiAlias := True;
  FGlowPaint.Style := TSkPaintStyle.Stroke;
  FGlowPaint.StrokeWidth := 7;
  FGlowPaint.StrokeJoin := TSkStrokeJoin.Round;
  FGlowPaint.Color := $FFB8C8FF;
  FGlowPaint.MaskFilter := TSkMaskFilter.MakeBlur(TSkBlurStyle.Normal, 4);
  FCorePaint := TSkPaint.Create;
  FCorePaint.AntiAlias := True;
  FCorePaint.Style := TSkPaintStyle.Stroke;
  FCorePaint.StrokeWidth := 1.8;
  FCorePaint.StrokeJoin := TSkStrokeJoin.Round;
  FCorePaint.Color := TAlphaColors.White;
  FFlashPaint := TSkPaint.Create;
  FFlashPaint.Color := $FFE8EEFF;
end;

procedure TLightningLayer.Displace(var APoints: TArray<TPointF>; const ALo, AHi: Integer;
  const ASpread: Single);
var
  Mid: Integer;
begin
  // Середина отрезка сдвигается вбок, разброс убывает вдвое на каждом уровне
  if AHi - ALo < 2 then
    Exit;
  Mid := (ALo + AHi) div 2;
  APoints[Mid].X := (APoints[ALo].X + APoints[AHi].X) / 2 + (Random - 0.5) * ASpread;
  APoints[Mid].Y := (APoints[ALo].Y + APoints[AHi].Y) / 2 + (Random - 0.5) * ASpread * 0.3;
  Displace(APoints, ALo, Mid, ASpread / 2);
  Displace(APoints, Mid, AHi, ASpread / 2);
end;

procedure TLightningLayer.Strike;
var
  Bottom, Spread: Single;
  From: Integer;
begin
  Bottom := FHeight * (0.45 + Random * 0.35);
  FMain[0] := PointF(FWidth * (0.15 + Random * 0.7), -10);
  FMain[High(FMain)] := PointF(FMain[0].X + (Random - 0.5) * FWidth * 0.25, Bottom);
  Spread := Bottom * 0.35;
  Displace(FMain, 0, High(FMain), Spread);
  // Ветка от случайной точки верхней половины ствола
  From := Random(MainPoints div 2);
  FBranch[0] := FMain[From];
  FBranch[High(FBranch)] := PointF(FBranch[0].X + (Random - 0.5) * Spread * 1.5,
    FBranch[0].Y + Bottom * (0.2 + Random * 0.25));
  Displace(FBranch, 0, High(FBranch), Spread * 0.5);
  FAge := 0;
  Inc(FStrikes);
end;

procedure TLightningLayer.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
  FHeight := AHeight;
end;

procedure TLightningLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
begin
  if APaused or (FWidth <= 0) then
    Exit;
  FAge := FAge + ADeltaTime;
  FTimer := FTimer - ADeltaTime * Intensity;
  if (FTimer <= 0) and (Intensity > 0.2) then
  begin
    Strike;
    FTimer := 4 + Random * 9;
  end;
end;

procedure TLightningLayer.DoDraw(const ACanvas: ISkCanvas);
var
  Fade: Single;
begin
  if FAge < FlashLife then
  begin
    // Вспышка — только доли секунды: заливка экрана дорогая
    FFlashPaint.Alpha := Round(70 * (1 - FAge / FlashLife));
    ACanvas.DrawRect(TRectF.Create(0, 0, FWidth, FHeight), FFlashPaint);
  end;
  if FAge >= BoltLife then
    Exit;
  // Мерцание: разряд гаснет неровно
  Fade := (1 - FAge / BoltLife) * IfThen(Frac(FAge * 18) < 0.5, 1, 0.55);
  FGlowPaint.Alpha := Round(200 * Fade);
  FCorePaint.Alpha := Round(255 * Fade);
  ACanvas.DrawPoints(TSkDrawPointsMode.Polygon, FMain, FGlowPaint);
  ACanvas.DrawPoints(TSkDrawPointsMode.Polygon, FBranch, FGlowPaint);
  ACanvas.DrawPoints(TSkDrawPointsMode.Polygon, FMain, FCorePaint);
  FCorePaint.StrokeWidth := 1;
  ACanvas.DrawPoints(TSkDrawPointsMode.Polygon, FBranch, FCorePaint);
  FCorePaint.StrokeWidth := 1.8;
end;

{ THailLayer }

constructor THailLayer.Create(const AIntensity: Single);
begin
  inherited Create(AIntensity);
  FPaint := TSkPaint.Create;
  FPaint.AntiAlias := True;
  FPaint.Color := $E8E4EEF6;
  FShinePaint := TSkPaint.Create;
  FShinePaint.AntiAlias := True;
  FShinePaint.Color := TAlphaColors.White;
end;

procedure THailLayer.Respawn(var AStone: TStone; const AAnywhere: Boolean);
begin
  AStone.Radius := 1.8 + Random * 2.4;
  AStone.X := Random * FWidth;
  AStone.VX := 0;
  AStone.VY := 500 + Random * 300;
  AStone.Bounces := 0;
  if AAnywhere then
    AStone.Y := Random * FHeight
  else
    AStone.Y := -10 - Random * 300;
end;

procedure THailLayer.DoViewport(const AWidth, AHeight: Single);
begin
  FWidth := AWidth;
  FHeight := AHeight;
  for var I := 0 to MaxStones - 1 do
    Respawn(FStones[I], True);
end;

procedure THailLayer.DoUpdate(const ADeltaTime: Single; const APaused: Boolean);
var
  Count: Integer;
  Top: Single;
begin
  if APaused or (FWidth <= 0) then
    Exit;
  Count := Round(MaxStones * Intensity);
  for var I := 0 to Count - 1 do
  begin
    FStones[I].VY := Min(FStones[I].VY + Gravity * ADeltaTime, 1100);
    FStones[I].X := FStones[I].X + (FStones[I].VX + Scene.Wind * 0.6) * ADeltaTime;
    FStones[I].Y := FStones[I].Y + FStones[I].VY * ADeltaTime;
    Top := GroundTopAt(Scene, FStones[I].X);
    if not IsNan(Top) and (FStones[I].VY > 0) and (FStones[I].Y + FStones[I].Radius >= Top) then
    begin
      // Отскок дважды, затем ложится в сугроб белой крупой
      if FStones[I].Bounces < 2 then
      begin
        FStones[I].Y := Top - FStones[I].Radius;
        FStones[I].VY := -FStones[I].VY * (0.3 + Random * 0.15);
        FStones[I].VX := (Random - 0.5) * 160;
        Inc(FStones[I].Bounces);
      end
      else
      begin
        Scene.Cover.Deposit(FStones[I].X, FStones[I].Radius * 2.5);
        Respawn(FStones[I], False);
      end;
    end
    else if FStones[I].Y > FHeight + 10 then
      Respawn(FStones[I], False);
  end;
end;

procedure THailLayer.DoDraw(const ACanvas: ISkCanvas);
begin
  for var I := 0 to Round(MaxStones * Intensity) - 1 do
  begin
    ACanvas.DrawCircle(PointF(FStones[I].X, FStones[I].Y), FStones[I].Radius, FPaint);
    ACanvas.DrawCircle(PointF(FStones[I].X - FStones[I].Radius * 0.3,
      FStones[I].Y - FStones[I].Radius * 0.3), FStones[I].Radius * 0.35, FShinePaint);
  end;
end;

end.
