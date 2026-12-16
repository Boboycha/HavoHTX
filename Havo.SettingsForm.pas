unit Havo.SettingsForm;

// Окно настроек: обычная форма, открывается из трея. Строится в коде.
// Изменения применяются сразу (OnChange), файл пишется при закрытии.

interface

uses
  System.SysUtils, System.Classes, System.UITypes, FMX.Types, FMX.Forms, FMX.Controls,
  FMX.StdCtrls, FMX.ListBox, FMX.Edit, Havo.Settings, Weather.Presets, Weather.Online
  {$IFDEF MSWINDOWS}, Havo.Instance{$ENDIF};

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
    FAutostart: TCheckBox;
    FCityEdit: TEdit;
    FFind: TButton;
    FCities: TComboBox;
    FFound: TArray<TCity>;
    FReport: TLabel;
    FProvider: IWeatherProvider;
    FTop: Single;
    procedure FindClick(Sender: TObject);
    procedure ShowCities(const ACities: TArray<TCity>);
    procedure CitySelected(Sender: TObject);
    procedure UpdateEnabled;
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
    /// Строка с текущей онлайн-погодой
    procedure ShowReport(const AText: string);
    property Settings: TSettings read FSettings;
    /// Для поиска города; задаётся до показа
    property Provider: IWeatherProvider read FProvider write FProvider;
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
  Credit: TLabel;
begin
  FTop := Pad - 8;

  AddLabel('Режим', True);
  FOffline := AddRadio('Оффлайн — погоду выбираю сам');
  FOnline := AddRadio('Онлайн — по реальной погоде (Open-Meteo)');

  // Город: поиск по названию, место по IP не определяем
  FCityEdit := TEdit.Create(Self);
  FCityEdit.Parent := Self;
  FCityEdit.SetBounds(Pad + 24, FTop, FormW - 2 * Pad - 24 - 96, RowH - 4);
  FCityEdit.TextPrompt := 'Город';
  FFind := TButton.Create(Self);
  FFind.Parent := Self;
  FFind.SetBounds(FormW - Pad - 88, FTop, 88, RowH - 4);
  FFind.Text := 'Найти';
  FFind.OnClick := FindClick;
  FTop := FTop + RowH + 2;
  FCities := TComboBox.Create(Self);
  FCities.Parent := Self;
  FCities.SetBounds(Pad + 24, FTop, FormW - 2 * Pad - 24, RowH - 4);
  FCities.OnChange := CitySelected;
  FCities.Visible := False;  // появляется с результатами поиска
  FTop := FTop + RowH + 2;
  FReport := AddLabel('');
  FReport.Position.X := Pad + 24;
  FReport.Width := FormW - 2 * Pad - 24;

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

  AddLabel('Запуск', True);
  FAutostart := AddCheck('Запускать вместе с Windows');

  FTop := FTop + 12;
  CloseButton := TButton.Create(Self);
  CloseButton.Parent := Self;
  CloseButton.SetBounds(FormW - Pad - 100, FTop, 100, 30);
  CloseButton.Text := 'Закрыть';
  CloseButton.Cancel := True;
  CloseButton.Default := True;
  CloseButton.OnClick := CloseClick;
  // Условие лицензии данных Open-Meteo (CC BY 4.0): указать источник
  Credit := TLabel.Create(Self);
  Credit.Parent := Self;
  Credit.SetBounds(Pad, FTop + 6, FormW - 2 * Pad - 110, 20);
  Credit.Text := 'Погода: Open-Meteo.com (CC BY 4.0)';
  Credit.StyledSettings := Credit.StyledSettings - [TStyledSetting.Size, TStyledSetting.FontColor];
  Credit.TextSettings.Font.Size := 11;
  Credit.TextSettings.FontColor := TAlphaColors.Gray;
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
    FCityEdit.Text := FSettings.City;
    {$IFDEF MSWINDOWS}
    FAutostart.IsChecked := AutostartEnabled;
    {$ELSE}
    FAutostart.Enabled := False;
    {$ENDIF}
    if not FSettings.HasPlace then
      FReport.Text := 'Найдите свой город';
    UpdateEnabled;
  finally
    FLoading := False;
  end;
end;

procedure TSettingsForm.UpdateEnabled;
begin
  // В онлайне погоду выбирает прогноз: ручной выбор и демо не нужны
  FWeather.Enabled := not FOnline.IsChecked;
  FDemo.Enabled := not FOnline.IsChecked;
end;

procedure TSettingsForm.ShowReport(const AText: string);
begin
  FReport.Text := AText;
end;

procedure TSettingsForm.FindClick(Sender: TObject);
var
  Name: string;
  Provider: IWeatherProvider;
begin
  Name := Trim(FCityEdit.Text);
  if (Name = '') or (FProvider = nil) then
    Exit;
  FFind.Enabled := False;
  FReport.Text := 'Поиск…';
  Provider := FProvider;
  // Сеть — не в потоке интерфейса: окно не должно замирать
  TThread.CreateAnonymousThread(
    procedure
    var
      Cities: TArray<TCity>;
    begin
      Cities := Provider.FindCities(Name);
      TThread.Queue(nil,
        procedure
        begin
          ShowCities(Cities);
        end);
    end).Start;
end;

procedure TSettingsForm.ShowCities(const ACities: TArray<TCity>);
begin
  FFind.Enabled := True;
  FFound := ACities;
  FLoading := True;
  try
    FCities.Items.Clear;
    for var City in ACities do
      FCities.Items.Add(City.Title);
    FCities.Visible := Length(ACities) > 0;
  finally
    FLoading := False;
  end;
  if Length(ACities) = 0 then
    FReport.Text := 'Не найдено (или нет сети)'
  else
  begin
    FReport.Text := 'Выберите город из списка';
    if Length(ACities) = 1 then
      FCities.ItemIndex := 0;  // единственный — сразу
  end;
end;

procedure TSettingsForm.CitySelected(Sender: TObject);
var
  City: TCity;
begin
  if FLoading or (FCities.ItemIndex < 0) or (FCities.ItemIndex > High(FFound)) then
    Exit;
  City := FFound[FCities.ItemIndex];
  FSettings.City := City.Name;
  FSettings.Latitude := City.Latitude;
  FSettings.Longitude := City.Longitude;
  FCityEdit.Text := City.Name;
  FCities.Visible := False;
  FReport.Text := 'Загрузка погоды…';
  // Выбрал город — значит, хочет настоящую погоду
  FLoading := True;
  try
    FOnline.IsChecked := True;
  finally
    FLoading := False;
  end;
  ControlChanged(Sender);
end;

procedure TSettingsForm.ControlChanged(Sender: TObject);
begin
  if FLoading then
    Exit;
  {$IFDEF MSWINDOWS}
  // Автозапуск хранится в реестре, не в settings.ini: пишем сразу
  if Sender = FAutostart then
  begin
    SetAutostart(FAutostart.IsChecked);
    Exit;
  end;
  {$ENDIF}
  if FOnline.IsChecked then
    FSettings.Mode := wmOnline
  else
    FSettings.Mode := wmOffline;
  UpdateEnabled;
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
