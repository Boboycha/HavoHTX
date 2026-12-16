unit Havo.Audio.Mac;

interface

uses Havo.Audio;

type
  TMacAudioOutput = class(TAudioOutput)
  private
    FQueue: Pointer;
    FFailed: Integer;
    FRetryAfter: UInt64;
  public
    destructor Destroy; override;
    procedure Start; override;
    procedure Stop; override;
    function Running: Boolean; override;
  end;

implementation

uses
  System.Classes, Macapi.CoreAudio, Posix.Dlfcn;

const
  BlockFrames = 1024;
  FrameBytes = 2 * SizeOf(Single);

type
  // Prefix of Apple's AudioQueueBuffer, with native pointer alignment.
  PBuffer = ^TBuffer;
  TBuffer = record
    Capacity: UInt32;
    Data: PSingle;
    Used: UInt32;
  end;
  TCallback = procedure(Context, Queue: Pointer; Buffer: PBuffer); cdecl;

var
  Lib: NativeUInt;
  NewOutput: function(Format: Pointer; Callback: TCallback; Context, RunLoop,
    Mode: Pointer; Flags: UInt32; out Queue: Pointer): Integer; cdecl;
  Allocate: function(Queue: Pointer; Bytes: UInt32; out Buffer: PBuffer): Integer; cdecl;
  Enqueue: function(Queue: Pointer; Buffer: PBuffer; Count: UInt32; Descs: Pointer): Integer; cdecl;
  Play: function(Queue, Time: Pointer): Integer; cdecl;
  DisposeQueue: function(Queue: Pointer; Immediate: Boolean): Integer; cdecl;

function LoadAudio: Boolean;
begin
  if Lib = 0 then
  begin
    Lib := dlopen('/System/Library/Frameworks/AudioToolbox.framework/AudioToolbox', RTLD_LAZY);
    if Lib = 0 then Exit(False);
    @NewOutput := dlsym(Lib, 'AudioQueueNewOutput');
    @Allocate := dlsym(Lib, 'AudioQueueAllocateBuffer');
    @Enqueue := dlsym(Lib, 'AudioQueueEnqueueBuffer');
    @Play := dlsym(Lib, 'AudioQueueStart');
    @DisposeQueue := dlsym(Lib, 'AudioQueueDispose');
  end;
  Result := Assigned(NewOutput) and Assigned(Allocate) and Assigned(Enqueue)
    and Assigned(Play) and Assigned(DisposeQueue);
end;

procedure FillBuffer(Context, Queue: Pointer; Buffer: PBuffer); cdecl;
var
  Output: TMacAudioOutput;
begin
  Output := TMacAudioOutput(Context);
  try
    Output.FMixer.Fill(Buffer.Data, BlockFrames);
    Buffer.Used := BlockFrames * FrameBytes;
    if Enqueue(Queue, Buffer, 0, nil) <> 0 then
      AtomicExchange(Output.FFailed, 1);
  except
    // Never unwind through the Core Audio callback.
    AtomicExchange(Output.FFailed, 1);
  end;
end;

procedure TMacAudioOutput.Start;
var
  Format: AudioStreamBasicDescription;
  Buffer: PBuffer;
  Started: Boolean;
begin
  if Running or (TThread.GetTickCount64 < FRetryAfter) then Exit;
  Stop;
  FRetryAfter := TThread.GetTickCount64 + 5000;
  if not LoadAudio then Exit;
  Format := Default(AudioStreamBasicDescription);
  Format.mSampleRate := FMixer.SampleRate;
  Format.mFormatID := kAudioFormatLinearPCM;
  Format.mFormatFlags := kAudioFormatFlagIsFloat or kAudioFormatFlagIsPacked;
  Format.mBytesPerPacket := FrameBytes;
  Format.mFramesPerPacket := 1;
  Format.mBytesPerFrame := FrameBytes;
  Format.mChannelsPerFrame := 2;
  Format.mBitsPerChannel := 32;
  AtomicExchange(FFailed, 0);
  Started := False;
  try
    if NewOutput(@Format, FillBuffer, Self, nil, nil, 0, FQueue) <> 0 then Exit;
    for var I := 1 to 3 do
    begin
      if Allocate(FQueue, BlockFrames * FrameBytes, Buffer) <> 0 then Exit;
      FillBuffer(Self, FQueue, Buffer);
      if not Running then Exit;
    end;
    Started := Play(FQueue, nil) = 0;
  finally
    if Started then FRetryAfter := 0 else Stop;
  end;
end;

function TMacAudioOutput.Running: Boolean;
begin
  Result := (FQueue <> nil) and (AtomicCmpExchange(FFailed, 0, 0) = 0);
end;

procedure TMacAudioOutput.Stop;
begin
  if FQueue = nil then Exit;
  // Synchronous disposal finishes callbacks before the mixer can be freed.
  DisposeQueue(FQueue, True);
  FQueue := nil;
end;

destructor TMacAudioOutput.Destroy;
begin
  Stop;
  inherited;
end;

initialization
  Lib := 0;
finalization
  if Lib <> 0 then dlclose(Lib);
end.
