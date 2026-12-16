unit Weather.Online;

// Онлайн-режим: настоящая погода и качество воздуха от Open-Meteo
// (бесплатно, без ключа). Город выбирается поиском, место по IP не
// определяется. Обновление — в своём потоке раз в 20 минут, без TTimer;
// результат передаётся в поток интерфейса через TThread.Queue.

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, Weather.Presets;

type
  TCity = record
    Name, Region, Country: string;
    Latitude, Longitude: Double;
    function Title: string;
  end;

  IWeatherProvider = interface
    ['{4C3A7E52-9B1D-4F06-8E2A-6D51B7A0C913}']
    /// Погода и воздух сейчас; False — сеть или сервис недоступны
    function Fetch(const ALatitude, ALongitude: Double; out AReport: TWeatherReport): Boolean;
    function FindCities(const AName: string): TArray<TCity>;
  end;

  TOpenMeteoProvider = class(TInterfacedObject, IWeatherProvider)
  private
    function GetJson(const AUrl: string): string;
  public
    function Fetch(const ALatitude, ALongitude: Double; out AReport: TWeatherReport): Boolean;
    function FindCities(const AName: string): TArray<TCity>;
  end;

  TWeatherUpdater = class
  public const
    Period = 20 * 60;      // с между обновлениями: данные Open-Meteo меняются раз в 15 мин
    RetryPeriod = 5 * 60;  // с до повтора после ошибки
  private
    FProvider: IWeatherProvider;
    FOnReport: TProc<TWeatherReport>;
    FThread: TThread;
    FWake: TEvent;
    FLock: TObject;
    FLatitude, FLongitude: Double;
    FHasPlace: Boolean;
    procedure Run;
    procedure Post(const AReport: TWeatherReport);
  public
    constructor Create(const AProvider: IWeatherProvider; const AOnReport: TProc<TWeatherReport>);
    destructor Destroy; override;
    /// Задать место и обновить сразу
    procedure SetPlace(const ALatitude, ALongitude: Double);
    /// Перестать обновлять (оффлайн)
    procedure Clear;
  end;

/// Описание погоды по коду WMO, по-русски
function WeatherCodeText(const ACode: Integer): string;

/// Последний ответ хранится рядом с настройками: при запуске погода сразу настоящая
procedure SaveReportCache(const AReport: TWeatherReport; const ALatitude, ALongitude: Double);
function LoadReportCache(const ALatitude, ALongitude: Double; out AReport: TWeatherReport): Boolean;

implementation

uses
  System.Math, System.DateUtils, System.IniFiles, System.IOUtils, System.JSON, System.NetEncoding,
  System.Net.HttpClient, System.Net.URLClient, Havo.Settings;

const
  CacheMaxAge = 3;         // ч: более старый кэш не показываем

function Num(const AValue: Double): string;
begin
  Result := FormatFloat('0.####', AValue, TFormatSettings.Invariant);
end;

function WeatherCodeText(const ACode: Integer): string;
begin
  case ACode of
    0: Result := 'ясно';
    1: Result := 'малооблачно';
    2: Result := 'переменная облачность';
    3: Result := 'пасмурно';
    45, 48: Result := 'туман';
    51..55: Result := 'морось';
    56, 57: Result := 'ледяная морось';
    61..65: Result := 'дождь';
    66, 67: Result := 'ледяной дождь';
    71..75: Result := 'снег';
    77: Result := 'снежные зёрна';
    80..82: Result := 'ливень';
    85, 86: Result := 'снегопад';
    95: Result := 'гроза';
    96, 99: Result := 'гроза с градом';
  else
    Result := '';
  end;
end;

{ TCity }

function TCity.Title: string;
begin
  Result := Name;
  if (Region <> '') and (Region <> Name) then
    Result := Result + ', ' + Region;
  if Country <> '' then
    Result := Result + ', ' + Country;
end;

{ TOpenMeteoProvider }

function TOpenMeteoProvider.GetJson(const AUrl: string): string;
var
  Client: THTTPClient;
  Response: IHTTPResponse;
begin
  Result := '';
  Client := THTTPClient.Create;
  try
    Client.ConnectionTimeout := 10000;
    Client.ResponseTimeout := 15000;
    Client.UserAgent := 'HavoHTX';
    try
      Response := Client.Get(AUrl);
      if Response.StatusCode = 200 then
        Result := Response.ContentAsString(TEncoding.UTF8);
    except
      on ENetException do
        Result := '';      // нет сети — не ошибка программы
    end;
  finally
    Client.Free;
  end;
end;

function TOpenMeteoProvider.Fetch(const ALatitude, ALongitude: Double; out AReport: TWeatherReport): Boolean;
var
  Json: TJSONValue;
  Place: string;
  Value: Double;
  Code, Day, Aqi: Integer;
begin
  Result := False;
  AReport := Default(TWeatherReport);
  AReport.Aqi := -1;
  AReport.Pm25 := -1;
  AReport.Pm10 := -1;
  AReport.Dust := -1;
  Place := 'latitude=' + Num(ALatitude) + '&longitude=' + Num(ALongitude);
  Json := TJSONObject.ParseJSONValue(GetJson('https://api.open-meteo.com/v1/forecast?' + Place +
    '&current=temperature_2m,weather_code,wind_speed_10m,is_day&wind_speed_unit=kmh'));
  if Json = nil then
    Exit;
  try
    if not (Json.TryGetValue<Double>('current.temperature_2m', Value)
      and Json.TryGetValue<Integer>('current.weather_code', Code)) then
      Exit;
    AReport.Temperature := Value;
    AReport.WeatherCode := Code;
    if Json.TryGetValue<Double>('current.wind_speed_10m', Value) then
      AReport.WindSpeed := Value;
    AReport.IsDay := not Json.TryGetValue<Integer>('current.is_day', Day) or (Day <> 0);
  finally
    Json.Free;
  end;
  // Воздух — отдельный сервис; без него погода всё равно годится
  Json := TJSONObject.ParseJSONValue(GetJson('https://air-quality-api.open-meteo.com/v1/air-quality?' +
    Place + '&current=us_aqi,pm2_5,pm10,dust'));
  if Json <> nil then
    try
      if Json.TryGetValue<Integer>('current.us_aqi', Aqi) then
        AReport.Aqi := Aqi;
      if Json.TryGetValue<Double>('current.pm2_5', Value) then
        AReport.Pm25 := Value;
      if Json.TryGetValue<Double>('current.pm10', Value) then
        AReport.Pm10 := Value;
      if Json.TryGetValue<Double>('current.dust', Value) then
        AReport.Dust := Value;
    finally
      Json.Free;
    end;
  AReport.Time := Now;
  Result := True;
end;

function TOpenMeteoProvider.FindCities(const AName: string): TArray<TCity>;
var
  Json: TJSONValue;
  Items: TJSONArray;
  City: TCity;
begin
  Result := nil;
  if Trim(AName) = '' then
    Exit;
  Json := TJSONObject.ParseJSONValue(GetJson('https://geocoding-api.open-meteo.com/v1/search?name=' +
    TNetEncoding.URL.Encode(Trim(AName)) + '&count=8&language=ru&format=json'));
  if Json = nil then
    Exit;
  try
    if not Json.TryGetValue<TJSONArray>('results', Items) then
      Exit;
    for var Item in Items do
    begin
      City := Default(TCity);
      if not (Item.TryGetValue<string>('name', City.Name)
        and Item.TryGetValue<Double>('latitude', City.Latitude)
        and Item.TryGetValue<Double>('longitude', City.Longitude)) then
        Continue;
      Item.TryGetValue<string>('admin1', City.Region);
      Item.TryGetValue<string>('country', City.Country);
      Result := Result + [City];
    end;
  finally
    Json.Free;
  end;
end;

{ TWeatherUpdater }

constructor TWeatherUpdater.Create(const AProvider: IWeatherProvider; const AOnReport: TProc<TWeatherReport>);
begin
  inherited Create;
  FProvider := AProvider;
  FOnReport := AOnReport;
  FLock := TObject.Create;
  FWake := TEvent.Create(nil, False, False, '');
  FThread := TThread.CreateAnonymousThread(Run);
  FThread.FreeOnTerminate := False;
  FThread.Start;
end;

destructor TWeatherUpdater.Destroy;
begin
  FThread.Terminate;
  FWake.SetEvent;
  FThread.WaitFor;         // запрос в полёте прервётся по таймауту клиента
  TThread.RemoveQueuedEvents(FThread);
  FThread.Free;
  FWake.Free;
  FLock.Free;
  inherited;
end;

procedure TWeatherUpdater.SetPlace(const ALatitude, ALongitude: Double);
begin
  TMonitor.Enter(FLock);
  try
    FLatitude := ALatitude;
    FLongitude := ALongitude;
    FHasPlace := True;
  finally
    TMonitor.Exit(FLock);
  end;
  FWake.SetEvent;
end;

procedure TWeatherUpdater.Clear;
begin
  TMonitor.Enter(FLock);
  try
    FHasPlace := False;
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TWeatherUpdater.Post(const AReport: TWeatherReport);
begin
  // Отдельный метод: замыкание захватит копию отчёта, а не переменную цикла
  TThread.Queue(FThread,
    procedure
    begin
      if Assigned(FOnReport) then
        FOnReport(AReport);
    end);
end;

procedure TWeatherUpdater.Run;
var
  HasPlace: Boolean;
  Latitude, Longitude: Double;
  Report: TWeatherReport;
  Wait: Cardinal;
begin
  while not TThread.CheckTerminated do
  begin
    TMonitor.Enter(FLock);
    try
      HasPlace := FHasPlace;
      Latitude := FLatitude;
      Longitude := FLongitude;
    finally
      TMonitor.Exit(FLock);
    end;
    Wait := INFINITE;      // места нет — спим, пока не зададут
    if HasPlace then
      if FProvider.Fetch(Latitude, Longitude, Report) then
      begin
        Wait := Period * 1000;
        Post(Report);
      end
      else
        Wait := RetryPeriod * 1000;
    if TThread.CheckTerminated then
      Break;
    FWake.WaitFor(Wait);
  end;
end;

{ Кэш }

function CacheFileName: string;
begin
  Result := TPath.Combine(ExtractFilePath(TSettings.FileName), 'report.ini');
end;

procedure SaveReportCache(const AReport: TWeatherReport; const ALatitude, ALongitude: Double);
var
  Ini: TMemIniFile;
begin
  Ini := TMemIniFile.Create(CacheFileName, TEncoding.UTF8);
  try
    Ini.WriteString('Report', 'Place', Num(ALatitude) + ',' + Num(ALongitude));
    Ini.WriteString('Report', 'Time', DateToISO8601(AReport.Time, False));
    Ini.WriteInteger('Report', 'Code', AReport.WeatherCode);
    Ini.WriteString('Report', 'Wind', Num(AReport.WindSpeed));
    Ini.WriteString('Report', 'Temperature', Num(AReport.Temperature));
    Ini.WriteInteger('Report', 'Aqi', AReport.Aqi);
    Ini.WriteString('Report', 'Pm25', Num(AReport.Pm25));
    Ini.WriteString('Report', 'Pm10', Num(AReport.Pm10));
    Ini.WriteString('Report', 'Dust', Num(AReport.Dust));
    Ini.WriteBool('Report', 'Day', AReport.IsDay);
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
end;

function LoadReportCache(const ALatitude, ALongitude: Double; out AReport: TWeatherReport): Boolean;
var
  Ini: TMemIniFile;

  function F(const AKey: string; const ADefault: Single): Single;
  begin
    Result := StrToFloatDef(Ini.ReadString('Report', AKey, ''), ADefault, TFormatSettings.Invariant);
  end;

begin
  Result := False;
  AReport := Default(TWeatherReport);
  if not FileExists(CacheFileName) then
    Exit;
  Ini := TMemIniFile.Create(CacheFileName, TEncoding.UTF8);
  try
    // Кэш другого города или слишком старый не годится
    if Ini.ReadString('Report', 'Place', '') <> Num(ALatitude) + ',' + Num(ALongitude) then
      Exit;
    if not TryISO8601ToDate(Ini.ReadString('Report', 'Time', ''), AReport.Time, False)
      or (HoursBetween(Now, AReport.Time) >= CacheMaxAge) then
      Exit;
    AReport.WeatherCode := Ini.ReadInteger('Report', 'Code', 0);
    AReport.WindSpeed := F('Wind', 0);
    AReport.Temperature := F('Temperature', 0);
    AReport.Aqi := Ini.ReadInteger('Report', 'Aqi', -1);
    AReport.Pm25 := F('Pm25', -1);
    AReport.Pm10 := F('Pm10', -1);
    AReport.Dust := F('Dust', -1);
    AReport.IsDay := Ini.ReadBool('Report', 'Day', True);
    Result := True;
  finally
    Ini.Free;
  end;
end;

end.
