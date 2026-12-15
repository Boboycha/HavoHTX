unit frmMainUnit;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Diagnostics,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Skia, System.Skia,
  FMX.DisplayLink, Weather.Scene, Snowfall.Engine, Havo.Settings
  {$IFDEF MSWINDOWS}, Snowfall.Tray, Snowfall.Power, Havo.SettingsForm{$ENDIF};

type
  TfrmMain = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
  private const
    FlakeCount = 48;
    VariantCount = 24;
    MaxDeltaTime = 0.1;     // с: после «заморозки» окна не прыгаем далеко
    GroundInterval = 1.0;   // с: как часто перечитывать положение панели задач
    // Кадров в секунду. Каждый кадр — пересылка прозрачного окна на весь экран,
    // это главная нагрузка; снегу 30 кадров хватает с запасом
    FpsActive = 30;
    FpsBattery = 20;
    FpsAway = 2;            // окно скрыто, тикаем только ради проверки «можно ли вернуться»
    PowerInterval = 1.0;    // с: как часто спрашивать о полноэкранных приложениях
  private
    FScene: TWeatherScene;
    FSnow: TSnowfall;      // принадлежит сцене
    FSnowBox: TSkAnimatedPaintBox;
    FClock: TStopwatch;
    FLastTime: Double;
    FGroundTimer: Double;
    FPaused: Boolean;
    FSettings: TSettings;
    FDisplayLink: IFMXDisplayLinkService;
    FPowerTimer: Double;
    {$IFDEF MSWINDOWS}
    FTray: TSnowTray;
    FPower: TPowerWatcher;
    FSettingsForm: TSettingsForm;
    FAway: Boolean;
    procedure MakeClickThrough;
    procedure TrayCommand(ACommand: TTrayCommand);
    procedure PowerChanged(Sender: TObject);
    procedure ShowSettingsForm;
    {$ENDIF}
    procedure DisplayTick(const ATime, ADeltaTime: Double);
    procedure ApplyFrameRate;
    procedure ApplySettings(const ASettings: TSettings; const AFadeSeconds: Single);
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
  FMX.Platform, System.Math;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  FullScreen := True;
  Randomize;
  FScene := TWeatherScene.Create;
  FSnow := FScene.Add(TSnowfall.Create(FlakeCount, VariantCount));
  FSettings.Load;
  ApplySettings(FSettings, 0);

  // Один холст Skia на весь экран. Кадры приходят от системы анимации FMX
  // (без TTimer и OnIdle), скорость считается по реальному времени.
  FSnowBox := TSkAnimatedPaintBox.Create(Self);
  FSnowBox.Parent := Self;
  FSnowBox.Align := TAlignLayout.Contents;
  FSnowBox.HitTest := False;
  FSnowBox.Animation.Loop := True;
  FSnowBox.OnAnimationDraw := SnowBoxAnimationDraw;

  {$IFDEF MSWINDOWS}
  FTray := TSnowTray.Create('HavoHTX');
  FTray.OnCommand := TrayCommand;
  FPower := TPowerWatcher.Create;
  FPower.OnChange := PowerChanged;
  PowerChanged(nil);
  // HavoHTX.exe -settings: сразу открыть настройки (ярлык, проверка)
  if FindCmdLineSwitch('settings') then
    TThread.ForceQueue(nil, ShowSettingsForm);
  {$ENDIF}
  ApplyFrameRate;

  // Отдельный такт от того же источника кадров: идёт и когда окно скрыто
  // и холст не рисуется — так можно заметить, что пора вернуться
  if TPlatformServices.Current.SupportsPlatformService(IFMXDisplayLinkService, FDisplayLink) then
    FDisplayLink.Subscribe(DisplayTick);

  FGroundTimer := GroundInterval; // прочитать панель задач в первом же кадре
  FClock := TStopwatch.StartNew;
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  if FDisplayLink <> nil then
    FDisplayLink.Unsubscribe(DisplayTick);
  {$IFDEF MSWINDOWS}
  FPower.Free;
  FTray.Free;
  {$ENDIF}
  FScene.Free;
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
    tcSettings:   ShowSettingsForm;
    tcAddFlake:   FSnow.AddFlake;
    tcClearDrift: FScene.Cover.Clear;
    tcExit:       Close;
  end;
end;

procedure TfrmMain.ShowSettingsForm;
begin
  if FSettingsForm = nil then
    FSettingsForm := TSettingsForm.CreateWith(Self, FSettings,
      procedure(ASettings: TSettings)
      begin
        ApplySettings(ASettings, 1);
      end);
  FSettingsForm.Show;
  FSettingsForm.BringToFront;
  FSettingsForm.Activate;
end;

procedure TfrmMain.PowerChanged(Sender: TObject);
var
  Away: Boolean;
  Wnd: HWND;
begin
  Away := FPower.Away;
  if Away <> FAway then
  begin
    FAway := Away;
    // Скрыть, а не просто остановить: окно поверх всего не должно лежать
    // на игре или презентации. Показ без активации — фокус не отнимаем
    FSnowBox.Animation.Enabled := not Away;
    Wnd := FormToHWND(Self);
    if Wnd <> 0 then
      if Away then
        ShowWindow(Wnd, SW_HIDE)
      else
        ShowWindow(Wnd, SW_SHOWNOACTIVATE);
  end;
  ApplyFrameRate;
end;
{$ENDIF}

procedure TfrmMain.ApplyFrameRate;
var
  Fps: Integer;
begin
  // Столько, сколько просят активные слои, но не больше потолка
  Fps := EnsureRange(FScene.PreferredFps, FpsAway, Min(FSettings.MaxFps, FpsActive));
  {$IFDEF MSWINDOWS}
  if FAway then
    Fps := FpsAway
  else if (FPower <> nil) and FPower.OnBattery then
    Fps := Min(Fps, FpsBattery);
  {$ENDIF}
  GlobalPreferredFramesPerSecond := Fps;
end;

procedure TfrmMain.ApplySettings(const ASettings: TSettings; const AFadeSeconds: Single);
begin
  FSettings := ASettings;
  if FSettings.SnowEnabled then
    FSnow.FadeTo(FSettings.SnowIntensity / 100, AFadeSeconds)
  else
    FSnow.FadeTo(0, AFadeSeconds);
  ApplyFrameRate;
end;

procedure TfrmMain.DisplayTick(const ATime, ADeltaTime: Double);
begin
  FPowerTimer := FPowerTimer + ADeltaTime;
  if FPowerTimer < PowerInterval then
    Exit;
  FPowerTimer := 0;
  {$IFDEF MSWINDOWS}
  FPower.CheckBusy;
  {$ENDIF}
  ApplyFrameRate; // слои могли затухнуть или проснуться
end;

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
    FScene.SetGround(Ground)
  else
    FScene.SetGround(TRectF.Empty);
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
  FScene.SetViewport(ADest.Width, ADest.Height);
  FScene.Update(DeltaTime, FPaused);
  FScene.Draw(ACanvas);
end;

end.
