{ KorgInputLibrary - TKorgInputReceiver (controlled computer).

    TBytes --> decode (untrusted) --> session / sequence --> validation -->
    security policy --> coordinate resolution --> state tracking -->
    native injection backend

  Guarantees:
  * a key or button pressed by the remote user is always released:
    on kccReleaseAll / kccSessionEnd, CloseSession, Pause, destruction,
    when a StateSync no longer lists it, and by the watchdog when no
    message arrives for StuckTimeoutMs while something is held;
  * releases of tracked keys / buttons are never blocked (not by
    permissions, rate limit or pause), presses can be;
  * events are reproduced in order; out-of-order / replayed sequence
    ids are rejected (ReplayProtection).

  Keyboard modes (set locally or by the sender with kccKeyboardMode):
  * kkmPhysical: KeyCode reproduced as is (local layout decides);
  * kkmText: text events inserted as Unicode; key events of character
    keys resolved by LOGICAL key in the local layout (Ctrl+Z stays
    Ctrl+Z on AZERTY), with the physical key as fallback.

  Not thread-safe by design for injection order: calls are serialized by
  an internal lock; callbacks run with the lock held. }
unit KorgInputReceiver;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, Classes, SyncObjs, KorgInputTypes, KorgInputEvents, KorgInputProtocol,
  KorgInputSerializer, KorgInputCoordinates, KorgInputState, KorgInputManager,
  KorgInputSecurity, KorgInputStatistics, KorgInputValidation;

type
  TKIPacketEvent = procedure(Sender: TObject; const Data: TBytes) of object;
  TKIEventAppliedEvent = procedure(Sender: TObject; const E: TKIInputEvent) of object;
  TKIEventRejectedEvent = procedure(Sender: TObject; const E: TKIInputEvent;
    Reason: TKIRejectReason; const Detail: string) of object;
  TKIMessageRejectedEvent = procedure(Sender: TObject; Reason: TKIRejectReason;
    const Detail: string) of object;

  TKIProcessResult = record
    MsgType: TKIMessageType;
    Accepted: Integer;     // events applied
    Rejected: Integer;     // events rejected
    Reason: TKIRejectReason; // message-level rejection (krrNone = message accepted)
    Detail: string;
  end;

  TKorgInputReceiver = class
  private
    FLock: TCriticalSection;
    FBackend: TKIInjectBackend;
    FOwnsBackend: Boolean;
    FCoords: TKorgInputCoordinates;
    FPolicy: TKISecurityPolicy;
    FGuard: TKISessionGuard;
    FState: TKIInputState;
    FRemoteKeys: array of LongWord;   // remote KeyCode ...
    FInjectedKeys: array of LongWord; // ... and the local key actually pressed
    FLimits: TKIDecodeLimits;
    FVLimits: TKIValidationLimits;
    FMode: TKIKeyboardMode;
    FAcceptModeFromSender: Boolean;
    FAutoOpenSession: Boolean;
    FStuckTimeoutMs: Cardinal;
    FIdleTimeoutMs: Cardinal;
    FSyncLocks: Boolean;
    FClampToDesktop: Boolean;
    FRejectStaleCoordinates: Boolean;
    FStaleNotified: LongWord;
    FWithCRC: Boolean;
    FStats: TKIStatistics;
    FOnPacket: TKIPacketEvent;
    FOnApplied: TKIEventAppliedEvent;
    FOnRejected: TKIEventRejectedEvent;
    FOnMessageRejected: TKIMessageRejectedEvent;
    FOnSessionChanged: TNotifyEvent;
    FInitialized: Boolean;
    procedure Emit(const Data: TBytes);
    procedure Reject(const E: TKIInputEvent; R: TKIRejectReason; const Detail: string;
      var Res: TKIProcessResult);
    function TimedCall(Ok: Boolean; T0: TKITimestamp): Boolean;
    procedure ReleaseAllLocked;
    function ReleaseKeyLocked(RemoteKey: LongWord): Boolean;
    function FindRemoteKey(RemoteKey: LongWord): Integer;
    procedure ProcessEvents(const M: TKIEventsMsg; var Res: TKIProcessResult);
    procedure ProcessStateSync(const M: TKIStateSyncMsg; var Res: TKIProcessResult);
    procedure ProcessControl(const M: TKIControlMsg; var Res: TKIProcessResult);
    function ApplyMouse(const E: TKIInputEvent; ConfigID: LongWord; out Detail: string): TKIRejectReason;
    function ApplyKey(const E: TKIInputEvent; out Detail: string): TKIRejectReason;
    function ApplyText(const E: TKIInputEvent; out Detail: string): TKIRejectReason;
    procedure SendMonitorConfigLocked;
    procedure SendControlLocked(Cmd: TKIControlCommand; Arg: LongWord);
    function GetBackend: TKIInjectBackend;
  public
    { ABackend = nil: the best native backend is created at Initialize. }
    constructor Create(ABackend: TKIInjectBackend = nil; AOwnsBackend: Boolean = True);
    destructor Destroy; override;
    { Opens the backend and reads the monitor layout. Raises
      EKIBackendUnavailable when no backend works. }
    procedure Initialize;
    { Re-reads the monitors; when they changed, ConfigID is incremented and
      a MonitorConfig is emitted. Returns True on change. }
    function RefreshMonitors: Boolean;
    { Overrides the layout (backends without monitor enumeration, tests,
      or a layout taken from KorgScreenLibrary). }
    procedure SetMonitors(const M: TKIMonitorInfoArray);
    function BuildMonitorConfigMessage: TBytes;

    { Sessions: only messages of the open session are applied. }
    procedure OpenSession(ASessionID: TKISessionID);
    procedure CloseSession;
    function SessionOpen: Boolean;
    function CurrentSession: TKISessionID;

    { Applies one message. Never raises on bad input. }
    function ProcessMessage(Data: PByte; Len: SizeInt): TKIProcessResult; overload;
    function ProcessMessage(const Data: TBytes): TKIProcessResult; overload;

    { Releases every key / button held by the remote user. }
    procedure ReleaseAll;
    { Presses and releases a key combination on this computer, on request
      of the application (not a message of the sender). Same permissions as
      the keyboard; what the remote user holds is released first. False when
      not allowed now or refused by the system. }
    function InjectShortcut(const Modifiers: array of LongWord; KeyCode: LongWord): Boolean;
    { Local user takes over: releases everything and refuses presses until
      Resume. The sender is notified (kccPause / kccResume). }
    procedure Pause;
    procedure Resume;
    function Paused: Boolean;
    { Watchdog; call periodically (e.g. every 100 ms). }
    procedure Tick;

    property Backend: TKIInjectBackend read GetBackend;
    property Coordinates: TKorgInputCoordinates read FCoords;
    property Policy: TKISecurityPolicy read FPolicy;
    property State: TKIInputState read FState;
    property KeyboardMode: TKIKeyboardMode read FMode write FMode;
    property AcceptModeFromSender: Boolean read FAcceptModeFromSender write FAcceptModeFromSender;
    { Opens a session automatically with the SessionID of the first valid
      message (only when the transport already authenticated the peer). }
    property AutoOpenSession: Boolean read FAutoOpenSession write FAutoOpenSession;
    property StuckTimeoutMs: Cardinal read FStuckTimeoutMs write FStuckTimeoutMs;
    { 0 = never. Session closed after this inactivity. }
    property IdleTimeoutMs: Cardinal read FIdleTimeoutMs write FIdleTimeoutMs;
    { Align Caps/Num/Scroll lock to the StateSync of the sender. }
    property SyncLocks: Boolean read FSyncLocks write FSyncLocks;
    { Points in gaps between monitors are moved onto the nearest monitor. }
    property ClampToDesktop: Boolean read FClampToDesktop write FClampToDesktop;
    { kcsVirtual moves referring to another ConfigID are rejected and a
      MonitorConfig is sent (default True). kcsMonitor / kcsNormalized
      events are always resolved with the current layout. }
    property RejectStaleCoordinates: Boolean read FRejectStaleCoordinates write FRejectStaleCoordinates;
    property DecodeLimits: TKIDecodeLimits read FLimits write FLimits;
    property ValidationLimits: TKIValidationLimits read FVLimits write FVLimits;
    property WithCRC: Boolean read FWithCRC write FWithCRC;
    property Statistics: TKIStatistics read FStats;
    { Messages for the controlling side (MonitorConfig, Control). }
    property OnPacket: TKIPacketEvent read FOnPacket write FOnPacket;
    property OnEventApplied: TKIEventAppliedEvent read FOnApplied write FOnApplied;
    property OnEventRejected: TKIEventRejectedEvent read FOnRejected write FOnRejected;
    property OnMessageRejected: TKIMessageRejectedEvent read FOnMessageRejected write FOnMessageRejected;
    property OnSessionChanged: TNotifyEvent read FOnSessionChanged write FOnSessionChanged;
  end;

implementation

uses
  KorgInputKeyboard, KorgInputUnicode;

constructor TKorgInputReceiver.Create(ABackend: TKIInjectBackend; AOwnsBackend: Boolean);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FBackend := ABackend;
  FOwnsBackend := AOwnsBackend or (ABackend = nil);
  FCoords := TKorgInputCoordinates.Create;
  FPolicy := TKISecurityPolicy.Create;
  FGuard := TKISessionGuard.Create;
  FState := TKIInputState.Create;
  FStats := TKIStatistics.Create;
  FLimits := TKIDecodeLimits.Default;
  FVLimits := TKIValidationLimits.Default;
  FMode := kkmPhysical;
  FAcceptModeFromSender := True;
  FStuckTimeoutMs := 3000;
  FIdleTimeoutMs := 0;
  FSyncLocks := False;
  FClampToDesktop := True;
  FRejectStaleCoordinates := True;
  FWithCRC := True;
end;

destructor TKorgInputReceiver.Destroy;
begin
  if FInitialized then
  try
    ReleaseAll;
  except
    { never raise from a destructor }
  end;
  if FOwnsBackend then
    FreeAndNil(FBackend);
  FStats.Free;
  FState.Free;
  FGuard.Free;
  FPolicy.Free;
  FCoords.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKorgInputReceiver.GetBackend: TKIInjectBackend;
begin
  Result := FBackend;
end;

procedure TKorgInputReceiver.Initialize;
var
  M: TKIMonitorInfoArray;
begin
  FLock.Enter;
  try
    if FBackend = nil then
    begin
      FBackend := KICreateInjectBackend;
      FOwnsBackend := True;
    end;
    if not FBackend.Opened then
      FBackend.Open;
    if FBackend.GetMonitors(M) and (Length(M) > 0) then
      FCoords.SetMonitors(M, 1);
    FInitialized := True;
  finally
    FLock.Leave;
  end;
end;

function TKorgInputReceiver.RefreshMonitors: Boolean;
var
  M, Old: TKIMonitorInfoArray;
  I: Integer;
begin
  Result := False;
  FLock.Enter;
  try
    if (FBackend = nil) or not FBackend.GetMonitors(M) or (Length(M) = 0) then
      Exit;
    Old := FCoords.ToArray;
    Result := Length(Old) <> Length(M);
    if not Result then
      for I := 0 to High(M) do
        if (M[I].MonitorID <> Old[I].MonitorID) or (M[I].PositionX <> Old[I].PositionX) or
          (M[I].PositionY <> Old[I].PositionY) or (M[I].Width <> Old[I].Width) or
          (M[I].Height <> Old[I].Height) or (M[I].Orientation <> Old[I].Orientation) or
          (M[I].Primary <> Old[I].Primary) or (Abs(M[I].ScaleFactor - Old[I].ScaleFactor) > 0.001) or
          (M[I].LogicalX <> Old[I].LogicalX) or (M[I].LogicalY <> Old[I].LogicalY) or
          (M[I].LogicalWidth <> Old[I].LogicalWidth) or (M[I].LogicalHeight <> Old[I].LogicalHeight) then
        begin
          Result := True;
          Break;
        end;
    if Result then
    begin
      FCoords.SetMonitors(M, FCoords.ConfigID + 1);
      SendMonitorConfigLocked;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputReceiver.SetMonitors(const M: TKIMonitorInfoArray);
begin
  FLock.Enter;
  try
    FCoords.SetMonitors(M, FCoords.ConfigID + 1);
  finally
    FLock.Leave;
  end;
end;

function TKorgInputReceiver.BuildMonitorConfigMessage: TBytes;
var
  C: TKIMonitorConfigMsg;
begin
  FLock.Enter;
  try
    C := Default(TKIMonitorConfigMsg);
    C.SessionID := FGuard.SessionID;
    C.ConfigID := FCoords.ConfigID;
    C.Monitors := FCoords.ToArray;
    Result := KIEncodeMonitorConfig(C, FWithCRC);
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputReceiver.Emit(const Data: TBytes);
begin
  FStats.AddMessageOut(Length(Data));
  if Assigned(FOnPacket) then
    FOnPacket(Self, Data);
end;

procedure TKorgInputReceiver.SendMonitorConfigLocked;
begin
  if Assigned(FOnPacket) then
    Emit(BuildMonitorConfigMessage);
end;

procedure TKorgInputReceiver.SendControlLocked(Cmd: TKIControlCommand; Arg: LongWord);
var
  C: TKIControlMsg;
begin
  if not Assigned(FOnPacket) then
    Exit;
  C := Default(TKIControlMsg);
  C.SessionID := FGuard.SessionID;
  C.Timestamp := KINowMicros;
  C.Command := Cmd;
  C.Arg := Arg;
  Emit(KIEncodeControl(C, FWithCRC));
end;

procedure TKorgInputReceiver.OpenSession(ASessionID: TKISessionID);
begin
  FLock.Enter;
  try
    ReleaseAllLocked;
    FGuard.Open(ASessionID);
    FStaleNotified := 0;
  finally
    FLock.Leave;
  end;
  if Assigned(FOnSessionChanged) then
    FOnSessionChanged(Self);
end;

procedure TKorgInputReceiver.CloseSession;
begin
  FLock.Enter;
  try
    ReleaseAllLocked;
    FGuard.Close;
  finally
    FLock.Leave;
  end;
  if Assigned(FOnSessionChanged) then
    FOnSessionChanged(Self);
end;

function TKorgInputReceiver.SessionOpen: Boolean;
begin
  FLock.Enter;
  Result := FGuard.IsOpen;
  FLock.Leave;
end;

function TKorgInputReceiver.CurrentSession: TKISessionID;
begin
  FLock.Enter;
  Result := FGuard.SessionID;
  FLock.Leave;
end;

function TKorgInputReceiver.TimedCall(Ok: Boolean; T0: TKITimestamp): Boolean;
begin
  FStats.AddInjected(KINowMicros - T0);
  Result := Ok;
end;

function TKorgInputReceiver.FindRemoteKey(RemoteKey: LongWord): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FRemoteKeys) do
    if FRemoteKeys[I] = RemoteKey then
      Exit(I);
  Result := -1;
end;

function TKorgInputReceiver.ReleaseKeyLocked(RemoteKey: LongWord): Boolean;
var
  I: Integer;
  Local: LongWord;
begin
  I := FindRemoteKey(RemoteKey);
  if I < 0 then
    Exit(False);
  Local := FInjectedKeys[I];
  FRemoteKeys[I] := FRemoteKeys[High(FRemoteKeys)];
  FInjectedKeys[I] := FInjectedKeys[High(FInjectedKeys)];
  SetLength(FRemoteKeys, Length(FRemoteKeys) - 1);
  SetLength(FInjectedKeys, Length(FInjectedKeys) - 1);
  FState.KeyUp(RemoteKey);
  Result := (FBackend <> nil) and FBackend.Key(Local, False);
end;

function TKorgInputReceiver.InjectShortcut(const Modifiers: array of LongWord;
  KeyCode: LongWord): Boolean;
var
  I, Pressed: Integer;
begin
  Result := False;
  FLock.Enter;
  try
    if (FBackend = nil) or not FInitialized or FGuard.Paused or
       not FPolicy.Has(kpKeyboard) or not FPolicy.Has(kpSystemKeys) then Exit;
    ReleaseAllLocked;
    Result := True;
    Pressed := 0;
    for I := 0 to High(Modifiers) do
    begin
      if not FBackend.Key(Modifiers[I], True) then
      begin
        Result := False;
        Break;
      end;
      Inc(Pressed);
    end;
    if Result then
    begin
      Result := FBackend.Key(KeyCode, True);
      FBackend.Key(KeyCode, False);
    end;
    for I := Pressed - 1 downto 0 do
      FBackend.Key(Modifiers[I], False);
    FBackend.Flush;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputReceiver.ReleaseAllLocked;
var
  B: TKIMouseButton;
  N: Integer;
begin
  if FBackend = nil then
    Exit;
  N := 0;
  { Non-modifier keys first, modifiers last (avoids triggering
    shortcuts in the wrong order). }
  while Length(FRemoteKeys) > 0 do
  begin
    N := High(FRemoteKeys);
    while (N > 0) and KIIsModifierKey(FRemoteKeys[N]) do
      Dec(N);
    if KIIsModifierKey(FRemoteKeys[N]) then
      N := High(FRemoteKeys);
    ReleaseKeyLocked(FRemoteKeys[N]);
    FStats.AddStuckReleased;
  end;
  for B := kmbLeft to High(TKIMouseButton) do
    if B in FState.Buttons then
    begin
      FBackend.Button(B, False);
      FState.ButtonUp(B);
      FStats.AddStuckReleased;
    end;
  FState.Clear;
  FBackend.Flush;
end;

procedure TKorgInputReceiver.ReleaseAll;
begin
  FLock.Enter;
  try
    ReleaseAllLocked;
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputReceiver.Pause;
begin
  FLock.Enter;
  try
    ReleaseAllLocked;
    FGuard.Paused := True;
    SendControlLocked(kccPause, 0);
  finally
    FLock.Leave;
  end;
end;

procedure TKorgInputReceiver.Resume;
begin
  FLock.Enter;
  try
    FGuard.Paused := False;
    SendControlLocked(kccResume, 0);
  finally
    FLock.Leave;
  end;
end;

function TKorgInputReceiver.Paused: Boolean;
begin
  FLock.Enter;
  Result := FGuard.Paused;
  FLock.Leave;
end;

procedure TKorgInputReceiver.Tick;
var
  Now: TKITimestamp;
  Closed: Boolean;
begin
  Closed := False;
  FLock.Enter;
  try
    if not FGuard.IsOpen then
      Exit;
    Now := KINowMicros;
    if (FStuckTimeoutMs > 0) and ((Length(FRemoteKeys) > 0) or (FState.Buttons <> [])) and
      (Now - FGuard.LastActivity > QWord(FStuckTimeoutMs) * 1000) then
      ReleaseAllLocked;
    if (FIdleTimeoutMs > 0) and (Now - FGuard.LastActivity > QWord(FIdleTimeoutMs) * 1000) then
    begin
      ReleaseAllLocked;
      FGuard.Close;
      Closed := True;
    end;
  finally
    FLock.Leave;
  end;
  if Closed and Assigned(FOnSessionChanged) then
    FOnSessionChanged(Self);
end;

procedure TKorgInputReceiver.Reject(const E: TKIInputEvent; R: TKIRejectReason;
  const Detail: string; var Res: TKIProcessResult);
begin
  Inc(Res.Rejected);
  FStats.AddRejected(R);
  if Assigned(FOnRejected) then
    FOnRejected(Self, E, R, Detail);
end;

function TKorgInputReceiver.ProcessMessage(const Data: TBytes): TKIProcessResult;
begin
  if Length(Data) = 0 then
    Result := ProcessMessage(nil, 0)
  else
    Result := ProcessMessage(@Data[0], Length(Data));
end;

function TKorgInputReceiver.ProcessMessage(Data: PByte; Len: SizeInt): TKIProcessResult;
var
  Msg: TKIMessage;
  Err: string;
  Sess: TKISessionID;
  Opened: Boolean;
begin
  Result := Default(TKIProcessResult);
  Opened := False;
  FLock.Enter;
  try
    FStats.AddMessageIn(Len);
    if FBackend = nil then
    begin
      Result.Reason := krrUnsupported;
      Result.Detail := 'receiver not initialized';
      Exit;
    end;
    if not KITryDecodeMessage(Data, Len, FLimits, Msg, Err) then
    begin
      Result.Reason := krrMalformed;
      Result.Detail := Err;
      FStats.AddRejected(krrMalformed);
      if Assigned(FOnMessageRejected) then
        FOnMessageRejected(Self, krrMalformed, Err);
      Exit;
    end;
    Result.MsgType := Msg.MsgType;
    case Msg.MsgType of
      kmtEvents: Sess := Msg.Events.SessionID;
      kmtStateSync: Sess := Msg.StateSync.SessionID;
      kmtControl: Sess := Msg.Control.SessionID;
    else
      { MonitorConfig travels the other way: ignored here. }
      Result.Reason := krrUnsupported;
      Result.Detail := 'MonitorConfig is not accepted by the receiver';
      Exit;
    end;
    if (not FGuard.CheckSession(Sess)) and FAutoOpenSession and (Sess <> 0) and
      ((not FGuard.IsOpen) or (Sess <> FGuard.SessionID)) then
    begin
      ReleaseAllLocked;
      FGuard.Open(Sess);
      FStaleNotified := 0;
      Opened := True;
    end;
    if not FGuard.CheckSession(Sess) then
    begin
      Result.Reason := krrWrongSession;
      Result.Detail := Format('session %u not open', [Sess]);
      FStats.AddRejected(krrWrongSession);
      if Assigned(FOnMessageRejected) then
        FOnMessageRejected(Self, krrWrongSession, Result.Detail);
      Exit;
    end;
    FGuard.Touch(KINowMicros);
    case Msg.MsgType of
      kmtEvents: ProcessEvents(Msg.Events, Result);
      kmtStateSync: ProcessStateSync(Msg.StateSync, Result);
      kmtControl: ProcessControl(Msg.Control, Result);
    end;
    FBackend.Flush;
  finally
    FLock.Leave;
  end;
  if Opened and Assigned(FOnSessionChanged) then
    FOnSessionChanged(Self);
end;

procedure TKorgInputReceiver.ProcessEvents(const M: TKIEventsMsg; var Res: TKIProcessResult);
var
  I: Integer;
  E: TKIInputEvent;
  Err: string;
  R: TKIRejectReason;
  IsRelease: Boolean;
  Now: TKITimestamp;
begin
  FStats.AddReceived(Length(M.Events));
  if M.SkippedUnknown > 0 then
    FStats.AddRejected(krrUnsupported, M.SkippedUnknown);
  for I := 0 to High(M.Events) do
  begin
    E := M.Events[I];
    if not FGuard.CheckSequence(E.SequenceID, FPolicy.ReplayProtection) then
    begin
      Reject(E, krrReplay, Format('sequence %u <= %u', [E.SequenceID, FGuard.LastSequence]), Res);
      Continue;
    end;
    if not KIValidateEvent(E, FVLimits, Err) then
    begin
      Reject(E, krrMalformed, Err, Res);
      Continue;
    end;
    IsRelease := ((E.Kind = kekKeyboard) and (E.Keyboard.EventType = kkeKeyUp)) or
      ((E.Kind = kekMouse) and (E.Mouse.EventType = kmeButtonUp));
    if not IsRelease then
    begin
      if FGuard.Paused then
      begin
        Reject(E, krrPaused, 'remote control paused locally', Res);
        Continue;
      end;
      Now := KINowMicros;
      if not FGuard.TakeToken(FPolicy, Now) then
      begin
        Reject(E, krrRateLimit, 'too many events', Res);
        Continue;
      end;
    end;
    Err := '';
    case E.Kind of
      kekMouse: R := ApplyMouse(E, M.ConfigID, Err);
      kekKeyboard: R := ApplyKey(E, Err);
    else
      R := ApplyText(E, Err);
    end;
    if R = krrNone then
    begin
      Inc(Res.Accepted);
      if (E.Timestamp > 0) and (KINowMicros >= E.Timestamp) then
        FStats.SetLatency(KINowMicros - E.Timestamp);
      if Assigned(FOnApplied) then
        FOnApplied(Self, E);
    end
    else
      Reject(E, R, Err, Res);
  end;
end;

function TKorgInputReceiver.ApplyMouse(const E: TKIInputEvent; ConfigID: LongWord;
  out Detail: string): TKIRejectReason;
var
  X, Y, I: Integer;
  AID: TKIMonitorID;
  Sub: TKorgInputCoordinates;
  SubM: TKIMonitorInfoArray;
  T0: TKITimestamp;
  M: TKIMouseEvent;
begin
  Result := krrNone;
  Detail := '';
  M := E.Mouse;
  T0 := KINowMicros;
  case M.EventType of
    kmeMove:
      begin
        if not FPolicy.Has(kpMouseMove) then
          Exit(krrPermission);
        if FCoords.Count = 0 then
        begin
          Detail := 'no local monitor layout';
          Exit(krrStaleConfig);
        end;
        if (M.CoordSpace = kcsVirtual) and FRejectStaleCoordinates and (ConfigID <> 0) and
          (ConfigID <> FCoords.ConfigID) then
        begin
          Detail := Format('config %u, current %u', [ConfigID, FCoords.ConfigID]);
          if FStaleNotified <> FCoords.ConfigID then
          begin
            FStaleNotified := FCoords.ConfigID;
            SendMonitorConfigLocked;
          end;
          Exit(krrStaleConfig);
        end;
        if not FCoords.ResolveToVirtual(M, X, Y, AID) then
        begin
          Detail := Format('unknown monitor %u', [QWord(M.MonitorID)]);
          Exit(krrStaleConfig);
        end;
        if FPolicy.HasMonitorRestriction and ((AID = 0) or not FPolicy.IsMonitorAllowed(AID)) then
        begin
          if not FPolicy.ClampToAllowedMonitors then
            Exit(krrPermission);
          { Clamp onto the allowed monitors only. }
          SubM := nil;
          for I := 0 to FCoords.Count - 1 do
            if FPolicy.IsMonitorAllowed(FCoords[I].MonitorID) then
            begin
              SetLength(SubM, Length(SubM) + 1);
              SubM[High(SubM)] := FCoords[I];
            end;
          if Length(SubM) = 0 then
            Exit(krrPermission);
          Sub := TKorgInputCoordinates.Create(SubM, 0);
          try
            Sub.ClampToDesktop(X, Y);
          finally
            Sub.Free;
          end;
        end
        else if AID = 0 then
        begin
          if not FClampToDesktop then
            Exit(krrOutOfBounds);
          FCoords.ClampToDesktop(X, Y);
        end;
        if not TimedCall(FBackend.MoveTo(X, Y), T0) then
          Exit(krrBackendError);
        FState.SetCursor(X, Y);
      end;
    kmeMoveRelative:
      begin
        if not FPolicy.Has(kpMouseMove) then
          Exit(krrPermission);
        if not TimedCall(FBackend.MoveBy(M.DeltaX, M.DeltaY), T0) then
          Exit(krrBackendError);
      end;
    kmeButtonDown:
      begin
        if not FPolicy.Has(kpMouseButtons) then
          Exit(krrPermission);
        if (M.Button in [kmbX1, kmbX2]) and not (kbcSideButtons in FBackend.Capabilities) then
          Exit(krrUnsupported);
        if M.Button in FState.Buttons then
          Exit(krrNone);    // already down
        if not TimedCall(FBackend.Button(M.Button, True), T0) then
          Exit(krrBackendError);
        FState.ButtonDown(M.Button);
      end;
    kmeButtonUp:
      begin
        { Always allowed for a button the session pressed. }
        if not (M.Button in FState.Buttons) then
        begin
          Detail := 'button not pressed';
          Exit(krrNone);
        end;
        FState.ButtonUp(M.Button);
        if not TimedCall(FBackend.Button(M.Button, False), T0) then
          Exit(krrBackendError);
      end;
    kmeWheel, kmeHWheel:
      begin
        if not FPolicy.Has(kpMouseWheel) then
          Exit(krrPermission);
        if (M.EventType = kmeHWheel) and not (kbcHWheel in FBackend.Capabilities) then
          Exit(krrUnsupported);
        if not TimedCall(FBackend.Wheel(M.WheelDelta, M.EventType = kmeHWheel), T0) then
          Exit(krrBackendError);
      end;
  end;
end;

function TKorgInputReceiver.ApplyKey(const E: TKIInputEvent; out Detail: string): TKIRejectReason;
var
  K: TKIKeyboardEvent;
  Local: LongWord;
  Ok: Boolean;
  T0: TKITimestamp;
  I: Integer;
begin
  Result := krrNone;
  Detail := '';
  K := E.Keyboard;
  T0 := KINowMicros;
  if K.EventType = kkeKeyUp then
  begin
    { Releases are always honoured for keys this session pressed. }
    if FindRemoteKey(K.KeyCode) < 0 then
    begin
      Detail := 'key not pressed';
      Exit(krrNone);
    end;
    if not TimedCall(ReleaseKeyLocked(K.KeyCode), T0) then
      Exit(krrBackendError);
    Exit;
  end;
  { Key down }
  if not FPolicy.Has(kpKeyboard) then
    Exit(krrPermission);
  if KIIsSystemKey(K.KeyCode) and not FPolicy.Has(kpSystemKeys) then
    Exit(krrPermission);
  if FPolicy.IsShortcutBlocked(FState.Modifiers, K.KeyCode) then
  begin
    Detail := KIKeyName(K.KeyCode);
    Exit(krrBlockedShortcut);
  end;
  I := FindRemoteKey(K.KeyCode);
  if I >= 0 then
  begin
    { Repeat of a held key. }
    if FBackend.NativeAutoRepeat then
      Exit(krrNone);
    if not TimedCall(FBackend.Key(FInjectedKeys[I], True), T0) then
      Exit(krrBackendError);
    Exit;
  end;
  Local := 0;
  Ok := False;
  if (FMode = kkmText) and KILogicalIsChar(K.VirtualKeyCode) and not KIIsModifierKey(K.KeyCode) then
    Ok := FBackend.LogicalKey(KILowerCodePoint(K.VirtualKeyCode), True, Local);
  if not Ok then
  begin
    if (K.KeyCode = 0) or not KIIsKnownKey(K.KeyCode) then
    begin
      if KILogicalIsNamed(K.VirtualKeyCode) then
        Ok := FBackend.LogicalKey(K.VirtualKeyCode, True, Local);
      if not Ok then
      begin
        Detail := 'unknown key';
        FStats.AddInjected(KINowMicros - T0);
        Exit(krrUnsupported);
      end;
    end
    else
    begin
      Local := K.KeyCode;
      Ok := FBackend.Key(Local, True);
    end;
  end;
  FStats.AddInjected(KINowMicros - T0);
  if not Ok then
    Exit(krrBackendError);
  if K.KeyCode <> 0 then
  begin
    SetLength(FRemoteKeys, Length(FRemoteKeys) + 1);
    SetLength(FInjectedKeys, Length(FInjectedKeys) + 1);
    FRemoteKeys[High(FRemoteKeys)] := K.KeyCode;
    FInjectedKeys[High(FInjectedKeys)] := Local;
    FState.KeyDown(K.KeyCode);
  end
  else
    FBackend.Key(Local, False);   // logical-only press: immediate release
end;

function TKorgInputReceiver.ApplyText(const E: TKIInputEvent; out Detail: string): TKIRejectReason;
var
  CPs: TKICodePoints;
  T0: TKITimestamp;
begin
  Detail := '';
  if not FPolicy.Has(kpText) then
    Exit(krrPermission);
  if not (kbcUnicodeText in FBackend.Capabilities) then
    Exit(krrUnsupported);
  if not KIUTF8Decode(RawByteString(E.Text.Text), CPs) then
    Exit(krrMalformed);
  T0 := KINowMicros;
  if not TimedCall(FBackend.Text(CPs), T0) then
    Exit(krrBackendError);
  Result := krrNone;
end;

procedure TKorgInputReceiver.ProcessStateSync(const M: TKIStateSyncMsg; var Res: TKIProcessResult);
var
  Stale: TKIKeyCodeArray;
  I: Integer;
  B: TKIMouseButton;
  Locks: TKIModifiers;
  L: TKIModifier;
  Dummy: TKIInputEvent;
begin
  if not FGuard.CheckSequence(M.SequenceID, FPolicy.ReplayProtection) then
  begin
    Dummy := Default(TKIInputEvent);
    Reject(Dummy, krrReplay, 'state sync replay', Res);
    Exit;
  end;
  { Keys / buttons held here that the sender no longer holds. }
  Stale := FState.KeysNotIn(M.PressedKeys);
  for I := 0 to High(Stale) do
  begin
    ReleaseKeyLocked(Stale[I]);
    FStats.AddStuckReleased;
  end;
  for B := kmbLeft to High(TKIMouseButton) do
    if (B in FState.Buttons) and not (B in M.Buttons) then
    begin
      FBackend.Button(B, False);
      FState.ButtonUp(B);
      FStats.AddStuckReleased;
    end;
  FState.SetLocks(M.Modifiers);
  if FSyncLocks and FPolicy.Has(kpKeyboard) and not FGuard.Paused and
    FBackend.GetLockState(Locks) then
    for L in KI_LOCK_MODIFIERS do
      if (L in M.Modifiers) <> (L in Locks) then
      begin
        FBackend.Key(KIKeyOfModifier(L), True);
        FBackend.Key(KIKeyOfModifier(L), False);
      end;
end;

procedure TKorgInputReceiver.ProcessControl(const M: TKIControlMsg; var Res: TKIProcessResult);
var
  Dummy: TKIInputEvent;
  Closed: Boolean;
begin
  if not FGuard.CheckSequence(M.SequenceID, FPolicy.ReplayProtection) then
  begin
    Dummy := Default(TKIInputEvent);
    Reject(Dummy, krrReplay, 'control replay', Res);
    Exit;
  end;
  Closed := False;
  case M.Command of
    kccReleaseAll:
      ReleaseAllLocked;
    kccSessionEnd:
      begin
        ReleaseAllLocked;
        FGuard.Close;
        Closed := True;
      end;
    kccKeyboardMode:
      if FAcceptModeFromSender and (M.Arg <= Ord(High(TKIKeyboardMode))) then
      begin
        { Keys held under the old mode are released first. }
        ReleaseAllLocked;
        FMode := TKIKeyboardMode(M.Arg);
      end;
    kccKeepAlive:
      ;
    kccRequestMonitorConfig:
      SendMonitorConfigLocked;
  end;
  if Closed and Assigned(FOnSessionChanged) then
    FOnSessionChanged(Self);
end;

end.
