{ KorgScreenLibrary - TKorgScreenReceiver (public receiver API).

  Thread-safe facade over TKSFrameDecoder + TKSReconstructor. The
  application passes every buffer received from its transport to
  ApplyUpdate; the receiver validates, decodes and applies it, and keeps
  the reconstructed monitors in memory.

  Events are called synchronously from the thread that calls ApplyUpdate
  (no hidden threads). In an LCL application that receives on a worker
  thread, use TThread.Queue inside the handlers before touching controls.

  Typical use:
     R := TKorgScreenReceiver.Create;
     R.Initialize;
     R.OnSyncLost := @HandleSyncLost;    // ask the source for a key frame
     ... for every buffer from the transport:
     R.ApplyUpdate(Buffer);
     ... for display:
     R.GetVirtualDesktopImage(Img, OX, OY);  or  R.GetMonitorImage(ID, Img) }
unit KorgScreenReceiver;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, Classes, SyncObjs, KorgScreenTypes, KorgScreenBuffer, KorgScreenMonitor,
  KorgScreenProtocol, KorgScreenDecoder, KorgScreenReconstructor, KorgScreenParallel,
  KorgScreenStatistics;

type
  TKSReceiverNotifyEvent = procedure(Sender: TObject) of object;
  TKSReceiverFrameEvent = procedure(Sender: TObject; AFrameID: TKSFrameID;
    AKind: TKSFrameKind) of object;
  TKSReceiverErrorEvent = procedure(Sender: TObject; const AMessage: string) of object;

  TKorgScreenReceiver = class
  private
    FLock: TCriticalSection;
    FPool: TKSWorkerPool;
    FDecoder: TKSFrameDecoder;
    FRecon: TKSReconstructor;
    FMsg: TKSDecodedMessage;
    FStats: TKSReceiverStatistics;
    FFps: TKSRateCounter;
    FInitialized: Boolean;
    FNeedKeyFrame: Boolean;
    FSyncLostNotified: Boolean;  // OnSyncLost fired once per loss
    FDecoderThreads: Integer;
    FOnMonitorConfigChanged: TKSReceiverNotifyEvent;
    FOnFrameCompleted: TKSReceiverFrameEvent;
    FOnSyncLost: TKSReceiverNotifyEvent;
    FOnDecodeError: TKSReceiverErrorEvent;
    FLastError: string;
    function GetLimits: TKSDecodeLimits;
    procedure SetLimits(const AValue: TKSDecodeLimits);
    function GetState: TKSSyncState;
    procedure CheckInit;
  public
    constructor Create;
    destructor Destroy; override;
    { ADecoderThreads: extra threads used to decode the blocks of a
      message in parallel (-1 = automatic, 0 = calling thread only). }
    procedure Initialize(ADecoderThreads: Integer = -1);
    { Local monitor configuration (when the application transports it
      by other means). The first key frame of any stream is accepted. }
    procedure SetMonitorConfiguration(const AMonitors: TKSMonitorInfoArray);
    { Applies one message (monitor configuration or frame part). }
    function ApplyUpdate(Data: PByte; Size: PtrInt): TKSApplyResult; overload;
    function ApplyUpdate(const Buffer: TBytes): TKSApplyResult; overload;
    { Applies the messages of a frame in order; returns the result of
      the last one, or the first failure. }
    function ApplyFrame(const Buffers: array of TBytes): TKSApplyResult;
    { Copies the image of one monitor into Dst. False if unknown. }
    function GetMonitorImage(AMonitorID: TKSMonitorID; Dst: TKSImage): Boolean;
    { All monitors at their positions. OriginX/Y = virtual coordinates of
      Dst's top-left (negative when monitors are left of / above 0,0). }
    function GetVirtualDesktopImage(Dst: TKSImage; out OriginX, OriginY: Integer): Boolean; overload;
    function GetVirtualDesktopImage(Dst: TKSImage): Boolean; overload;
    function GetMonitors: TKSMonitorInfoArray;
    { True if the monitor changed in the last completed frame. }
    function MonitorChanged(AMonitorID: TKSMonitorID): Boolean;
    function LastFrameRects(AMonitorID: TKSMonitorID): TKSRectArray;
    { Clears the surfaces and waits for a key frame. }
    procedure Reset;
    function GetStatistics: TKSReceiverStatistics;
    { Direct access under lock (avoid copies for display). }
    procedure Lock;
    procedure Unlock;
    function SurfaceUnlocked(AMonitorID: TKSMonitorID): TKSImage;
    property State: TKSSyncState read GetState;
    { Set when a key frame is needed; cleared when one completes. }
    property NeedKeyFrame: Boolean read FNeedKeyFrame;
    property Limits: TKSDecodeLimits read GetLimits write SetLimits;
    property LastError: string read FLastError;
    property OnMonitorConfigChanged: TKSReceiverNotifyEvent read FOnMonitorConfigChanged write FOnMonitorConfigChanged;
    property OnFrameCompleted: TKSReceiverFrameEvent read FOnFrameCompleted write FOnFrameCompleted;
    property OnSyncLost: TKSReceiverNotifyEvent read FOnSyncLost write FOnSyncLost;
    property OnDecodeError: TKSReceiverErrorEvent read FOnDecodeError write FOnDecodeError;
  end;

implementation

uses
  KorgScreenCodecRaw, KorgScreenCodecZlib, KorgScreenCodecZstd, KorgScreenCodecImage;

constructor TKorgScreenReceiver.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FRecon := TKSReconstructor.Create;
  FMsg := TKSDecodedMessage.Create;
  FFps.Init;
  FDecoderThreads := -1;
end;

destructor TKorgScreenReceiver.Destroy;
begin
  FMsg.Free;
  FRecon.Free;
  FDecoder.Free;
  FPool.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TKorgScreenReceiver.Initialize(ADecoderThreads: Integer);
var
  OldLimits: TKSDecodeLimits;
  HadDecoder: Boolean;
begin
  FLock.Acquire;
  try
    HadDecoder := FDecoder <> nil;
    if HadDecoder then
      OldLimits := FDecoder.Limits;
    FreeAndNil(FDecoder);
    FreeAndNil(FPool);
    if ADecoderThreads < 0 then
      ADecoderThreads := KSDefaultWorkerThreads;
    FDecoderThreads := ADecoderThreads;
    FPool := TKSWorkerPool.Create(ADecoderThreads);
    FDecoder := TKSFrameDecoder.Create(FPool);
    if HadDecoder then
      FDecoder.Limits := OldLimits;
    FInitialized := True;
  finally
    FLock.Release;
  end;
end;

procedure TKorgScreenReceiver.CheckInit;
begin
  if not FInitialized then
    Initialize(FDecoderThreads);
end;

function TKorgScreenReceiver.GetLimits: TKSDecodeLimits;
begin
  CheckInit;
  Result := FDecoder.Limits;
end;

procedure TKorgScreenReceiver.SetLimits(const AValue: TKSDecodeLimits);
begin
  CheckInit;
  FLock.Acquire;
  try
    FDecoder.Limits := AValue;
  finally
    FLock.Release;
  end;
end;

function TKorgScreenReceiver.GetState: TKSSyncState;
begin
  FLock.Acquire;
  try
    Result := FRecon.State;
  finally
    FLock.Release;
  end;
end;

procedure TKorgScreenReceiver.SetMonitorConfiguration(const AMonitors: TKSMonitorInfoArray);
begin
  CheckInit;
  FLock.Acquire;
  try
    FRecon.SetConfiguration(AMonitors);
    FNeedKeyFrame := True;
  finally
    FLock.Release;
  end;
  if Assigned(FOnMonitorConfigChanged) then
    FOnMonitorConfigChanged(Self);
end;

function TKorgScreenReceiver.ApplyUpdate(Data: PByte; Size: PtrInt): TKSApplyResult;
var
  T0, T1: QWord;
  SyncLost, ConfigChanged, Completed: Boolean;
  ErrMsg: string;
  FrameID: TKSFrameID;
  Kind: TKSFrameKind;
begin
  CheckInit;
  SyncLost := False;
  ConfigChanged := False;
  Completed := False;
  ErrMsg := '';
  FrameID := 0;
  Kind := kfkFull;
  FLock.Acquire;
  try
    Inc(FStats.MessagesReceived);
    Inc(FStats.BytesReceived, Size);
    T0 := KSNowMicro;
    try
      FDecoder.DecodeMessage(Data, Size, FRecon.Monitors, FMsg);
    except
      on E: EKSInvalidData do
      begin
        Inc(FStats.InvalidMessages);
        FLastError := E.Message;
        ErrMsg := E.Message;
        { A rejected frame part leaves a hole in the sequence. A rejected
          configuration leaves the current state as it is. }
        if FRecon.State in [kssSynchronized, kssReceivingKeyFrame] then
          FRecon.MarkDesynchronized;
        FNeedKeyFrame := FRecon.State <> kssSynchronized;
        SyncLost := FNeedKeyFrame and not FSyncLostNotified;
        Result := karInvalid;
      end;
    end;
    if ErrMsg = '' then
    begin
      T1 := KSNowMicro;
      FStats.DecodeTimeMs.Add((T1 - T0) / 1000);
      try
        Result := FRecon.Apply(FMsg);
      except
        on E: EKSInvalidData do
        begin
          Inc(FStats.InvalidMessages);
          FLastError := E.Message;
          ErrMsg := E.Message;
          Result := karInvalid;
        end;
      end;
      FStats.ApplyTimeMs.Add((KSNowMicro - T1) / 1000);
      case Result of
        karApplied, karFrameCompleted:
          begin
            Inc(FStats.UpdatesApplied, FMsg.UpdateCount);
            Inc(FStats.DecodedPixelBytes, FMsg.DecodedPixelBytes);
          end;
        karDuplicate:
          Inc(FStats.DuplicatesIgnored);
      end;
      if Result = karFrameCompleted then
      begin
        Inc(FStats.FramesCompleted);
        if KSIsKeyFrame(FMsg.Frame.Kind) then
          Inc(FStats.KeyFramesCompleted);
        FStats.LastFrameID := FMsg.Frame.FrameID;
        FFps.Tick(KSNowMicro);
        Completed := True;
        FrameID := FMsg.Frame.FrameID;
        Kind := FMsg.Frame.Kind;
      end;
      ConfigChanged := Result = karConfigApplied;
      FNeedKeyFrame := FRecon.State <> kssSynchronized;
      { Waiting for the key frame that normally follows a configuration
        is not a loss of synchronization; receiving something that cannot
        be applied (gap, wrong stream, invalid data) is. }
      if Completed or ConfigChanged then
        FSyncLostNotified := False;
      SyncLost := (Result in [karNeedKeyFrame, karInvalid]) and not FSyncLostNotified;
    end;
    if SyncLost then
    begin
      Inc(FStats.SyncLossCount);
      FSyncLostNotified := True;
    end;
  finally
    FLock.Release;
  end;
  { Events outside the lock: handlers may call back into the receiver. }
  if (ErrMsg <> '') and Assigned(FOnDecodeError) then
    FOnDecodeError(Self, ErrMsg);
  if ConfigChanged and Assigned(FOnMonitorConfigChanged) then
    FOnMonitorConfigChanged(Self);
  if SyncLost and Assigned(FOnSyncLost) then
    FOnSyncLost(Self);
  if Completed and Assigned(FOnFrameCompleted) then
    FOnFrameCompleted(Self, FrameID, Kind);
end;

function TKorgScreenReceiver.ApplyUpdate(const Buffer: TBytes): TKSApplyResult;
begin
  if Length(Buffer) = 0 then
    Result := ApplyUpdate(nil, 0)
  else
    Result := ApplyUpdate(@Buffer[0], Length(Buffer));
end;

function TKorgScreenReceiver.ApplyFrame(const Buffers: array of TBytes): TKSApplyResult;
var
  I: Integer;
begin
  Result := karIgnored;
  for I := 0 to High(Buffers) do
  begin
    Result := ApplyUpdate(Buffers[I]);
    if Result in [karNeedKeyFrame, karInvalid] then
      Exit;
  end;
end;

function TKorgScreenReceiver.GetMonitorImage(AMonitorID: TKSMonitorID; Dst: TKSImage): Boolean;
var
  S: TKSImage;
begin
  FLock.Acquire;
  try
    S := FRecon.Surface(AMonitorID);
    Result := S <> nil;
    if Result then
      Dst.Assign(S);
  finally
    FLock.Release;
  end;
end;

function TKorgScreenReceiver.GetVirtualDesktopImage(Dst: TKSImage; out OriginX,
  OriginY: Integer): Boolean;
begin
  FLock.Acquire;
  try
    Result := FRecon.Layout.Count > 0;
    if Result then
      FRecon.ComposeVirtualDesktop(Dst, OriginX, OriginY)
    else
    begin
      OriginX := 0;
      OriginY := 0;
    end;
  finally
    FLock.Release;
  end;
end;

function TKorgScreenReceiver.GetVirtualDesktopImage(Dst: TKSImage): Boolean;
var
  OX, OY: Integer;
begin
  Result := GetVirtualDesktopImage(Dst, OX, OY);
end;

function TKorgScreenReceiver.GetMonitors: TKSMonitorInfoArray;
begin
  FLock.Acquire;
  try
    Result := FRecon.Monitors;
  finally
    FLock.Release;
  end;
end;

function TKorgScreenReceiver.MonitorChanged(AMonitorID: TKSMonitorID): Boolean;
begin
  FLock.Acquire;
  try
    Result := FRecon.MonitorChanged(AMonitorID);
  finally
    FLock.Release;
  end;
end;

function TKorgScreenReceiver.LastFrameRects(AMonitorID: TKSMonitorID): TKSRectArray;
begin
  FLock.Acquire;
  try
    Result := FRecon.LastFrameRects(AMonitorID);
  finally
    FLock.Release;
  end;
end;

procedure TKorgScreenReceiver.Reset;
begin
  FLock.Acquire;
  try
    FRecon.Reset;
    FNeedKeyFrame := FRecon.State <> kssNoConfig;
  finally
    FLock.Release;
  end;
end;

function TKorgScreenReceiver.GetStatistics: TKSReceiverStatistics;
begin
  FLock.Acquire;
  try
    FStats.FPS := FFps.Rate(KSNowMicro);
    Result := FStats;
  finally
    FLock.Release;
  end;
end;

procedure TKorgScreenReceiver.Lock;
begin
  FLock.Acquire;
end;

procedure TKorgScreenReceiver.Unlock;
begin
  FLock.Release;
end;

function TKorgScreenReceiver.SurfaceUnlocked(AMonitorID: TKSMonitorID): TKSImage;
begin
  Result := FRecon.Surface(AMonitorID);
end;

end.
