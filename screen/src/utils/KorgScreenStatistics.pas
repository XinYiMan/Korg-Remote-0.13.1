{ KorgScreenLibrary - statistics and timing.

  KSNowMicro returns a monotonic timestamp in microseconds.
  TKSRateCounter measures events per second over a sliding window.
  TKSSourceStatistics / TKSReceiverStatistics are plain value records
  (snapshots) returned by GetStatistics; collectors protect them with a
  critical section. }
unit KorgScreenStatistics;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, SyncObjs;

function KSNowMicro: QWord;

type
  { Sliding-window rate counter (default 1 s). Not thread-safe by itself. }
  TKSRateCounter = record
  private
    FStamps: array[0..255] of QWord;
    FHead, FCount: Integer;
    FWindow: QWord;
  public
    procedure Init(AWindowMicro: QWord = 1000000);
    procedure Tick(Now: QWord);
    function Rate(Now: QWord): Double;
  end;

  { Exponential moving average helper for timings. }
  TKSAverage = record
    Value: Double;
    Last: Double;
    Samples: QWord;
    procedure Add(V: Double);
  end;

  TKSSourceStatistics = record
    CaptureFPS: Double;          // frames acquired per second
    ProcessedFPS: Double;        // frames diffed/encoded per second
    EmittedFPS: Double;          // frames that produced updates
    FramesCaptured: QWord;
    FramesProcessed: QWord;
    FramesDropped: QWord;        // captures replaced before processing
    KeyFrames: QWord;
    TotalTiles: Integer;         // last processed frame
    ModifiedTiles: Integer;
    UnchangedTiles: Integer;
    ModifiedPercent: Double;
    RectsLastFrame: Integer;
    HashCollisions: QWord;       // equal hash, different pixels (verify mode)
    FullFrameRawBytes: Int64;    // raw BGRA size of every monitor
    LastFrameRawBytes: Int64;    // raw size of the regions sent last frame
    LastFrameEncodedBytes: Int64;
    LastKeyFrameEncodedBytes: Int64;
    TotalRawBytes: QWord;
    TotalEncodedBytes: QWord;
    CompressionRatio: Double;    // TotalRaw / TotalEncoded
    CaptureTimeMs: TKSAverage;
    DiffTimeMs: TKSAverage;
    EncodeTimeMs: TKSAverage;
    QueuedPackets: Integer;
    PacketsDiscarded: QWord;     // by kbpDropAndResync
    CaptureErrors: QWord;
  end;

  TKSReceiverStatistics = record
    MessagesReceived: QWord;
    FramesCompleted: QWord;
    KeyFramesCompleted: QWord;
    UpdatesApplied: QWord;
    BytesReceived: QWord;
    DecodedPixelBytes: QWord;
    DuplicatesIgnored: QWord;
    InvalidMessages: QWord;
    SyncLossCount: QWord;
    FPS: Double;
    DecodeTimeMs: TKSAverage;
    ApplyTimeMs: TKSAverage;
    LastFrameID: QWord;
  end;

implementation

{$IFDEF WINDOWS}
uses
  Windows;

var
  PerfFreq: Int64 = 0;

function KSNowMicro: QWord;
var
  C: Int64;
begin
  if PerfFreq = 0 then
    QueryPerformanceFrequency(PerfFreq);
  QueryPerformanceCounter(C);
  Result := QWord((C div PerfFreq) * 1000000 + (C mod PerfFreq) * 1000000 div PerfFreq);
end;
{$ELSE}
{$IFDEF LINUX}
uses
  Linux, UnixType;

function KSNowMicro: QWord;
var
  Ts: TTimeSpec;
begin
  clock_gettime(CLOCK_MONOTONIC, @Ts);
  Result := QWord(Ts.tv_sec) * 1000000 + QWord(Ts.tv_nsec) div 1000;
end;
{$ELSE}
function KSNowMicro: QWord;
begin
  { Portable fallback (millisecond resolution). }
  Result := GetTickCount64 * 1000;
end;
{$ENDIF}
{$ENDIF}

{ TKSRateCounter }

procedure TKSRateCounter.Init(AWindowMicro: QWord);
begin
  FHead := 0;
  FCount := 0;
  FWindow := AWindowMicro;
end;

procedure TKSRateCounter.Tick(Now: QWord);
begin
  FStamps[FHead] := Now;
  FHead := (FHead + 1) and High(FStamps);
  if FCount < Length(FStamps) then
    Inc(FCount);
end;

function TKSRateCounter.Rate(Now: QWord): Double;
var
  I, Idx, N: Integer;
  Oldest: QWord;
begin
  N := 0;
  Oldest := Now;
  for I := 1 to FCount do
  begin
    Idx := (FHead - I) and High(FStamps);
    if Now - FStamps[Idx] > FWindow then
      Break;
    Oldest := FStamps[Idx];
    Inc(N);
  end;
  if (N < 2) or (Now = Oldest) then
    Result := N * 1000000.0 / FWindow
  else
    Result := (N - 1) * 1000000.0 / (Now - Oldest);
end;

{ TKSAverage }

procedure TKSAverage.Add(V: Double);
begin
  Last := V;
  if Samples = 0 then
    Value := V
  else
    Value := Value * 0.9 + V * 0.1;
  Inc(Samples);
end;

end.
