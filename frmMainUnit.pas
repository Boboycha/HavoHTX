unit frmMainUnit;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs,
  FMX.Filter.Effects, FMX.Effects, FMX.Controls.Presentation, FMX.StdCtrls,
  FMX.Objects, FMX.Ani, FMX.Layouts;

type
  TfrmMain = class(TForm)
    btnClose: TButton;
    btnPause: TButton;
    btnNewFlake: TButton;
    grdpnlytMain: TGridPanelLayout;
    procedure btnCloseClick(Sender: TObject);
    procedure btnPauseClick(Sender: TObject);
    procedure btnNewFlakeClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
  private
    procedure SetTransparent(ABMP: TBitmap; AColor: TAlphaColor);
    procedure CreateSnowflakeEffect(img: TImage);
    procedure ApplyRotationAnimation(img: TImage);
    procedure AnimateSnowfall;
    function GetRandomColor: TAlphaColor;
    procedure ApplyWindEffect;
    procedure ToggleAnimations(State: Boolean);
  public
    procedure SnowFall(Sender: TObject; var Done: Boolean);
  end;

var
  frmMain: TfrmMain;
  WindDirection: Integer;
  WindStrength: Integer;

implementation

{$R *.fmx}

procedure TfrmMain.btnCloseClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmMain.btnPauseClick(Sender: TObject);
begin
  ToggleAnimations(btnPause.IsPressed);
end;

procedure TfrmMain.ToggleAnimations(State: Boolean);
begin
  for var img in frmMain.Children do
    if img is TImage then
      for var fla in img.Children do
        if fla is TFloatAnimation then
          TFloatAnimation(fla).Enabled := State;
end;

procedure TfrmMain.btnNewFlakeClick;
var
  rss: TResourceStream;
  img: TImage;
begin
  // Загружаем один случайный снежный образ
  rss := TResourceStream.Create(HInstance, 'Snowflake_' + IntToStr(Random(5) + 1), RT_RCDATA);
  try
    img := TImage.Create(frmMain);
    img.Parent := frmMain;
    img.HitTest := False;
    img.Position.X := Random(frmMain.ClientWidth);
    img.Position.Y := 0;  // Снежинка создаётся сверху
    img.Size.Width := 12 + Random(36);
    img.Size.Height := img.Size.Width;
    img.Bitmap.LoadFromStream(rss);

    SetTransparent(img.Bitmap, TColorRec.Black);
    CreateSnowflakeEffect(img);
    ApplyRotationAnimation(img);
  finally
    rss.Free;
  end;
end;

procedure TfrmMain.CreateSnowflakeEffect(img: TImage);
var
  gle: TGlowEffect;
begin
  gle := TGlowEffect.Create(img);
  gle.Parent := img;
  gle.Opacity := 0.9;
  gle.Softness := 0.9;
  gle.GlowColor := GetRandomColor;
end;

procedure TfrmMain.ApplyRotationAnimation(img: TImage);
var
  fla: TFloatAnimation;
begin
  fla := TFloatAnimation.Create(img);
  fla.Parent := img;
  fla.Duration := 2;
  fla.Loop := True;
  fla.PropertyName := 'RotationAngle';
  fla.StartFromCurrent := True;
  fla.StartValue := 1.0;
  fla.StopValue := 360.0;
  fla.Enabled := btnPause.IsPressed;
  fla.Inverse := Random(2) = 0;
end;

procedure TfrmMain.SetTransparent(ABMP: TBitmap; AColor: TAlphaColor);
var
  bmpData: TBitmapData;
  colorToMakeTransparent, color: TAlphaColor;
  x, y: Integer;
begin
  ABMP.Map(TMapAccess.ReadWrite, bmpData);
  colorToMakeTransparent := bmpData.GetPixel(0, 0);
  for x := 0 to bmpData.Width - 1 do
    for y := 0 to bmpData.Height - 1 do
    begin
      color := bmpData.GetPixel(x, y);
      if color = colorToMakeTransparent then
        bmpData.SetPixel(x, y, AColor);
    end;
  ABMP.Unmap(bmpData);
end;

function TfrmMain.GetRandomColor: TAlphaColor;
begin
  // Генерация случайных значений для каждого канала цвета (Red, Green, Blue)
  Result := TAlphaColor(Random(256) or (Random(256) shl 8) or (Random(256) shl 16) or (255 shl 24));
end;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  FullScreen := True;
  Randomize;
  for var i := 1 to 48 do
    btnNewFlakeClick(Self);
  Application.OnIdle := SnowFall;
  WindDirection := 0;
  WindStrength := 0;
end;

procedure TfrmMain.SnowFall(Sender: TObject; var Done: Boolean);
begin
  if not btnPause.IsPressed then
  begin
    ApplyWindEffect;
    AnimateSnowfall;
  end;
end;

procedure TfrmMain.AnimateSnowfall;
begin
  for var img in frmMain.Children do
    if img is TImage then
      with (img as TImage) do
      begin
        Position.Y := Position.Y + Random(Round(Size.Height)) + 2;
        Position.X := Position.X + WindDirection * WindStrength;

      // Пересоздание снежинки при выходе за границы
        if (Position.X < 0) or (Position.X > frmMain.ClientWidth) or (Position.Y > frmMain.ClientHeight) then
        begin
          Free;
          btnNewFlakeClick(Self);
        end;
      end;
end;

procedure TfrmMain.ApplyWindEffect;
begin
  if Random(100) < 5 then  // 5% шанс изменения ветра
  begin
    WindDirection := Random(3) - 1;
    WindStrength := 3 + Random(12);
  end;
end;

end.

