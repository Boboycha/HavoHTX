program IconGen;

{ Генератор иконок и заставок из процедурной снежинки (Snowfall.Engine).

  IconGen preview <sheet.png>
      Лист 4x4 с вариантами для RandSeed = 1..16 (по строкам), чтобы выбрать.
  IconGen build <seed> <outdir>
      Пишет всё для всех платформ:
        Snowfall.ico (Windows), Snowfall.icns (macOS), Snowfall_1024.png,
        Android\, iOS\, UWP\ — PNG под свойства .dproj (иконки, заставки). }

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes, System.Math,
  System.IOUtils, System.Skia,
  Weather.Scene in '..\..\Weather.Scene.pas',
  Weather.Ground in '..\..\Weather.Ground.pas',
  Snowfall.Engine in '..\..\Snowfall.Engine.pas';

const
  BackTop = $FF24508F;
  BackBottom = $FF0A1530;
  GlowColor = $FF7FE7FF;
  IcnsMagic: AnsiString = 'icns';

type
  TIconStyle = (
    isTile,        // скруглённый квадрат с прозрачными углами: Windows, macOS, Android, UWP
    isFull,        // квадрат без прозрачности (iOS сам скругляет углы; App Store не принимает альфу)
    isSilhouette); // белый силуэт на прозрачном: значок уведомлений Android

  TArtKind = (akIcon, akSplash, akLaunch);

  TArt = record
    Name: string;
    Kind: TArtKind;
    Style: TIconStyle;
    W, H: Integer;
  end;

const
  Artwork: array[0..30] of TArt = (
    // Android
    (Name: 'Android\LauncherIcon_36.png';     Kind: akIcon;   Style: isTile;       W: 36;   H: 36),
    (Name: 'Android\LauncherIcon_48.png';     Kind: akIcon;   Style: isTile;       W: 48;   H: 48),
    (Name: 'Android\LauncherIcon_72.png';     Kind: akIcon;   Style: isTile;       W: 72;   H: 72),
    (Name: 'Android\LauncherIcon_96.png';     Kind: akIcon;   Style: isTile;       W: 96;   H: 96),
    (Name: 'Android\LauncherIcon_144.png';    Kind: akIcon;   Style: isTile;       W: 144;  H: 144),
    (Name: 'Android\LauncherIcon_192.png';    Kind: akIcon;   Style: isTile;       W: 192;  H: 192),
    (Name: 'Android\NotificationIcon_24.png'; Kind: akIcon;   Style: isSilhouette; W: 24;   H: 24),
    (Name: 'Android\NotificationIcon_36.png'; Kind: akIcon;   Style: isSilhouette; W: 36;   H: 36),
    (Name: 'Android\NotificationIcon_48.png'; Kind: akIcon;   Style: isSilhouette; W: 48;   H: 48),
    (Name: 'Android\NotificationIcon_72.png'; Kind: akIcon;   Style: isSilhouette; W: 72;   H: 72),
    (Name: 'Android\NotificationIcon_96.png'; Kind: akIcon;   Style: isSilhouette; W: 96;   H: 96),
    (Name: 'Android\Splash_426x320.png';      Kind: akSplash; Style: isFull;       W: 426;  H: 320),
    (Name: 'Android\Splash_470x320.png';      Kind: akSplash; Style: isFull;       W: 470;  H: 320),
    (Name: 'Android\Splash_640x480.png';      Kind: akSplash; Style: isFull;       W: 640;  H: 480),
    (Name: 'Android\Splash_960x720.png';      Kind: akSplash; Style: isFull;       W: 960;  H: 720),
    // iOS / iPadOS
    (Name: 'iOS\AppIcon_120.png';             Kind: akIcon;   Style: isFull;       W: 120;  H: 120),
    (Name: 'iOS\AppIcon_152.png';             Kind: akIcon;   Style: isFull;       W: 152;  H: 152),
    (Name: 'iOS\AppIcon_167.png';             Kind: akIcon;   Style: isFull;       W: 167;  H: 167),
    (Name: 'iOS\AppIcon_180.png';             Kind: akIcon;   Style: isFull;       W: 180;  H: 180),
    (Name: 'iOS\AppIcon_1024.png';            Kind: akIcon;   Style: isFull;       W: 1024; H: 1024),
    (Name: 'iOS\Notification_40.png';         Kind: akIcon;   Style: isFull;       W: 40;   H: 40),
    (Name: 'iOS\Notification_60.png';         Kind: akIcon;   Style: isFull;       W: 60;   H: 60),
    (Name: 'iOS\Setting_58.png';              Kind: akIcon;   Style: isFull;       W: 58;   H: 58),
    (Name: 'iOS\Setting_87.png';              Kind: akIcon;   Style: isFull;       W: 87;   H: 87),
    (Name: 'iOS\Spotlight_80.png';            Kind: akIcon;   Style: isFull;       W: 80;   H: 80),
    (Name: 'iOS\Spotlight_120.png';           Kind: akIcon;   Style: isFull;       W: 120;  H: 120),
    (Name: 'iOS\Launch_iPhone_2x.png';        Kind: akLaunch; Style: isTile;       W: 230;  H: 384),
    (Name: 'iOS\Launch_iPhone_3x.png';        Kind: akLaunch; Style: isTile;       W: 344;  H: 576),
    (Name: 'iOS\Launch_iPad_2x.png';          Kind: akLaunch; Style: isTile;       W: 415;  H: 694),
    // Windows UWP
    (Name: 'UWP\Logo_44.png';                 Kind: akIcon;   Style: isTile;       W: 44;   H: 44),
    (Name: 'UWP\Logo_150.png';                Kind: akIcon;   Style: isTile;       W: 150;  H: 150));

function MakeSurface(const AWidth, AHeight: Integer; const AOpaque: Boolean): ISkSurface;
begin
  if AOpaque then
    // Непрозрачная поверхность: PNG пишется без альфа-канала
    Result := TSkSurface.MakeRaster(AWidth, AHeight, TSkColorType.BGRA8888, TSkAlphaType.Opaque)
  else
    Result := TSkSurface.MakeRaster(AWidth, AHeight);
  Result.Canvas.Clear(TAlphaColors.Null);
end;

procedure DrawBackground(const ACanvas: ISkCanvas; const ARect: TRectF; const ARadius: Single);
var
  Paint: ISkPaint;
begin
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Shader := TSkShader.MakeGradientLinear(PointF(0, ARect.Top), PointF(0, ARect.Bottom), BackTop, BackBottom);
  ACanvas.DrawRoundRect(ARect, ARadius, ARadius, Paint);
end;

/// Снежинка с центром в (ACX, ACY). AScale — «размер иконки», от него
/// считаются радиус, толщина линий и размытие; ASmall — утолщённые линии.
procedure DrawFlake(const ACanvas: ISkCanvas; const ACX, ACY, AScale: Single;
  const ASeed: Integer; const AGlow, ASmall: Boolean; const ARadiusK: Single = 0.34);
var
  Paint: ISkPaint;
  Path: ISkPath;
  Width: Single;
begin
  RandSeed := ASeed;
  Path := TSnowfall.MakeFlakePath(AScale * ARadiusK);
  if ASmall then
    Width := AScale * 0.085          // на мелких размерах линии толще, иначе рассыпаются
  else
    Width := Max(AScale * 0.05, 1.25);

  ACanvas.Save;
  try
    ACanvas.Translate(ACX, ACY);
    Paint := TSkPaint.Create(TSkPaintStyle.Stroke);
    Paint.AntiAlias := True;
    Paint.StrokeCap := TSkStrokeCap.Round;
    Paint.StrokeJoin := TSkStrokeJoin.Round;
    if AGlow then
    begin
      Paint.Color := GlowColor;
      Paint.StrokeWidth := Width * 2.5;
      Paint.ImageFilter := TSkImageFilter.MakeBlur(AScale * 0.035, AScale * 0.035);
      ACanvas.DrawPath(Path, Paint);
      ACanvas.DrawPath(Path, Paint);
      Paint.ImageFilter := nil;
    end;
    Paint.Color := TAlphaColors.White;
    Paint.StrokeWidth := Width;
    ACanvas.DrawPath(Path, Paint);
  finally
    ACanvas.Restore;
  end;
end;

function RenderIcon(const ASize, ASeed: Integer; const AStyle: TIconStyle = isTile): ISkImage;
var
  Surface: ISkSurface;
  N, Pad: Single;
  Small: Boolean;
begin
  N := ASize;
  Small := ASize <= 24;
  Surface := MakeSurface(ASize, ASize, AStyle = isFull);
  if AStyle = isTile then
  begin
    Pad := IfThen(Small, 0, N * 0.04);
    DrawBackground(Surface.Canvas, RectF(Pad, Pad, N - Pad, N - Pad), N * 0.2);
    DrawFlake(Surface.Canvas, N / 2, N / 2, N, ASeed, True, Small);
  end
  else if AStyle = isFull then
  begin
    DrawBackground(Surface.Canvas, RectF(0, 0, N, N), 0);
    DrawFlake(Surface.Canvas, N / 2, N / 2, N, ASeed, True, Small);
  end
  else
    // Android перекрашивает значок уведомления сам: важна только альфа
    DrawFlake(Surface.Canvas, N / 2, N / 2, N, ASeed, False, ASize <= 36, 0.42);
  Result := Surface.MakeImageSnapshot;
end;

function RenderArt(const AArt: TArt; const ASeed: Integer): ISkImage;
var
  Surface: ISkSurface;
  Side, Tile: Single;
begin
  case AArt.Kind of
    akSplash:
      begin
        // Заставка Android: градиент на весь кадр и снежинка по центру
        Surface := MakeSurface(AArt.W, AArt.H, True);
        DrawBackground(Surface.Canvas, RectF(0, 0, AArt.W, AArt.H), 0);
        Side := Min(AArt.W, AArt.H);
        DrawFlake(Surface.Canvas, AArt.W / 2, AArt.H / 2, Side * 0.8, ASeed, True, False);
        Result := Surface.MakeImageSnapshot;
      end;
    akLaunch:
      begin
        // Экран запуска iOS: иконка-плитка по центру на прозрачном,
        // одинаково смотрится на светлом и тёмном фоне
        Surface := MakeSurface(AArt.W, AArt.H, False);
        Tile := Round(AArt.W * 0.5);
        Surface.Canvas.DrawImage(RenderIcon(Round(Tile), ASeed, isTile),
          (AArt.W - Tile) / 2, (AArt.H - Tile) / 2);
        Result := Surface.MakeImageSnapshot;
      end;
  else
    Result := RenderIcon(AArt.W, ASeed, AArt.Style);
  end;
end;

procedure WriteBE32(const AStream: TStream; const AValue: Cardinal);
var
  B: array[0..3] of Byte;
begin
  B[0] := AValue shr 24; B[1] := AValue shr 16; B[2] := AValue shr 8; B[3] := AValue;
  AStream.WriteBuffer(B, 4);
end;

procedure SaveIco(const AFileName: string; const ASeed: Integer);
const
  Sizes: array[0..8] of Integer = (16, 20, 24, 32, 40, 48, 64, 128, 256);
var
  Stream: TFileStream;
  Data: array of TBytes;
  Offset: Cardinal;
  Dim: Byte;
begin
  SetLength(Data, Length(Sizes));
  for var I := 0 to High(Sizes) do
    Data[I] := RenderIcon(Sizes[I], ASeed).Encode(TSkEncodedImageFormat.PNG);

  Stream := TFileStream.Create(AFileName, fmCreate);
  try
    // ICONDIR
    Stream.WriteData(Word(0));
    Stream.WriteData(Word(1));
    Stream.WriteData(Word(Length(Sizes)));
    // ICONDIRENTRY x N, данные — PNG (поддерживается начиная с Windows Vista)
    Offset := 6 + 16 * Length(Sizes);
    for var I := 0 to High(Sizes) do
    begin
      Dim := IfThen(Sizes[I] >= 256, 0, Sizes[I]);
      Stream.WriteData(Dim);
      Stream.WriteData(Dim);
      Stream.WriteData(Byte(0));      // палитра
      Stream.WriteData(Byte(0));      // reserved
      Stream.WriteData(Word(1));      // planes
      Stream.WriteData(Word(32));     // bpp
      Stream.WriteData(Cardinal(Length(Data[I])));
      Stream.WriteData(Offset);
      Inc(Offset, Length(Data[I]));
    end;
    for var I := 0 to High(Sizes) do
      Stream.WriteBuffer(Data[I][0], Length(Data[I]));
  finally
    Stream.Free;
  end;
end;

procedure SaveIcns(const AFileName: string; const ASeed: Integer);
type
  TEntry = record
    Kind: AnsiString;
    Size: Integer;
  end;
const
  Entries: array[0..7] of TEntry = (
    (Kind: 'ic11'; Size: 32), (Kind: 'ic12'; Size: 64), (Kind: 'ic07'; Size: 128),
    (Kind: 'ic13'; Size: 256), (Kind: 'ic08'; Size: 256), (Kind: 'ic14'; Size: 512),
    (Kind: 'ic09'; Size: 512), (Kind: 'ic10'; Size: 1024));
var
  Stream: TFileStream;
  Data: array of TBytes;
  Total: Cardinal;
begin
  SetLength(Data, Length(Entries));
  Total := 8;
  for var I := 0 to High(Entries) do
  begin
    Data[I] := RenderIcon(Entries[I].Size, ASeed).Encode(TSkEncodedImageFormat.PNG);
    Inc(Total, 8 + Length(Data[I]));
  end;

  Stream := TFileStream.Create(AFileName, fmCreate);
  try
    Stream.WriteBuffer(IcnsMagic[1], 4);
    WriteBE32(Stream, Total);
    for var I := 0 to High(Entries) do
    begin
      Stream.WriteBuffer(Entries[I].Kind[1], 4);
      WriteBE32(Stream, 8 + Length(Data[I]));
      Stream.WriteBuffer(Data[I][0], Length(Data[I]));
    end;
  finally
    Stream.Free;
  end;
end;

procedure SavePng(const AFileName: string; const AImage: ISkImage);
begin
  ForceDirectories(ExtractFilePath(AFileName));
  TFile.WriteAllBytes(AFileName, AImage.Encode(TSkEncodedImageFormat.PNG));
end;

procedure SavePreviewSheet(const AFileName: string);
const
  Cell = 160;
  IconSize = 128;
var
  Surface: ISkSurface;
begin
  Surface := TSkSurface.MakeRaster(Cell * 4, Cell * 4);
  Surface.Canvas.Clear($FF808080);
  for var Seed := 1 to 16 do
    Surface.Canvas.DrawImage(RenderIcon(IconSize, Seed),
      ((Seed - 1) mod 4) * Cell + (Cell - IconSize) div 2,
      ((Seed - 1) div 4) * Cell + (Cell - IconSize) div 2);
  SavePng(AFileName, Surface.MakeImageSnapshot);
end;

procedure Build(const ASeed: Integer; const ADir: string);
begin
  ForceDirectories(ADir);
  SaveIco(ADir + 'Snowfall.ico', ASeed);
  SaveIcns(ADir + 'Snowfall.icns', ASeed);
  SavePng(ADir + 'Snowfall_1024.png', RenderIcon(1024, ASeed));
  for var Art in Artwork do
    SavePng(ADir + Art.Name, RenderArt(Art, ASeed));
end;

begin
  try
    if (ParamCount = 2) and SameText(ParamStr(1), 'preview') then
      SavePreviewSheet(ExpandFileName(ParamStr(2)))
    else if (ParamCount = 3) and SameText(ParamStr(1), 'build') then
      Build(StrToInt(ParamStr(2)), IncludeTrailingPathDelimiter(ExpandFileName(ParamStr(3))))
    else
    begin
      Writeln('Usage: IconGen preview <sheet.png> | IconGen build <seed> <outdir>');
      ExitCode := 1;
    end;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
