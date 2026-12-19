{ KorgScreenLibrary - TKorgScreenManager (public source API).

  Threads:
    * capture thread   - paced at FrameRate; captures the selected
                         monitors into a private frame and publishes it
                         in the "latest frame" slot. If the previous
                         frame was not consumed yet it is replaced (its
                         hints are merged, nothing is lost) and counted
                         as dropped.
    * processing thread - takes the latest frame, runs TKSFrameProcessor
                         (diff, regions, parallel encoding on the worker
                         pool) and appends the produced messages to the
                         output queue.
    * worker pool      - EncoderThreads extra threads used by the diff
                         (rows in parallel) and the encoder (regions in
                         parallel).
  The application thread only calls the API and GetNextUpdate; it is
  never blocked by capture or encoding.

  Backpressure (output queue holds at most MaxQueuedPackets messages
  before a new frame is processed):
    * kbpCoalesce (default): the processing thread waits for space.
      Meanwhile captures keep replacing the latest frame, so when the
      consumer catches up the next frame contains every accumulated
      change. The incremental chain is never broken.
    * kbpDropAndResync: the queue is discarded, the configuration is
      re-emitted and a key frame (kfkSync) is produced. Lower latency,
      more bandwidth.

  All setters may be called while capturing; changes are applied by the
  processing thread before the next frame. }
unit KorgScreenManager;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, Classes, SyncObjs, KorgScreenTypes, KorgScreenBuffer, KorgScreenMonitor,
  KorgScreenCapture, KorgScreenProcessor, KorgScreenEncoder, KorgScreenRegions,
  KorgScreenParallel, KorgScreenStatistics, KorgScreenProtocol, KorgScreenScale;

type
  TKSBackpressureMode = (kbpCoalesce, kbpDropAndResync);
  TKSEventMode = (
    kemWorkerThread,  // handlers run in the library threads
    kemMainThread     // handlers queued with TThread.Queue (LCL apps)
  );

  { One message ready for the transport. Data[0..Size-1] is the buffer
    to send. Return it with TKorgScreenManager.ReleasePacket to recycle
    the memory (or Free it). }
  TKSPacket = class
  public
    Data: TBytes;
    Size: Integer;
    Info: TKSMessageInfo;
    function Memory: PByte; inline;
    { Exact-size copy. }
    function ToBytes: TBytes;
  end;

  TKSManagerEvent = procedure(Sender: TObject) of object;
  TKSManagerErrorEvent = procedure(Sender: TObject; const AMessage: string) of object;

  TKSManagerState = (kmsCreated, kmsInitialized, kmsRunning, kmsPaused, kmsShutdown);

  TKorgScreenManager = class;

  TKSCaptureThread = class(TThread)
  private
    FOwner: TKorgScreenManager;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKorgScreenManager);
  end;

  TKSProcessThread = class(TThread)
  private
    FOwner: TKorgScreenManager;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TKorgScreenManager);
  end;

  TKorgScreenManager = class
  private
    FState: TKSManagerState;
    FBackend: TKSCaptureBackend;
    FOwnsBackend: Boolean;
    FBackendLock: TCriticalSection;
    FPool: TKSWorkerPool;
    FProcessor: TKSFrameProcessor;
    FProcLock: TCriticalSection;
    FCaptureThread: TKSCaptureThread;
    FProcessThread: TKSProcessThread;
    { configuration }
    FLock: TCriticalSection;            // settings, slot, monitors
    FOptions: TKSProcessorOptions;
    FOptionsDirty: Boolean;
    FFrameRate: Double;
    FEncoderThreads: Integer;
    FMaxQueuedPackets: Integer;
    FBackpressure: TKSBackpressureMode;
    FLayoutCheckMs: Integer;
    FAllMonitors: TKSMonitorInfoArray;
    FSelected: array of TKSMonitorID;   // empty = all
    FLayoutDirty: Boolean;
    FKeyPending: Boolean;
    FConfigResendPending: Boolean;
    { frames }
    FCapFrame: TKSCapturedFrame;        // owned by capture thread
    FSlot: TKSCapturedFrame;            // latest unprocessed
    FSpare: TKSCapturedFrame;
    FFrameEvent: TEvent;
    FWakeEvent: TEvent;                 // wakes capture thread (stop/resume/rate)
    { output queue }
    FQueueLock: TCriticalSection;
    FQueue: TList;
    FFreePackets: TList;
    FQueueEvent: TEvent;                // manual: set while queue not empty
    FSpaceEvent: TEvent;                // manual: set while queue has space
    FFrameMessages: Integer;
    { statistics }
    FStatsLock: TCriticalSection;
    FStats: TKSSourceStatistics;
    FCapRate, FProcRate, FEmitRate: TKSRateCounter;
    FLastLayoutCheck: QWord;
    { events }
    FEventMode: TKSEventMode;
    FOnUpdateAvailable: TKSManagerEvent;
    FOnMonitorConfigChanged: TKSManagerEvent;
    FOnCaptureError: TKSManagerErrorEvent;
    FEvtLock: TCriticalSection;
    FPendingUpdate, FPendingConfig: Boolean;
    FPendingErrors: TStringList;
    FDispatchQueued: Boolean;
    FLastError: string;
    { reduction of the transmitted image (SetScalePercent) }
    FScalePercent: Integer;             // requested, under FLock
    FAppliedScale: Integer;             // of the processor layout (FProcLock)
    FScalers: array of TKSImageScaler;  // one per transmitted monitor (FProcLock)
    FScaledFrame: TKSCapturedFrame;     // (FProcLock)
    FScaledCount: Integer;              // frames reduced since the last full reduction
    function ScaleLayout(const AMons: TKSMonitorInfoArray; APercent: Integer): TKSMonitorInfoArray;
    function ReduceFrame(Frame: TKSCapturedFrame): TKSCapturedFrame;
    procedure CheckState(AllowedStates: array of TKSManagerState; const Op: string);
    procedure SinkMessage(Data: PByte; Size: PtrInt; const Info: TKSMessageInfo);
    function SelectedMonitors: TKSMonitorInfoArray;
    procedure ReloadMonitors;
    procedure ApplyPendingSettings;
    procedure ClearQueue(CountAsDiscarded: Boolean);
    function CaptureInto(Frame: TKSCapturedFrame): Boolean;
    procedure DoCaptureStep;
    procedure DoProcessStep;
    function ProcessOne(Frame: TKSCapturedFrame): TKSProcessResult;
    procedure UpdateProcessStats(const R: TKSProcessResult);
    procedure RaiseUpdate;
    procedure RaiseConfig;
    procedure RaiseError(const Msg: string);
    procedure DispatchEvents;
    procedure UpdateSpaceEvent;
    function GetFrameRate: Double;
  public
    constructor Create;
    destructor Destroy; override;
    { Opens a capture backend: by name ('x11', 'gdi', 'image', 'push', ...)
      or the best supported one for this system when empty. Returns
      False (see LastError) if no backend is available. }
    function Initialize(const ABackendName: string = ''): Boolean; overload;
    { Uses an application-created backend (e.g. TKSImageCaptureBackend). }
    function Initialize(ABackend: TKSCaptureBackend; AOwnsBackend: Boolean = True): Boolean; overload;
    procedure StartCapture;
    procedure StopCapture;
    procedure PauseCapture;
    procedure ResumeCapture;
    procedure Shutdown;
    { Synchronous single step for applications without threads (and tests):
      captures the selected monitors, processes the frame and queues the
      resulting messages. Not allowed while capturing. }
    function CaptureOnce: TKSProcessResult;
    procedure SetFrameRate(AFPS: Double);
    procedure SetTileSize(AWidth, AHeight: Integer); overload;
    procedure SetTileSize(ASize: Integer); overload;
    { Quality 1..100 for lossy codecs (JPEG). }
    procedure SetCaptureQuality(AQuality: Integer);
    { Default codec and level (0 = codec default). }
    procedure SetCompression(ACodec: TKSCodecID; ALevel: Integer = 0);
    procedure SetCodecPolicy(const APolicy: TKSCodecPolicy);
    procedure SetRegionStrategy(AStrategy: TKSRegionStrategy);
    procedure SetDiffMode(AMode: TKSDiffMode);
    procedure SetOptions(const AOptions: TKSProcessorOptions);
    function GetOptions: TKSProcessorOptions;
    { Monitor selection: 0 = all monitors. }
    procedure SetMonitor(AMonitorID: TKSMonitorID);
    procedure SetMonitors(const AMonitorIDs: array of TKSMonitorID);
    { Every monitor reported by the backend. }
    function GetMonitors: TKSMonitorInfoArray;
    { Monitors currently transmitted (reduced sizes and positions when
      the scale is below 100 %). }
    function GetTransmittedMonitors: TKSMonitorInfoArray;
    { Transmits the image reduced to APercent % (10..100) of its real
      size: the layout sent to the receiver has the reduced sizes and
      positions, the captured images are reduced with area averaging
      (KorgScreenScale) before the diff. A change sends a new monitor
      configuration and a key frame. Any thread. }
    procedure SetScalePercent(APercent: Integer);
    function GetScalePercent: Integer;
    { Next message for the transport. Waits up to ATimeoutMs (0 = poll). }
    function GetNextUpdate(out APacket: TKSPacket; ATimeoutMs: Cardinal = 0): Boolean;
    procedure ReleasePacket(APacket: TKSPacket);
    function QueuedPackets: Integer;
    { Next frame is a key frame (receiver reconnected / lost sync). }
    procedure ForceFullFrame;
    { Re-sends the monitor configuration followed by a key frame. }
    procedure ResendConfiguration;
    { Captures a rectangle of the virtual desktop (synchronous). }
    function CaptureRegion(const R: TKSRect; Dst: TKSImage): Boolean;
    function GetStatistics: TKSSourceStatistics;
    function BackendName: string;
    { FrameID of the last emitted frame (0 = none yet). }
    function LastFrameID: TKSFrameID;
    property State: TKSManagerState read FState;
    { Last error message (also reported through OnCaptureError). }
    property LastError: string read FLastError;
    property Backend: TKSCaptureBackend read FBackend;
    property FrameRate: Double read GetFrameRate;
    { Set before Initialize. -1 = automatic. }
    property EncoderThreads: Integer read FEncoderThreads write FEncoderThreads;
    property MaxQueuedPackets: Integer read FMaxQueuedPackets write FMaxQueuedPackets;
    property Backpressure: TKSBackpressureMode read FBackpressure write FBackpressure;
    property LayoutCheckIntervalMs: Integer read FLayoutCheckMs write FLayoutCheckMs;
    property EventMode: TKSEventMode read FEventMode write FEventMode;
    property OnUpdateAvailable: TKSManagerEvent read FOnUpdateAvailable write FOnUpdateAvailable;
    property OnMonitorConfigChanged: TKSManagerEvent read FOnMonitorConfigChanged write FOnMonitorConfigChanged;
    property OnCaptureError: TKSManagerErrorEvent read FOnCaptureError write FOnCaptureError;
  end;

implementation

uses
  KorgScreenCodec, KorgScreenTiles;

const
  { with valid change hints only the modified areas are reduced again;
    every this many frames the whole image is (hints may miss changes) }
  SCALE_FULL_INTERVAL = 30;

{ TKSPacket }

function TKSPacket.Memory: PByte;
begin
  if Length(Data) = 0 then
    Result := nil
  else
    Result := @Data[0];
end;

function TKSPacket.ToBytes: TBytes;
begin
  SetLength(Result, Size);
  if Size > 0 then
    Move(Data[0], Result[0], Size);
end;

{ TKSCaptureThread }

constructor TKSCaptureThread.Create(AOwner: TKorgScreenManager);
begin
  FOwner := AOwner;
  inherited Create(False);
end;

procedure TKSCaptureThread.Execute;
var
  Next, Now, Interval: QWord;
  WaitMs: Int64;
begin
  Next := KSNowMicro;
  while not Terminated do
  begin
    if FOwner.FState = kmsPaused then
    begin
      FOwner.FWakeEvent.WaitFor(100);
      Next := KSNowMicro;
      Continue;
    end;
    Now := KSNowMicro;
    if Now < Next then
    begin
      WaitMs := (Next - Now) div 1000;
      if WaitMs > 0 then
      begin
        FOwner.FWakeEvent.WaitFor(WaitMs);
        Continue;  // re-check state / time
      end;
    end;
    Interval := Round(1000000 / FOwner.GetFrameRate);
    Next := Next + Interval;
    if Next + Interval < KSNowMicro then
      Next := KSNowMicro;  // too slow: do not try to catch up
    try
      FOwner.DoCaptureStep;
    except
      on E: Exception do
        FOwner.RaiseError('Capture: ' + E.Message);
    end;
  end;
end;

{ TKSProcessThread }

constructor TKSProcessThread.Create(AOwner: TKorgScreenManager);
begin
  FOwner := AOwner;
  inherited Create(False);
end;

procedure TKSProcessThread.Execute;
begin
  while not Terminated do
  begin
    FOwner.FFrameEvent.WaitFor(100);
    if Terminated then
      Break;
    try
      FOwner.DoProcessStep;
    except
      on E: Exception do
        FOwner.RaiseError('Processing: ' + E.Message);
    end;
  end;
end;

{ TKorgScreenManager }

constructor TKorgScreenManager.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FBackendLock := TCriticalSection.Create;
  FProcLock := TCriticalSection.Create;
  FQueueLock := TCriticalSection.Create;
  FStatsLock := TCriticalSection.Create;
  FEvtLock := TCriticalSection.Create;
  FPendingErrors := TStringList.Create;
  FQueue := TList.Create;
  FFreePackets := TList.Create;
  FFrameEvent := TEvent.Create(nil, False, False, '');
  FWakeEvent := TEvent.Create(nil, False, False, '');
  FQueueEvent := TEvent.Create(nil, True, False, '');
  FSpaceEvent := TEvent.Create(nil, True, True, '');
  FOptions := TKSProcessorOptions.Default;
  FFrameRate := 30;
  FEncoderThreads := -1;
  FMaxQueuedPackets := 64;
  FBackpressure := kbpCoalesce;
  FLayoutCheckMs := 1000;
  FEventMode := kemWorkerThread;
  FScalePercent := 100;
  FAppliedScale := 100;
  FCapRate.Init;
  FProcRate.Init;
  FEmitRate.Init;
  FState := kmsCreated;
end;

destructor TKorgScreenManager.Destroy;
var
  I: Integer;
begin
  Shutdown;
  TThread.RemoveQueuedEvents(@DispatchEvents);
  ClearQueue(False);
  for I := 0 to High(FScalers) do
    FScalers[I].Free;
  FScalers := nil;
  FreeAndNil(FScaledFrame);
  for I := 0 to FFreePackets.Count - 1 do
    TKSPacket(FFreePackets[I]).Free;
  FFreePackets.Free;
  FQueue.Free;
  FFrameEvent.Free;
  FWakeEvent.Free;
  FQueueEvent.Free;
  FSpaceEvent.Free;
  FPendingErrors.Free;
  FEvtLock.Free;
  FStatsLock.Free;
  FQueueLock.Free;
  FProcLock.Free;
  FBackendLock.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKorgScreenManager.CheckState(AllowedStates: array of TKSManagerState;
  const Op: string);
var
  S: TKSManagerState;
begin
  for S in AllowedStates do
    if S = FState then
      Exit;
  raise EKorgScreen.CreateFmt('%s not allowed in current state', [Op]);
end;

function TKorgScreenManager.Initialize(const ABackendName: string): Boolean;
var
  B: TKSCaptureBackend;
begin
  try
    if ABackendName = '' then
    begin
      B := KSCreateBestBackend;
      if B = nil then
        raise EKSBackendUnavailable.Create('No supported capture backend on this system');
    end
    else
      B := KSCreateBackend(ABackendName);
  except
    on E: Exception do
    begin
      RaiseError(E.Message);
      Exit(False);
    end;
  end;
  Result := Initialize(B, True);
end;

function TKorgScreenManager.Initialize(ABackend: TKSCaptureBackend;
  AOwnsBackend: Boolean): Boolean;
var
  Threads: Integer;
begin
  CheckState([kmsCreated, kmsShutdown], 'Initialize');
  Result := False;
  FBackend := ABackend;
  FOwnsBackend := AOwnsBackend;
  try
    FBackend.Open;
    Threads := FEncoderThreads;
    if Threads < 0 then
      Threads := KSDefaultWorkerThreads;
    FPool := TKSWorkerPool.Create(Threads);
    FProcessor := TKSFrameProcessor.Create(FOptions, FPool);
    FCapFrame := TKSCapturedFrame.Create;
    FAllMonitors := FBackend.GetMonitors;
    if Length(FAllMonitors) = 0 then
      raise EKSCaptureError.Create('Backend reports no monitors');
    FLayoutDirty := True;
    FState := kmsInitialized;
    ApplyPendingSettings;  // emits the configuration message
    Result := True;
  except
    on E: Exception do
    begin
      RaiseError(E.Message);
      FreeAndNil(FProcessor);
      FreeAndNil(FPool);
      FreeAndNil(FCapFrame);
      if FOwnsBackend then
        FreeAndNil(FBackend)
      else
        FBackend := nil;
      FState := kmsCreated;
    end;
  end;
end;

procedure TKorgScreenManager.StartCapture;
begin
  CheckState([kmsInitialized], 'StartCapture');
  FState := kmsRunning;
  FProcessThread := TKSProcessThread.Create(Self);
  FCaptureThread := TKSCaptureThread.Create(Self);
end;

procedure TKorgScreenManager.StopCapture;
begin
  if not (FState in [kmsRunning, kmsPaused]) then
    Exit;
  if FCaptureThread <> nil then
  begin
    FCaptureThread.Terminate;
    FWakeEvent.SetEvent;
    FCaptureThread.WaitFor;
    FreeAndNil(FCaptureThread);
  end;
  if FProcessThread <> nil then
  begin
    FProcessThread.Terminate;
    FFrameEvent.SetEvent;
    FSpaceEvent.SetEvent;   // release a backpressure wait
    FProcessThread.WaitFor;
    FreeAndNil(FProcessThread);
    UpdateSpaceEvent;
  end;
  FState := kmsInitialized;
end;

procedure TKorgScreenManager.PauseCapture;
begin
  if FState = kmsRunning then
    FState := kmsPaused;
end;

procedure TKorgScreenManager.ResumeCapture;
begin
  if FState = kmsPaused then
  begin
    FState := kmsRunning;
    FWakeEvent.SetEvent;
  end;
end;

procedure TKorgScreenManager.Shutdown;
begin
  if FState = kmsShutdown then
    Exit;
  StopCapture;
  if FBackend <> nil then
  begin
    FBackendLock.Acquire;
    try
      try
        FBackend.Close;
      except
      end;
    finally
      FBackendLock.Release;
    end;
    if FOwnsBackend then
      FreeAndNil(FBackend)
    else
      FBackend := nil;
  end;
  FreeAndNil(FProcessor);
  FreeAndNil(FPool);
  FreeAndNil(FCapFrame);
  FreeAndNil(FSlot);
  FreeAndNil(FSpare);
  if FState <> kmsCreated then
    FState := kmsShutdown;
end;

{ settings }

procedure TKorgScreenManager.SetFrameRate(AFPS: Double);
begin
  if AFPS < 0.1 then AFPS := 0.1;
  if AFPS > 240 then AFPS := 240;
  FLock.Acquire;
  try
    FFrameRate := AFPS;
  finally
    FLock.Release;
  end;
  FWakeEvent.SetEvent;
end;

function TKorgScreenManager.GetFrameRate: Double;
begin
  FLock.Acquire;
  try
    Result := FFrameRate;
  finally
    FLock.Release;
  end;
end;

procedure TKorgScreenManager.SetOptions(const AOptions: TKSProcessorOptions);
begin
  FLock.Acquire;
  try
    FOptions := AOptions;
    FOptionsDirty := True;
  finally
    FLock.Release;
  end;
  if FState = kmsInitialized then
    ApplyPendingSettings;
end;

function TKorgScreenManager.GetOptions: TKSProcessorOptions;
begin
  FLock.Acquire;
  try
    Result := FOptions;
  finally
    FLock.Release;
  end;
end;

procedure TKorgScreenManager.SetTileSize(AWidth, AHeight: Integer);
var
  O: TKSProcessorOptions;
begin
  KSValidateTileSize(AWidth, AHeight);
  O := GetOptions;
  O.TileWidth := AWidth;
  O.TileHeight := AHeight;
  SetOptions(O);
end;

procedure TKorgScreenManager.SetTileSize(ASize: Integer);
begin
  SetTileSize(ASize, ASize);
end;

procedure TKorgScreenManager.SetCaptureQuality(AQuality: Integer);
var
  O: TKSProcessorOptions;
begin
  O := GetOptions;
  O.Policy.Quality := AQuality;
  SetOptions(O);
end;

procedure TKorgScreenManager.SetCompression(ACodec: TKSCodecID; ALevel: Integer);
var
  O: TKSProcessorOptions;
begin
  if KSFindCodec(ACodec) = nil then
    raise EKorgScreen.CreateFmt('Unknown codec %d', [ACodec]);
  O := GetOptions;
  O.Policy.DefaultCodec := ACodec;
  O.Policy.Level := ALevel;
  SetOptions(O);
end;

procedure TKorgScreenManager.SetCodecPolicy(const APolicy: TKSCodecPolicy);
var
  O: TKSProcessorOptions;
begin
  O := GetOptions;
  O.Policy := APolicy;
  SetOptions(O);
end;

procedure TKorgScreenManager.SetRegionStrategy(AStrategy: TKSRegionStrategy);
var
  O: TKSProcessorOptions;
begin
  O := GetOptions;
  O.Regions.Strategy := AStrategy;
  SetOptions(O);
end;

procedure TKorgScreenManager.SetDiffMode(AMode: TKSDiffMode);
var
  O: TKSProcessorOptions;
begin
  O := GetOptions;
  O.DiffMode := AMode;
  SetOptions(O);
end;

procedure TKorgScreenManager.SetMonitor(AMonitorID: TKSMonitorID);
begin
  if AMonitorID = 0 then
    SetMonitors([])
  else
    SetMonitors([AMonitorID]);
end;

procedure TKorgScreenManager.SetMonitors(const AMonitorIDs: array of TKSMonitorID);
var
  I: Integer;
begin
  FLock.Acquire;
  try
    SetLength(FSelected, Length(AMonitorIDs));
    for I := 0 to High(AMonitorIDs) do
      FSelected[I] := AMonitorIDs[I];
    FLayoutDirty := True;
  finally
    FLock.Release;
  end;
  if FState = kmsInitialized then
    ApplyPendingSettings;
end;

function TKorgScreenManager.GetMonitors: TKSMonitorInfoArray;
begin
  FLock.Acquire;
  try
    Result := Copy(FAllMonitors);
  finally
    FLock.Release;
  end;
end;

function TKorgScreenManager.SelectedMonitors: TKSMonitorInfoArray;
var
  I, J, N: Integer;
begin
  { caller holds FLock }
  if Length(FSelected) = 0 then
    Exit(Copy(FAllMonitors));
  Result := nil;
  N := 0;
  for I := 0 to High(FAllMonitors) do
    for J := 0 to High(FSelected) do
      if FAllMonitors[I].MonitorID = FSelected[J] then
      begin
        SetLength(Result, N + 1);
        Result[N] := FAllMonitors[I];
        Inc(N);
      end;
  if N = 0 then
    Result := Copy(FAllMonitors);  // selection no longer exists: all
end;

function TKorgScreenManager.GetTransmittedMonitors: TKSMonitorInfoArray;
begin
  FProcLock.Acquire;
  try
    if FProcessor = nil then
      Result := nil
    else
      Result := FProcessor.Layout.ToArray;
  finally
    FProcLock.Release;
  end;
end;

procedure TKorgScreenManager.SetScalePercent(APercent: Integer);
begin
  if APercent < 10 then APercent := 10;
  if APercent > 100 then APercent := 100;
  FLock.Acquire;
  try
    if APercent = FScalePercent then Exit;
    FScalePercent := APercent;
    FLayoutDirty := True;
    FKeyPending := True;
  finally
    FLock.Release;
  end;
  if FState = kmsInitialized then
    ApplyPendingSettings
  else
    FFrameEvent.SetEvent;
end;

function TKorgScreenManager.GetScalePercent: Integer;
begin
  FLock.Acquire;
  try
    Result := FScalePercent;
  finally
    FLock.Release;
  end;
end;

function TKorgScreenManager.ScaleLayout(const AMons: TKSMonitorInfoArray;
  APercent: Integer): TKSMonitorInfoArray;
var
  I: Integer;

  function Pos(V: Integer): Integer;
  begin
    // positions may be negative: rounded the same way on both sides of 0
    if V >= 0 then Result := (Int64(V) * APercent + 50) div 100
    else Result := -((Int64(-V) * APercent + 50) div 100);
  end;

begin
  Result := Copy(AMons);
  if APercent >= 100 then Exit;
  for I := 0 to High(Result) do
  begin
    Result[I].Width := KSScaledLength(AMons[I].Width, APercent);
    Result[I].Height := KSScaledLength(AMons[I].Height, APercent);
    Result[I].PositionX := Pos(AMons[I].PositionX);
    Result[I].PositionY := Pos(AMons[I].PositionY);
  end;
end;

{ Caller holds FProcLock. The reduced copy of Frame (Frame itself at 100 %). }
function TKorgScreenManager.ReduceFrame(Frame: TKSCapturedFrame): TKSCapturedFrame;
var
  I, J, W, H: Integer;
  IDs: array of TKSMonitorID;
  E: TKSCapturedMonitor;
  Dst: TKSImage;
  Full: Boolean;
  Hints: TKSRectArray;
  R: TKSRect;
begin
  if FAppliedScale >= 100 then Exit(Frame);
  if FScaledFrame = nil then
    FScaledFrame := TKSCapturedFrame.Create;
  SetLength(IDs, Frame.Count);
  for I := 0 to Frame.Count - 1 do
    IDs[I] := Frame.Entries[I].MonitorID;
  FScaledFrame.SetMonitorIDs(IDs);
  if Length(FScalers) <> Frame.Count then
  begin
    for I := 0 to High(FScalers) do
      FScalers[I].Free;
    SetLength(FScalers, Frame.Count);
    for I := 0 to High(FScalers) do
      FScalers[I] := TKSImageScaler.Create;
    FScaledCount := 0;
  end;
  Full := FScaledCount mod SCALE_FULL_INTERVAL = 0;
  Inc(FScaledCount);
  for I := 0 to Frame.Count - 1 do
  begin
    E := Frame.Entries[I];
    Dst := FScaledFrame.ImageAt(I);
    W := KSScaledLength(E.Image.Width, FAppliedScale);
    H := KSScaledLength(E.Image.Height, FAppliedScale);
    if Full or not E.HintsValid or (Dst.Width <> W) or (Dst.Height <> H) then
    begin
      FScalers[I].Scale(E.Image, Dst, W, H);
      FScaledFrame.SetHints(I, nil, False);
    end
    else
    begin
      Hints := nil;
      SetLength(Hints, Length(E.Hints));
      for J := 0 to High(E.Hints) do
      begin
        R := FScalers[I].ScaleRect(E.Image, Dst, W, H, E.Hints[J]);
        Hints[J] := R;
      end;
      FScaledFrame.SetHints(I, Hints, True);
    end;
  end;
  FScaledFrame.TimestampMicro := Frame.TimestampMicro;
  Result := FScaledFrame;
end;

procedure TKorgScreenManager.ForceFullFrame;
begin
  FLock.Acquire;
  try
    FKeyPending := True;
  finally
    FLock.Release;
  end;
end;

procedure TKorgScreenManager.ResendConfiguration;
begin
  FLock.Acquire;
  try
    FConfigResendPending := True;
    FKeyPending := True;
  finally
    FLock.Release;
  end;
  if FState = kmsInitialized then
    ApplyPendingSettings;
end;

function TKorgScreenManager.LastFrameID: TKSFrameID;
begin
  FProcLock.Acquire;
  try
    if FProcessor = nil then
      Result := 0
    else
      Result := FProcessor.LastFrameID;
  finally
    FProcLock.Release;
  end;
end;

function TKorgScreenManager.BackendName: string;
begin
  if FBackend = nil then
    Result := ''
  else
    Result := FBackend.BackendName;
end;

{ Applies settings changed by the API. Runs in the processing thread
  (or in the caller when not capturing). }
procedure TKorgScreenManager.ApplyPendingSettings;
var
  Opts: TKSProcessorOptions;
  OptsDirty, LayoutDirty, KeyPending, Resend: Boolean;
  Mons: TKSMonitorInfoArray;
  Pct: Integer;
begin
  FLock.Acquire;
  try
    OptsDirty := FOptionsDirty;
    Opts := FOptions;
    LayoutDirty := FLayoutDirty;
    Pct := FScalePercent;
    KeyPending := FKeyPending;
    Resend := FConfigResendPending;
    if LayoutDirty then
      Mons := SelectedMonitors;
    FOptionsDirty := False;
    FLayoutDirty := False;
    FKeyPending := False;
    FConfigResendPending := False;
  finally
    FLock.Release;
  end;
  if FProcessor = nil then
    Exit;
  FProcLock.Acquire;
  try
    if OptsDirty then
      FProcessor.SetOptions(Opts);
    if LayoutDirty then
    begin
      FAppliedScale := Pct;
      FScaledCount := 0;
      FProcessor.SetLayout(ScaleLayout(Mons, Pct), @SinkMessage);
    end
    else if Resend then
      FProcessor.EmitConfig(@SinkMessage);
    if KeyPending then
      FProcessor.RequestKeyFrame(True);
  finally
    FProcLock.Release;
  end;
  if LayoutDirty or Resend then
  begin
    RaiseUpdate;
    if LayoutDirty then
      RaiseConfig;
  end;
end;

procedure TKorgScreenManager.ReloadMonitors;
var
  NewList: TKSMonitorInfoArray;
begin
  FBackendLock.Acquire;
  try
    NewList := FBackend.GetMonitors;
  finally
    FBackendLock.Release;
  end;
  if Length(NewList) = 0 then
    Exit;
  FLock.Acquire;
  try
    if (Length(NewList) = Length(FAllMonitors)) and
      (KSCompareLayouts(FAllMonitors, NewList) = []) then
      Exit;
    FAllMonitors := NewList;
    FLayoutDirty := True;
  finally
    FLock.Release;
  end;
  FFrameEvent.SetEvent;
end;

{ Captures the monitors of the transmitted layout into Frame. }
function TKorgScreenManager.CaptureInto(Frame: TKSCapturedFrame): Boolean;
var
  Mons: TKSMonitorInfoArray;
  IDs: array of TKSMonitorID;
  I: Integer;
  Hints: TKSRectArray;
  HV: Boolean;
  Res: TKSCaptureResult;
  T0: QWord;
begin
  Result := False;
  FLock.Acquire;
  try
    Mons := SelectedMonitors;
  finally
    FLock.Release;
  end;
  SetLength(IDs, Length(Mons));
  for I := 0 to High(Mons) do
    IDs[I] := Mons[I].MonitorID;
  if Frame.Count <> Length(IDs) then
    Frame.SetMonitorIDs(IDs)
  else
    for I := 0 to High(IDs) do
      if Frame.Entries[I].MonitorID <> IDs[I] then
      begin
        Frame.SetMonitorIDs(IDs);
        Break;
      end;
  T0 := KSNowMicro;
  FBackendLock.Acquire;
  try
    for I := 0 to High(Mons) do
    begin
      Res := FBackend.CaptureMonitor(Mons[I].MonitorID, Frame.ImageAt(I), Hints, HV);
      case Res of
        kcrOK:
          Frame.SetHints(I, Hints, HV);
        kcrNoChange:
          Exit(False);
        kcrLayoutChanged:
          begin
            FBackendLock.Release;
            try
              ReloadMonitors;
            finally
              FBackendLock.Acquire;
            end;
            Exit(False);
          end;
      else
        begin
          FStatsLock.Acquire;
          Inc(FStats.CaptureErrors);
          FStatsLock.Release;
          RaiseError(Format('Capture of monitor %u failed: %s',
            [QWord(Mons[I].MonitorID), FBackend.LastError]));
          Exit(False);
        end;
      end;
    end;
  finally
    FBackendLock.Release;
  end;
  Frame.TimestampMicro := KSNowMicro;
  FStatsLock.Acquire;
  try
    FStats.CaptureTimeMs.Add((Frame.TimestampMicro - T0) / 1000);
    Inc(FStats.FramesCaptured);
    FCapRate.Tick(Frame.TimestampMicro);
  finally
    FStatsLock.Release;
  end;
  Result := True;
end;

procedure TKorgScreenManager.DoCaptureStep;
var
  Now: QWord;
  Old: TKSCapturedFrame;
  NeedCheck: Boolean;
begin
  Now := KSNowMicro;
  NeedCheck := (FLayoutCheckMs > 0) and (Now - FLastLayoutCheck >= QWord(FLayoutCheckMs) * 1000);
  if NeedCheck then
  begin
    FLastLayoutCheck := Now;
    ReloadMonitors;
  end;
  if FCapFrame = nil then
    FCapFrame := TKSCapturedFrame.Create;
  if not CaptureInto(FCapFrame) then
    Exit;
  FLock.Acquire;
  try
    Old := FSlot;
    if Old <> nil then
    begin
      { Not processed yet: keep its change hints. }
      FCapFrame.MergeHintsFrom(Old);
      FStatsLock.Acquire;
      Inc(FStats.FramesDropped);
      FStatsLock.Release;
    end
    else
    begin
      Old := FSpare;
      FSpare := nil;
    end;
    FSlot := FCapFrame;
    FCapFrame := Old;   // may be nil: a new frame is created next time
  finally
    FLock.Release;
  end;
  FFrameEvent.SetEvent;
end;

procedure TKorgScreenManager.UpdateProcessStats(const R: TKSProcessResult);
var
  Now: QWord;
  I: Integer;
  Full: Int64;
  Mons: TKSMonitorInfoArray;
begin
  Now := KSNowMicro;
  Mons := FProcessor.Layout.ToArray;
  Full := 0;
  for I := 0 to High(Mons) do
    Inc(Full, Int64(Mons[I].Width) * Mons[I].Height * 4);
  FStatsLock.Acquire;
  try
    Inc(FStats.FramesProcessed);
    FProcRate.Tick(Now);
    FStats.TotalTiles := R.TotalTiles;
    FStats.ModifiedTiles := R.DirtyTiles;
    FStats.UnchangedTiles := R.TotalTiles - R.DirtyTiles;
    if R.TotalTiles > 0 then
      FStats.ModifiedPercent := R.DirtyTiles * 100.0 / R.TotalTiles
    else
      FStats.ModifiedPercent := 0;
    Inc(FStats.HashCollisions, R.Collisions);
    FStats.FullFrameRawBytes := Full;
    FStats.DiffTimeMs.Add(R.DiffMicro / 1000);
    if R.Emitted then
    begin
      FEmitRate.Tick(Now);
      FStats.RectsLastFrame := R.Encode.Regions;
      FStats.LastFrameRawBytes := R.Encode.RawBytes;
      FStats.LastFrameEncodedBytes := R.Encode.EncodedBytes;
      if KSIsKeyFrame(R.Kind) then
      begin
        Inc(FStats.KeyFrames);
        FStats.LastKeyFrameEncodedBytes := R.Encode.EncodedBytes;
      end;
      Inc(FStats.TotalRawBytes, R.Encode.RawBytes);
      Inc(FStats.TotalEncodedBytes, R.Encode.EncodedBytes);
      if FStats.TotalEncodedBytes > 0 then
        FStats.CompressionRatio := FStats.TotalRawBytes / FStats.TotalEncodedBytes;
      FStats.EncodeTimeMs.Add(R.Encode.TimeMicro / 1000);
    end
    else
    begin
      FStats.RectsLastFrame := 0;
      FStats.LastFrameRawBytes := 0;
      FStats.LastFrameEncodedBytes := 0;
    end;
  finally
    FStatsLock.Release;
  end;
end;

function TKorgScreenManager.ProcessOne(Frame: TKSCapturedFrame): TKSProcessResult;
var
  I: Integer;
  Mons: TKSMonitorInfoArray;
  Img: TKSImage;
  Match: Boolean;
begin
  Result := Default(TKSProcessResult);
  FProcLock.Acquire;
  try
    { Discard frames captured with a different layout (the layout has
      the reduced sizes when FAppliedScale < 100). }
    Mons := FProcessor.Layout.ToArray;
    Match := Length(Mons) = Frame.Count;
    for I := 0 to High(Mons) do
    begin
      Img := Frame.ImageOf(Mons[I].MonitorID);
      if (Img = nil) or (KSScaledLength(Img.Width, FAppliedScale) <> Mons[I].Width) or
         (KSScaledLength(Img.Height, FAppliedScale) <> Mons[I].Height) then
        Match := False;
    end;
    if not Match then
    begin
      if Length(Mons) > 0 then
      begin
        { size mismatch without a reported layout change (resolution
          changed between checks): reload now. }
        FProcLock.Release;
        try
          ReloadMonitors;
        finally
          FProcLock.Acquire;
        end;
      end;
      Exit;
    end;
    FFrameMessages := 0;
    Result := FProcessor.ProcessFrame(ReduceFrame(Frame), @SinkMessage);
  finally
    FProcLock.Release;
  end;
  UpdateProcessStats(Result);
  if Result.Emitted then
    RaiseUpdate;
end;

procedure TKorgScreenManager.DoProcessStep;
var
  Frame: TKSCapturedFrame;
  Full: Boolean;
begin
  ApplyPendingSettings;
  { Backpressure. }
  FQueueLock.Acquire;
  try
    Full := (FMaxQueuedPackets > 0) and (FQueue.Count >= FMaxQueuedPackets);
  finally
    FQueueLock.Release;
  end;
  if Full then
  begin
    if FBackpressure = kbpCoalesce then
    begin
      { Wait for the consumer; captures keep coalescing in the slot. }
      FSpaceEvent.WaitFor(100);
      FFrameEvent.SetEvent;  // come back even if no new capture arrives
      Exit;
    end
    else
    begin
      ClearQueue(True);
      FProcLock.Acquire;
      try
        FProcessor.EmitConfig(@SinkMessage);
        FProcessor.RequestKeyFrame(True);
      finally
        FProcLock.Release;
      end;
    end;
  end;
  FLock.Acquire;
  try
    Frame := FSlot;
    FSlot := nil;
  finally
    FLock.Release;
  end;
  if Frame = nil then
    Exit;
  try
    ProcessOne(Frame);
  finally
    FLock.Acquire;
    try
      if FSpare = nil then
        FSpare := Frame
      else
        Frame.Free;
    finally
      FLock.Release;
    end;
  end;
end;

function TKorgScreenManager.CaptureOnce: TKSProcessResult;
begin
  CheckState([kmsInitialized], 'CaptureOnce');
  ApplyPendingSettings;
  Result := Default(TKSProcessResult);
  { After threaded capture the private frame may have been handed over
    (frames are swapped between capture slot and spare). }
  if FCapFrame = nil then
  begin
    FLock.Acquire;
    try
      FCapFrame := FSpare;
      FSpare := nil;
    finally
      FLock.Release;
    end;
    if FCapFrame = nil then
      FCapFrame := TKSCapturedFrame.Create;
  end;
  if not CaptureInto(FCapFrame) then
  begin
    ApplyPendingSettings;   // layout may have changed
    Exit;
  end;
  Result := ProcessOne(FCapFrame);
end;

function TKorgScreenManager.CaptureRegion(const R: TKSRect; Dst: TKSImage): Boolean;
begin
  if FBackend = nil then
    Exit(False);
  FBackendLock.Acquire;
  try
    Result := FBackend.CaptureRegion(R, Dst) = kcrOK;
  finally
    FBackendLock.Release;
  end;
end;

{ queue }

procedure TKorgScreenManager.UpdateSpaceEvent;
begin
  { caller may or may not hold FQueueLock; events are thread-safe }
  if (FMaxQueuedPackets <= 0) or (FQueue.Count < FMaxQueuedPackets) then
    FSpaceEvent.SetEvent
  else
    FSpaceEvent.ResetEvent;
end;

procedure TKorgScreenManager.SinkMessage(Data: PByte; Size: PtrInt;
  const Info: TKSMessageInfo);
var
  P: TKSPacket;
begin
  FQueueLock.Acquire;
  try
    if FFreePackets.Count > 0 then
    begin
      P := TKSPacket(FFreePackets[FFreePackets.Count - 1]);
      FFreePackets.Delete(FFreePackets.Count - 1);
    end
    else
      P := TKSPacket.Create;
  finally
    FQueueLock.Release;
  end;
  if Length(P.Data) < Size then
    SetLength(P.Data, Size);
  Move(Data^, P.Data[0], Size);
  P.Size := Size;
  P.Info := Info;
  FQueueLock.Acquire;
  try
    FQueue.Add(P);
    FQueueEvent.SetEvent;
    UpdateSpaceEvent;
    FStatsLock.Acquire;
    FStats.QueuedPackets := FQueue.Count;
    FStatsLock.Release;
  finally
    FQueueLock.Release;
  end;
  Inc(FFrameMessages);
end;

function TKorgScreenManager.GetNextUpdate(out APacket: TKSPacket;
  ATimeoutMs: Cardinal): Boolean;
var
  Deadline, Now: QWord;
begin
  APacket := nil;
  Deadline := KSNowMicro + QWord(ATimeoutMs) * 1000;
  repeat
    FQueueLock.Acquire;
    try
      if FQueue.Count > 0 then
      begin
        APacket := TKSPacket(FQueue[0]);
        FQueue.Delete(0);
        if FQueue.Count = 0 then
          FQueueEvent.ResetEvent;
        UpdateSpaceEvent;
        FStatsLock.Acquire;
        FStats.QueuedPackets := FQueue.Count;
        FStatsLock.Release;
        Exit(True);
      end;
    finally
      FQueueLock.Release;
    end;
    Now := KSNowMicro;
    if (ATimeoutMs = 0) or (Now >= Deadline) then
      Exit(False);
    FQueueEvent.WaitFor((Deadline - Now) div 1000 + 1);
  until False;
end;

procedure TKorgScreenManager.ReleasePacket(APacket: TKSPacket);
begin
  if APacket = nil then
    Exit;
  FQueueLock.Acquire;
  try
    if (FFreePackets.Count < 2 * FMaxQueuedPackets + 8) and (Length(APacket.Data) <= 4 * 1024 * 1024) then
    begin
      FFreePackets.Add(APacket);
      APacket := nil;
    end;
  finally
    FQueueLock.Release;
  end;
  APacket.Free;
end;

function TKorgScreenManager.QueuedPackets: Integer;
begin
  FQueueLock.Acquire;
  try
    Result := FQueue.Count;
  finally
    FQueueLock.Release;
  end;
end;

procedure TKorgScreenManager.ClearQueue(CountAsDiscarded: Boolean);
var
  I, N: Integer;
begin
  FQueueLock.Acquire;
  try
    N := FQueue.Count;
    for I := 0 to N - 1 do
      FFreePackets.Add(FQueue[I]);
    FQueue.Clear;
    FQueueEvent.ResetEvent;
    UpdateSpaceEvent;
  finally
    FQueueLock.Release;
  end;
  if CountAsDiscarded then
  begin
    FStatsLock.Acquire;
    Inc(FStats.PacketsDiscarded, N);
    FStats.QueuedPackets := 0;
    FStatsLock.Release;
  end;
end;

function TKorgScreenManager.GetStatistics: TKSSourceStatistics;
var
  Now: QWord;
begin
  Now := KSNowMicro;
  FStatsLock.Acquire;
  try
    FStats.CaptureFPS := FCapRate.Rate(Now);
    FStats.ProcessedFPS := FProcRate.Rate(Now);
    FStats.EmittedFPS := FEmitRate.Rate(Now);
    Result := FStats;
  finally
    FStatsLock.Release;
  end;
end;

{ events }

procedure TKorgScreenManager.RaiseUpdate;
begin
  if not Assigned(FOnUpdateAvailable) then
    Exit;
  if FEventMode = kemWorkerThread then
    FOnUpdateAvailable(Self)
  else
  begin
    FEvtLock.Acquire;
    try
      FPendingUpdate := True;
      if not FDispatchQueued then
      begin
        FDispatchQueued := True;
        TThread.Queue(nil, @DispatchEvents);
      end;
    finally
      FEvtLock.Release;
    end;
  end;
end;

procedure TKorgScreenManager.RaiseConfig;
begin
  if not Assigned(FOnMonitorConfigChanged) then
    Exit;
  if FEventMode = kemWorkerThread then
    FOnMonitorConfigChanged(Self)
  else
  begin
    FEvtLock.Acquire;
    try
      FPendingConfig := True;
      if not FDispatchQueued then
      begin
        FDispatchQueued := True;
        TThread.Queue(nil, @DispatchEvents);
      end;
    finally
      FEvtLock.Release;
    end;
  end;
end;

procedure TKorgScreenManager.RaiseError(const Msg: string);
begin
  FEvtLock.Acquire;
  FLastError := Msg;
  FEvtLock.Release;
  if not Assigned(FOnCaptureError) then
    Exit;
  if FEventMode = kemWorkerThread then
    FOnCaptureError(Self, Msg)
  else
  begin
    FEvtLock.Acquire;
    try
      if FPendingErrors.Count < 32 then
        FPendingErrors.Add(Msg);
      if not FDispatchQueued then
      begin
        FDispatchQueued := True;
        TThread.Queue(nil, @DispatchEvents);
      end;
    finally
      FEvtLock.Release;
    end;
  end;
end;

procedure TKorgScreenManager.DispatchEvents;
var
  U, C: Boolean;
  Errs: TStringArray;
  I: Integer;
begin
  FEvtLock.Acquire;
  try
    U := FPendingUpdate;
    C := FPendingConfig;
    Errs := FPendingErrors.ToStringArray;
    FPendingErrors.Clear;
    FPendingUpdate := False;
    FPendingConfig := False;
    FDispatchQueued := False;
  finally
    FEvtLock.Release;
  end;
  for I := 0 to High(Errs) do
    if Assigned(FOnCaptureError) then
      FOnCaptureError(Self, Errs[I]);
  if C and Assigned(FOnMonitorConfigChanged) then
    FOnMonitorConfigChanged(Self);
  if U and Assigned(FOnUpdateAvailable) then
    FOnUpdateAvailable(Self);
end;

end.
