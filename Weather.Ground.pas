unit Weather.Ground;

{ Накопление на «земле» (верхней кромке панели задач) и капли талой воды.
  Общее для всех слоёв: сцена владеет им, слои кладут сюда снег (дальше — град)
  и ускоряют таяние (дождь, жара) через MeltRate.

  Сугроб — карта высот: столбцы шириной ColumnStep px над Ground.Top.
  Упавшая снежинка добавляет «горку» объёмом пропорционально размеру.
  Склон осыпается, если круче угла естественного откоса.
  Таяние: постоянное плюс пропорциональное высоте, так что сугроб
  растёт до равновесия, а без снега тает до нуля.
  Часть растаявшего объёма превращается в капли: капля набухает на
  кромке и стекает вниз по панели задач до нижнего края. }

interface

uses
  System.Types, System.UITypes, System.Skia;

type
  TDrop = record
    X, Y: Single;
    Radius, TargetRadius: Single;
    Speed: Single;         // px/s, 0 пока капля набухает
    Alive: Boolean;
  end;

  TGroundCover = class
  public const
    ColumnStep = 2;        // px на столбец
    MaxHeight = 40;        // px, предел высоты сугроба
    MaxSlope = 0.6;        // перепад высоты на 1 px ширины, круче — осыпается
    MeltLinear = 0.15;     // px/s, постоянное таяние
    MeltK = 0.06;          // 1/s, таяние пропорционально высоте
    DropVolume = 500;      // px² растаявшего снега на одну каплю
    Gravity = 900;         // px/s² для капель
    MaxDrops = 48;
  private
    FMeltRate: Single;
    FGround: TRectF;
    FHeights: TArray<Single>;
    FDrops: array[0..MaxDrops - 1] of TDrop;
    FMeltAccum: Single;
    FMaxHeight: Single;
    FPaint: ISkPaint;
    FGlowPaint: ISkPaint;
    FDropPaint: ISkPaint;
    FHighlightPaint: ISkPaint;
    function ColumnOf(const AX: Single): Integer; inline;
    procedure Relax;
    procedure Smooth(const ADeltaTime: Single);
    procedure Melt(const ADeltaTime: Single);
    procedure SpawnDrop;
    procedure UpdateDrops(const ADeltaTime: Single);
  public
    constructor Create;
    /// Где лежит снег. Пустой прямоугольник — сугроба нет.
    /// Смена ширины сбрасывает сугроб, смена высоты сохраняет.
    procedure SetGround(const AGround: TRectF);
    /// Верхняя кромка снега над точкой X; NaN, если X вне земли.
    function SurfaceAt(const AX: Single): Single;
    /// Снежинка размера ASize легла в точке X.
    procedure Deposit(const AX, ASize: Single);
    procedure Clear;
    /// Снега не видно и капли не летят: слою можно не считать
    function IsEmpty: Boolean;
    procedure Update(const ADeltaTime: Single);
    procedure Draw(const ACanvas: ISkCanvas);
    property Ground: TRectF read FGround;
    /// Множитель таяния: 1 — обычное, больше — дождь или жара
    property MeltRate: Single read FMeltRate write FMeltRate;
  end;

implementation

uses
  System.Math;

{ TGroundCover }

constructor TGroundCover.Create;
begin
  inherited;
  FMeltRate := 1;
  FPaint := TSkPaint.Create;
  FPaint.AntiAlias := True;

  FGlowPaint := TSkPaint.Create;
  FGlowPaint.AntiAlias := True;
  FGlowPaint.Color := $A07FE7FF;
  FGlowPaint.MaskFilter := TSkMaskFilter.MakeBlur(TSkBlurStyle.Normal, 4);

  FDropPaint := TSkPaint.Create;
  FDropPaint.AntiAlias := True;
  FDropPaint.Color := $C0A8DCFF;

  FHighlightPaint := TSkPaint.Create;
  FHighlightPaint.AntiAlias := True;
  FHighlightPaint.Color := $E0FFFFFF;
end;

procedure TGroundCover.SetGround(const AGround: TRectF);
var
  Count: Integer;
begin
  Count := Max(0, Ceil(AGround.Width / ColumnStep) + 1);
  if (AGround.Width <= 0) or (Count <> Length(FHeights)) or not SameValue(AGround.Left, FGround.Left) then
  begin
    SetLength(FHeights, 0);
    if AGround.Width > 0 then
      SetLength(FHeights, Count);
    FMaxHeight := 0;
    for var I := 0 to High(FDrops) do
      FDrops[I].Alive := False;
  end;
  FGround := AGround;
end;

function TGroundCover.IsEmpty: Boolean;
begin
  Result := FMaxHeight < 0.3;
  if Result then
    for var I := 0 to MaxDrops - 1 do
      if FDrops[I].Alive then
        Exit(False);
end;

procedure TGroundCover.Clear;
begin
  for var I := 0 to High(FHeights) do
    FHeights[I] := 0;
  FMaxHeight := 0;
end;

function TGroundCover.ColumnOf(const AX: Single): Integer;
begin
  Result := Round((AX - FGround.Left) / ColumnStep);
end;

function TGroundCover.SurfaceAt(const AX: Single): Single;
var
  I: Integer;
begin
  I := ColumnOf(AX);
  if (I < 0) or (I > High(FHeights)) then
    Exit(NaN);
  Result := FGround.Top - FHeights[I];
end;

procedure TGroundCover.Deposit(const AX, ASize: Single);
var
  Half, Amp, D: Single;
  First, Last: Integer;
begin
  if Length(FHeights) = 0 then
    Exit;
  // Горка-парабола шириной 2*Half с площадью ~ ASize² * 0.35
  Half := ASize * 0.8;
  Amp := ASize * ASize * 0.35 * 3 / (4 * Half);
  First := Max(0, ColumnOf(AX - Half));
  Last := Min(High(FHeights), ColumnOf(AX + Half));
  for var I := First to Last do
  begin
    D := (FGround.Left + I * ColumnStep - AX) / Half;
    if Abs(D) < 1 then
      FHeights[I] := Min(MaxHeight, FHeights[I] + Amp * (1 - D * D));
  end;
end;

procedure TGroundCover.Relax;
var
  Limit, Diff, Move: Single;
begin
  // Осыпание: два прохода в разные стороны, чтобы не было перекоса
  Limit := MaxSlope * ColumnStep;
  for var I := 0 to High(FHeights) - 1 do
  begin
    Diff := FHeights[I] - FHeights[I + 1];
    if Abs(Diff) > Limit then
    begin
      Move := (Abs(Diff) - Limit) / 2 * Sign(Diff);
      FHeights[I] := FHeights[I] - Move;
      FHeights[I + 1] := FHeights[I + 1] + Move;
    end;
  end;
  for var I := High(FHeights) downto 1 do
  begin
    Diff := FHeights[I] - FHeights[I - 1];
    if Abs(Diff) > Limit then
    begin
      Move := (Abs(Diff) - Limit) / 2 * Sign(Diff);
      FHeights[I] := FHeights[I] - Move;
      FHeights[I - 1] := FHeights[I - 1] + Move;
    end;
  end;
end;

procedure TGroundCover.Smooth(const ADeltaTime: Single);
var
  K, Prev, Cur: Single;
begin
  // Лёгкая диффузия: снег оседает в мягкие волны, а не острые пики
  if Length(FHeights) < 3 then
    Exit;
  K := Min(0.5, ADeltaTime * 5);
  Prev := FHeights[0];
  for var I := 1 to High(FHeights) - 1 do
  begin
    Cur := FHeights[I];
    FHeights[I] := Cur + K * ((Prev + FHeights[I + 1]) / 2 - Cur);
    Prev := Cur;
  end;
end;

procedure TGroundCover.Melt(const ADeltaTime: Single);
var
  Loss: Single;
begin
  FMaxHeight := 0;
  for var I := 0 to High(FHeights) do
    if FHeights[I] > 0 then
    begin
      Loss := Min(FHeights[I], (MeltLinear + FHeights[I] * MeltK) * FMeltRate * ADeltaTime);
      FHeights[I] := FHeights[I] - Loss;
      FMeltAccum := FMeltAccum + Loss * ColumnStep;
      if FHeights[I] > FMaxHeight then
        FMaxHeight := FHeights[I];
    end;
  while FMeltAccum >= DropVolume do
  begin
    FMeltAccum := FMeltAccum - DropVolume;
    SpawnDrop;
  end;
end;

procedure TGroundCover.SpawnDrop;
var
  Best, Col: Integer;
begin
  // Капля появляется там, где снега больше: лучший из нескольких случайных столбцов
  Best := -1;
  for var Attempt := 1 to 8 do
  begin
    Col := Random(Length(FHeights));
    if (FHeights[Col] > 1) and ((Best < 0) or (FHeights[Col] > FHeights[Best])) then
      Best := Col;
  end;
  if Best < 0 then
    Exit;
  for var I := 0 to High(FDrops) do
    if not FDrops[I].Alive then
    begin
      FDrops[I].X := FGround.Left + Best * ColumnStep;
      FDrops[I].Y := FGround.Top;
      FDrops[I].Radius := 0.5;
      FDrops[I].TargetRadius := 2.5 + Random * 2;
      FDrops[I].Speed := 0;
      FDrops[I].Alive := True;
      Exit;
    end;
end;

procedure TGroundCover.UpdateDrops(const ADeltaTime: Single);
begin
  for var I := 0 to High(FDrops) do
  begin
    if not FDrops[I].Alive then
      Continue;
    if FDrops[I].Radius < FDrops[I].TargetRadius then
      // Набухает на кромке примерно секунду
      FDrops[I].Radius := Min(FDrops[I].TargetRadius, FDrops[I].Radius + FDrops[I].TargetRadius * ADeltaTime)
    else
    begin
      FDrops[I].Speed := FDrops[I].Speed + Gravity * ADeltaTime;
      FDrops[I].Y := FDrops[I].Y + FDrops[I].Speed * ADeltaTime;
      if FDrops[I].Y - FDrops[I].Radius * 3 > FGround.Bottom then
        FDrops[I].Alive := False;
    end;
  end;
end;

procedure TGroundCover.Update(const ADeltaTime: Single);
begin
  if Length(FHeights) = 0 then
    Exit;
  Relax;
  Smooth(ADeltaTime);
  Melt(ADeltaTime);
  UpdateDrops(ADeltaTime);
end;

procedure TGroundCover.Draw(const ACanvas: ISkCanvas);
var
  Builder: ISkPathBuilder;
  Path: ISkPath;
  R, Stretch: Single;
begin
  if Length(FHeights) = 0 then
    Exit;

  // Капли — под сугробом, они «вытекают» из-под него
  for var I := 0 to High(FDrops) do
    if FDrops[I].Alive then
    begin
      R := FDrops[I].Radius;
      Stretch := 1 + Min(1.5, FDrops[I].Speed / 400); // в полёте вытягивается
      Builder := TSkPathBuilder.Create;
      // Капля: круг снизу и острый «хвост» сверху
      Builder.MoveTo(FDrops[I].X, FDrops[I].Y - R * 1.6 * Stretch);
      Builder.CubicTo(FDrops[I].X + R * 0.4, FDrops[I].Y - R * 0.6,
        FDrops[I].X + R, FDrops[I].Y, FDrops[I].X + R, FDrops[I].Y + R * 0.3);
      Builder.ArcTo(RectF(FDrops[I].X - R, FDrops[I].Y - R * 0.7, FDrops[I].X + R, FDrops[I].Y + R * 1.3), 0, 180, False);
      Builder.CubicTo(FDrops[I].X - R, FDrops[I].Y, FDrops[I].X - R * 0.4, FDrops[I].Y - R * 0.6,
        FDrops[I].X, FDrops[I].Y - R * 1.6 * Stretch);
      Builder.Close;
      ACanvas.DrawPath(Builder.Detach, FDropPaint);
      ACanvas.DrawCircle(FDrops[I].X - R * 0.35, FDrops[I].Y + R * 0.1, R * 0.28, FHighlightPaint);
    end;

  if FMaxHeight < 0.3 then
    Exit;

  // Контур сугроба: кромка снега, замкнутая по линии земли
  Builder := TSkPathBuilder.Create;
  Builder.MoveTo(FGround.Left, FGround.Top);
  for var I := 0 to High(FHeights) do
    Builder.LineTo(FGround.Left + I * ColumnStep, FGround.Top - FHeights[I]);
  Builder.LineTo(FGround.Left + High(FHeights) * ColumnStep, FGround.Top);
  Builder.Close;
  Path := Builder.Detach;

  ACanvas.DrawPath(Path, FGlowPaint);
  FPaint.Shader := TSkShader.MakeGradientLinear(
    PointF(0, FGround.Top - FMaxHeight), PointF(0, FGround.Top), TAlphaColors.White, $FFD6E9FF);
  ACanvas.DrawPath(Path, FPaint);
end;

end.
