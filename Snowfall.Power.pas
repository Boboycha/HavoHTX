unit Snowfall.Power;

// Когда рисовать незачем и когда беречь батарею. Блокировка, экран и питание
// приходят событиями Windows в скрытое окно; о полноэкранных приложениях
// событий нет, их опрашивает вызывающий через CheckBusy (раз в секунду).

interface

{$IFDEF MSWINDOWS}
uses
  System.Classes, Winapi.Windows, Winapi.Messages;

type
  TPowerWatcher = class
  private
    FWnd: HWND;
    FDisplayNotify: HPOWERNOTIFY;
    FSourceNotify: HPOWERNOTIFY;
    FDisplayOff: Boolean;
    FLocked: Boolean;
    FBusy: Boolean;
    FOnBattery: Boolean;
    FOnChange: TNotifyEvent;
    procedure WndProc(var AMsg: TMessage);
    procedure PowerSetting(const ASetting: PPowerBroadcastSetting);
    procedure Changed;
  public
    constructor Create;
    destructor Destroy; override;
    procedure CheckBusy;
    // Полноэкранное приложение, презентация, блокировка или выключенный экран
    function Away: Boolean;
    property OnBattery: Boolean read FOnBattery;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
  end;
{$ENDIF}

implementation

{$IFDEF MSWINDOWS}
uses
  System.SysUtils, Winapi.ShellAPI, Winapi.WTSApi32, Winapi.MultiMon;

// Активное окно чужого процесса закрывает весь свой монитор (рабочий стол не в счёт)
function ForegroundFullScreen: Boolean;
var
  Wnd: HWND;
  Pid: DWORD;
  ClassName: array[0..31] of Char;
  WndRect: TRect;
  Info: TMonitorInfo;
begin
  Result := False;
  Wnd := GetForegroundWindow;
  if Wnd = 0 then
    Exit;
  GetWindowThreadProcessId(Wnd, Pid);
  if Pid = GetCurrentProcessId then
    Exit;
  GetClassName(Wnd, ClassName, Length(ClassName));
  if (ClassName = 'Progman') or (ClassName = 'WorkerW') then
    Exit;
  Info.cbSize := SizeOf(Info);
  if not GetWindowRect(Wnd, WndRect)
    or not GetMonitorInfo(MonitorFromWindow(Wnd, MONITOR_DEFAULTTONEAREST), @Info) then
    Exit;
  Result := (WndRect.Left <= Info.rcMonitor.Left) and (WndRect.Top <= Info.rcMonitor.Top)
    and (WndRect.Right >= Info.rcMonitor.Right) and (WndRect.Bottom >= Info.rcMonitor.Bottom);
end;

{ TPowerWatcher }

constructor TPowerWatcher.Create;
begin
  inherited Create;
  FWnd := AllocateHWnd(WndProc);
  // Сразу после регистрации Windows присылает текущие значения
  FDisplayNotify := RegisterPowerSettingNotification(FWnd, GUID_CONSOLE_DISPLAY_STATE,
    DEVICE_NOTIFY_WINDOW_HANDLE);
  FSourceNotify := RegisterPowerSettingNotification(FWnd, GUID_ACDC_POWER_SOURCE,
    DEVICE_NOTIFY_WINDOW_HANDLE);
  WTSRegisterSessionNotification(FWnd, NOTIFY_FOR_THIS_SESSION);
end;

destructor TPowerWatcher.Destroy;
begin
  WTSUnRegisterSessionNotification(FWnd);
  if FSourceNotify <> nil then
    UnregisterPowerSettingNotification(FSourceNotify);
  if FDisplayNotify <> nil then
    UnregisterPowerSettingNotification(FDisplayNotify);
  DeallocateHWnd(FWnd);
  inherited;
end;

function TPowerWatcher.Away: Boolean;
begin
  Result := FDisplayOff or FLocked or FBusy;
end;

procedure TPowerWatcher.Changed;
begin
  if Assigned(FOnChange) then
    FOnChange(Self);
end;

procedure TPowerWatcher.CheckBusy;
var
  State: QUERY_USER_NOTIFICATION_STATE;
  Busy: Boolean;
begin
  if SHQueryUserNotificationState(State) <> S_OK then
    Exit;
  // NOT_PRESENT — заставка или чужой сеанс; остальные — игра, видео, презентация.
  // BUSY Windows ставит и из-за нашего же окна на весь экран — проверяем сами
  Busy := (State in [QUNS_NOT_PRESENT, QUNS_RUNNING_D3D_FULL_SCREEN, QUNS_PRESENTATION_MODE])
    or ((State = QUNS_BUSY) and ForegroundFullScreen);
  if Busy <> FBusy then
  begin
    FBusy := Busy;
    Changed;
  end;
end;

procedure TPowerWatcher.PowerSetting(const ASetting: PPowerBroadcastSetting);
var
  Value: DWORD;
begin
  if ASetting.DataLength < SizeOf(DWORD) then
    Exit;
  Value := PDWORD(@ASetting.Data)^;
  if IsEqualGUID(ASetting.PowerSetting, GUID_CONSOLE_DISPLAY_STATE) then
    FDisplayOff := Value = 0         // 0 — выключен, 1 — включён, 2 — притушен
  else if IsEqualGUID(ASetting.PowerSetting, GUID_ACDC_POWER_SOURCE) then
    FOnBattery := Value <> 0          // 0 — сеть, 1 — батарея, 2 — ИБП
  else
    Exit;
  Changed;
end;

procedure TPowerWatcher.WndProc(var AMsg: TMessage);
begin
  case AMsg.Msg of
    WM_POWERBROADCAST:
      begin
        if AMsg.WParam = PBT_POWERSETTINGCHANGE then
          PowerSetting(PPowerBroadcastSetting(AMsg.LParam));
        AMsg.Result := 1;
      end;
    WM_WTSSESSION_CHANGE:
      begin
        case AMsg.WParam of
          WTS_SESSION_LOCK:   FLocked := True;
          WTS_SESSION_UNLOCK: FLocked := False;
        end;
        Changed;
      end;
  else
    AMsg.Result := DefWindowProc(FWnd, AMsg.Msg, AMsg.WParam, AMsg.LParam);
  end;
end;
{$ENDIF}

end.
