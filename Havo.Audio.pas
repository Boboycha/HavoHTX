unit Havo.Audio;

// Звуковой движок без привязки к системе: петли, синтезированные заранее,
// и микшер, который только складывает их с громкостью. Вывод на устройство —
// сменный (TAudioOutput): на Windows — WASAPI, на других системах потом miniaudio.
//
// Потоки: громкости и запуски пишет поток интерфейса, Fill зовёт звуковой
// поток. Обмен — выровненными 32-битными полями (атомарны на x64 и ARM64),
// без блокировок: звуковой поток не должен ждать интерфейс.

interface

type
  /// Готовый звук: стерео, float, чередование L R
  TAudioClip = class
  private
    FData: TArray<Single>;
    FFrames: Integer;
  public
    constructor Create(const AData: TArray<Single>);
    property Frames: Integer read FFrames;
  end;

  TAudioMixer = class
  private type
    TVoice = record
      Clip: TAudioClip;
      Looped: Boolean;
      Position: Integer;
      Gain: Single;          // текущая, ведёт звуковой поток
      Target: Single;        // желаемая, пишет интерфейс
      Request: Integer;      // счётчик запусков разового звука (пишет интерфейс)
      Served: Integer;       // сколько запусков уже начато (пишет звуковой поток)
      Playing: Boolean;
    end;
  private const
    FadeSeconds = 1.5;       // громкость петли меняется плавно, без щелчков
  private
    FSampleRate: Integer;
    FVoices: TArray<TVoice>;
    FVolume: Single;
  public
    constructor Create(const ASampleRate: Integer);
    destructor Destroy; override;
    /// Голоса добавляются до запуска вывода; микшер владеет звуками
    function AddLoop(const AClip: TAudioClip): Integer;
    function AddOneShot(const AClip: TAudioClip): Integer;
    procedure SetGain(const AVoice: Integer; const AGain: Single);
    /// Разовый звук с начала, с громкостью AGain
    procedure Trigger(const AVoice: Integer; const AGain: Single);
    /// Звуковой поток: заполнить AFrames стерео-кадров
    procedure Fill(const AOut: PSingle; const AFrames: Integer);
    /// Всё затихло: вывод можно закрыть
    function Silent: Boolean;
    property SampleRate: Integer read FSampleRate;
    property Volume: Single read FVolume write FVolume;
  end;

  /// Вывод на звуковое устройство; работает в своём потоке
  TAudioOutput = class abstract
  protected
    FMixer: TAudioMixer;
  public
    constructor Create(const AMixer: TAudioMixer); virtual;
    procedure Start; virtual; abstract;
    procedure Stop; virtual; abstract;
    function Running: Boolean; virtual; abstract;
  end;

/// Вывод для текущей системы; nil — звука нет
function CreatePlatformOutput(const AMixer: TAudioMixer): TAudioOutput;

implementation

uses
  {$IFDEF MSWINDOWS}
  Havo.Audio.Wasapi,
  {$ENDIF}
  {$IF Defined(MACOS) and not Defined(IOS)}
  Havo.Audio.Mac,
  {$ENDIF}
  System.Math;

function CreatePlatformOutput(const AMixer: TAudioMixer): TAudioOutput;
begin
  {$IFDEF MSWINDOWS}
  Result := TWasapiOutput.Create(AMixer);
  {$ELSE}
  {$IF Defined(MACOS) and not Defined(IOS)}
  Result := TMacAudioOutput.Create(AMixer);
  {$ELSE}
  Result := nil;
  {$ENDIF}
  {$ENDIF}
end;

{ TAudioClip }

constructor TAudioClip.Create(const AData: TArray<Single>);
begin
  inherited Create;
  FData := AData;
  FFrames := Length(AData) div 2;
end;

{ TAudioMixer }

constructor TAudioMixer.Create(const ASampleRate: Integer);
begin
  inherited Create;
  FSampleRate := ASampleRate;
  FVolume := 1;
end;

destructor TAudioMixer.Destroy;
begin
  for var I := 0 to High(FVoices) do
    FVoices[I].Clip.Free;
  inherited;
end;

function TAudioMixer.AddLoop(const AClip: TAudioClip): Integer;
begin
  Result := Length(FVoices);
  SetLength(FVoices, Result + 1);
  FVoices[Result] := Default(TVoice);
  FVoices[Result].Clip := AClip;
  FVoices[Result].Looped := True;
  FVoices[Result].Playing := True;
end;

function TAudioMixer.AddOneShot(const AClip: TAudioClip): Integer;
begin
  Result := AddLoop(AClip);
  FVoices[Result].Looped := False;
  FVoices[Result].Playing := False;
end;

procedure TAudioMixer.SetGain(const AVoice: Integer; const AGain: Single);
begin
  FVoices[AVoice].Target := AGain;
end;

procedure TAudioMixer.Trigger(const AVoice: Integer; const AGain: Single);
begin
  FVoices[AVoice].Target := AGain;
  AtomicIncrement(FVoices[AVoice].Request);
end;

function TAudioMixer.Silent: Boolean;
begin
  for var I := 0 to High(FVoices) do
  begin
    if FVoices[I].Request <> FVoices[I].Served then
      Exit(False);
    if FVoices[I].Looped then
    begin
      if (FVoices[I].Target > 0) or (FVoices[I].Gain > 0) then
        Exit(False);
    end
    else if FVoices[I].Playing then   // у разового громкость задана, важно лишь, звучит ли
      Exit(False);
  end;
  Result := True;
end;

procedure TAudioMixer.Fill(const AOut: PSingle; const AFrames: Integer);
var
  Output: PSingle;
  Src: PSingle;
  Gain, Target, Step, MaxStep, X: Single;
  Count, Chunk, Pos: Integer;
begin
  FillChar(AOut^, AFrames * 2 * SizeOf(Single), 0);
  MaxStep := 1 / (FSampleRate * FadeSeconds);
  for var V := 0 to High(FVoices) do
  begin
    // Новый запуск разового звука — с начала и сразу на нужной громкости
    if FVoices[V].Request <> FVoices[V].Served then
    begin
      FVoices[V].Served := FVoices[V].Request;
      FVoices[V].Position := 0;
      FVoices[V].Playing := True;
      FVoices[V].Gain := FVoices[V].Target;
    end;
    if not FVoices[V].Playing then
      Continue;
    Gain := FVoices[V].Gain;
    Target := FVoices[V].Target * FVolume;
    if FVoices[V].Looped and (Gain <= 0) and (Target <= 0) then
      Continue;              // молчащая петля не стоит ничего
    if not FVoices[V].Looped then
      Target := Gain;        // разовый звук: громкость задана при запуске
    // Линейный переход громкости за блок, не быстрее MaxStep на кадр
    Step := EnsureRange(Target - Gain, -MaxStep * AFrames, MaxStep * AFrames) / AFrames;
    Output := AOut;
    Count := AFrames;
    Pos := FVoices[V].Position;
    while Count > 0 do
    begin
      Chunk := Min(Count, FVoices[V].Clip.Frames - Pos);
      Src := @FVoices[V].Clip.FData[Pos * 2];
      for var I := 1 to Chunk * 2 do
      begin
        Output^ := Output^ + Src^ * Gain;
        Inc(Output);
        Inc(Src);
        if not Odd(I) then
          Gain := Gain + Step;
      end;
      Dec(Count, Chunk);
      Inc(Pos, Chunk);
      if Pos >= FVoices[V].Clip.Frames then
      begin
        Pos := 0;
        if not FVoices[V].Looped then
        begin
          FVoices[V].Playing := False;
          Break;
        end;
      end;
    end;
    FVoices[V].Position := Pos;
    FVoices[V].Gain := Max(0, Gain);
  end;
  // Мягкое ограничение: сумма голосов не хрипит при перегрузке
  Output := AOut;
  for var I := 1 to AFrames * 2 do
  begin
    X := EnsureRange(Output^, -3, 3);
    Output^ := X * (27 + X * X) / (27 + 9 * X * X);
    Inc(Output);
  end;
end;

{ TAudioOutput }

constructor TAudioOutput.Create(const AMixer: TAudioMixer);
begin
  inherited Create;
  FMixer := AMixer;
end;

end.
