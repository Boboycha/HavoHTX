unit Havo.MacMenu;

interface

uses
  Macapi.AppKit, Macapi.Foundation, Macapi.ObjectiveC, Weather.Presets;

const
  cmdPause = -1;
  cmdDemo = -2;
  cmdClear = -3;
  cmdSettings = -4;
  cmdExit = -5;

type
  THavoCommand = procedure(ATag: Integer) of object;

  IHavoMenuTarget = interface(IObjectiveC)
    ['{6B7B74D7-83C9-471F-8969-22D0DDA6536B}']
    procedure havoCommand(sender: Pointer); cdecl;
  end;

  THavoMacMenu = class(TOCLocal, IHavoMenuTarget)
  private
    FCommand: THavoCommand;
    FBar: NSStatusBar;
    FStatus: NSStatusItem;
    FMenu: NSMenu;
    FPause, FDemo: NSMenuItem;
    FWeather: array[TWeatherPreset] of NSMenuItem;
    function Add(const AText: string; ATag: Integer): NSMenuItem;
    procedure Separator;
  public
    constructor Create(ACommand: THavoCommand);
    destructor Destroy; override;
    procedure havoCommand(sender: Pointer); cdecl;
    procedure Sync(APreset: TWeatherPreset; APaused, ADemo, AOnline: Boolean);
  end;

implementation

uses
  Macapi.Helpers, Macapi.ObjCRuntime, FMX.Forms;

function THavoMacMenu.Add(const AText: string; ATag: Integer): NSMenuItem;
begin
  Result := FMenu.addItemWithTitle(StrToNSStr(AText), sel_getUid('havoCommand:'), StrToNSStr(''));
  Result.setTag(ATag);
  Result.setTarget(GetObjectID);
end;

procedure THavoMacMenu.Separator;
begin
  FMenu.addItem(TNSMenuItem.Wrap(TNSMenuItem.OCClass.separatorItem));
end;

constructor THavoMacMenu.Create(ACommand: THavoCommand);
begin
  inherited Create;
  FCommand := ACommand;
  FBar := TNSStatusBar.Wrap(TNSStatusBar.OCClass.systemStatusBar);
  FStatus := FBar.statusItemWithLength(NSVariableStatusItemLength);
  FStatus.retain;
  FStatus.setTitle(StrToNSStr('Havo'));
  FStatus.setToolTip(StrToNSStr('HavoHTX'));
  FMenu := TNSMenu.Create;
  FMenu.setAutoenablesItems(False);
  FPause := Add('Пауза', cmdPause);
  FDemo := Add('Демонстрация', cmdDemo);
  Separator;
  for var Preset := Low(TWeatherPreset) to High(TWeatherPreset) do
    FWeather[Preset] := Add(PresetNames[Preset], Ord(Preset));
  Separator;
  Add('Очистить сугробы', cmdClear);
  Add('Настройки…', cmdSettings);
  Separator;
  Add('Завершить HavoHTX', cmdExit);
  FStatus.setMenu(FMenu);
end;

destructor THavoMacMenu.Destroy;
begin
  if FStatus <> nil then
  begin
    FStatus.setMenu(nil);
    FBar.removeStatusItem(FStatus);
    FStatus.release;
  end;
  if FMenu <> nil then
    FMenu.release;
  inherited;
end;

procedure THavoMacMenu.havoCommand(sender: Pointer);
begin
  try
    FCommand(TNSMenuItem.Wrap(sender).tag);
  except
    Application.HandleException(Self);
  end;
end;

procedure THavoMacMenu.Sync(APreset: TWeatherPreset; APaused, ADemo, AOnline: Boolean);
begin
  if APaused then
    FPause.setTitle(StrToNSStr('Продолжить'))
  else
    FPause.setTitle(StrToNSStr('Пауза'));
  FDemo.setState(Ord(ADemo));
  for var Preset := Low(TWeatherPreset) to High(TWeatherPreset) do
    FWeather[Preset].setState(Ord((Preset = APreset) and not AOnline));
end;

end.
