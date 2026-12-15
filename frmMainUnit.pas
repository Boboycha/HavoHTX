unit frmMainUnit;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Diagnostics,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Skia, System.Skia,
  Snowfall.Engine
  {$IFDEF MSWINDOWS}, Snowfall.Tray{$ENDIF};

type
  TfrmMain = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
  private const
    FlakeCount = 48;
    VariantCount = 24;
    MaxDeltaTime = 0.1;     // с: после «заморозки» окна не прыгаем далеко
    GroundInterval = 1.0;   // с: как часто перечитывать положение панели задач
  private
    FSnow: TSnowfall;
    FSnowBox: TSkAnimatedPaintBox;
    FClock: TStopwatch;
    FLastTime: Double;
    FGroundTimer: Double;
    FPaused: Boolean;
    {$IFDEF MSWINDOWS}
    FTray: TSnowTray;
    procedure MakeClickThrough;
    procedure TrayCommand(ACommand: TTrayCommand);
    {$ENDIF}
    procedure UpdateGround(const ADeltaTime: Double);
    procedure SnowBoxAnimationDraw(ASender: TObject; const ACanvas: ISkCanvas;
      const ADest: TRectF; const AProgress: Double; const AOpacity: Single);
  protected
    procedure CreateHandle; override;
  end;

var
  frmMain: TfrmMain;

implementation

{$R *.fmx}

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows, FMX.Platform.Win, Snowfall.Taskbar,
  {$ENDIF}
  System.Math;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  FullScreen := True;
  Randomize;
  FSnow := TSnowfall.Create(FlakeCount, VariantCount);

  // Один холст Skia на весь экран. Кадры приходят от системы анимации FMX
  // (без TTimer и OnIdle), скорость считается по реальному времени.
  FSnowBox := TSkAnimatedPaintBox.Create(Self);
  FSnowBox.Parent := Self;
  FSnowBox.Align := TAlignLayout.Contents;
  FSnowBox.HitTest := False;
  FSnowBox.Animation.Loop := True;
  FSnowBox.OnAnimationDraw := SnowBoxAnimationDraw;

  {$IFDEF MSWINDOWS}
  FTray := TSnowTray.Create('FmxSnowfall');
  FTray.OnCommand := TrayCommand;
  {$ENDIF}

  FGroundTimer := GroundInterval; // прочитать панель задач в первом же кадре
  FClock := TStopwatch.StartNew;
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  {$IFDEF MSWINDOWS}
  FTray.Free;
  {$ENDIF}
  FSnow.Free;
end;

procedure TfrmMain.CreateHandle;
begin
  inherited;
  {$IFDEF MSWINDOWS}
  MakeClickThrough;
  {$ENDIF}
end;

{$IFDEF MSWINDOWS}
procedure TfrmMain.MakeClickThrough;
var
  Wnd: HWND;
begin
  // Окно поверх всего экрана не должно мешать работать: клики уходят
  // в окна под ним, фокус оно не забирает
  Wnd := FormToHWND(Self);
  if Wnd <> 0 then
    SetWindowLongPtr(Wnd, GWL_EXSTYLE, GetWindowLongPtr(Wnd, GWL_EXSTYLE)
      or WS_EX_LAYERED or WS_EX_TRANSPARENT or WS_EX_NOACTIVATE);
end;

procedure TfrmMain.TrayCommand(ACommand: TTrayCommand);
begin
  case ACommand of
    tcPause:      FPaused := FTray.Paused;
    tcAddFlake:   FSnow.AddFlake;
    tcClearDrift: FSnow.Drift.Clear;
    tcExit:       Close;
  end;
end;
{$ENDIF}

procedure TfrmMain.UpdateGround(const ADeltaTime: Double);
{$IFDEF MSWINDOWS}
var
  Ground: TRectF;
{$ENDIF}
begin
  FGroundTimer := FGroundTimer + ADeltaTime;
  if FGroundTimer < GroundInterval then
    Exit;
  FGroundTimer := 0;
  {$IFDEF MSWINDOWS}
  // Панель задач могут передвинуть, скрыть или поменять масштаб экрана
  if (Handle <> nil) and GetTaskbarGround(Handle.Scale, Ground) then
    FSnow.Drift.SetGround(Ground)
  else
    FSnow.Drift.SetGround(TRectF.Empty);
  {$ENDIF}
end;

procedure TfrmMain.SnowBoxAnimationDraw(ASender: TObject; const ACanvas: ISkCanvas;
  const ADest: TRectF; const AProgress: Double; const AOpacity: Single);
var
  CurTime, DeltaTime: Double;
begin
  CurTime := FClock.Elapsed.TotalSeconds;
  DeltaTime := Min(CurTime - FLastTime, MaxDeltaTime);
  FLastTime := CurTime;

  UpdateGround(DeltaTime);
  // Задумано так: в обычном режиме снег падает, на паузе снежинки вращаются на месте
  FSnow.SetViewport(ADest.Width, ADest.Height);
  FSnow.Update(DeltaTime, not FPaused, FPaused);
  FSnow.Draw(ACanvas);
end;

end.
