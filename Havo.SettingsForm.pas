unit Havo.SettingsForm;

// Окно настроек: обычная форма, открывается из трея. Строится в коде.
// Изменения применяются сразу (OnChange), файл пишется при закрытии.

interface

uses
  System.SysUtils, System.Classes, System.UITypes, FMX.Types, FMX.Forms, FMX.Controls,
  FMX.StdCtrls, FMX.ListBox, Havo.Settings, Weather.Presets;

type
  TSettingsForm = class(TForm)
  private
    FSettings: TSettings;
    FOnChange: TProc<TSettings>;
    FLoading: Boolean;
    FOffline, FOnline: TRadioButton;
    FWeather: TComboBox;
    FDemo: TCheckBox;
    FSmog, FAurora: TCheckBox;
    FShowAqi: TCheckBox;
    FIntensity: TTrackBar;
    FIntensityText: TLabel;
    FFps: TComboBox;
    FMouse: TCheckBox;
    FRadius: TTrackBar;
    FSound: TCheckBox;
    FVolume: TTrackBar;
    FTop: Single;
    function AddLabel(const AText: string; const AHeader: Boolean = False): TLabel;
    function AddCheck(const AText: string): TCheckBox;
    function AddRadio(const AText: string): TRadioButton;
    function AddTrack(const AMax: Single): TTrackBar;
    procedure BuildUi;
    procedure ShowSettings;
    procedure ControlChanged(Sender: TObject);
    procedure CloseClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
  public
    constructor CreateWith(AOwner: TComponent; const ASettings: TSettings;
      const AOnChange: TProc<TSettings>);
    /// Погода сменилась не из окна (трей, демо): показать
    procedure Refresh(const ASettings: TSettings);
    property Settings: TSettings read FSettings;
  end;

implementation

uses
  Weather.Director;

const
  Pad = 16;
  RowH = 28;
  FormW = 400;

{ TSettingsForm }

constructor TSettingsForm.CreateWith(AOwner: TComponent; const ASettings: TSettings;
  const AOnChange: TProc<TSettings>);
begin
  inherited CreateNew(AOwner);
  FSettings := ASettings;
  FOnChange := AOnChange;
  Caption := 'HavoHTX — настройки';
  BorderStyle := TFmxFormBorderStyle.Single;
  BorderIcons := [TBorderIcon.biSystemMenu];
  // Поверх окна погоды, которое само лежит поверх всего
  FormStyle := TFormStyle.StayOnTop;
  Position := TFormPosition.ScreenCenter;
  OnClose := FormClose;
  // Пока окно строится, ползунки и флажки шлют OnChange — пропускаем их
  FLoading := True;
  BuildUi;
  ShowSettings;
end;

function TSettingsForm.AddLabel(const AText: string; const AHeader: Boolean): TLabel;
begin
  if AHeader then
    FTop := FTop + 8;
  Result := TLabel.Create(Self);
  Result.Parent := Self;
  Result.SetBounds(Pad, FTop, FormW - 2 * Pad, RowH);
  Result.Text := AText;
  if AHeader then
  begin
    Result.StyledSettings := Result.StyledSettings - [TStyledSetting.Style];
    Result.TextSettings.Font.Style := [TFontStyle.fsBold];
  end;
  FTop := FTop + RowH;
end;

function TSettingsForm.AddCheck(const AText: string): TCheckBox;
begin
  Result := TCheckBox.Create(Self);
  Result.Parent := Self;
  Result.SetBounds(Pad, FTop, FormW - 2 * Pad, RowH);
  Result.Text := AText;
  Result.OnChange := ControlChanged;
  FTop := FTop + RowH;
end;

function TSettingsForm.AddRadio(const AText: string): TRadioButton;
begin
  Result := TRadioButton.Create(Self);
  Result.Parent := Self;
  Result.SetBounds(Pad, FTop, FormW - 2 * Pad, RowH);
  Result.Text := AText;
  Result.GroupName := 'Mode';
  Result.OnChange := ControlChanged;
  FTop := FTop + RowH;
end;

function TSettingsForm.AddTrack(const AMax: Single): TTrackBar;
begin
  Result := TTrackBar.Create(Self);
  Result.Parent := Self;
  Result.SetBounds(Pad + 24, FTop, FormW - 2 * Pad - 24 - 56, RowH);
  Result.Max := AMax;
  Result.OnChange := ControlChanged;
end;

procedure TSettingsForm.BuildUi;
var
  CloseButton: TButton;
begin
  FTop := Pad - 8;

  AddLabel('Режим', True);
  FOffline := AddRadio('Оффлайн — погоду выбираю сам');
  FOnline := AddRadio('Онлайн — по реальной погоде (скоро)');
  FOnline.Enabled := False;

  AddLabel('Погода', True);
  FWeather := TComboBox.Create(Self);
  FWeather.Parent := Self;
  FWeather.SetBounds(Pad, FTop, 200, RowH);
  for var Preset := Low(TWeatherPreset) to High(TWeatherPreset) do
    FWeather.Items.Add(PresetNames[Preset]);
  FWeather.OnChange := ControlChanged;
  FTop := FTop + RowH + 4;
  FSmog := AddCheck('Плюс смог');
  FAurora := AddCheck('Плюс северное сияние');
  FDemo := AddCheck(Format('Демо: погода меняется каждые %d с', [Round(TWeatherDirector.DemoPeriod)]));
  AddLabel('Сила погоды');
  FIntensity := AddTrack(100);
  FIntensityText := TLabel.Create(Self);
  FIntensityText.Parent := Self;
  FIntensityText.SetBounds(FormW - Pad - 48, FTop, 48, RowH);
  FIntensityText.TextSettings.HorzAlign := TTextAlign.Trailing;
  FTop := FTop + RowH;
  FShowAqi := AddCheck('Табличка в углу: ИКВ и температура');

  AddLabel('Частота кадров', True);
  FFps := TComboBox.Create(Self);
  FFps.Parent := Self;
  FFps.SetBounds(Pad, FTop, 160, RowH);
  for var Fps in FpsChoices do
    FFps.Items.Add(Format('%d кадров/с', [Fps]));
  FFps.OnChange := ControlChanged;
  FTop := FTop + RowH + 4;

  AddLabel('Мышь', True);
  FMouse := AddCheck('Погода расступается вокруг курсора');
  AddLabel('Радиус');
  FRadius := AddTrack(400);
  FRadius.Min := 40;
  FTop := FTop + RowH;

  AddLabel('Звук', True);
  FSound := AddCheck('Звуки погоды');
  AddLabel('Громкость');
  FVolume := AddTrack(100);
  FTop := FTop + RowH;

  FTop := FTop + 12;
  CloseButton := TButton.Create(Self);
  CloseButton.Parent := Self;
  CloseButton.SetBounds(FormW - Pad - 100, FTop, 100, 30);
  CloseButton.Text := 'Закрыть';
  CloseButton.Cancel := True;
  CloseButton.Default := True;
  CloseButton.OnClick := CloseClick;

  ClientWidth := FormW;
  ClientHeight := Round(FTop + 30 + Pad);
end;

procedure TSettingsForm.ShowSettings;
begin
  FLoading := True;
  try
    FOffline.IsChecked := FSettings.Mode = wmOffline;
    FOnline.IsChecked := FSettings.Mode = wmOnline;
    FWeather.ItemIndex := Ord(FSettings.Weather);
    FDemo.IsChecked := FSettings.Demo;
    FSmog.IsChecked := woSmog in FSettings.Overlays;
    FAurora.IsChecked := woAurora in FSettings.Overlays;
    FShowAqi.IsChecked := FSettings.ShowAqi;
    FIntensity.Value := FSettings.Intensity;
    FIntensityText.Text := Format('%d%%', [FSettings.Intensity]);
    FFps.ItemIndex := 0;
    for var I := 0 to High(FpsChoices) do
      if FpsChoices[I] = FSettings.MaxFps then
        FFps.ItemIndex := I;
    FMouse.IsChecked := FSettings.MouseClear;
    FRadius.Value := FSettings.MouseRadius;
    FSound.IsChecked := FSettings.Sound;
    FVolume.Value := FSettings.Volume;
  finally
    FLoading := False;
  end;
end;

procedure TSettingsForm.ControlChanged(Sender: TObject);
begin
  if FLoading then
    Exit;
  if FOnline.IsChecked then
    FSettings.Mode := wmOnline
  else
    FSettings.Mode := wmOffline;
  if FWeather.ItemIndex >= 0 then
    FSettings.Weather := TWeatherPreset(FWeather.ItemIndex);
  FSettings.Demo := FDemo.IsChecked;
  FSettings.Overlays := [];
  if FSmog.IsChecked then
    Include(FSettings.Overlays, woSmog);
  if FAurora.IsChecked then
    Include(FSettings.Overlays, woAurora);
  FSettings.ShowAqi := FShowAqi.IsChecked;
  FSettings.Intensity := Round(FIntensity.Value);
  FIntensityText.Text := Format('%d%%', [FSettings.Intensity]);
  if FFps.ItemIndex >= 0 then
    FSettings.MaxFps := FpsChoices[FFps.ItemIndex];
  FSettings.MouseClear := FMouse.IsChecked;
  FSettings.MouseRadius := Round(FRadius.Value);
  FSettings.Sound := FSound.IsChecked;
  FSettings.Volume := Round(FVolume.Value);
  if Assigned(FOnChange) then
    FOnChange(FSettings);
end;

procedure TSettingsForm.Refresh(const ASettings: TSettings);
begin
  FSettings := ASettings;
  ShowSettings;
end;

procedure TSettingsForm.CloseClick(Sender: TObject);
begin
  Close;
end;

procedure TSettingsForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  // Окно живёт до выхода из программы: повторное открытие мгновенное
  Action := TCloseAction.caHide;
  FSettings.Save;
end;

end.
