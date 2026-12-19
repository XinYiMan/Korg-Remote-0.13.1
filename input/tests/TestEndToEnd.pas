unit TestEndToEnd;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  SysUtils, fpcunit, testregistry, KorgInputTypes, KorgInputKeyboard, KorgInputEvents,
  KorgInputProtocol, KorgInputSerializer, KorgInputCoordinates, KorgInputStatistics,
  KorgInputManager, KorgInputMouse, KorgInputSender, KorgInputReceiver, KITestHelpers;

type
  TTestEndToEnd = class(TTestCase)
  private
    L: TKILoop;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestMonitorConfigReachesSender;
    procedure TestSurfaceClickOnSecondMonitor;
    procedure TestMoveCoalescing;
    procedure TestRelativeCoalescing;
    procedure TestButtonsAndWheel;
    procedure TestDoubleClickSequence;
    procedure TestPhysicalModeDifferentLayouts;
    procedure TestTextModeCharacters;
    procedure TestTextModeShortcutByLogicalKey;
    procedure TestTextModeLogicalFallbackToPhysical;
    procedure TestTextModeAltGrNotForwarded;
    procedure TestComplexUnicodeText;
    procedure TestLongTextSplit;
    procedure TestStateSyncReleasesStuckKeys;
    procedure TestLostKeyUpRepairedBySync;
    procedure TestWatchdogReleases;
    procedure TestReleaseAllOnReceiverDestroy;
    procedure TestStaleConfigTriggersMonitorConfig;
    procedure TestMonitorLocalSurvivesMove;
    procedure TestRequestMonitorConfig;
    procedure TestRepeatAndNativeAutoRepeat;
    procedure TestBackendFailureReported;
    procedure TestQueueModeWithoutCallback;
    procedure TestDisabledSenderDropsPresses;
    procedure TestShortcutHelper;
    procedure TestClickHelperAndWheelAccumulator;
    procedure TestEventQueueDropsMovesFirst;
  end;

implementation

procedure TTestEndToEnd.SetUp;
begin
  L := TKILoop.Create;
end;

procedure TTestEndToEnd.TearDown;
begin
  L.Free;
end;

procedure TTestEndToEnd.TestMonitorConfigReachesSender;
begin
  AssertEquals(2, L.Sender.Coordinates.Count);
  AssertEquals(1, L.Sender.Coordinates.ConfigID);
  AssertEquals(-1280, L.Sender.Coordinates.VirtualBounds.X);
end;

procedure TTestEndToEnd.TestSurfaceClickOnSecondMonitor;
begin
  { Virtual desktop: x -1280..1920 (3200), y -1024..1080 (2104).
    View 1600x1052 = exactly half size. }
  L.Sender.View := TKISurfaceView.Make(L.Sender.Coordinates.VirtualBounds, 1600, 1052, ksfFit);
  AssertTrue(L.Sender.MouseButtonSurface(100, 50, kmbLeft, True));
  AssertTrue(L.Sender.MouseButtonSurface(100, 50, kmbLeft, False));
  AssertEquals('move -1080,-924; button left down; button left up', L.Actions);
  { Release outside the image is still sent. }
  L.Backend.ClearActions;
  L.Sender.View := TKISurfaceView.Make(L.Sender.Coordinates.VirtualBounds, 1600, 2000, ksfFit);
  L.Sender.MouseButtonSurface(100, 600, kmbRight, True);
  L.Sender.MouseButtonSurface(100, 5, kmbRight, False);   // letterbox area
  AssertTrue(Pos('button right up', L.Actions) > 0);
end;

procedure TTestEndToEnd.TestMoveCoalescing;
var
  I: Integer;
begin
  L.Sender.MoveCoalesceUs := 60 * 1000000;   // never by time in this test
  for I := 1 to 50 do
    L.Sender.MouseMoveTo(I, I);
  AssertEquals('nothing sent yet', 0, Length(L.Packets));
  L.Sender.MouseButton(kmbLeft, True);       // flushes, in order
  AssertEquals(1, Length(L.Packets));
  AssertEquals('move 50,50; button left down', L.Actions);
  AssertEquals(49, L.Sender.Statistics.Snapshot.EventsCoalesced);
end;

procedure TTestEndToEnd.TestRelativeCoalescing;
var
  I: Integer;
begin
  L.Sender.MoveCoalesceUs := 60 * 1000000;
  for I := 1 to 10 do
    L.Sender.MouseMoveRelative(2, -1);
  L.Sender.Flush;
  AssertEquals('moveby 20,-10', L.Actions);
end;

procedure TTestEndToEnd.TestButtonsAndWheel;
begin
  L.Sender.MouseMoveTo(10, 10);
  L.Sender.MouseButton(kmbX1, True);
  L.Sender.MouseButton(kmbX1, False);
  L.Sender.MouseButton(kmbMiddle, True);
  L.Sender.MouseButton(kmbMiddle, True);    // duplicate press ignored
  L.Sender.MouseButton(kmbMiddle, False);
  L.Sender.MouseWheel(30);                   // high resolution
  L.Sender.MouseWheel(-240, True);
  AssertEquals('move 10,10; button x1 down; button x1 up; button middle down; ' +
    'button middle up; wheel 30; hwheel -240', L.Actions);
end;

procedure TTestEndToEnd.TestDoubleClickSequence;
begin
  L.Sender.Click(kmbLeft, 300, 200, 2);
  AssertEquals('move 300,200; button left down; button left up; button left down; button left up',
    L.Actions);
end;

procedure TTestEndToEnd.TestPhysicalModeDifferentLayouts;
begin
  { Controlling: Italian; controlled: French. Physical mode reproduces the
    key POSITION: KeyQ stays KeyQ (the French layout then types 'a'). }
  L.Backend.CharToKey := @KIFrenchCharToKey;
  L.Sender.KeyDown(KIK_Q, Ord('q'), Ord('q'));
  L.Sender.KeyUp(KIK_Q);
  AssertEquals('key KeyQ down; key KeyQ up', L.Actions);
end;

procedure TTestEndToEnd.TestTextModeCharacters;
begin
  L.Sender.KeyboardMode := kkmText;
  AssertTrue('receiver follows the sender mode', L.Receiver.KeyboardMode = kkmText);
  { Italian keyboard: the key right of P (BracketLeft) types 'è'. }
  L.Sender.KeyDown(KIK_BRACKETLEFT, $E8, $E8);
  L.Sender.KeyUp(KIK_BRACKETLEFT);
  { Shift + 2 on Italian layout = '"' }
  L.Sender.KeyDown(KIK_SHIFTLEFT);
  L.Sender.KeyDown(KIK_2, Ord('"'), Ord('2'));
  L.Sender.KeyUp(KIK_2);
  L.Sender.KeyUp(KIK_SHIFTLEFT);
  { Arrow keys stay keys }
  L.Sender.KeyDown(KIK_ARROWLEFT);
  L.Sender.KeyUp(KIK_ARROWLEFT);
  AssertEquals('text "è"; key ShiftLeft down; text """; key ShiftLeft up; ' +
    'key ArrowLeft down; key ArrowLeft up', L.Actions);
end;

procedure TTestEndToEnd.TestTextModeShortcutByLogicalKey;
begin
  { Sender QWERTY, receiver French AZERTY: Ctrl+Z (logical 'z', physical
    KeyZ) must press the key that types 'z' on AZERTY = HID KeyW. }
  L.Backend.CharToKey := @KIFrenchCharToKey;
  L.Sender.KeyboardMode := kkmText;
  L.Sender.KeyDown(KIK_CONTROLLEFT);
  L.Sender.KeyDown(KIK_Z, $1A, Ord('z'));
  L.Sender.KeyUp(KIK_Z);
  L.Sender.KeyUp(KIK_CONTROLLEFT);
  AssertEquals('key ControlLeft down; key KeyW down; key KeyW up; key ControlLeft up', L.Actions);
end;

procedure TTestEndToEnd.TestTextModeLogicalFallbackToPhysical;
begin
  { Ctrl + a character the receiver layout does not have: physical key. }
  L.Backend.CharToKey := @KIGermanCharToKey;
  L.Sender.KeyboardMode := kkmText;
  L.Sender.KeyDown(KIK_CONTROLLEFT);
  L.Sender.KeyDown(KIK_BACKQUOTE, 0, Ord('`'));
  L.Sender.KeyUp(KIK_BACKQUOTE);
  L.Sender.KeyUp(KIK_CONTROLLEFT);
  AssertEquals('key ControlLeft down; key Backquote down; key Backquote up; key ControlLeft up',
    L.Actions);
end;

procedure TTestEndToEnd.TestTextModeAltGrNotForwarded;
begin
  { Italian AltGr+E = '€': only the text reaches the receiver. }
  L.Sender.KeyboardMode := kkmText;
  L.Sender.KeyDown(KIK_ALTRIGHT);
  L.Sender.KeyDown(KIK_E, $20AC, Ord('e'));
  L.Sender.KeyUp(KIK_E);
  L.Sender.KeyUp(KIK_ALTRIGHT);
  AssertEquals('text "€"', L.Actions);
end;

procedure TTestEndToEnd.TestComplexUnicodeText;
begin
  L.Sender.SendText('e'#$CC#$81' 👨‍👩‍👧 🇮🇹 日本');
  AssertEquals('text "e'#$CC#$81' 👨‍👩‍👧 🇮🇹 日本"', L.Actions);
end;

procedure TTestEndToEnd.TestLongTextSplit;
var
  S: UTF8String;
  I: Integer;
  A: TKIInjectedActionArray;
  Joined: UTF8String;
begin
  S := '';
  for I := 1 to 1500 do
    S := S + #$C3#$A8;  // 'è': 3000 bytes: split on a character boundary
  L.Sender.SendText(S);
  A := L.Backend.Actions;
  AssertTrue(Length(A) >= 3);
  Joined := '';
  for I := 0 to High(A) do
    Joined := Joined + A[I].Text;
  AssertEquals(string(S), string(Joined));
end;

procedure TTestEndToEnd.TestStateSyncReleasesStuckKeys;
begin
  L.Sender.KeyDown(KIK_SHIFTLEFT);
  L.Sender.KeyDown(KIK_A);
  L.Sender.MouseButton(kmbLeft, True);
  AssertEquals(2, L.Receiver.State.KeyCount);
  { The sender says: nothing is pressed (e.g. it lost focus). }
  L.Sender.State.Clear;
  L.Sender.SendStateSync;
  AssertEquals(0, L.Receiver.State.KeyCount);
  AssertTrue(L.Receiver.State.Buttons = []);
  AssertTrue(Pos('key KeyA up', L.Actions) > 0);
  AssertTrue(Pos('key ShiftLeft up', L.Actions) > 0);
  AssertTrue(Pos('button left up', L.Actions) > 0);
  AssertEquals(3, L.Receiver.Statistics.Snapshot.StuckKeysReleased);
end;

procedure TTestEndToEnd.TestLostKeyUpRepairedBySync;
begin
  L.Sender.KeyDown(KIK_W);
  L.Drop := True;
  L.Sender.KeyUp(KIK_W);       // lost
  L.Drop := False;
  AssertTrue(L.Receiver.State.IsKeyPressed(KIK_W));
  L.Sender.SendStateSync;
  AssertFalse(L.Receiver.State.IsKeyPressed(KIK_W));
  AssertEquals('key KeyW down; key KeyW up', L.Actions);
end;

procedure TTestEndToEnd.TestWatchdogReleases;
begin
  L.Receiver.StuckTimeoutMs := 50;
  L.Sender.KeyDown(KIK_D);
  L.Receiver.Tick;
  AssertTrue(L.Receiver.State.IsKeyPressed(KIK_D));
  Sleep(120);
  L.Receiver.Tick;
  AssertFalse(L.Receiver.State.IsKeyPressed(KIK_D));
  AssertEquals('key KeyD down; key KeyD up', L.Actions);
end;

procedure TTestEndToEnd.TestReleaseAllOnReceiverDestroy;
var
  B: TKIRecordingInjectBackend;
  R: TKorgInputReceiver;
  S: TKorgInputSender;
  P: TBytes;
begin
  B := TKIRecordingInjectBackend.Create;
  R := TKorgInputReceiver.Create(B, False);
  S := TKorgInputSender.Create;
  try
    R.Initialize;
    R.OpenSession(S.SessionID);
    S.KeyDown(KIK_CONTROLRIGHT);
    S.MouseButton(kmbRight, True);
    while S.PopPacket(P) do
      R.ProcessMessage(P);
    FreeAndNil(R);
    AssertEquals('key ControlRight down; button right down; key ControlRight up; button right up',
      B.ActionsAsText);
  finally
    R.Free;
    S.Free;
    B.Free;
  end;
end;

procedure TTestEndToEnd.TestStaleConfigTriggersMonitorConfig;
var
  M: TKIMonitorInfoArray;
begin
  { The controlled computer changes its layout; the sender still uses
    ConfigID 1. }
  SetLength(M, 1);
  M[0] := KIMonitor(100, 0, 0, 3840, 2160, True, 'main');
  L.Receiver.SetMonitors(M);
  L.Back := nil;
  L.Sender.MouseMoveTo(5, 5);
  AssertEquals('', L.Actions);
  AssertEquals(1, L.Receiver.Statistics.Snapshot.Rejected[krrStaleConfig]);
  AssertEquals(1, Length(L.Back));
  AssertTrue(L.Sender.ProcessMessage(L.Back[0]));
  AssertEquals(2, L.Sender.Coordinates.ConfigID);
  L.Sender.MouseMoveTo(3000, 2000);
  AssertEquals('move 3000,2000', L.Actions);
end;

procedure TTestEndToEnd.TestMonitorLocalSurvivesMove;
var
  M: TKIMonitorInfoArray;
begin
  { Monitor 200 moves; monitor-local coordinates still land on it. }
  SetLength(M, 2);
  M[0] := KIMonitor(100, 0, 0, 1920, 1080, True, 'main');
  M[1] := KIMonitor(200, 1920, 0, 1280, 1024, False, 'now right');
  L.Receiver.SetMonitors(M);
  L.Sender.MouseMoveOnMonitor(200, 10, 20);
  AssertEquals('move 1930,20', L.Actions);
end;

procedure TTestEndToEnd.TestRequestMonitorConfig;
var
  Msg: TKIMessage;
begin
  L.Back := nil;
  L.Sender.RequestMonitorConfig;
  AssertEquals(1, Length(L.Back));
  KIDecodeMessage(L.Back[0], TKIDecodeLimits.Default, Msg);
  AssertTrue(Msg.MsgType = kmtMonitorConfig);
  AssertEquals(2, Length(Msg.MonitorConfig.Monitors));
end;

type
  TAutoRepeatBackend = class(TKIRecordingInjectBackend)
    function NativeAutoRepeat: Boolean; override;
  end;

function TAutoRepeatBackend.NativeAutoRepeat: Boolean;
begin
  Result := True;
end;

procedure TTestEndToEnd.TestRepeatAndNativeAutoRepeat;
var
  B: TAutoRepeatBackend;
  R: TKorgInputReceiver;
  P: TBytes;
begin
  L.Sender.KeyDown(KIK_J);
  L.Sender.KeyDown(KIK_J, 0, 0, True);
  L.Sender.KeyDown(KIK_J);
  L.Sender.KeyUp(KIK_J);
  AssertEquals('key KeyJ down; key KeyJ down; key KeyJ down; key KeyJ up', L.Actions);
  { Backend with native auto-repeat (X11): repeats are dropped. }
  B := TAutoRepeatBackend.Create;
  R := TKorgInputReceiver.Create(B, True);
  try
    R.Initialize;
    R.OpenSession(L.Sender.SessionID);
    L.Forward := False;
    L.Sender.NewSession(L.Sender.SessionID);
    L.Sender.KeyDown(KIK_J);
    L.Sender.KeyDown(KIK_J);
    L.Sender.KeyUp(KIK_J);
    for P in Copy(L.Packets, Length(L.Packets) - 3, 3) do
      R.ProcessMessage(P);
    AssertEquals('key KeyJ down; key KeyJ up', B.ActionsAsText);
  finally
    R.Free;
  end;
end;

procedure TTestEndToEnd.TestBackendFailureReported;
begin
  L.Backend.FailKeys := True;
  L.Sender.KeyDown(KIK_K);
  AssertEquals(1, L.Receiver.Statistics.Snapshot.Rejected[krrBackendError]);
  AssertFalse(L.Receiver.State.IsKeyPressed(KIK_K));
end;

procedure TTestEndToEnd.TestQueueModeWithoutCallback;
var
  S: TKorgInputSender;
  P: TBytes;
  N: Integer;
begin
  S := TKorgInputSender.Create;
  try
    S.MoveCoalesceUs := 0;
    S.MouseMoveTo(1, 2);
    S.KeyDown(KIK_A);
    S.KeyUp(KIK_A);
    AssertEquals(3, S.QueuedPackets);
    N := 0;
    while S.PopPacket(P) do
    begin
      AssertTrue(Length(P) > KI_ENVELOPE_SIZE);
      Inc(N);
    end;
    AssertEquals(3, N);
  finally
    S.Free;
  end;
end;

procedure TTestEndToEnd.TestDisabledSenderDropsPresses;
begin
  L.Sender.KeyDown(KIK_S);
  L.Sender.MouseButton(kmbLeft, True);
  L.Sender.Enabled := False;
  L.Sender.KeyDown(KIK_T);
  L.Sender.MouseMoveTo(9, 9);
  L.Sender.KeyUp(KIK_S);                 // releases still pass
  L.Sender.MouseButton(kmbLeft, False);
  AssertEquals('key KeyS down; button left down; key KeyS up; button left up', L.Actions);
end;

procedure TTestEndToEnd.TestShortcutHelper;
begin
  L.Sender.KeyboardMode := kkmText;
  L.Sender.SendShortcut([KIK_CONTROLLEFT, KIK_SHIFTLEFT], KIK_ESCAPE);
  AssertEquals('key ControlLeft down; key ShiftLeft down; key Escape down; key Escape up; ' +
    'key ShiftLeft up; key ControlLeft up', L.Actions);
  AssertTrue(L.Sender.KeyboardMode = kkmText);
end;

procedure TTestEndToEnd.TestClickHelperAndWheelAccumulator;
var
  A: TKIInputEventArray;
  W: TKIWheelAccumulator;
begin
  A := KIClickSequence(kmbRight, 5, 6, 3);
  AssertEquals(7, Length(A));
  AssertTrue(A[0].Mouse.EventType = kmeMove);
  AssertTrue(A[6].Mouse.EventType = kmeButtonUp);
  W.Reset;
  AssertEquals(0, W.Add(60));
  AssertEquals(1, W.Add(60));
  AssertEquals(0, W.Rest);
  AssertEquals(-2, W.Add(-250));
  AssertEquals(-10, W.Rest);
  AssertEquals(0, W.Add(100));     // direction change drops the remainder
  AssertEquals(100, W.Rest);
  AssertEquals(KI_WHEEL_DELTA * 3, KIWheelEvent(3).Mouse.WheelDelta);
end;

procedure TTestEndToEnd.TestEventQueueDropsMovesFirst;
var
  Q: TKIEventQueue;
  I: Integer;
  E: TKIInputEvent;
  A: TKIInputEventArray;
begin
  Q := TKIEventQueue.Create(16);
  try
    for I := 1 to 16 do
      AssertTrue(Q.Push(KIMouseInputEvent(KIMouseEvent(kmeMove, I, I))));
    AssertFalse('move dropped when full', Q.Push(KIMouseInputEvent(KIMouseEvent(kmeMove, 99, 99))));
    AssertTrue('key accepted: a move is evicted',
      Q.Push(KIKeyInputEvent(KIKeyEvent(kkeKeyDown, KIK_A))));
    A := Q.PopAll;
    AssertEquals(16, Length(A));
    AssertTrue(A[15].Kind = kekKeyboard);
    AssertEquals(2, A[0].Mouse.X);
    AssertFalse(Q.Pop(E));
    AssertEquals(2, Q.Dropped);
  finally
    Q.Free;
  end;
end;

initialization
  RegisterTest(TTestEndToEnd);
end.
