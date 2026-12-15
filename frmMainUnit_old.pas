unit frmMainUnit;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs,
  FMX.Filter.Effects, FMX.Effects, FMX.Controls.Presentation, FMX.StdCtrls,
  FMX.Objects, FMX.Ani, FMX.Layouts{, FMX.Edit, FMX.EditBox, FMX.SpinBox};

type
  TfrmMain = class(TForm)
    btnClose: TButton;
    img1: TImage;
    img2: TImage;
    img3: TImage;
    img4: TImage;
    img5: TImage;
    glwfct1: TGlowEffect;
    glwfct2: TGlowEffect;
    fltnmtn1: TFloatAnimation;
    btnPause: TButton;
    btnNewFlake: TButton;
    grdpnlytMain: TGridPanelLayout;
    procedure btnCloseClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure btnPauseClick(Sender: TObject);
    procedure CreateSnowFlake(Sender: TObject);
  private
    procedure SetTransparent(ABMP: TBitmap; AColor: TAlphaColor);
  public
    procedure SnowFall(Sender: TObject; var Done: Boolean);
  end;

var
  frmMain: TfrmMain;

implementation

{$R *.fmx}

procedure TfrmMain.btnCloseClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmMain.btnPauseClick(Sender: TObject);
begin
  for var img in frmMain.Children do
    if (img is TImage) then
      for var fla in (img as TImage).Children do
        if (fla is TFloatAnimation) then
          (fla as TFloatAnimation).Enabled := btnPause.IsPressed;
end;

procedure TfrmMain.CreateSnowFlake(Sender: TObject);
var
  rss: TResourceStream;
  img: TImage;
  gle: TGlowEffect;
  fla: TFloatAnimation;
begin
  Randomize;
  // выбор рисунка флейка
  case Random(5) of
    0:
      rss := TResourceStream.Create(HInstance, 'Snowflake_1', RT_RCDATA);
    1:
      rss := TResourceStream.Create(HInstance, 'Snowflake_2', RT_RCDATA);
    2:
      rss := TResourceStream.Create(HInstance, 'Snowflake_3', RT_RCDATA);
    3:
      rss := TResourceStream.Create(HInstance, 'Snowflake_4', RT_RCDATA);
  else
    rss := TResourceStream.Create(HInstance, 'Snowflake_5', RT_RCDATA);
  end;
  rss.Position := 0;
  // создание флейка
  img := TImage.Create(frmMain);
  img.Parent := frmMain;
  img.HitTest := False;
  img.Position.X := Random(frmMain.ClientWidth);
  img.Position.Y := 0;//Random(frmMain.ClientHeight);
  img.Size.Width := 12 + Random(36);
  img.Size.Height := img.Size.Width;
  img.Bitmap.LoadFromStream(rss);
  SetTransparent(img.Bitmap, TColorRec.Black); // чистим фон флейка
  // добавляем эффект
  gle := TGlowEffect.Create(img);
  gle.Parent := img;
  gle.Opacity := 0.9;
  gle.Softness := 0.9;
  case Random(5) of // случайный цвет TO-DO
    0:
      gle.GlowColor := TAlphaColors.Gold;
    1:
      gle.GlowColor := TAlphaColors.Lawngreen;
    2:
      gle.GlowColor := TAlphaColors.Greenyellow;
    3:
      gle.GlowColor := TAlphaColors.Aqua;
  else
    gle.GlowColor := TAlphaColors.Azure;
  end;
  // раскручиваем флейк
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


  rss.Free;
end;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  //
  FullScreen := True;
  for var img in frmMain.Children do
    if (img is TImage) then
      (img as TImage).Free;

  //Randomize;
  for var i := 1 to 48 do
    CreateSnowFlake(Self);

  Application.OnIdle := SnowFall;
end;

procedure TfrmMain.SetTransparent(ABMP: TBitmap; AColor: TAlphaColor);
var
  bmpData: TBitmapData;
  colorToMakeTransparent: TAlphaColor;
  color: TAlphaColor;
  x, y: Integer;
begin
  ABMP.Map(TMapAccess.ReadWrite, bmpData);
  colorToMakeTransparent := bmpData.GetPixel(0, 0);
  for x := 0 to bmpData.Width - 1 do
    for y := 0 to bmpData.Height - 1 do
    begin
      color := bmpData.GetPixel(x, y);
      if (color = colorToMakeTransparent) then
        bmpData.SetPixel(x, y, AColor);
    end;
  ABMP.Unmap(bmpData);
end;

procedure TfrmMain.SnowFall(Sender: TObject; var Done: Boolean);
var
  XWind: Integer;
begin
  if not btnPause.IsPressed then
  for var img in frmMain.Children do
    if (img is TImage) then
    begin
      (img as TImage).Position.Y := Round((img as TImage).Position.Y
        + Random(Round((img as TImage).Size.Height)));// mod frmMain.ClientHeight;

      XWind := Random(3) - 1;
      (img as TImage).Position.X := Round((img as TImage).Position.X
        + XWind * Random(Round((img as TImage).Size.Width)) + 2) mod frmMain.ClientWidth;

      if (img as TImage).Position.Y > frmMain.ClientHeight then
      begin
        (img as TImage).Free;
        CreateSnowFlake(Self);
      end;

     end;
end;

end.
