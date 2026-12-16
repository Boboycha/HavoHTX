unit frmMainUnit;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Diagnostics,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Skia, System.Skia,
  FMX.DisplayLink, Weather.Presets, Weather.Scene, Snowfall.Engine, Weather.Director, Weather.Heat, Weather.Air, Weather.Rain, Weather.Sky, Weather.Sound, Weather.Online,
  Havo.Settings, Havo.SettingsForm
  {$IF Defined(MACOS) and not Defined(IOS)}, Havo.MacMenu{$ENDIF}
  {$IFDEF MSWINDOWS}, Snowfall.Tray, Snowfall.Power{$ENDIF};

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
    FDirector: TWeatherDirector;
    FSound: TWeatherSound;
    FProvider: IWeatherProvider;
    FUpdater: TWeatherUpdater;
    FReportText: string;   // последняя онлайн-погода словами
    FAqiBadge: TAqiIndicator; // принадлежит сцене; включается настройкой, не погодой
    FSnowBox: TSkAnimatedPaintBox;
    FClock: TStopwatch;
    FLastTime: Double;
    FGroundTimer: Double;
    FPaused: Boolean;
    FSettings: TSettings;
    FDisplayLink: IFMXDisplayLinkService;
    FPowerTimer: Double;
    FSettingsForm: TSettingsForm;
    {$IF Defined(MACOS) and not Defined(IOS)}
    FMacMenu: THavoMacMenu;
    FExtraScreens: TArray<TfrmMain>;
    FLastReport: TWeatherReport;
    FHasReport: Boolean;
    procedure UpdateScreens;
    procedure MirrorWeather(const AMain: TfrmMain; const AInitial: Boolean);
    procedure MacCommand(ATag: Integer);
    {$ENDIF}
    {$IFDEF MSWINDOWS}
    FTray: TSnowTray;
    FPower: TPowerWatcher;
    FAway: Boolean;
    procedure MakeClickThrough;
    procedure TrayCommand(ACommand: TTrayCommand);
    procedure PowerChanged(Sender: TObject);
    {$ENDIF}
    procedure ShowSettingsForm;
    procedure DisplayTick(const ATime, ADeltaTime: Double);
    procedure ApplyFrameRate;
    procedure UpdateSound;
    procedure SetMode(const AMode: TWeatherMode);
    procedure UpdateOnline(const AFadeSeconds: Single);
    procedure ReportReceived(const AReport: TWeatherReport);
    procedure ApplySettings(const ASettings: TSettings; const AFadeSeconds: Single;
      const AInitial: Boolean = False);
    procedure SettingsChangedOutside;
    procedure SyncTray;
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
  {$IF Defined(MACOS) and not Defined(IOS)}
  FMX.Platform.Mac, Macapi.AppKit,
  {$ENDIF}
  FMX.Platform, System.Math;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  {$IF Defined(MACOS) and not Defined(IOS)}
  // Keep the overlay in the desktop Space instead of entering native full screen.
  Position := TFormPosition.Designed;
  if not (Owner is TfrmMain) then
    SetBounds(Screen.Displays[0].Bounds.Round);
  {$ELSE}
  FullScreen := True;
  {$ENDIF}
  if not (Owner is TfrmMain) then Randomize;
  FScene := TWeatherScene.Create;
  FDirector := TWeatherDirector.Create(FScene);
  // Порядок добавления — порядок рисования: фон и дымка снизу, частицы сверху.
  // Слои создаются с нулевой силой, её задаёт погода
  FDirector.Register(lkVignette, FScene.Add(TVignette.Create));
  FDirector.Register(lkAurora, FScene.Add(TAuroraLayer.Create));
  FDirector.Register(lkClouds, FScene.Add(TCloudsLayer.Create));
  FDirector.Register(lkDust, FScene.Add(TDustHaze.Create));
  FDirector.Register(lkSun, FScene.Add(TSunLayer.Create));
  FDirector.Register(lkHaze, FScene.Add(THeatHaze.Create));
  FDirector.Register(lkSweat, FScene.Add(TSweatLayer.Create));
  FDirector.Register(lkSmog, FScene.Add(TSmogLayer.Create));
  FDirector.Register(lkParticles, FScene.Add(TParticlesLayer.Create));
  FDirector.Register(lkFog, FScene.Add(TFogLayer.Create));
  FSnow := FDirector.Register(lkSnow, FScene.Add(TSnowfall.Create(FlakeCount, VariantCount)));
  FDirector.Register(lkRain, FScene.Add(TRainLayer.Create));
  FDirector.Register(lkHail, FScene.Add(THailLayer.Create));
  FDirector.Register(lkLightning, FScene.Add(TLightningLayer.Create));
  // Иней — на «стекле», поверх всей погоды
  FDirector.Register(lkFrost, FScene.Add(TFrostLayer.Create));
  FAqiBadge := FScene.Add(TAqiIndicator.Create);
  // Один холст Skia на весь экран. Кадры приходят от системы анимации FMX
  // (без TTimer и OnIdle), скорость считается по реальному времени.
  FSnowBox := TSkAnimatedPaintBox.Create(Self);
  FSnowBox.Parent := Self;
  FSnowBox.Align := TAlignLayout.Contents;
  FSnowBox.HitTest := False;
  FSnowBox.Animation.Loop := True;
  FSnowBox.OnAnimationDraw := SnowBoxAnimationDraw;

  {$IF Defined(MACOS) and not Defined(IOS)}
  // Additional windows own only their viewport and animation.
  if Owner is TfrmMain then
  begin
    FClock := TStopwatch.StartNew;
    MirrorWeather(TfrmMain(Owner), True);
    Exit;
  end;
  {$ENDIF}
  FDirector.OnChange := SyncTray; // демо сменило погоду
  FSound := TWeatherSound.Create(FDirector, FScene);
  FProvider := TOpenMeteoProvider.Create;
  FUpdater := TWeatherUpdater.Create(FProvider,
    procedure(AReport: TWeatherReport)
    begin
      ReportReceived(AReport);
    end);
  FSettings.Load;
  ApplySettings(FSettings, 0, True);

  {$IFDEF MSWINDOWS}
  FTray := TSnowTray.Create('HavoHTX');
  FTray.OnCommand := TrayCommand;
  for var Preset := Low(TWeatherPreset) to High(TWeatherPreset) do
    FTray.WeatherNames := FTray.WeatherNames + [PresetNames[Preset]];
  FTray.OnWeather :=
    procedure(AIndex: Integer)
    begin
      // Погода выбрана руками — значит, оффлайн
      var Settings := FSettings;
      Settings.Weather := TWeatherPreset(AIndex);
      Settings.Mode := wmOffline;
      ApplySettings(Settings, 3);
      SettingsChangedOutside;
    end;
  SyncTray;
  FPower := TPowerWatcher.Create;
  FPower.OnChange := PowerChanged;
  PowerChanged(nil);
  // HavoHTX.exe -settings: сразу открыть настройки (ярлык, проверка)
  if FindCmdLineSwitch('settings') then
    TThread.ForceQueue(nil, ShowSettingsForm);
  {$ENDIF}
  {$IF Defined(MACOS) and not Defined(IOS)}
  FMacMenu := THavoMacMenu.Create(MacCommand);
  SyncTray;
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
  FSound.Free;             // первым: звуковой поток читает слои сцены
  FUpdater.Free;           // ждёт сетевой поток; его ответы в очереди отбрасываются
  if FDisplayLink <> nil then
    FDisplayLink.Unsubscribe(DisplayTick);
  {$IFDEF MSWINDOWS}
  FPower.Free;
  FTray.Free;
  {$ENDIF}
  {$IF Defined(MACOS) and not Defined(IOS)}
  for var Extra in FExtraScreens do Extra.Free;
  FExtraScreens := nil;
  FreeAndNil(FMacMenu);
  {$ENDIF}
  FDirector.Free;
  FScene.Free;
end;

procedure TfrmMain.CreateHandle;
begin
  inherited;
  {$IFDEF MSWINDOWS}
  MakeClickThrough;
  {$ENDIF}
  {$IF Defined(MACOS) and not Defined(IOS)}
  var Overlay := WindowHandleToPlatform(Handle).Wnd;
  Overlay.setIgnoresMouseEvents(True);
  Overlay.setCollectionBehavior(NSWindowCollectionBehaviorCanJoinAllSpaces or
    NSWindowCollectionBehaviorFullScreenAuxiliary);
  {$ENDIF}
end;

{$IFDEF MSWINDOWS}
procedure TfrmMain.MakeClickThrough;
var
  Wnd: HWND;
  App: HWND;
begin
  // Кнопку на панели задач даёт скрытое окно приложения FMX (WS_EX_APPWINDOW),
  // а не форма: делаем его «инструментом». Стиль меняется у скрытого окна
  App := ApplicationHWND;
  if App <> 0 then
  begin
    ShowWindow(App, SW_HIDE);
    SetWindowLongPtr(App, GWL_EXSTYLE,
      GetWindowLongPtr(App, GWL_EXSTYLE) and not WS_EX_APPWINDOW or WS_EX_TOOLWINDOW);
    ShowWindow(App, SW_SHOWNA);
  end;
  // Окно поверх всего экрана не должно мешать работать: клики уходят
  // в окна под ним, фокус оно не забирает
  Wnd := FormToHWND(Self);
  if Wnd <> 0 then
    SetWindowLongPtr(Wnd, GWL_EXSTYLE, GetWindowLongPtr(Wnd, GWL_EXSTYLE)
      or WS_EX_LAYERED or WS_EX_TRANSPARENT or WS_EX_NOACTIVATE
      // Без кнопки на панели задач и в Alt+Tab: управление — из трея
      or WS_EX_TOOLWINDOW);
end;

procedure TfrmMain.TrayCommand(ACommand: TTrayCommand);
begin
  case ACommand of
    tcPause:
      begin
        FPaused := FTray.Paused;
        UpdateSound;
      end;
    tcSettings:   ShowSettingsForm;
    tcDemo:
      begin
        FSettings.Demo := FTray.Demo;
        FDirector.Demo := FSettings.Demo;
        SettingsChangedOutside;
      end;
    tcOffline, tcOnline:
      SetMode(TWeatherMode(Ord(ACommand = tcOnline)));
    tcClearDrift: FScene.Cover.Clear;
    tcExit:       Close;
  end;
end;

{$ENDIF}

{$IF Defined(MACOS) and not Defined(IOS)}
procedure TfrmMain.MirrorWeather(const AMain: TfrmMain; const AInitial: Boolean);
begin
  FPaused := AMain.FPaused;
  FSettings := AMain.FSettings;
  FDirector.Mode := FSettings.Mode;
  if AMain.FHasReport and (FSettings.Mode = wmOnline) then
    FDirector.ApplyReport(AMain.FLastReport)
  else
    FDirector.ForgetReport;
  var Fade: Single := 1;
  if AInitial then Fade := 0;
  FDirector.SetIntensity(FSettings.Intensity / 100, Fade);
  FDirector.SetOverlays(FSettings.Overlays, Fade);
  FDirector.SetPreset(AMain.FDirector.Preset, Fade);
  FAqiBadge.FadeTo(IfThen(FSettings.ShowAqi, 1, 0), Fade);
end;

procedure TfrmMain.UpdateScreens;
begin
  var Count := Screen.DisplayCount;
  if Count < 1 then Exit;
  while Length(FExtraScreens) > Count - 1 do
  begin
    FExtraScreens[High(FExtraScreens)].Free;
    SetLength(FExtraScreens, Length(FExtraScreens) - 1);
  end;
  for var I := 0 to Count - 1 do
  begin
    var Bounds := Screen.Displays[I].Bounds.Round;
    var Overlay := Self;
    if I > 0 then
    begin
      if I > Length(FExtraScreens) then
      begin
        Overlay := TfrmMain.Create(Self);
        SetLength(FExtraScreens, I);
        FExtraScreens[I - 1] := Overlay;
        Overlay.SetBounds(Bounds);
        Overlay.Show;
      end
      else
        Overlay := FExtraScreens[I - 1];
    end;
    if (Overlay.Left <> Bounds.Left) or (Overlay.Top <> Bounds.Top) or
       (Overlay.Width <> Bounds.Width) or (Overlay.Height <> Bounds.Height) then
      Overlay.SetBounds(Bounds);
  end;
end;

procedure TfrmMain.MacCommand(ATag: Integer);
begin
  case ATag of
    cmdPause:
      begin
        FPaused := not FPaused;
        UpdateSound;
      end;
    cmdSettings:
      begin
        TNSApplication.Wrap(TNSApplication.OCClass.sharedApplication).activateIgnoringOtherApps(True);
        ShowSettingsForm;
      end;
    cmdClear:
      begin
        FScene.Cover.Clear;
        for var Extra in FExtraScreens do Extra.FScene.Cover.Clear;
      end;
    cmdExit: TThread.ForceQueue(nil, procedure begin Application.Terminate; end);
    cmdDemo, 0..Ord(High(TWeatherPreset)):
      begin
        var Settings := FSettings;
        Settings.Mode := wmOffline;
        Settings.Demo := (ATag = cmdDemo) and not FDirector.Demo;
        if ATag >= 0 then
          Settings.Weather := TWeatherPreset(ATag);
        FPaused := False;
        ApplySettings(Settings, 1);
        if (ATag >= 0) and (FDirector.Preset <> Settings.Weather) then
          FDirector.SetPreset(Settings.Weather, 1);
        SettingsChangedOutside;
      end;
  end;
  SyncTray;
end;
{$ENDIF}

procedure TfrmMain.ShowSettingsForm;
begin
  if FSettingsForm = nil then
    FSettingsForm := TSettingsForm.CreateWith(Self, FSettings,
      procedure(ASettings: TSettings)
      begin
        ApplySettings(ASettings, 1);
      end);
  FSettingsForm.Provider := FProvider;
  if FReportText <> '' then
    FSettingsForm.ShowReport(FReportText);
  FSettingsForm.Show;
  FSettingsForm.BringToFront;
  FSettingsForm.Activate;
end;

{$IFDEF MSWINDOWS}
procedure TfrmMain.PowerChanged(Sender: TObject);
var
  Away: Boolean;
  Wnd: HWND;
begin
  Away := FPower.Away;
  if Away <> FAway then
  begin
    FAway := Away;
    UpdateSound;
    // Скрыть, а не просто остановить: окно поверх всего не должно лежать
    // на игре или презентации. Показ без активации — фокус не отнимаем.
    // SW_SHOWNA, а не SW_SHOWNOACTIVATE: та восстанавливает развёрнутое окно
    // (FullScreen в FMX — это wsMaximized) до размера из дизайнера
    FSnowBox.Animation.Enabled := not Away;
    Wnd := FormToHWND(Self);
    if Wnd <> 0 then
      if Away then
        ShowWindow(Wnd, SW_HIDE)
      else
        ShowWindow(Wnd, SW_SHOWNA);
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

procedure TfrmMain.ApplySettings(const ASettings: TSettings; const AFadeSeconds: Single;
  const AInitial: Boolean);
var
  Old: TSettings;
begin
  Old := FSettings;
  FSettings := ASettings;
  FDirector.Mode := FSettings.Mode;
  // Только то, что поменялось: движение ползунка не сбивает погоду демо
  // Демо — только в оффлайне: в онлайне погоду задаёт прогноз
  if AInitial or (FSettings.Demo <> Old.Demo) or (FSettings.Mode <> Old.Mode) then
    FDirector.Demo := FSettings.Demo and (FSettings.Mode = wmOffline);
  if AInitial or (FSettings.Intensity <> Old.Intensity) then
    FDirector.SetIntensity(FSettings.Intensity / 100, AFadeSeconds);
  if AInitial or (FSettings.Weather <> Old.Weather) then
    FDirector.SetPreset(FSettings.Weather, AFadeSeconds);
  if AInitial or (FSettings.Overlays <> Old.Overlays) then
    FDirector.SetOverlays(FSettings.Overlays, AFadeSeconds);
  if AInitial or (FSettings.Mode <> Old.Mode) or (FSettings.City <> Old.City)
    or (FSettings.Latitude <> Old.Latitude) or (FSettings.Longitude <> Old.Longitude) then
  begin
    if (FSettings.City <> Old.City) and not AInitial then
    begin
      {$IF Defined(MACOS) and not Defined(IOS)}
      FHasReport := False;
      {$ENDIF}
      FDirector.ForgetReport;
    end;
    // Назад в оффлайн — вернуть выбранную вручную погоду
    if (FSettings.Mode = wmOffline) and (Old.Mode = wmOnline) and not AInitial then
      FDirector.SetPreset(FSettings.Weather, AFadeSeconds);
    UpdateOnline(AFadeSeconds);
  end;
  if AInitial or (FSettings.ShowAqi <> Old.ShowAqi) then
    FAqiBadge.FadeTo(IfThen(FSettings.ShowAqi, 1, 0), AFadeSeconds);
  FSound.Volume := FSettings.Volume / 100;
  UpdateSound;
  SyncTray;
  ApplyFrameRate;
end;

procedure TfrmMain.SettingsChangedOutside;
begin
  FSettings.Save;
  if FSettingsForm <> nil then
    FSettingsForm.Refresh(FSettings);
end;

procedure TfrmMain.SyncTray;
begin
  {$IF Defined(MACOS) and not Defined(IOS)}
  for var Extra in FExtraScreens do Extra.MirrorWeather(Self, False);
  if FMacMenu <> nil then
    FMacMenu.Sync(FDirector.Preset, FPaused, FDirector.Demo, FSettings.Mode = wmOnline);
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  if FTray = nil then
    Exit;
  FTray.WeatherIndex := Ord(FDirector.Preset);
  FTray.Demo := FDirector.Demo;
  FTray.Online := FSettings.Mode = wmOnline;
  if FTray.Online then
    FTray.Info := FReportText
  else
    FTray.Info := '';
  {$ENDIF}
end;

procedure TfrmMain.DisplayTick(const ATime, ADeltaTime: Double);
begin
  FPowerTimer := FPowerTimer + ADeltaTime;
  if FPowerTimer < PowerInterval then
    Exit;
  FPowerTimer := 0;
  {$IF Defined(MACOS) and not Defined(IOS)}
  UpdateScreens;
  {$ENDIF}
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

function TemperatureText(const ACelsius: Single): string;
var
  T: Integer;
begin
  T := Round(ACelsius);
  if T > 0 then
    Result := '+' + IntToStr(T) + '°'
  else if T < 0 then
    Result := '−' + IntToStr(-T) + '°'
  else
    Result := '0°';
end;

procedure TfrmMain.UpdateOnline(const AFadeSeconds: Single);
var
  Report: TWeatherReport;
begin
  if (FSettings.Mode = wmOnline) and FSettings.HasPlace then
  begin
    // Свежий кэш — погода настоящая сразу, не дожидаясь сети
    if LoadReportCache(FSettings.Latitude, FSettings.Longitude, Report) then
      ReportReceived(Report);
    FUpdater.SetPlace(FSettings.Latitude, FSettings.Longitude);
  end
  else
  begin
    FUpdater.Clear;
    FReportText := '';
    {$IFDEF MSWINDOWS}
    if FTray <> nil then
      FTray.SetHint('HavoHTX');
    {$ENDIF}
  end;
end;

procedure TfrmMain.ReportReceived(const AReport: TWeatherReport);
begin
  if (FSettings.Mode <> wmOnline) or not FSettings.HasPlace then
    Exit;                  // ответ пришёл после перехода в оффлайн
  SaveReportCache(AReport, FSettings.Latitude, FSettings.Longitude);
  FReportText := FSettings.City + ': ' + TemperatureText(AReport.Temperature) + ', ' +
    WeatherCodeText(AReport.WeatherCode);
  if AReport.Aqi >= 0 then
    FReportText := FReportText + ', ИКВ ' + IntToStr(AReport.Aqi);
  {$IF Defined(MACOS) and not Defined(IOS)}
  FLastReport := AReport;
  FHasReport := True;
  {$ENDIF}
  FDirector.ApplyReport(AReport);   // через OnChange обновит и меню трея
  {$IFDEF MSWINDOWS}
  if FTray <> nil then
    FTray.SetHint('HavoHTX — ' + FReportText);
  {$ENDIF}
  if FSettingsForm <> nil then
    FSettingsForm.ShowReport(FReportText + FormatDateTime(' (hh:nn)', AReport.Time));
end;

procedure TfrmMain.SetMode(const AMode: TWeatherMode);
var
  Settings: TSettings;
begin
  // Онлайн без города бессмыслен: сначала выбрать город в настройках
  if (AMode = wmOnline) and not FSettings.HasPlace then
  begin
    {$IFDEF MSWINDOWS}
    ShowSettingsForm;
    {$ENDIF}
    Exit;
  end;
  Settings := FSettings;
  Settings.Mode := AMode;
  ApplySettings(Settings, 3);
  SettingsChangedOutside;
end;

procedure TfrmMain.UpdateSound;
begin
  // Звук молчит и не держит устройство, когда погоду не видно
  FSound.Enabled := FSettings.Sound and not FPaused
    {$IFDEF MSWINDOWS} and not FAway{$ENDIF};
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
  // Курсор — раз в кадр; дёшево, никаких хуков
  if FSettings.MouseClear then
    FScene.SetCursor(ScreenToClient(Screen.MousePos), FSettings.MouseRadius)
  else
    FScene.SetCursor(TPointF.Zero, 0);
  if not FPaused then
  begin
    FDirector.Update(DeltaTime);
    if FSound <> nil then FSound.Update(DeltaTime);
  end;
  FScene.Update(DeltaTime, FPaused);
  FScene.Draw(ACanvas);
end;

end.
