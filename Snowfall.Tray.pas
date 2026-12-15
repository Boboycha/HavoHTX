unit Snowfall.Tray;

{ Значок в области уведомлений Windows с меню управления.
  Окно снегопада пропускает клики насквозь, поэтому управление живёт здесь. }

interface

{$IFDEF MSWINDOWS}

uses
  Winapi.Windows, Winapi.Messages, Winapi.ShellAPI, System.Classes, System.SysUtils;

type
  TTrayCommand = (tcSettings, tcPause, tcAddFlake, tcClearDrift, tcExit);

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
    procedure WndProc(var AMsg: TMessage);
    procedure ShowMenu;
  public
    constructor Create(const AHint: string);
    destructor Destroy; override;
    property Paused: Boolean read FPaused write FPaused;
    property OnCommand: TProc<TTrayCommand> read FOnCommand write FOnCommand;
  end;

{$ENDIF MSWINDOWS}

implementation

{$IFDEF MSWINDOWS}

const
  MenuIds: array[TTrayCommand] of UINT = (5, 1, 2, 3, 4);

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
var
  Menu: HMENU;
  Pos: TPoint;
  Id: UINT;
begin
  Menu := CreatePopupMenu;
  try
    AppendMenu(Menu, MF_STRING, MenuIds[tcSettings], 'Настройки…');
    SetMenuDefaultItem(Menu, MenuIds[tcSettings], 0);
    AppendMenu(Menu, MF_SEPARATOR, 0, nil);
    AppendMenu(Menu, MF_STRING or Checked[FPaused], MenuIds[tcPause], 'Пауза');
    AppendMenu(Menu, MF_STRING, MenuIds[tcAddFlake], 'Добавить снежинку');
    AppendMenu(Menu, MF_STRING, MenuIds[tcClearDrift], 'Растопить сугроб');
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

  if Assigned(FOnCommand) then
    for var Cmd := Low(TTrayCommand) to High(TTrayCommand) do
      if MenuIds[Cmd] = Id then
      begin
        if Cmd = tcPause then
          FPaused := not FPaused;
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
