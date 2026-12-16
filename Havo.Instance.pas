unit Havo.Instance;

// Один экземпляр программы и автозапуск вместе с Windows.
// Второй запуск не создаёт второе окно погоды поверх первого, а просит
// первый экземпляр показать настройки и сразу выходит.

interface

{$IFDEF MSWINDOWS}
/// True — мы первые; иначе первый экземпляр уже попросили показать настройки
function AcquireSingleInstance: Boolean;

/// Сообщение «покажи настройки» от второго запуска (ловит окно трея)
function ShowSettingsMessage: Cardinal;

/// Автозапуск: значение в HKCU\...\Run — единственный источник правды
function AutostartEnabled: Boolean;
procedure SetAutostart(const AEnabled: Boolean);
{$ENDIF}

implementation

{$IFDEF MSWINDOWS}
uses
  System.SysUtils, System.Win.Registry, Winapi.Windows;

const
  MutexName = 'Local\HavoHTX.SingleInstance';
  RunKey = 'Software\Microsoft\Windows\CurrentVersion\Run';
  RunValue = 'HavoHTX';

var
  GMutex: THandle;
  GShowSettings: Cardinal;

function ShowSettingsMessage: Cardinal;
begin
  if GShowSettings = 0 then
    GShowSettings := RegisterWindowMessage('HavoHTX.ShowSettings');
  Result := GShowSettings;
end;

function AcquireSingleInstance: Boolean;
begin
  // Мьютекс живёт до конца процесса: его закроет система
  GMutex := CreateMutex(nil, False, MutexName);
  Result := (GMutex <> 0) and (GetLastError <> ERROR_ALREADY_EXISTS);
  if not Result then
    // Окно трея первого экземпляра скрыто, но верхнего уровня — сообщение дойдёт
    PostMessage(HWND_BROADCAST, ShowSettingsMessage, 0, 0);
end;

function RunCommand: string;
begin
  Result := '"' + ParamStr(0) + '"';
end;

function AutostartEnabled: Boolean;
var
  Reg: TRegistry;
begin
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    // Включено, только если путь — к этому exe: папку могли перенести
    Result := Reg.OpenKeyReadOnly(RunKey) and Reg.ValueExists(RunValue)
      and SameText(Reg.ReadString(RunValue), RunCommand);
  finally
    Reg.Free;
  end;
end;

procedure SetAutostart(const AEnabled: Boolean);
var
  Reg: TRegistry;
begin
  Reg := TRegistry.Create(KEY_READ or KEY_WRITE);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if not Reg.OpenKey(RunKey, True) then
      Exit;
    if AEnabled then
      Reg.WriteString(RunValue, RunCommand)
    else if Reg.ValueExists(RunValue) then
      Reg.DeleteValue(RunValue);
  finally
    Reg.Free;
  end;
end;
{$ENDIF}

end.
