unit Snowfall.Tray;

{ Значок в области уведомлений Windows с меню управления.
  Окно снегопада пропускает клики насквозь, поэтому управление живёт здесь. }

interface

{$IFDEF MSWINDOWS}

uses
  Winapi.Windows, Winapi.Messages, Winapi.ShellAPI, System.Classes, System.SysUtils, Havo.Instance;

type
  TTrayCommand = (tcSettings, tcDemo, tcClearDrift, tcPause, tcOffline, tcOnline, tcExit);

  TSnowTray = class
  private const
    WM_TRAY = WM_APP + 1;
  private
    FWnd: HWND;
    FData: TNotifyIconData;
    FIcon: HICON;
    FTaskbarCreated: UINT;
    FPaused: Boolean;
    FOnCommand: TProc<TTrayCommand>;
    FDemo: Boolean;
    FWeatherNames: TArray<string>;
    FWeatherIndex: Integer;
    FOnWeather: TProc<Integer>;
    FOnline: Boolean;
    FInfo: string;
    procedure WndProc(var AMsg: TMessage);
    procedure ShowMenu;
  public
    constructor Create(const AHint: string);
    destructor Destroy; override;
    property Paused: Boolean read FPaused write FPaused;
    /// Подсказка над значком (до 127 символов)
    procedure SetHint(const AHint: string);
    property OnCommand: TProc<TTrayCommand> read FOnCommand write FOnCommand;
    property Demo: Boolean read FDemo write FDemo;
    /// Подменю «Погода»: названия, отмеченная, выбор пользователя
    property WeatherNames: TArray<string> read FWeatherNames write FWeatherNames;
    property WeatherIndex: Integer read FWeatherIndex write FWeatherIndex;
    property OnWeather: TProc<Integer> read FOnWeather write FOnWeather;
    /// Режим для переключателя; строка с погодой сверху меню (пусто — нет)
    property Online: Boolean read FOnline write FOnline;
    property Info: string read FInfo write FInfo;
  end;

{$ENDIF MSWINDOWS}

implementation

{$IFDEF MSWINDOWS}

const
  MenuIds: array[TTrayCommand] of UINT = (1, 2, 3, 4, 5, 6, 7);  // tcOffline и tcOnline — подряд: радио
  WeatherIdBase = 100;

{ TSnowTray }

constructor TSnowTray.Create(const AHint: string);
begin
  inherited Create;
  FWnd := AllocateHWnd(WndProc);
  // Explorer рассылает это сообщение после перезапуска: значок надо добавить заново
  FTaskbarCreated := RegisterWindowMessage('TaskbarCreated');
  FIcon := LoadImage(HInstance, 'MAINICON', IMAGE_ICON,
    GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), LR_DEFAULTCOLOR);

  FillChar(FData, SizeOf(FData), 0);
  FData.cbSize := SizeOf(FData);
  FData.Wnd := FWnd;
  FData.uID := 1;
  FData.uFlags := NIF_ICON or NIF_MESSAGE or NIF_TIP;
  FData.uCallbackMessage := WM_TRAY;
  FData.hIcon := FIcon;
  StrPLCopy(FData.szTip, AHint, Length(FData.szTip) - 1);
  Shell_NotifyIcon(NIM_ADD, @FData);
end;

procedure TSnowTray.SetHint(const AHint: string);
begin
  StrPLCopy(FData.szTip, AHint, Length(FData.szTip) - 1);
  FData.uFlags := NIF_TIP;
  Shell_NotifyIcon(NIM_MODIFY, @FData);
  FData.uFlags := NIF_ICON or NIF_MESSAGE or NIF_TIP;
end;

destructor TSnowTray.Destroy;
begin
  Shell_NotifyIcon(NIM_DELETE, @FData);
  if FIcon <> 0 then
    DestroyIcon(FIcon);
  DeallocateHWnd(FWnd);
  inherited;
end;

procedure TSnowTray.ShowMenu;
const
  Checked: array[Boolean] of UINT = (MF_UNCHECKED, MF_CHECKED);
  Grayed: array[Boolean] of UINT = (0, MF_GRAYED);
var
  Menu, WeatherMenu: HMENU;
  Pos: TPoint;
  Id: UINT;
begin
  Menu := CreatePopupMenu;
  try
    // Сверху — что сейчас за окном (только онлайн); строка не нажимается
    if FInfo <> '' then
    begin
      AppendMenu(Menu, MF_STRING or MF_GRAYED, 0, PChar(FInfo));
      AppendMenu(Menu, MF_SEPARATOR, 0, nil);
    end;

    // Режим — переключатель из двух пунктов
    AppendMenu(Menu, MF_STRING, MenuIds[tcOffline], 'Оффлайн — погоду выбираю сам');
    AppendMenu(Menu, MF_STRING, MenuIds[tcOnline], 'Онлайн — по реальной погоде');
    CheckMenuRadioItem(Menu, MenuIds[tcOffline], MenuIds[tcOnline],
      MenuIds[TTrayCommand(Ord(tcOffline) + Ord(FOnline))], MF_BYCOMMAND);
    AppendMenu(Menu, MF_SEPARATOR, 0, nil);

    // Погода: выбор вручную переводит в оффлайн; подменю уничтожается вместе с Menu
    WeatherMenu := CreatePopupMenu;
    for var I := 0 to High(FWeatherNames) do
      AppendMenu(WeatherMenu, MF_STRING, WeatherIdBase + UINT(I), PChar(FWeatherNames[I]));
    if Length(FWeatherNames) > 0 then
      CheckMenuRadioItem(WeatherMenu, WeatherIdBase, WeatherIdBase + UINT(High(FWeatherNames)),
        WeatherIdBase + UINT(FWeatherIndex), MF_BYCOMMAND);
    AppendMenu(Menu, MF_POPUP, UINT_PTR(WeatherMenu), 'Погода');
    // Демо — только в оффлайне: в онлайне погоду задаёт прогноз
    AppendMenu(Menu, MF_STRING or Checked[FDemo] or Grayed[FOnline], MenuIds[tcDemo],
      'Менять погоду по кругу');
    AppendMenu(Menu, MF_STRING, MenuIds[tcClearDrift], 'Растопить сугроб');
    AppendMenu(Menu, MF_SEPARATOR, 0, nil);

    AppendMenu(Menu, MF_STRING or Checked[FPaused], MenuIds[tcPause], 'Пауза');
    AppendMenu(Menu, MF_STRING, MenuIds[tcSettings], 'Настройки…');
    SetMenuDefaultItem(Menu, MenuIds[tcSettings], 0);
    AppendMenu(Menu, MF_SEPARATOR, 0, nil);
    AppendMenu(Menu, MF_STRING, MenuIds[tcExit], 'Выход');

    GetCursorPos(Pos);
    // Без этого меню не закрывается при клике мимо
    SetForegroundWindow(FWnd);
    Id := UINT(TrackPopupMenu(Menu, TPM_RETURNCMD or TPM_RIGHTBUTTON or TPM_BOTTOMALIGN,
      Pos.X, Pos.Y, 0, FWnd, nil));
    PostMessage(FWnd, WM_NULL, 0, 0);
  finally
    DestroyMenu(Menu);
  end;

  if (Id >= WeatherIdBase) and (Id <= WeatherIdBase + UINT(High(FWeatherNames))) then
  begin
    FWeatherIndex := Id - WeatherIdBase;
    if Assigned(FOnWeather) then
      FOnWeather(FWeatherIndex);
    Exit;
  end;

  if Assigned(FOnCommand) then
    for var Cmd := Low(TTrayCommand) to High(TTrayCommand) do
      if MenuIds[Cmd] = Id then
      begin
        case Cmd of
          tcPause: FPaused := not FPaused;
          tcDemo:  FDemo := not FDemo;
        end;
        FOnCommand(Cmd);
        Break;
      end;
end;

procedure TSnowTray.WndProc(var AMsg: TMessage);
begin
  if AMsg.Msg = WM_TRAY then
  begin
    case AMsg.LParam of
      WM_LBUTTONUP, WM_RBUTTONUP:
        ShowMenu;
    end;
    AMsg.Result := 0;
  end
  else if AMsg.Msg = ShowSettingsMessage then
  begin
    // Второй запуск программы: вместо второго окна погоды — настройки
    if Assigned(FOnCommand) then
      FOnCommand(tcSettings);
    AMsg.Result := 0;
  end
  else if (FTaskbarCreated <> 0) and (AMsg.Msg = FTaskbarCreated) then
  begin
    Shell_NotifyIcon(NIM_ADD, @FData);
    AMsg.Result := 0;
  end
  else
    AMsg.Result := DefWindowProc(FWnd, AMsg.Msg, AMsg.WParam, AMsg.LParam);
end;

{$ENDIF MSWINDOWS}

end.
