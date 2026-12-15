unit Snowfall.Taskbar;

{ Где на экране лежит панель задач Windows: на её верхней кромке копится сугроб. }

interface

{$IFDEF MSWINDOWS}

uses
  System.Types;

/// Прямоугольник «земли» для сугроба в логических px окна, которое занимает
/// весь основной монитор (AScale — масштаб окна, Handle.Scale).
/// Панель внизу: её прямоугольник. Панель автоскрываемая: полоса нулевой
/// высоты по нижнему краю экрана. Панель сбоку или сверху: False.
function GetTaskbarGround(const AScale: Single; out AGround: TRectF): Boolean;

{$ENDIF MSWINDOWS}

implementation

{$IFDEF MSWINDOWS}

uses
  Winapi.Windows, Winapi.ShellAPI;

function GetTaskbarGround(const AScale: Single; out AGround: TRectF): Boolean;
var
  Data: TAppBarData;
  State: UINT_PTR;
  ScreenW, ScreenH: Integer;
begin
  AGround := TRectF.Empty;
  if AScale <= 0 then
    Exit(False);
  ScreenW := GetSystemMetrics(SM_CXSCREEN);
  ScreenH := GetSystemMetrics(SM_CYSCREEN);

  FillChar(Data, SizeOf(Data), 0);
  Data.cbSize := SizeOf(Data);
  State := SHAppBarMessage(ABM_GETSTATE, Data);
  if (State and ABS_AUTOHIDE) <> 0 then
  begin
    AGround := RectF(0, ScreenH / AScale, ScreenW / AScale, ScreenH / AScale);
    Exit(True);
  end;

  FillChar(Data, SizeOf(Data), 0);
  Data.cbSize := SizeOf(Data);
  if SHAppBarMessage(ABM_GETTASKBARPOS, Data) = 0 then
    Exit(False);
  if Data.uEdge <> ABE_BOTTOM then
    Exit(False);

  AGround := RectF(Data.rc.Left / AScale, Data.rc.Top / AScale,
    Data.rc.Right / AScale, Data.rc.Bottom / AScale);
  Result := True;
end;

{$ENDIF MSWINDOWS}

end.
