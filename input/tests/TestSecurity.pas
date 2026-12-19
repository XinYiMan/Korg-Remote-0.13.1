unit TestSecurity;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpcunit, testregistry, KorgInputTypes, KorgInputKeyboard, KorgInputEvents,
  KorgInputProtocol, KorgInputSerializer, KorgInputSecurity, KorgInputStatistics,
  KorgInputManager, KorgInputSender, KorgInputReceiver, KITestHelpers;

type
  TTestSecurity = class(TTestCase)
  private
    L: TKILoop;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestWrongSessionRejected;
    procedure TestAutoOpenSession;
    procedure TestViewOnly;
    procedure TestReleaseAllowedAfterRevoke;
    procedure TestMouseOnly;
    procedure TestSystemKeys;
    procedure TestBlockedShortcut;
    procedure TestBlockedShortcutExtraModifier;
    procedure TestReplayRejected;
    procedure TestRateLimit;
    procedure TestMonitorRestrictionClamp;
    procedure TestMonitorRestrictionReject;
    procedure TestPause;
    procedure TestMalformedCounted;
    procedure TestControlCharsInTextRejected;
    procedure TestSessionEndRefusesFurtherInput;
  end;

implementation

procedure TTestSecurity.SetUp;
begin
  L := TKILoop.Create;
end;

procedure TTestSecurity.TearDown;
begin
  L.Free;
end;

procedure TTestSecurity.TestWrongSessionRejected;
begin
  L.Receiver.OpenSession(12345);
  L.Sender.MouseMoveTo(10, 10);
  AssertTrue(L.LastResult.Reason = krrWrongSession);
  AssertEquals('', L.Actions);
end;

procedure TTestSecurity.TestAutoOpenSession;
begin
  L.Receiver.CloseSession;
  L.Sender.MouseMoveTo(10, 10);
  AssertTrue(L.LastResult.Reason = krrWrongSession);
  L.Receiver.AutoOpenSession := True;
  L.Sender.MouseMoveTo(11, 10);
  AssertTrue(L.LastResult.Reason = krrNone);
  AssertEquals(L.Sender.SessionID, L.Receiver.CurrentSession);
  AssertEquals('move 11,10', L.Actions);
end;

procedure TTestSecurity.TestViewOnly;
begin
  L.Receiver.Policy.SetViewOnly;
  L.Sender.MouseMoveTo(10, 10);
  L.Sender.MouseButton(kmbLeft, True);
  L.Sender.KeyDown(KIK_A, Ord('a'));
  L.Sender.SendText('x');
  AssertEquals('', L.Actions);
  AssertEquals(4, L.Receiver.Statistics.Snapshot.Rejected[krrPermission]);
end;

procedure TTestSecurity.TestReleaseAllowedAfterRevoke;
begin
  L.Sender.KeyDown(KIK_SHIFTLEFT);
  L.Sender.MouseButton(kmbLeft, True);
  L.Receiver.Policy.SetViewOnly;
  L.Sender.KeyDown(KIK_A);
  L.Sender.KeyUp(KIK_A);
  L.Sender.KeyUp(KIK_SHIFTLEFT);
  L.Sender.MouseButton(kmbLeft, False);
  AssertEquals('key ShiftLeft down; button left down; key ShiftLeft up; button left up', L.Actions);
end;

procedure TTestSecurity.TestMouseOnly;
begin
  L.Receiver.Policy.SetMouseOnly;
  L.Sender.MouseMoveTo(5, 6);
  L.Sender.MouseWheel(120);
  L.Sender.KeyDown(KIK_B);
  AssertEquals('move 5,6; wheel 120', L.Actions);
end;

procedure TTestSecurity.TestSystemKeys;
begin
  L.Receiver.Policy.Permissions := L.Receiver.Policy.Permissions - [kpSystemKeys];
  L.Sender.KeyDown(KIK_METALEFT);
  L.Sender.KeyDown(KIK_AUDIO_VOLUMEUP);
  L.Sender.KeyDown(KIK_C);
  AssertEquals('key KeyC down', L.Actions);
end;

procedure TTestSecurity.TestBlockedShortcut;
begin
  L.Sender.KeyDown(KIK_CONTROLLEFT);
  L.Sender.KeyDown(KIK_ALTLEFT);
  L.Sender.KeyDown(KIK_F2);      // VT switch: blocked by default
  L.Sender.KeyUp(KIK_F2);
  L.Sender.KeyDown(KIK_BACKSPACE);  // kill X: blocked by default
  AssertEquals('key ControlLeft down; key AltLeft down', L.Actions);
  AssertEquals(2, L.Receiver.Statistics.Snapshot.Rejected[krrBlockedShortcut]);
  { a custom block }
  L.Receiver.Policy.BlockShortcut([ksmCtrl, ksmAlt], KIK_DELETE);
  L.Sender.KeyDown(KIK_DELETE);
  AssertEquals(3, L.Receiver.Statistics.Snapshot.Rejected[krrBlockedShortcut]);
  { after clearing, allowed }
  L.Receiver.Policy.ClearBlockedShortcuts;
  L.Sender.KeyUp(KIK_DELETE);
  L.Sender.KeyDown(KIK_DELETE);
  AssertTrue(Pos('key Delete down', L.Actions) > 0);
end;

procedure TTestSecurity.TestBlockedShortcutExtraModifier;
begin
  { Ctrl+Alt+Shift+F1 still contains Ctrl+Alt+F1. }
  L.Sender.KeyDown(KIK_SHIFTRIGHT);
  L.Sender.KeyDown(KIK_CONTROLRIGHT);
  L.Sender.KeyDown(KIK_ALTLEFT);
  L.Sender.KeyDown(KIK_F1);
  AssertEquals(1, L.Receiver.Statistics.Snapshot.Rejected[krrBlockedShortcut]);
end;

procedure TTestSecurity.TestReplayRejected;
var
  N: Integer;
begin
  L.Sender.MouseMoveTo(1, 1);
  L.Sender.MouseMoveTo(2, 2);
  N := Length(L.Packets);
  { Replay of an already applied packet. }
  L.LastResult := L.Receiver.ProcessMessage(L.Packets[N - 2]);
  AssertEquals(1, L.LastResult.Rejected);
  AssertEquals(1, L.Receiver.Statistics.Snapshot.Rejected[krrReplay]);
  { Disabled protection: accepted. }
  L.Receiver.Policy.ReplayProtection := False;
  L.LastResult := L.Receiver.ProcessMessage(L.Packets[N - 2]);
  AssertEquals(1, L.LastResult.Accepted);
end;

procedure TTestSecurity.TestRateLimit;
var
  I: Integer;
  S: TKIStatsSnapshot;
begin
  L.Receiver.Policy.MaxEventsPerSecond := 10;
  L.Receiver.Policy.Burst := 5;
  for I := 1 to 20 do
    L.Sender.MouseMoveTo(I, I);
  S := L.Receiver.Statistics.Snapshot;
  AssertTrue(S.Rejected[krrRateLimit] >= 14);
  AssertTrue(S.EventsInjected <= 6);
end;

procedure TTestSecurity.TestMonitorRestrictionClamp;
begin
  L.Receiver.Policy.SetAllowedMonitors([100]);
  L.Sender.MouseMoveTo(-500, -500);  // on monitor 200: clamped onto 100
  AssertEquals('move 0,0', L.Actions);
end;

procedure TTestSecurity.TestMonitorRestrictionReject;
begin
  L.Receiver.Policy.SetAllowedMonitors([100]);
  L.Receiver.Policy.ClampToAllowedMonitors := False;
  L.Sender.MouseMoveTo(-500, -500);
  L.Sender.MouseMoveTo(500, 500);
  AssertEquals('move 500,500', L.Actions);
end;

procedure TTestSecurity.TestPause;
begin
  L.Sender.KeyDown(KIK_SHIFTLEFT);
  L.Receiver.Pause;
  AssertTrue(L.Receiver.Paused);
  AssertEquals('key ShiftLeft down; key ShiftLeft up', L.Actions);
  AssertEquals(1, Length(L.Back));   // kccPause to the sender
  L.Sender.MouseMoveTo(3, 3);
  AssertEquals(1, L.Receiver.Statistics.Snapshot.Rejected[krrPaused]);
  L.Receiver.Resume;
  L.Sender.MouseMoveTo(4, 4);
  AssertTrue(Pos('move 4,4', L.Actions) > 0);
end;

procedure TTestSecurity.TestMalformedCounted;
var
  B: TBytes;
  R: TKIProcessResult;
begin
  SetLength(B, 10);
  FillChar(B[0], 10, $41);
  R := L.Receiver.ProcessMessage(B);
  AssertTrue(R.Reason = krrMalformed);
  R := L.Receiver.ProcessMessage(nil);
  AssertTrue(R.Reason = krrMalformed);
  AssertEquals(2, L.Receiver.Statistics.Snapshot.Rejected[krrMalformed]);
end;

procedure TTestSecurity.TestControlCharsInTextRejected;
begin
  L.Sender.SendText('a'#27'[2J');
  AssertEquals('', L.Actions);
  AssertEquals(1, L.Receiver.Statistics.Snapshot.Rejected[krrMalformed]);
  L.Sender.SendText('line1'#10'line2'#9'x');
  AssertEquals('text "line1'#10'line2'#9'x"', L.Actions);
end;

procedure TTestSecurity.TestSessionEndRefusesFurtherInput;
begin
  L.Sender.KeyDown(KIK_A);
  L.Sender.EndSession;
  AssertFalse(L.Receiver.SessionOpen);
  AssertEquals('key KeyA down; key KeyA up', L.Actions);
  L.Sender.KeyDown(KIK_B);
  AssertTrue(L.LastResult.Reason = krrWrongSession);
end;

initialization
  RegisterTest(TTestSecurity);
end.
