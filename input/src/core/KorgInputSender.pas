{ KorgInputLibrary - TKorgInputSender (controlling computer).

  Turns local input into protocol messages:

    viewer control events  --+
    (Surface coordinates)    +--> standardized events --> batching /
    global capture backend --+    sequence ids, stamps     coalescing --> TBytes
                                                                          (OnPacket or queue)

  * Coordinates: the remote monitor layout (received in a MonitorConfig
    message from the receiver) lives in Coordinates; View describes how
    the remote desktop is drawn in the local viewer control, so that
    MouseMoveSurface / MouseButtonSurface convert a click on the viewer
    into the exact remote VIRTUAL pixel.
  * Keyboard modes (TKIKeyboardMode): in kkmText a key press that
    produces a printable character without shortcut modifiers becomes a
    text event (its release is suppressed); everything else (arrows,
    F-keys, Ctrl+C...) remains a key event, resolved by logical key on the
    receiver. In kkmPhysical only key events are sent.
  * Mouse moves are coalesced for MoveCoalesceUs; key and button events
    flush immediately, preserving order.
  * StateSync messages are produced periodically by Tick so the receiver
    can release keys whose key-up was lost.

  Thread safety: every public method can be called from any thread
  (an internal lock serializes them). OnPacket is called with the lock
  held, from the calling thread (or the capture thread): it must not call
  back into the sender. }
unit KorgInputSender;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, Classes, SyncObjs, KorgInputTypes, KorgInputEvents, KorgInputProtocol,
  KorgInputSerializer, KorgInputCoordinates, KorgInputState, KorgInputManager,
  KorgInputStatistics;

type
  TKIPacketEvent = procedure(Sender: TObject; const Data: TBytes) of object;

  { How globally captured absolute pointer positions are sent. }
  TKICaptureMapping = (
    kcmNormalized,   // local virtual desktop mapped proportionally onto the remote one
    kcmRelative      // only motion deltas (KVM-like)
  );

  TKorgInputSender = class
  private
    FLock: TCriticalSection;
    FSessionID: TKISessionID;
    FSeq: TKISequenceID;
    FMode: TKIKeyboardMode;
    FCoords: TKorgInputCoordinates;        // remote layout
    FLocalCoords: TKorgInputCoordinates;   // local layout (global capture)
    FView: TKISurfaceView;
    FState: TKIInputState;
    FTextKeys: array of LongWord;          // keys whose press became text
    FPending: TKIInputEventArray;
    FPendingCount: Integer;
    FPendingSince: TKITimestamp;
    FMoveCoalesceUs: QWord;
    FMaxBatch: Integer;
    FWithCRC: Boolean;
    FStateSyncIntervalMs: Cardinal;
    FLastSync: TKITimestamp;
    FLastX, FLastY: Integer;
    FLastMonitor: TKIMonitorID;
    FHasPosition: Boolean;
    FOnPacket: TKIPacketEvent;
    FQueue: array of TBytes;
    FQueueHead: Integer;
    FMaxQueued: Integer;
    FStats: TKIStatistics;
    FCapture: TKICaptureBackend;
    FOwnsCapture: Boolean;
    FCaptureMapping: TKICaptureMapping;
    FCaptureLastX, FCaptureLastY: Integer;
    FCaptureHasPos: Boolean;
    FEnabled: Boolean;
    FForwardAltGr: Boolean;
    function NextSeq: TKISequenceID; inline;
    procedure Emit(const Data: TBytes);
    procedure FlushLocked;
    procedure AddEvent(E: TKIInputEvent);
    procedure SendControlLocked(Cmd: TKIControlCommand; Arg: LongWord);
    procedure SendStateSyncLocked;
    function IsTextKey(Code: LongWord; Remove: Boolean): Boolean;
    procedure AddTextKey(Code: LongWord);
    procedure SetKeyboardMode(AValue: TKIKeyboardMode);
    procedure CaptureCallback(const E: TKIInputEvent);
    procedure SetView(const AValue: TKISurfaceView);
    function GetView: TKISurfaceView;
  public
    constructor Create;
    destructor Destroy; override;

    { --- session / configuration --- }
    { Starts a new session (new random SessionID unless given), resets
      sequence numbers and state. }
    procedure NewSession(ASessionID: TKISessionID = 0);
    { Applies a MonitorConfig message received from the controlled side.
      Returns False if Data is not a valid MonitorConfig. }
    function ApplyMonitorConfig(const Data: TBytes): Boolean;
    procedure SetRemoteMonitors(const M: TKIMonitorInfoArray; AConfigID: LongWord);
    { Handles a message from the receiver (MonitorConfig or Control).
      Returns False if it is not valid. }
    function ProcessMessage(const Data: TBytes): Boolean;

    { --- viewer input (coordinates of the viewer control) --- }
    function MouseMoveSurface(SX, SY: Double): Boolean;
    function MouseButtonSurface(SX, SY: Double; Button: TKIMouseButton; Down: Boolean): Boolean;

    { --- remote VIRTUAL coordinates --- }
    procedure MouseMoveTo(X, Y: Integer);
    { Moves inside a remote monitor (monitor-local pixels, robust to
      changes of monitor positions). }
    procedure MouseMoveOnMonitor(AMonitorID: TKIMonitorID; LX, LY: Integer);
    procedure MouseMoveRelative(DX, DY: Integer);
    procedure MouseButton(Button: TKIMouseButton; Down: Boolean);
    { Delta in KI_WHEEL_DELTA units (120 = one notch). }
    procedure MouseWheel(Delta: Integer; Horizontal: Boolean = False);
    procedure Click(Button: TKIMouseButton; X, Y: Integer; Count: Integer = 1);

    { --- keyboard --- }
    { KeyCode = HID usage; Logical = KorgInputKeyboard logical key (0 =
      US default); Unicode = produced character (0 = none). }
    procedure KeyDown(KeyCode: LongWord; Unicode: LongWord = 0; Logical: LongWord = 0;
      IsRepeat: Boolean = False);
    procedure KeyUp(KeyCode: LongWord; Logical: LongWord = 0);
    procedure SendKey(const K: TKIKeyboardEvent);
    { Text to insert (any Unicode: surrogates, combining sequences, emoji). }
    procedure SendText(const S: UTF8String);
    { Types a key combination: presses modifiers, the key, releases all. }
    procedure SendShortcut(const Modifiers: array of LongWord; KeyCode: LongWord);

    { --- generic --- }
    procedure SendEvent(const E: TKIInputEvent);
    procedure ReleaseAll;          // local release + kccReleaseAll
    procedure EndSession;          // releases everything, kccSessionEnd
    procedure RequestMonitorConfig;
    procedure SendStateSync;
    procedure Flush;
    { Call periodically (e.g. every 5-10 ms from a timer): flushes
      coalesced moves and sends the periodic StateSync. }
    procedure Tick;

    { --- global capture --- }
    { Starts capturing the local keyboard / mouse with a capture backend
      (nil = best available). Local layout is used for kcmNormalized. }
    procedure StartCapture(ABackend: TKICaptureBackend = nil; AOwnsBackend: Boolean = True);
    procedure StopCapture;
    function Capturing: Boolean;

    { --- output --- }
    { Packet queue used when OnPacket is not assigned. }
    function PopPacket(out Data: TBytes): Boolean;
    function QueuedPackets: Integer;

    property SessionID: TKISessionID read FSessionID;
    property KeyboardMode: TKIKeyboardMode read FMode write SetKeyboardMode;
    property Coordinates: TKorgInputCoordinates read FCoords;
    property LocalCoordinates: TKorgInputCoordinates read FLocalCoords;
    property View: TKISurfaceView read GetView write SetView;
    property State: TKIInputState read FState;
    property MoveCoalesceUs: QWord read FMoveCoalesceUs write FMoveCoalesceUs;
    property MaxBatch: Integer read FMaxBatch write FMaxBatch;
    property WithCRC: Boolean read FWithCRC write FWithCRC;
    property StateSyncIntervalMs: Cardinal read FStateSyncIntervalMs write FStateSyncIntervalMs;
    property CaptureMapping: TKICaptureMapping read FCaptureMapping write FCaptureMapping;
    property MaxQueuedPackets: Integer read FMaxQueued write FMaxQueued;
    { False: input is discarded (e.g. viewer not focused). }
    property Enabled: Boolean read FEnabled write FEnabled;
    { Text mode: forward AltGr (AltRight) presses as keys. Default False:
      AltGr only composes characters locally. }
    property ForwardAltGr: Boolean read FForwardAltGr write FForwardAltGr;
    property Statistics: TKIStatistics read FStats;
    property OnPacket: TKIPacketEvent read FOnPacket write FOnPacket;
  end;

implementation

uses
  KorgInputKeyboard, KorgInputSecurity, KorgInputUnicode;

constructor TKorgInputSender.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FCoords := TKorgInputCoordinates.Create;
  FLocalCoords := TKorgInputCoordinates.Create;
  FState := TKIInputState.Create;
  FStats := TKIStatistics.Create;
  FMoveCoalesceUs := 8000;
  FMaxBatch := 64;
  FWithCRC := True;
  FStateSyncIntervalMs := 1000;
  FMaxQueued := 4096;
  FMode := kkmPhysical;
  FEnabled := True;
  FView := TKISurfaceView.Make(TKIRect.Make(0, 0, 0, 0), 0, 0);
  NewSession;
end;

destructor TKorgInputSender.Destroy;
begin
  StopCapture;
  FStats.Free;
  FState.Free;
  FLocalCoords.Free;
  FCoords.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKorgInputSender.NextSeq: TKISequenceID;
begin
  Inc(FSeq);
  Result := FSeq;
end;

procedure TKorgInputSender.Emit(const Data: TBytes);
begin
  FStats.AddMessageOut(Length(Data));
  if Assigned(FOnPacket) then
    FOnPacket(Self, Data)
  else
  begin
    if Length(FQueue) - FQueueHead >= FMaxQueued then
      Exit;     // consumer not reading: drop (state sync repairs keys)
    SetLength(FQueue, Length(FQueue) + 1);
    FQueue[High(FQueue)] := Data;
  end;
end;

procedure TKorgInputSender.FlushLocked;
var
  M: TKIEventsMsg;
begin
  if FPendingCount = 0 then
    Exit;
  M := Default(TKIEventsMsg);
  M.SessionID := FSessionID;
  M.ConfigID := FCoords.ConfigID;
  M.Events := Copy(FPending, 0, FPendingCount);
  FPendingCount := 0;
  FStats.AddSent(Length(M.Events));
  Emit(KIEncodeEvents(M, FWithCRC));
end;

procedure TKorgInputSender.AddEvent(E: TKIInputEvent);
var
  Now: TKITimestamp;
  IsMove: Boolean;
begin
  Now := KINowMicros;
  IsMove := KIIsMouseMove(E);
  { Coalescing: an absolute move replaces a pending absolute move; a
    relative move is added to a pending relative move. }
  if IsMove and (FPendingCount > 0) and KIIsMouseMove(FPending[FPendingCount - 1]) and
    (FPending[FPendingCount - 1].Mouse.EventType = E.Mouse.EventType) and
    (FPending[FPendingCount - 1].Mouse.CoordSpace = E.Mouse.CoordSpace) then
  begin
    if E.Mouse.EventType = kmeMoveRelative then
    begin
      Inc(E.Mouse.DeltaX, FPending[FPendingCount - 1].Mouse.DeltaX);
      Inc(E.Mouse.DeltaY, FPending[FPendingCount - 1].Mouse.DeltaY);
    end;
    E.SetStamp(NextSeq, Now);
    FPending[FPendingCount - 1] := E;
    FStats.AddCoalesced;
    FStats.AddCaptured;
  end
  else
  begin
    E.SetStamp(NextSeq, Now);
    if FPendingCount = 0 then
      FPendingSince := Now;
    if FPendingCount = Length(FPending) then
      SetLength(FPending, FPendingCount * 2 + 16);
    FPending[FPendingCount] := E;
    Inc(FPendingCount);
    FStats.AddCaptured;
  end;
  FState.Apply(E);
  if (not IsMove) or (FMoveCoalesceUs = 0) or (FPendingCount >= FMaxBatch) then
    FlushLocked;
end;

procedure TKorgInputSender.SendControlLocked(Cmd: TKIControlCommand; Arg: LongWord);
var
  C: TKIControlMsg;
begin
  FlushLocked;
  C := Default(TKIControlMsg);
  C.SessionID := FSessionID;
  C.SequenceID := NextSeq;
  C.Timestamp := KINowMicros;
  C.Command := Cmd;
  C.Arg := Arg;
  Emit(KIEncodeControl(C, FWithCRC));
end;

procedure TKorgInputSender.SendStateSyncLocked;
var
  S: TKIStateSyncMsg;
  K: TKIKeyCodeArray;
  I: Integer;
begin
  FlushLocked;
  S := Default(TKIStateSyncMsg);
  S.SessionID := FSessionID;
  S.SequenceID := NextSeq;
  S.Timestamp := KINowMicros;
  S.Buttons := FState.Buttons;
  S.Modifiers := FState.Modifiers;
  K := FState.PressedKeys;
  SetLength(S.PressedKeys, Length(K));
  for I := 0 to High(K) do
    S.PressedKeys[I] := K[I];
  FLastSync := S.Timestamp;
  Emit(KIEncodeStateSync(S, FWithCRC));
end;

function TKorgInputSender.IsTextKey(Code: LongWord; Remove: Boolean): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(FTextKeys) do
    if FTextKeys[I] = Code then
    begin
      if Remove then
      begin
        FTextKeys[I] := FTextKeys[High(FTextKeys)];
        SetLength(FTextKeys, Length(FTextKeys) - 1);
      end;
      Exit(True);
    end;
  Result := False;
end;

procedure TKorgInputSender.AddTextKey(Code: LongWord);
begin
  if IsTextKey(Code, False) then
    Exit;
  SetLength(FTextKeys, Length(FTextKeys) + 1);
  FTextKeys[High(FTextKeys)] := Code;
end;

procedure TKorgInputSender.NewSession(ASessionID: TKISessionID);
begin
  FLock.Enter;
  try
    if ASessionID = 0 then
      ASessionID := KINewSessionID;
    FSessionID := ASessionID;
    FSeq := 0;
    FState.Clear;
    FTextKeys := nil;
    FPendingCount := 0;
    FHasPosition := False;
    FLastSync := 0;
  finally
    FLock.Leave;
  end;
end;

function TKorgInputSender.ProcessMessage(const Data: TBytes): Boolean;
var
  Msg: TKIMessage;
  Err: string;
begin
  Result := False;
  if Length(Data) = 0 then
    Exit;
  if not KITryDecodeMessage(@Data[0], Length(Data), TKIDecodeLimits.Default, Msg, Err) then
    Exit;
  FStats.AddMessageIn(Length(Data));
  case Msg.MsgType of
    kmtMonitorConfig:
      begin
        try
          SetRemoteMonitors(Msg.MonitorConfig.Monitors, Msg.MonitorConfig.ConfigID);
          Result := True;
        except
          on EKorgInput do
            Result := False;
        end;
      end;
    kmtControl:
      Result := True;   // kccPause / kccResume are informative for the UI
  end;
end;

function TKorgInputSender.ApplyMonitorConfig(const Data: TBytes): Boolean;
var
  Msg: TKIMessage;
  Err: string;
begin
  Result := (Length(Data) > 0) and
    KITryDecodeMessage(@Data[0], Length(Data), TKIDecodeLimits.Default, Msg, Err) and
    (Msg.MsgType = kmtMonitorConfig);
  if Result then
    SetRemoteMonitors(Msg.MonitorConfig.Monitors, Msg.MonitorConfig.ConfigID);
end;

procedure TKorgInputSender.SetRemoteMonitors(const M: TKIMonitorInfoArray; AConfigID: LongWord);
begin
  FLock.Enter;
  try
    FlushLocked;
    FCoords.SetMonitors(M, AConfigID);
    if FView.Source.IsEmpty then
      FView.Source := FCoords.VirtualBounds;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.SetView(const AValue: TKISurfaceView);
begin
  FLock.Enter;
  FView := AValue;
  FLock.Leave;
end;

function TKorgInputSender.GetView: TKISurfaceView;
begin
  FLock.Enter;
  Result := FView;
  FLock.Leave;
end;

procedure TKorgInputSender.SetKeyboardMode(AValue: TKIKeyboardMode);
begin
  FLock.Enter;
  try
    if FMode = AValue then
      Exit;
    FMode := AValue;
    FTextKeys := nil;
    SendControlLocked(kccKeyboardMode, Ord(AValue));
  finally
    FLock.Leave;
  end;
end;

function TKorgInputSender.MouseMoveSurface(SX, SY: Double): Boolean;
var
  X, Y: Integer;
begin
  FLock.Enter;
  try
    Result := FCoords.SurfaceToVirtual(FView, SX, SY, X, Y);
  finally
    FLock.Leave;
  end;
  if Result then
    MouseMoveTo(X, Y);
end;

function TKorgInputSender.MouseButtonSurface(SX, SY: Double; Button: TKIMouseButton;
  Down: Boolean): Boolean;
var
  X, Y: Integer;
begin
  FLock.Enter;
  try
    Result := FCoords.SurfaceToVirtual(FView, SX, SY, X, Y);
  finally
    FLock.Leave;
  end;
  { A release is always sent (even outside the image) so that a drag
    that ends outside the view does not leave the button pressed. }
  if Result then
    MouseMoveTo(X, Y);
  if Result or not Down then
    MouseButton(Button, Down);
  Result := Result or not Down;
end;

procedure TKorgInputSender.MouseMoveTo(X, Y: Integer);
var
  M: TKIMouseEvent;
  AID: TKIMonitorID;
  LX, LY: Integer;
begin
  if not FEnabled then
    Exit;
  FLock.Enter;
  try
    if FHasPosition and (FLastX = X) and (FLastY = Y) then
      Exit;
    M := KIMouseEvent(kmeMove, X, Y);
    if FCoords.VirtualToMonitor(X, Y, AID, LX, LY) then
      M.MonitorID := AID;
    M.CoordSpace := kcsVirtual;
    M.Buttons := FState.Buttons;
    M.Modifiers := FState.Modifiers;
    FLastX := X;
    FLastY := Y;
    FLastMonitor := M.MonitorID;
    FHasPosition := True;
    AddEvent(KIMouseInputEvent(M));
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.MouseMoveOnMonitor(AMonitorID: TKIMonitorID; LX, LY: Integer);
var
  M: TKIMouseEvent;
  X, Y: Integer;
begin
  if not FEnabled then
    Exit;
  FLock.Enter;
  try
    M := KIMouseEvent(kmeMove, LX, LY);
    M.MonitorID := AMonitorID;
    M.CoordSpace := kcsMonitor;
    M.Buttons := FState.Buttons;
    if FCoords.MonitorToVirtual(AMonitorID, LX, LY, X, Y) then
    begin
      FLastX := X;
      FLastY := Y;
      FHasPosition := True;
    end
    else
      FHasPosition := False;
    AddEvent(KIMouseInputEvent(M));
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.MouseMoveRelative(DX, DY: Integer);
var
  M: TKIMouseEvent;
begin
  if (not FEnabled) or ((DX = 0) and (DY = 0)) then
    Exit;
  FLock.Enter;
  try
    M := KIMouseEvent(kmeMoveRelative, 0, 0);
    M.DeltaX := DX;
    M.DeltaY := DY;
    M.Buttons := FState.Buttons;
    FHasPosition := False;
    AddEvent(KIMouseInputEvent(M));
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.MouseButton(Button: TKIMouseButton; Down: Boolean);
var
  M: TKIMouseEvent;
begin
  if Button = kmbNone then
    Exit;
  FLock.Enter;
  try
    { Disabled: presses are dropped, releases of pressed buttons pass. }
    if (not FEnabled) and (Down or not (Button in FState.Buttons)) then
      Exit;
    if Down and (Button in FState.Buttons) then
      Exit;
    if (not Down) and not (Button in FState.Buttons) then
      Exit;
    if Down then
      M := KIMouseEvent(kmeButtonDown, FLastX, FLastY, Button)
    else
      M := KIMouseEvent(kmeButtonUp, FLastX, FLastY, Button);
    M.MonitorID := FLastMonitor;
    M.Modifiers := FState.Modifiers;
    AddEvent(KIMouseInputEvent(M));
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.MouseWheel(Delta: Integer; Horizontal: Boolean);
var
  M: TKIMouseEvent;
begin
  if (not FEnabled) or (Delta = 0) then
    Exit;
  FLock.Enter;
  try
    if Horizontal then
      M := KIMouseEvent(kmeHWheel, FLastX, FLastY)
    else
      M := KIMouseEvent(kmeWheel, FLastX, FLastY);
    M.WheelDelta := Delta;
    M.Buttons := FState.Buttons;
    M.Modifiers := FState.Modifiers;
    AddEvent(KIMouseInputEvent(M));
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.Click(Button: TKIMouseButton; X, Y: Integer; Count: Integer);
var
  I: Integer;
begin
  MouseMoveTo(X, Y);
  for I := 1 to Count do
  begin
    MouseButton(Button, True);
    MouseButton(Button, False);
  end;
end;

procedure TKorgInputSender.KeyDown(KeyCode: LongWord; Unicode: LongWord; Logical: LongWord;
  IsRepeat: Boolean);
var
  K: TKIKeyboardEvent;
begin
  K := KIKeyEvent(kkeKeyDown, KeyCode, [], Unicode);
  if Logical <> 0 then
    K.VirtualKeyCode := Logical;
  K.IsRepeat := IsRepeat;
  SendKey(K);
end;

procedure TKorgInputSender.KeyUp(KeyCode: LongWord; Logical: LongWord);
var
  K: TKIKeyboardEvent;
begin
  K := KIKeyEvent(kkeKeyUp, KeyCode);
  if Logical <> 0 then
    K.VirtualKeyCode := Logical;
  SendKey(K);
end;

procedure TKorgInputSender.SendKey(const K: TKIKeyboardEvent);
var
  E: TKIKeyboardEvent;
  Held: TKIModifiers;
  CP: LongWord;
begin
  E := K;
  FLock.Enter;
  try
    if E.KeyCode <> 0 then
    begin
      if E.ScanCode = 0 then
        E.ScanCode := KIKeyToScanCode(E.KeyCode);
      if not E.IsExtended then
        E.IsExtended := KIKeyIsExtended(E.KeyCode);
      if E.VirtualKeyCode = 0 then
        E.VirtualKeyCode := KIDefaultLogicalKey(E.KeyCode);
    end;
    if E.EventType = kkeKeyDown then
    begin
      if not FEnabled then
        Exit;
      { Repeat flag computed from the state when the source does not
        report it. }
      if (E.KeyCode <> 0) and FState.IsKeyPressed(E.KeyCode) then
        E.IsRepeat := True;
      Held := FState.Modifiers;
      E.Modifiers := E.Modifiers + Held;
      if FMode = kkmText then
      begin
        if (E.KeyCode = KIK_ALTRIGHT) and not FForwardAltGr then
          Exit;
        CP := E.UnicodeCodePoint;
        if (CP >= 32) and (CP <> 127) and not ((CP >= $80) and (CP < $A0)) and
          KIIsValidCodePoint(CP) and not KIHasShortcutModifier(Held) then
        begin
          if E.KeyCode <> 0 then
            AddTextKey(E.KeyCode);
          SendText(KICodePointToUTF8(CP));
          Exit;
        end;
      end;
    end
    else
    begin
      if (FMode = kkmText) and (E.KeyCode <> 0) and IsTextKey(E.KeyCode, True) then
        Exit;
      if (FMode = kkmText) and (E.KeyCode = KIK_ALTRIGHT) and not FForwardAltGr and
        not FState.IsKeyPressed(KIK_ALTRIGHT) then
        Exit;
      { Releases of keys never sent are dropped. }
      if (E.KeyCode <> 0) and not FState.IsKeyPressed(E.KeyCode) then
        Exit;
      E.Modifiers := E.Modifiers + FState.Modifiers;
    end;
    AddEvent(KIKeyInputEvent(E));
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.SendText(const S: UTF8String);
var
  Start, Cut: Integer;
  Part: UTF8String;
const
  Chunk = 1024;
begin
  if (not FEnabled) or (S = '') then
    Exit;
  FLock.Enter;
  try
    { Long text is split on UTF-8 boundaries. }
    Start := 1;
    while Start <= Length(S) do
    begin
      Cut := Start + Chunk;
      if Cut > Length(S) + 1 then
        Cut := Length(S) + 1;
      while (Cut <= Length(S)) and ((Byte(S[Cut]) and $C0) = $80) do
        Dec(Cut);
      Part := Copy(S, Start, Cut - Start);
      Start := Cut;
      AddEvent(KITextInputEvent(Part));
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.SendShortcut(const Modifiers: array of LongWord; KeyCode: LongWord);
var
  I: Integer;
  SavedMode: TKIKeyboardMode;
begin
  FLock.Enter;
  try
    SavedMode := FMode;
    FMode := kkmPhysical;   // a shortcut is never text
    try
      for I := 0 to High(Modifiers) do
        KeyDown(Modifiers[I]);
      KeyDown(KeyCode);
      KeyUp(KeyCode);
      for I := High(Modifiers) downto 0 do
        KeyUp(Modifiers[I]);
    finally
      FMode := SavedMode;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.SendEvent(const E: TKIInputEvent);
begin
  case E.Kind of
    kekKeyboard:
      SendKey(E.Keyboard);
    kekText:
      SendText(E.Text.Text);
    kekMouse:
      case E.Mouse.EventType of
        kmeMove:
          case E.Mouse.CoordSpace of
            kcsVirtual: MouseMoveTo(E.Mouse.X, E.Mouse.Y);
            kcsMonitor: MouseMoveOnMonitor(E.Mouse.MonitorID, E.Mouse.X, E.Mouse.Y);
          else
            if FEnabled then
            begin
              FLock.Enter;
              try
                FHasPosition := False;
                AddEvent(E);
              finally
                FLock.Leave;
              end;
            end;
          end;
        kmeMoveRelative: MouseMoveRelative(E.Mouse.DeltaX, E.Mouse.DeltaY);
        kmeButtonDown: MouseButton(E.Mouse.Button, True);
        kmeButtonUp: MouseButton(E.Mouse.Button, False);
        kmeWheel: MouseWheel(E.Mouse.WheelDelta, False);
        kmeHWheel: MouseWheel(E.Mouse.WheelDelta, True);
      end;
  end;
end;

procedure TKorgInputSender.ReleaseAll;
begin
  FLock.Enter;
  try
    FlushLocked;
    FState.Clear;
    FTextKeys := nil;
    SendControlLocked(kccReleaseAll, 0);
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.EndSession;
begin
  FLock.Enter;
  try
    FlushLocked;
    FState.Clear;
    FTextKeys := nil;
    SendControlLocked(kccSessionEnd, 0);
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.RequestMonitorConfig;
begin
  FLock.Enter;
  try
    SendControlLocked(kccRequestMonitorConfig, 0);
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.SendStateSync;
begin
  FLock.Enter;
  try
    SendStateSyncLocked;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.Flush;
begin
  FLock.Enter;
  try
    FlushLocked;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputSender.Tick;
var
  Now: TKITimestamp;
begin
  FLock.Enter;
  try
    Now := KINowMicros;
    if (FPendingCount > 0) and (Now - FPendingSince >= FMoveCoalesceUs) then
      FlushLocked;
    if (FStateSyncIntervalMs > 0) and
      ((FLastSync = 0) or (Now - FLastSync >= QWord(FStateSyncIntervalMs) * 1000)) then
      SendStateSyncLocked;
  finally
    FLock.Leave;
  end;
end;

{ global capture }

procedure TKorgInputSender.CaptureCallback(const E: TKIInputEvent);
var
  M: TKIMouseEvent;
  NX, NY: Integer;
begin
  if (E.Kind = kekMouse) and (E.Mouse.EventType = kmeMove) then
  begin
    M := E.Mouse;
    if FCaptureMapping = kcmRelative then
    begin
      if FCaptureHasPos then
        MouseMoveRelative(M.X - FCaptureLastX, M.Y - FCaptureLastY);
      FCaptureLastX := M.X;
      FCaptureLastY := M.Y;
      FCaptureHasPos := True;
      Exit;
    end;
    { Local virtual desktop -> normalized -> remote virtual desktop. }
    if (FLocalCoords.Count > 0) and FLocalCoords.VirtualToNormalized(0, M.X, M.Y, NX, NY) then
    begin
      M.X := NX;
      M.Y := NY;
      M.MonitorID := 0;
      M.CoordSpace := kcsNormalized;
      SendEvent(KIMouseInputEvent(M));
    end;
    Exit;
  end;
  SendEvent(E);
end;

procedure TKorgInputSender.StartCapture(ABackend: TKICaptureBackend; AOwnsBackend: Boolean);
var
  M: TKIMonitorInfoArray;
begin
  StopCapture;
  if ABackend = nil then
  begin
    ABackend := KICreateCaptureBackend;
    AOwnsBackend := True;
  end;
  FCapture := ABackend;
  FOwnsCapture := AOwnsBackend;
  if FCapture.GetMonitors(M) and (Length(M) > 0) then
    FLocalCoords.SetMonitors(M, 1);
  FCaptureHasPos := False;
  FCapture.Start(@CaptureCallback);
end;

procedure TKorgInputSender.StopCapture;
begin
  if FCapture = nil then
    Exit;
  FCapture.Stop;
  if FOwnsCapture then
    FCapture.Free;
  FCapture := nil;
  { Whatever is still held locally is released remotely. }
  ReleaseAll;
end;

function TKorgInputSender.Capturing: Boolean;
begin
  Result := (FCapture <> nil) and FCapture.Running;
end;

function TKorgInputSender.PopPacket(out Data: TBytes): Boolean;
begin
  FLock.Enter;
  try
    Result := FQueueHead < Length(FQueue);
    if Result then
    begin
      Data := FQueue[FQueueHead];
      FQueue[FQueueHead] := nil;
      Inc(FQueueHead);
      if FQueueHead = Length(FQueue) then
      begin
        FQueue := nil;
        FQueueHead := 0;
      end;
    end
    else
      Data := nil;
  finally
    FLock.Leave;
  end;
end;

function TKorgInputSender.QueuedPackets: Integer;
begin
  FLock.Enter;
  Result := Length(FQueue) - FQueueHead;
  FLock.Leave;
end;

end.
