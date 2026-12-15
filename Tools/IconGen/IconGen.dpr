program IconGen;

{ Генератор иконки приложения из процедурной снежинки (Snowfall.Engine).

  IconGen preview <sheet.png>
      Лист 4x4 с вариантами для RandSeed = 1..16 (по строкам), чтобы выбрать.
  IconGen build <seed> <outdir>
      Пишет <outdir>\Snowfall.ico, Snowfall.icns и Snowfall_1024.png. }

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes, System.Math,
  System.IOUtils, System.Skia,
  Snowfall.Engine in '..\..\Snowfall.Engine.pas';

const
  IcnsMagic: AnsiString = 'icns';
  BackTop = $FF24508F;
  BackBottom = $FF0A1530;
  GlowColor = $FF7FE7FF;

function RenderIcon(const ASize, ASeed: Integer): ISkImage;
var
  Surface: ISkSurface;
  Canvas: ISkCanvas;
  Paint: ISkPaint;
  Path: ISkPath;
  N, Pad, Width: Single;
begin
  N := ASize;
  Surface := TSkSurface.MakeRaster(ASize, ASize);
  Canvas := Surface.Canvas;
  Canvas.Clear(TAlphaColors.Null);

  // Фон: скруглённый квадрат с вертикальным градиентом
  Pad := IfThen(ASize <= 24, 0, N * 0.04);
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Shader := TSkShader.MakeGradientLinear(PointF(0, Pad), PointF(0, N - Pad), BackTop, BackBottom);
  Canvas.DrawRoundRect(RectF(Pad, Pad, N - Pad, N - Pad), N * 0.2, N * 0.2, Paint);

  // Снежинка: тот же генератор, что и в приложении
  RandSeed := ASeed;
  Path := TSnowfall.MakeFlakePath(N * 0.34);
  if ASize <= 24 then
    Width := N * 0.085            // на мелких размерах линии толще, иначе рассыпаются
  else
    Width := Max(N * 0.05, 1.25);

  Canvas.Translate(N / 2, N / 2);
  Paint := TSkPaint.Create(TSkPaintStyle.Stroke);
  Paint.AntiAlias := True;
  Paint.StrokeCap := TSkStrokeCap.Round;
  Paint.StrokeJoin := TSkStrokeJoin.Round;

  // Свечение
  Paint.Color := GlowColor;
  Paint.StrokeWidth := Width * 2.5;
  Paint.ImageFilter := TSkImageFilter.MakeBlur(N * 0.035, N * 0.035);
  Canvas.DrawPath(Path, Paint);
  Canvas.DrawPath(Path, Paint);

  // Сама снежинка
  Paint.ImageFilter := nil;
  Paint.Color := TAlphaColors.White;
  Paint.StrokeWidth := Width;
  Canvas.DrawPath(Path, Paint);

  Result := Surface.MakeImageSnapshot;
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
  TFile.WriteAllBytes(AFileName, Surface.MakeImageSnapshot.Encode(TSkEncodedImageFormat.PNG));
end;

begin
  try
    if (ParamCount = 2) and SameText(ParamStr(1), 'preview') then
      SavePreviewSheet(ParamStr(2))
    else if (ParamCount = 3) and SameText(ParamStr(1), 'build') then
    begin
      var Seed := StrToInt(ParamStr(2));
      var Dir := IncludeTrailingPathDelimiter(ExpandFileName(ParamStr(3)));
      ForceDirectories(Dir);
      SaveIco(Dir + 'Snowfall.ico', Seed);
      SaveIcns(Dir + 'Snowfall.icns', Seed);
      TFile.WriteAllBytes(Dir + 'Snowfall_1024.png', RenderIcon(1024, Seed).Encode(TSkEncodedImageFormat.PNG));
    end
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
