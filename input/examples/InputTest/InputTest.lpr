{ KorgInputLibrary - InputTest: console diagnostic tool.

    InputTest --backends          registered backends and availability
    InputTest --monitors          local monitor layout (inject backend)
    InputTest --keys              physical key table
    InputTest --selftest          sender -> bytes -> receiver loopback on the
                                  'recording' backend (no real input)
    InputTest --live-pointer      REAL injection: moves the pointer to the
                                  centre of every monitor, verifies the
                                  position, restores it
    InputTest --live-shift        REAL injection: presses / releases Shift
                                  and verifies it through global capture
    InputTest --live-text         REAL injection (X11): text, physical and
                                  logical keys typed into a private test
                                  window, received keysyms verified
    InputTest --capture N         prints captured local events for N seconds

  Live options act on the real desktop; they only perform harmless
  actions (pointer moved back, Shift key). }
program InputTest;

{$mode objfpc}{$H+}
{$codepage utf8}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, SyncObjs, KorgInputTypes, KorgInputKeyboard, KorgInputEvents,
  KorgInputManager, KorgInputPlatform, KorgInputSender, KorgInputReceiver,
  KorgInputCoordinates, KorgInputStatistics, X11LiveText
  {$IF DEFINED(LINUX)}, KorgInputX11{$ENDIF};

type
  TCaptureSink = class
    Count: Integer;
    SawShiftDown, SawShiftUp: Boolean;
    Lock: TCriticalSection;
    Print: Boolean;
    constructor Create;
    destructor Destroy; override;
    procedure OnEvent(const E: TKIInputEvent);
  end;

  TLoop = class
    Receiver: TKorgInputReceiver;
    procedure OnPacket(Sender: TObject; const Data: TBytes);
  end;

constructor TCaptureSink.Create;
begin
  Lock := TCriticalSection.Create;
end;

destructor TCaptureSink.Destroy;
begin
  Lock.Free;
  inherited;
end;

procedure TCaptureSink.OnEvent(const E: TKIInputEvent);
begin
  Lock.Enter;
  try
    Inc(Count);
    if (E.Kind = kekKeyboard) and (E.Keyboard.KeyCode = KIK_SHIFTLEFT) then
      if E.Keyboard.EventType = kkeKeyDown then
        SawShiftDown := True
      else
        SawShiftUp := True;
    if Print then
      WriteLn(KIEventToString(E));
  finally
    Lock.Leave;
  end;
end;

procedure TLoop.OnPacket(Sender: TObject; const Data: TBytes);
var
  R: TKIProcessResult;
begin
  R := Receiver.ProcessMessage(Data);
  if R.Reason <> krrNone then
    WriteLn('  message rejected: ', KIRejectReasonToStr(R.Reason), ' ', R.Detail);
end;

procedure ListBackends;
begin
  WriteLn(KIDescribeBackends);
end;

procedure ListMonitors;
var
  B: TKIInjectBackend;
  M: TKIMonitorInfoArray;
  C: TKorgInputCoordinates;
  X, Y: Integer;
begin
  B := KICreateInjectBackend;
  try
    B.Open;
    WriteLn('backend: ', B.BackendName);
    if B.GetMonitors(M) then
    begin
      C := TKorgInputCoordinates.Create(M, 1);
      WriteLn(C.ToString);
      C.Free;
    end;
    if B.GetCursorPos(X, Y) then
      WriteLn(Format('pointer at %d,%d', [X, Y]));
  finally
    B.Free;
  end;
end;

procedure ListKeys;
var
  I: Integer;
  K: TKIKeyInfo;
begin
  WriteLn('HID       name                 set1  evdev macVK android winVK');
  for I := 0 to KIKeyCount - 1 do
  begin
    K := KIKeyByIndex(I);
    WriteLn(Format('%.8x  %-20s %.4x  %5d  %4x  %5d    %.2x',
      [K.KeyCode, K.Name, K.ScanCode, K.Evdev, K.MacVK, K.Android, K.WinVK]));
  end;
end;

function SelfTest: Boolean;
var
  S: TKorgInputSender;
  R: TKorgInputReceiver;
  B: TKIRecordingInjectBackend;
  L: TLoop;
  Mons: TKIMonitorInfoArray;
  Expected: string;
begin
  B := TKIRecordingInjectBackend.Create;
  SetLength(Mons, 2);
  Mons[0] := KIMonitor(1, 0, 0, 1920, 1080, True, 'A');
  Mons[1] := KIMonitor(2, -1280, 200, 1280, 1024, False, 'B');
  B.SetMonitors(Mons);
  R := TKorgInputReceiver.Create(B, True);
  S := TKorgInputSender.Create;
  L := TLoop.Create;
  try
    R.Initialize;
    R.OpenSession(S.SessionID);
    L.Receiver := R;
    S.OnPacket := @L.OnPacket;
    S.MoveCoalesceUs := 0;
    S.ApplyMonitorConfig(R.BuildMonitorConfigMessage);
    S.View := TKISurfaceView.Make(S.Coordinates.VirtualBounds, 800, 600, ksfFit);
    S.MouseMoveSurface(100, 300);
    S.MouseButton(kmbLeft, True);
    S.MouseButton(kmbLeft, False);
    S.MouseWheel(-240);
    S.KeyboardMode := kkmText;
    S.KeyDown(KIK_E, $E8);
    S.KeyUp(KIK_E);
    S.SendText('€😀');
    S.KeyDown(KIK_CONTROLLEFT);
    S.KeyDown(KIK_Z, 0, Ord('z'));
    S.KeyUp(KIK_Z);
    S.KeyUp(KIK_CONTROLLEFT);
    S.EndSession;
    WriteLn('injected: ', B.ActionsAsText);
    WriteLn('receiver: ', R.Statistics.Snapshot.ToString);
    WriteLn('sender:   ', S.Statistics.Snapshot.ToString);
    Expected := 'move -880,612; button left down; button left up; wheel -240; ' +
      'text "è"; text "€😀"; key ControlLeft down; key KeyZ down; key KeyZ up; key ControlLeft up';
    Result := B.ActionsAsText = Expected;
    if not Result then
      WriteLn('expected: ', Expected);
  finally
    S.Free;
    R.Free;
    L.Free;
  end;
end;

function LivePointer: Boolean;
var
  B: TKIInjectBackend;
  M: TKIMonitorInfoArray;
  OX, OY, X, Y, I, TX, TY: Integer;
begin
  Result := True;
  B := KICreateInjectBackend;
  try
    B.Open;
    WriteLn('backend: ', B.BackendName);
    if not B.GetCursorPos(OX, OY) then
      raise Exception.Create('cannot read the pointer position');
    WriteLn(Format('pointer initially at %d,%d', [OX, OY]));
    B.GetMonitors(M);
    for I := 0 to High(M) do
    begin
      TX := M[I].PositionX + M[I].Width div 2;
      TY := M[I].PositionY + M[I].Height div 2;
      B.MoveTo(TX, TY);
      B.Flush;
      Sleep(50);
      B.GetCursorPos(X, Y);
      WriteLn(Format('monitor %u: moved to %d,%d, pointer at %d,%d %s',
        [QWord(M[I].MonitorID), TX, TY, X, Y, BoolToStr((X = TX) and (Y = TY), 'OK', 'MISMATCH')]));
      Result := Result and (X = TX) and (Y = TY);
    end;
    B.MoveBy(10, 5);
    B.Flush;
    Sleep(50);
    B.GetCursorPos(X, Y);
    WriteLn(Format('relative +10,+5 -> %d,%d %s', [X, Y,
      BoolToStr((X = TX + 10) and (Y = TY + 5), 'OK', 'MISMATCH')]));
    Result := Result and (X = TX + 10) and (Y = TY + 5);
    B.MoveTo(OX, OY);
    B.Flush;
    Sleep(50);
    B.GetCursorPos(X, Y);
    WriteLn(Format('restored to %d,%d %s', [X, Y, BoolToStr((X = OX) and (Y = OY), 'OK', 'MISMATCH')]));
    Result := Result and (X = OX) and (Y = OY);
  finally
    B.Free;
  end;
end;

function LiveShift: Boolean;
var
  B: TKIInjectBackend;
  C: TKICaptureBackend;
  Sink: TCaptureSink;
begin
  Sink := TCaptureSink.Create;
  B := KICreateInjectBackend;
  C := KICreateCaptureBackend;
  try
    B.Open;
    C.IgnoreInjected := False;     // we want to see our own injection
    C.Start(@Sink.OnEvent);
    Sleep(200);
    B.Key(KIK_SHIFTLEFT, True);
    B.Flush;
    Sleep(50);
    B.Key(KIK_SHIFTLEFT, False);
    B.Flush;
    Sleep(300);
    C.Stop;
    WriteLn(Format('captured %d events, Shift down=%s up=%s',
      [Sink.Count, BoolToStr(Sink.SawShiftDown, True), BoolToStr(Sink.SawShiftUp, True)]));
    Result := Sink.SawShiftDown and Sink.SawShiftUp;
  finally
    C.Free;
    B.Free;
    Sink.Free;
  end;
end;

procedure Capture(Seconds: Integer);
var
  C: TKICaptureBackend;
  Sink: TCaptureSink;
begin
  Sink := TCaptureSink.Create;
  Sink.Print := True;
  C := KICreateCaptureBackend;
  try
    WriteLn('capturing with ', C.BackendName, ' for ', Seconds, ' s...');
    C.Start(@Sink.OnEvent);
    Sleep(Seconds * 1000);
    C.Stop;
    WriteLn(Sink.Count, ' events');
  finally
    C.Free;
    Sink.Free;
  end;
end;

function SafeToInject: Boolean;
begin
  Result := True;
  {$IF DEFINED(LINUX)}
  if KIX11KeyboardGrabbedByOther then
  begin
    WriteLn('ABORTED: another client holds the keyboard grab (screen locked, menu open...).');
    WriteLn('Injected input would go to that client. Unlock / close it and retry.');
    Result := False;
  end;
  {$ENDIF}
end;

var
  Ok: Boolean;
begin
  Ok := True;
  try
    if (Copy(ParamStr(1), 1, 7) = '--live-') and not SafeToInject then
      Halt(3);
    if ParamCount = 0 then
    begin
      WriteLn('usage: InputTest --backends | --monitors | --keys | --selftest | ' +
        '--live-pointer | --live-shift | --live-text | --capture N');
      Halt(1);
    end;
    if ParamStr(1) = '--backends' then ListBackends
    else if ParamStr(1) = '--monitors' then ListMonitors
    else if ParamStr(1) = '--keys' then ListKeys
    else if ParamStr(1) = '--selftest' then Ok := SelfTest
    else if ParamStr(1) = '--live-pointer' then Ok := LivePointer
    else if ParamStr(1) = '--live-shift' then Ok := LiveShift
    else if ParamStr(1) = '--live-text' then Ok := RunX11LiveText
    else if ParamStr(1) = '--capture' then Capture(StrToIntDef(ParamStr(2), 5))
    else
    begin
      WriteLn('unknown option ', ParamStr(1));
      Halt(1);
    end;
  except
    on E: Exception do
    begin
      WriteLn('error: ', E.ClassName, ': ', E.Message);
      DumpExceptionBacktrace(Output);
      Ok := False;
    end;
  end;
  if Ok then
    WriteLn('RESULT: OK')
  else
  begin
    WriteLn('RESULT: FAILED');
    ExitCode := 2;
  end;
end.
