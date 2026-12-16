unit Havo.Audio.Wasapi;

// Вывод звука через WASAPI (общий режим) напрямую, без посредников.
// Буфер длинный (300 мс), поток просыпается раз в 70 мс и доливает свободное
// место: ~14 пробуждений в секунду вместо ~100 по событию устройства.
// Задержка для погоды не важна. При ошибке (наушники выдернули, устройство
// сменилось) поток переоткрывает устройство по умолчанию через 2 с.

interface

{$IFDEF MSWINDOWS}
uses
  System.Classes, Winapi.Windows, Havo.Audio;

type
  TWasapiOutput = class(TAudioOutput)
  private
    FThread: TThread;
  public
    destructor Destroy; override;
    procedure Start; override;
    procedure Stop; override;
    function Running: Boolean; override;
  end;
{$ENDIF}

implementation

{$IFDEF MSWINDOWS}
uses
  System.SysUtils, Winapi.ActiveX, Winapi.MMSystem;

// Объявлений WASAPI в RTL нет — только нужные методы, порядок как в mmdeviceapi.h / audioclient.h
type
  IMMDevice = interface(IUnknown)
    ['{D666063F-1587-4E43-81F1-B948E807363F}']
    function Activate(const iid: TGUID; dwClsCtx: DWORD; pActivationParams: Pointer; out ppInterface): HResult; stdcall;
    function OpenPropertyStore(stgmAccess: DWORD; out ppProperties: IUnknown): HResult; stdcall;
    function GetId(out ppstrId: PWideChar): HResult; stdcall;
    function GetState(out pdwState: DWORD): HResult; stdcall;
  end;

  IMMDeviceEnumerator = interface(IUnknown)
    ['{A95664D2-9614-4F35-A746-DE8DB63617E6}']
    function EnumAudioEndpoints(dataFlow: Integer; dwStateMask: DWORD; out ppDevices: IUnknown): HResult; stdcall;
    function GetDefaultAudioEndpoint(dataFlow, role: Integer; out ppEndpoint: IMMDevice): HResult; stdcall;
  end;

  IAudioClient = interface(IUnknown)
    ['{1CB9AD4C-DBFA-4C32-B178-C2F568A703B2}']
    function Initialize(ShareMode: Integer; StreamFlags: DWORD; hnsBufferDuration, hnsPeriodicity: Int64;
      pFormat: PWaveFormatEx; AudioSessionGuid: PGUID): HResult; stdcall;
    function GetBufferSize(out pNumBufferFrames: UINT32): HResult; stdcall;
    function GetStreamLatency(out phnsLatency: Int64): HResult; stdcall;
    function GetCurrentPadding(out pNumPaddingFrames: UINT32): HResult; stdcall;
    function IsFormatSupported(ShareMode: Integer; pFormat: PWaveFormatEx; out ppClosestMatch: PWaveFormatEx): HResult; stdcall;
    function GetMixFormat(out ppDeviceFormat: PWaveFormatEx): HResult; stdcall;
    function GetDevicePeriod(out phnsDefaultDevicePeriod, phnsMinimumDevicePeriod: Int64): HResult; stdcall;
    function Start: HResult; stdcall;
    function Stop: HResult; stdcall;
    function Reset: HResult; stdcall;
    function SetEventHandle(eventHandle: THandle): HResult; stdcall;
    function GetService(const riid: TGUID; out ppv): HResult; stdcall;
  end;

  IAudioRenderClient = interface(IUnknown)
    ['{F294ACFC-3146-4483-A7BF-ADDCA7C260E2}']
    function GetBuffer(NumFramesRequested: UINT32; out ppData: PByte): HResult; stdcall;
    function ReleaseBuffer(NumFramesWritten: UINT32; dwFlags: DWORD): HResult; stdcall;
  end;

const
  CLSID_MMDeviceEnumerator: TGUID = '{BCDE0395-E52F-467C-8E3D-C4579291692E}';
  eRender = 0;
  eConsole = 0;
  AUDCLNT_SHAREMODE_SHARED = 0;
  // Windows сама переведёт наш float 48 кГц в формат устройства
  AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM = $80000000;
  AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY = $08000000;
  WAVE_FORMAT_IEEE_FLOAT = 3;
  BufferHns = 300 * 10000;   // 300 мс в единицах по 100 нс
  WakeMs = 70;
  RetryMs = 2000;

type
  TRenderThread = class(TThread)
  private
    FMixer: TAudioMixer;
    FWake: THandle;          // будит поток раньше срока при остановке
    function Play: Boolean;
  protected
    procedure Execute; override;
    procedure TerminatedSet; override;
  public
    constructor Create(const AMixer: TAudioMixer);
    destructor Destroy; override;
  end;

{ TRenderThread }

constructor TRenderThread.Create(const AMixer: TAudioMixer);
begin
  FMixer := AMixer;
  FWake := CreateEvent(nil, False, False, nil);
  inherited Create(False);
end;

destructor TRenderThread.Destroy;
begin
  inherited;                 // ждёт завершения Execute
  CloseHandle(FWake);
end;

procedure TRenderThread.TerminatedSet;
begin
  SetEvent(FWake);
end;

function TRenderThread.Play: Boolean;
var
  Enumerator: IMMDeviceEnumerator;
  Device: IMMDevice;
  Client: IAudioClient;
  Render: IAudioRenderClient;
  Format: TWaveFormatEx;
  BufferFrames, Padding, FreeFrames: UINT32;
  Data: PByte;
begin
  Result := False;
  if Failed(CoCreateInstance(CLSID_MMDeviceEnumerator, nil, CLSCTX_ALL, IMMDeviceEnumerator, Enumerator))
    or Failed(Enumerator.GetDefaultAudioEndpoint(eRender, eConsole, Device))
    or Failed(Device.Activate(IAudioClient, CLSCTX_ALL, nil, Client)) then
    Exit;
  Format := Default(TWaveFormatEx);
  Format.wFormatTag := WAVE_FORMAT_IEEE_FLOAT;
  Format.nChannels := 2;
  Format.nSamplesPerSec := FMixer.SampleRate;
  Format.wBitsPerSample := 32;
  Format.nBlockAlign := Format.nChannels * Format.wBitsPerSample div 8;
  Format.nAvgBytesPerSec := Format.nSamplesPerSec * Format.nBlockAlign;
  if Failed(Client.Initialize(AUDCLNT_SHAREMODE_SHARED,
      AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM or AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
      BufferHns, 0, @Format, nil))
    or Failed(Client.GetBufferSize(BufferFrames))
    or Failed(Client.GetService(IAudioRenderClient, Render)) then
    Exit;
  // Полный буфер до старта, чтобы не начать с тишины
  if Succeeded(Render.GetBuffer(BufferFrames, Data)) then
  begin
    FMixer.Fill(System.PSingle(Data), BufferFrames);
    Render.ReleaseBuffer(BufferFrames, 0);
  end;
  if Failed(Client.Start) then
    Exit;
  Result := True;
  while not Terminated do
  begin
    WaitForSingleObject(FWake, WakeMs);
    if Terminated then
      Break;
    if Failed(Client.GetCurrentPadding(Padding)) then
    begin
      Result := False;       // устройство пропало — переоткроем
      Break;
    end;
    FreeFrames := BufferFrames - Padding;
    if (FreeFrames > 0) and Succeeded(Render.GetBuffer(FreeFrames, Data)) then
    begin
      FMixer.Fill(System.PSingle(Data), FreeFrames);
      Render.ReleaseBuffer(FreeFrames, 0);
    end;
  end;
  Client.Stop;
end;

procedure TRenderThread.Execute;
begin
  NameThreadForDebugging('HavoHTX audio');
  CoInitializeEx(nil, COINIT_MULTITHREADED);
  try
    while not Terminated do
    begin
      try
        if Play and Terminated then
          Break;
      except
        // звук — не повод ронять программу; попробуем позже
      end;
      WaitForSingleObject(FWake, RetryMs);
    end;
  finally
    CoUninitialize;
  end;
end;

{ TWasapiOutput }

destructor TWasapiOutput.Destroy;
begin
  Stop;
  inherited;
end;

function TWasapiOutput.Running: Boolean;
begin
  Result := FThread <> nil;
end;

procedure TWasapiOutput.Start;
begin
  if FThread = nil then
    FThread := TRenderThread.Create(FMixer);
end;

procedure TWasapiOutput.Stop;
begin
  if FThread = nil then
    Exit;
  FThread.Terminate;
  FThread.Free;              // ждёт выхода потока
  FThread := nil;
end;
{$ENDIF}

end.
