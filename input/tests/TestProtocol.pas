unit TestProtocol;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  SysUtils, fpcunit, testregistry, KorgInputTypes, KorgInputKeyboard, KorgInputEvents,
  KorgInputProtocol, KorgInputSerializer, KorgInputCRC;

type
  TTestProtocol = class(TTestCase)
  private
    function SampleEvents: TKIEventsMsg;
  published
    procedure TestEventsRoundTrip;
    procedure TestMonitorConfigRoundTrip;
    procedure TestStateSyncRoundTrip;
    procedure TestControlRoundTrip;
    procedure TestGoldenMouseMessage;
    procedure TestCRCMismatch;
    procedure TestRequireCRC;
    procedure TestVersionRejected;
    procedure TestTruncationNeverCrashes;
    procedure TestRandomFuzz;
    procedure TestBitFlipFuzz;
    procedure TestLimits;
    procedure TestUnknownEventKindSkipped;
    procedure TestFutureFieldsIgnored;
    procedure TestPeekMessageSize;
  end;

implementation

function TTestProtocol.SampleEvents: TKIEventsMsg;
var
  M: TKIMouseEvent;
  K: TKIKeyboardEvent;
begin
  Result := Default(TKIEventsMsg);
  Result.SessionID := $1122334455667788;
  Result.ConfigID := 7;
  SetLength(Result.Events, 4);
  M := KIMouseEvent(kmeMove, -1280, 300);
  M.MonitorID := $AABBCCDD;
  M.Buttons := [kmbLeft, kmbX2];
  M.Modifiers := [kmCtrlLeft];
  M.SequenceID := 1;
  M.Timestamp := 123456789;
  Result.Events[0] := KIMouseInputEvent(M);
  M := KIMouseEvent(kmeHWheel, 0, 0);
  M.WheelDelta := -60;
  M.SequenceID := 2;
  Result.Events[1] := KIMouseInputEvent(M);
  K := KIKeyEvent(kkeKeyDown, KIK_ALTRIGHT, [kmShiftLeft, kmCapsLock], $20AC);
  K.IsRepeat := True;
  K.NativeCode := 108;
  K.SourcePlatform := kipLinuxX11;
  K.SequenceID := 3;
  Result.Events[2] := KIKeyInputEvent(K);
  Result.Events[3] := KITextInputEvent('ciao 😀 è');
  Result.Events[3].Text.SequenceID := 4;
end;

procedure TTestProtocol.TestEventsRoundTrip;
var
  Src: TKIEventsMsg;
  B: TBytes;
  Msg: TKIMessage;
begin
  Src := SampleEvents;
  B := KIEncodeEvents(Src);
  KIDecodeMessage(B, TKIDecodeLimits.Default, Msg);
  AssertTrue(Msg.MsgType = kmtEvents);
  AssertEquals(QWord($1122334455667788), Msg.Events.SessionID);
  AssertEquals(7, Msg.Events.ConfigID);
  AssertEquals(4, Length(Msg.Events.Events));
  with Msg.Events.Events[0].Mouse do
  begin
    AssertTrue(EventType = kmeMove);
    AssertEquals(-1280, X);
    AssertEquals(300, Y);
    AssertEquals(QWord($AABBCCDD), QWord(MonitorID));
    AssertTrue(Buttons = [kmbLeft, kmbX2]);
    AssertTrue(Modifiers = [kmCtrlLeft]);
    AssertEquals(QWord(123456789), Timestamp);
  end;
  AssertEquals(-60, Msg.Events.Events[1].Mouse.WheelDelta);
  AssertTrue(Msg.Events.Events[1].Mouse.EventType = kmeHWheel);
  with Msg.Events.Events[2].Keyboard do
  begin
    AssertEquals(KIK_ALTRIGHT, KeyCode);
    AssertEquals($E038, ScanCode);
    AssertTrue(IsExtended);
    AssertTrue(IsRepeat);
    AssertEquals($20AC, UnicodeCodePoint);
    AssertEquals(108, NativeCode);
    AssertTrue(SourcePlatform = kipLinuxX11);
    AssertTrue(Modifiers = [kmShiftLeft, kmCapsLock]);
    AssertEquals(3, SequenceID);
  end;
  AssertEquals('ciao 😀 è', string(Msg.Events.Events[3].Text.Text));
  AssertEquals(4, Msg.Events.Events[3].Text.SequenceID);
end;

procedure TTestProtocol.TestMonitorConfigRoundTrip;
var
  C: TKIMonitorConfigMsg;
  Msg: TKIMessage;
begin
  C := Default(TKIMonitorConfigMsg);
  C.SessionID := 99;
  C.ConfigID := 3;
  SetLength(C.Monitors, 2);
  C.Monitors[0] := KIMonitor(10, 0, 0, 3840, 2160, True, 'DP-1', 1.5);
  C.Monitors[1] := KIMonitor(20, -1080, -500, 1080, 1920, False, 'HDMI-1 ü');
  C.Monitors[1].Orientation := kioPortrait;
  C.Monitors[1].LogicalX := -1080;
  C.Monitors[1].LogicalY := -500;
  C.Monitors[1].LogicalWidth := 1080;
  C.Monitors[1].LogicalHeight := 1920;
  KIDecodeMessage(KIEncodeMonitorConfig(C), TKIDecodeLimits.Default, Msg);
  AssertTrue(Msg.MsgType = kmtMonitorConfig);
  AssertEquals(2, Length(Msg.MonitorConfig.Monitors));
  AssertEquals(3, Msg.MonitorConfig.ConfigID);
  with Msg.MonitorConfig.Monitors[0] do
  begin
    AssertEquals(10, MonitorID);
    AssertEquals(3840, Width);
    AssertEquals(1.5, ScaleFactor, 0.0001);
    AssertTrue(Primary);
    AssertEquals('DP-1', Name);
  end;
  with Msg.MonitorConfig.Monitors[1] do
  begin
    AssertEquals(-1080, PositionX);
    AssertEquals(-500, PositionY);
    AssertTrue(Orientation = kioPortrait);
    AssertEquals('HDMI-1 ü', Name);
    AssertEquals(1920, LogicalHeight);
    AssertEquals(1.0, ScaleFactor, 0.0001);
  end;
end;

procedure TTestProtocol.TestStateSyncRoundTrip;
var
  S: TKIStateSyncMsg;
  Msg: TKIMessage;
begin
  S := Default(TKIStateSyncMsg);
  S.SessionID := 5;
  S.SequenceID := 77;
  S.Buttons := [kmbRight];
  S.Modifiers := [kmShiftRight, kmNumLock];
  SetLength(S.PressedKeys, 2);
  S.PressedKeys[0] := KIK_SHIFTRIGHT;
  S.PressedKeys[1] := KIK_W;
  KIDecodeMessage(KIEncodeStateSync(S), TKIDecodeLimits.Default, Msg);
  AssertTrue(Msg.MsgType = kmtStateSync);
  AssertEquals(77, Msg.StateSync.SequenceID);
  AssertTrue(Msg.StateSync.Buttons = [kmbRight]);
  AssertTrue(Msg.StateSync.Modifiers = [kmShiftRight, kmNumLock]);
  AssertEquals(2, Length(Msg.StateSync.PressedKeys));
  AssertEquals(KIK_W, Msg.StateSync.PressedKeys[1]);
end;

procedure TTestProtocol.TestControlRoundTrip;
var
  C: TKIControlMsg;
  Msg: TKIMessage;
begin
  C := Default(TKIControlMsg);
  C.SessionID := 5;
  C.SequenceID := 9;
  C.Command := kccKeyboardMode;
  C.Arg := Ord(kkmText);
  KIDecodeMessage(KIEncodeControl(C, False), TKIDecodeLimits.Default, Msg);
  AssertTrue(Msg.MsgType = kmtControl);
  AssertTrue(Msg.Control.Command = kccKeyboardMode);
  AssertEquals(1, Msg.Control.Arg);
end;

procedure TTestProtocol.TestGoldenMouseMessage;
const
  { Envelope (no CRC) + payload of one left-button-down event, exactly as
    documented in docs/PROTOCOL.md section 8. }
  Golden: array[0..80] of Byte = (
    $4B, $49, $4E, $50, $01, $00, $02, $00, $41, $00, $00, $00, $00, $00, $00, $00,
    $08, $07, $06, $05, $04, $03, $02, $01,   // SessionID
    $02, $00, $00, $00,                       // ConfigID
    $01, $00,                                 // Count
    $01, $30, $00,                            // Kind=mouse, BodyLen=48
    $03, $01, $00, $01, $00, $00, $00, $00,   // ButtonDown, Left, virtual, buttons=left, mods, reserved
    $2A, $00, $00, $00, $00, $00, $00, $00,   // SequenceID 42
    $E8, $03, $00, $00, $00, $00, $00, $00,   // Timestamp 1000
    $9C, $FF, $FF, $FF,                       // X = -100
    $C8, $00, $00, $00,                       // Y = 200
    $00, $00, $00, $00, $00, $00, $00, $00,   // DeltaX, DeltaY
    $00, $00, $00, $00,                       // Wheel
    $01, $00, $00, $00);                      // MonitorID 1
var
  M: TKIEventsMsg;
  E: TKIMouseEvent;
  B: TBytes;
  I: Integer;
begin
  M := Default(TKIEventsMsg);
  M.SessionID := $0102030405060708;
  M.ConfigID := 2;
  E := KIMouseEvent(kmeButtonDown, -100, 200, kmbLeft);
  E.Buttons := [kmbLeft];
  E.MonitorID := 1;
  E.SequenceID := 42;
  E.Timestamp := 1000;
  SetLength(M.Events, 1);
  M.Events[0] := KIMouseInputEvent(E);
  B := KIEncodeEvents(M, False);
  AssertEquals(Length(Golden), Length(B));
  for I := 0 to High(Golden) do
    AssertEquals(Format('byte %d', [I]), Golden[I], B[I]);
end;

procedure TTestProtocol.TestCRCMismatch;
var
  B: TBytes;
  Msg: TKIMessage;
  Err: string;
begin
  B := KIEncodeEvents(SampleEvents, True);
  B[High(B)] := B[High(B)] xor $01;
  AssertFalse(KITryDecodeMessage(@B[0], Length(B), TKIDecodeLimits.Default, Msg, Err));
  AssertEquals('CRC mismatch', Err);
end;

procedure TTestProtocol.TestRequireCRC;
var
  B: TBytes;
  Msg: TKIMessage;
  Err: string;
  L: TKIDecodeLimits;
begin
  L := TKIDecodeLimits.Default;
  L.RequireCRC := True;
  B := KIEncodeEvents(SampleEvents, False);
  AssertFalse(KITryDecodeMessage(@B[0], Length(B), L, Msg, Err));
  B := KIEncodeEvents(SampleEvents, True);
  AssertTrue(KITryDecodeMessage(@B[0], Length(B), L, Msg, Err));
end;

procedure TTestProtocol.TestVersionRejected;
var
  B: TBytes;
  Msg: TKIMessage;
  Err: string;
begin
  B := KIEncodeEvents(SampleEvents, False);
  B[4] := 2;
  AssertFalse(KITryDecodeMessage(@B[0], Length(B), TKIDecodeLimits.Default, Msg, Err));
  { a newer MINOR version is accepted }
  B[4] := 1;
  B[5] := 7;
  AssertTrue(KITryDecodeMessage(@B[0], Length(B), TKIDecodeLimits.Default, Msg, Err));
end;

procedure TTestProtocol.TestTruncationNeverCrashes;
var
  Full, B: TBytes;
  N: Integer;
  Msg: TKIMessage;
  Err: string;
begin
  Full := KIEncodeEvents(SampleEvents, False);
  for N := 0 to Length(Full) - 1 do
  begin
    B := Copy(Full, 0, N);
    { fix the envelope length so the payload parser itself is exercised }
    if N >= KI_ENVELOPE_SIZE then
    begin
      B[8] := (N - KI_ENVELOPE_SIZE) and $FF;
      B[9] := ((N - KI_ENVELOPE_SIZE) shr 8) and $FF;
    end;
    if N = 0 then
      AssertFalse(KITryDecodeMessage(nil, 0, TKIDecodeLimits.Default, Msg, Err))
    else
      AssertFalse(Format('truncated at %d accepted', [N]),
        KITryDecodeMessage(@B[0], N, TKIDecodeLimits.Default, Msg, Err));
  end;
end;

procedure TTestProtocol.TestRandomFuzz;
var
  I, N, J: Integer;
  B: TBytes;
  Msg: TKIMessage;
  Err: string;
begin
  RandSeed := 12345;
  for I := 1 to 20000 do
  begin
    N := Random(300);
    SetLength(B, N + KI_ENVELOPE_SIZE);
    for J := 0 to High(B) do
      B[J] := Random(256);
    { valid envelope, random payload }
    B[0] := KI_MAGIC0; B[1] := KI_MAGIC1; B[2] := KI_MAGIC2; B[3] := KI_MAGIC3;
    B[4] := 1; B[6] := 1 + Random(4); B[7] := 0;
    B[8] := N and $FF; B[9] := N shr 8; B[10] := 0; B[11] := 0;
    KITryDecodeMessage(@B[0], Length(B), TKIDecodeLimits.Default, Msg, Err);
  end;
  AssertTrue(True);
end;

procedure TTestProtocol.TestBitFlipFuzz;
var
  Full, B: TBytes;
  I, Accepted: Integer;
  Msg: TKIMessage;
  Err: string;
begin
  Full := KIEncodeEvents(SampleEvents, False);
  Accepted := 0;
  RandSeed := 777;
  for I := 1 to 20000 do
  begin
    B := Copy(Full);
    B[KI_ENVELOPE_SIZE + Random(Length(B) - KI_ENVELOPE_SIZE)] := Random(256);
    if KITryDecodeMessage(@B[0], Length(B), TKIDecodeLimits.Default, Msg, Err) then
      Inc(Accepted);
  end;
  { Most single-byte changes hit values that are still structurally valid
    (coordinates, timestamps); the point is: no crash, no exception leak. }
  AssertTrue(Accepted > 0);
end;

procedure TTestProtocol.TestLimits;
var
  M: TKIEventsMsg;
  B: TBytes;
  L: TKIDecodeLimits;
  Msg: TKIMessage;
  Err: string;
  I: Integer;
  Big: UTF8String;
begin
  M := Default(TKIEventsMsg);
  SetLength(M.Events, 10);
  for I := 0 to 9 do
    M.Events[I] := KIMouseInputEvent(KIMouseEvent(kmeMove, I, I));
  B := KIEncodeEvents(M);
  L := TKIDecodeLimits.Default;
  L.MaxEventsPerMessage := 9;
  AssertFalse(KITryDecodeMessage(@B[0], Length(B), L, Msg, Err));
  L := TKIDecodeLimits.Default;
  L.MaxMessageSize := Length(B) - 1;
  AssertFalse(KITryDecodeMessage(@B[0], Length(B), L, Msg, Err));
  { text larger than MaxTextBytes }
  SetLength(Big, 5000);
  FillChar(Big[1], 5000, Ord('x'));
  SetLength(M.Events, 1);
  M.Events[0] := KITextInputEvent(Big);
  B := KIEncodeEvents(M);
  AssertFalse(KITryDecodeMessage(@B[0], Length(B), TKIDecodeLimits.Default, Msg, Err));
end;

procedure TTestProtocol.TestUnknownEventKindSkipped;
var
  B: TBytes;
  Msg: TKIMessage;
  Pos: Integer;
begin
  B := KIEncodeEvents(SampleEvents, False);
  { first event starts after envelope + 8 + 4 + 2: change its kind to 200 }
  Pos := KI_ENVELOPE_SIZE + 14;
  AssertEquals(Ord(kekMouse), B[Pos]);
  B[Pos] := 200;
  KIDecodeMessage(B, TKIDecodeLimits.Default, Msg);
  AssertEquals(3, Length(Msg.Events.Events));
  AssertEquals(1, Msg.Events.SkippedUnknown);
  AssertTrue(Msg.Events.Events[0].Mouse.EventType = kmeHWheel);
end;

procedure TTestProtocol.TestFutureFieldsIgnored;
var
  W: TKIWriter;
  B: TBytes;
  Msg: TKIMessage;
  PL: LongWord;
  I: Integer;
begin
  { A v1.1 mouse body with 8 extra bytes at the end. }
  W.Init;
  for I := 0 to 15 do
    W.U8(0);
  W.U64(1); W.U32(0); W.U16(1);
  W.U8(Ord(kmeMove)); W.U16(KI_MOUSE_BODY_SIZE + 8);
  W.U8(Ord(kmeMove)); W.U8(0); W.U8(0); W.U8(0); W.U16(0); W.U16(0);
  W.U64(5); W.U64(0);
  W.I32(11); W.I32(22); W.I32(0); W.I32(0); W.I32(0); W.U32(0);
  W.U64($DEADBEEF);
  B := W.Finish;
  B[0] := KI_MAGIC0; B[1] := KI_MAGIC1; B[2] := KI_MAGIC2; B[3] := KI_MAGIC3;
  B[4] := 1; B[5] := 1; B[6] := Ord(kmtEvents);
  PL := Length(B) - KI_ENVELOPE_SIZE;
  B[8] := PL and $FF;
  B[9] := PL shr 8;
  KIDecodeMessage(B, TKIDecodeLimits.Default, Msg);
  AssertEquals(1, Length(Msg.Events.Events));
  AssertEquals(11, Msg.Events.Events[0].Mouse.X);
  AssertEquals(22, Msg.Events.Events[0].Mouse.Y);
end;

procedure TTestProtocol.TestPeekMessageSize;
var
  B: TBytes;
begin
  B := KIEncodeEvents(SampleEvents);
  AssertEquals(Length(B), KIPeekMessageSize(@B[0], 16));
  AssertEquals(-1, KIPeekMessageSize(@B[0], 15));
  B[0] := 0;
  AssertEquals(-1, KIPeekMessageSize(@B[0], Length(B)));
end;

initialization
  RegisterTest(TTestProtocol);
end.
