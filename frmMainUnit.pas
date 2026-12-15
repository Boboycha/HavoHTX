unit frmMainUnit;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Diagnostics,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Controls.Presentation,
  FMX.StdCtrls, FMX.Layouts, FMX.Skia, System.Skia,
  Snowfall.Engine;

type
  TfrmMain = class(TForm)
    btnClose: TButton;
    btnPause: TButton;
    btnNewFlake: TButton;
    grdpnlytMain: TGridPanelLayout;
    procedure btnCloseClick(Sender: TObject);
    procedure btnNewFlakeClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
  private const
    FlakeCount = 48;
    VariantCount = 24;
    MaxDeltaTime = 0.1; // с: после «заморозки» окна не прыгаем далеко
  private
    FSnow: TSnowfall;
    FSnowBox: TSkAnimatedPaintBox;
    FClock: TStopwatch;
    FLastTime: Double;
    procedure SnowBoxAnimationDraw(ASender: TObject; const ACanvas: ISkCanvas;
      const ADest: TRectF; const AProgress: Double; const AOpacity: Single);
  end;

var
  frmMain: TfrmMain;

implementation

{$R *.fmx}

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  FullScreen := True;
  Randomize;
  FSnow := TSnowfall.Create(FlakeCount, VariantCount);

  // Один холст Skia на весь экран под кнопками. Кадры приходят от системы
  // анимации FMX (без TTimer и OnIdle), скорость считается по реальному времени.
  FSnowBox := TSkAnimatedPaintBox.Create(Self);
  FSnowBox.Parent := Self;
  FSnowBox.Align := TAlignLayout.Contents;
  FSnowBox.HitTest := False;
  FSnowBox.Animation.Loop := True;
  FSnowBox.OnAnimationDraw := SnowBoxAnimationDraw;
  FSnowBox.SendToBack;

  FClock := TStopwatch.StartNew;
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  FSnow.Free;
end;

procedure TfrmMain.SnowBoxAnimationDraw(ASender: TObject; const ACanvas: ISkCanvas;
  const ADest: TRectF; const AProgress: Double; const AOpacity: Single);
var
  CurTime, DeltaTime: Double;
  Paused: Boolean;
begin
  CurTime := FClock.Elapsed.TotalSeconds;
  DeltaTime := CurTime - FLastTime;
  FLastTime := CurTime;
  if DeltaTime > MaxDeltaTime then
    DeltaTime := MaxDeltaTime;

  // Задумано так: в обычном режиме снег падает, на паузе снежинки вращаются на месте
  Paused := btnPause.IsPressed;
  FSnow.SetViewport(ADest.Width, ADest.Height);
  FSnow.Update(DeltaTime, not Paused, Paused);
  FSnow.Draw(ACanvas);
end;

procedure TfrmMain.btnCloseClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmMain.btnNewFlakeClick(Sender: TObject);
begin
  FSnow.AddFlake;
end;

end.
