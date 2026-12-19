unit TestPlatformHelpers;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpcunit, testregistry, KorgInputTypes, KorgInputKeyboard, KorgInputManager,
  KorgInputUnicode, KorgInputStatistics, KorgInputExternal, KorgInputAndroid, KorgInputReceiver, KorgInputSender,
  KorgInputPlatform
  {$IF DEFINED(LINUX)}, KorgInputX11{$ENDIF};

type
  TTestPlatformHelpers = class(TTestCase)
  published
    procedure TestAndroidKeyEvent;
    procedure TestAndroidButtonsAndScroll;
    procedure TestExternalBackendCallbacks;
    procedure TestExternalBackendWithReceiver;
    procedure TestRegistry;
    {$IF DEFINED(LINUX)}
    procedure TestX11KeysymConversion;
    {$ENDIF}
  end;

implementation

var
  Log: string;

function CbMove(U: Pointer; X, Y: LongInt): LongBool; cdecl;
begin
  Log := Log + Format('M%d,%d;', [X, Y]);
  Result := True;
end;

function CbButton(U: Pointer; B: LongInt; Down: LongBool): LongBool; cdecl;
begin
  Log := Log + Format('B%d%s;', [B, BoolToStr(Down, 'd', 'u')]);
  Result := True;
end;

function CbKey(U: Pointer; K, N: LongWord; Down: LongBool): LongBool; cdecl;
begin
  Log := Log + Format('K%x/%d%s;', [K, N, BoolToStr(Down, 'd', 'u')]);
  Result := True;
end;

function CbText(U: Pointer; S: PAnsiChar; Len: LongInt): LongBool; cdecl;
var
  T: string;
begin
  SetString(T, S, Len);
  Log := Log + 'T' + T + ';';
  Result := True;
end;

function CbMonitors(U: Pointer; Buf: PKIExternalMonitor; Max: LongInt): LongInt; cdecl;
begin
  Buf[0].MonitorID := 77;
  Buf[0].Width := 1080;
  Buf[0].Height := 2340;
  Buf[0].Primary := 1;
  Buf[0].ScaleX1000 := 2625;
  Buf[0].Orientation := 1;
  Result := 1;
end;

procedure TTestPlatformHelpers.TestAndroidKeyEvent;
var
  K: TKIKeyboardEvent;
begin
  { KEYCODE_A = 29, META_SHIFT_LEFT_ON, unicode 'A', scan code 30 (evdev KEY_A). }
  K := KIAndroidKeyEvent(AKEY_ACTION_DOWN, 29, AMETA_SHIFT_LEFT_ON, Ord('A'), 0, 30);
  AssertEquals(KIK_A, K.KeyCode);
  AssertTrue(K.EventType = kkeKeyDown);
  AssertTrue(K.Modifiers = [kmShiftLeft]);
  AssertEquals(Ord('A'), K.UnicodeCodePoint);
  AssertTrue(K.SourcePlatform = kipAndroid);
  { no scan code: Android keycode used }
  K := KIAndroidKeyEvent(AKEY_ACTION_UP, 22, 0, 0, 0);
  AssertEquals(KIK_ARROWRIGHT, K.KeyCode);
  AssertTrue(K.EventType = kkeKeyUp);
  { dead key (COMBINING_ACCENT bit) gives no character }
  K := KIAndroidKeyEvent(AKEY_ACTION_DOWN, 75, 0, LongInt($80000060), 0);
  AssertEquals(0, K.UnicodeCodePoint);
  K := KIAndroidKeyEvent(AKEY_ACTION_DOWN, 29, AMETA_CTRL_RIGHT_ON or AMETA_CAPS_LOCK_ON, 0, 2);
  AssertTrue(K.IsRepeat);
  AssertTrue(K.Modifiers = [kmCtrlRight, kmCapsLock]);
end;

procedure TTestPlatformHelpers.TestAndroidButtonsAndScroll;
begin
  AssertTrue(KIAndroidButtons(AMOTION_BUTTON_PRIMARY or AMOTION_BUTTON_BACK) = [kmbLeft, kmbX1]);
  AssertEquals(-120, KIAndroidScrollToWheel(-1.0));
  AssertEquals(60, KIAndroidScrollToWheel(0.5));
end;

procedure TTestPlatformHelpers.TestExternalBackendCallbacks;
var
  CB: TKIExternalCallbacks;
  B: TKIExternalInjectBackend;
  M: TKIMonitorInfoArray;
  CPs: TKICodePoints;
begin
  CB := Default(TKIExternalCallbacks);
  CB.MoveTo := @CbMove;
  CB.Button := @CbButton;
  CB.Key := @CbKey;
  CB.Text := @CbText;
  CB.GetMonitors := @CbMonitors;
  B := TKIExternalInjectBackend.Create(CB);
  try
    Log := '';
    AssertTrue(kbcAbsoluteMove in B.Capabilities);
    AssertFalse(kbcWheel in B.Capabilities);
    AssertTrue(B.MoveTo(-5, 7));
    AssertTrue(B.Button(kmbRight, True));
    AssertTrue(B.Key(KIK_A, False));
    KIUTF8Decode('hé', CPs);
    AssertTrue(B.Text(CPs));
    AssertFalse(B.Wheel(120, False));
    AssertEquals('M-5,7;B2d;K70004/30u;Thé;', Log);
    AssertTrue(B.GetMonitors(M));
    AssertEquals(1, Length(M));
    AssertEquals(2.625, M[0].ScaleFactor, 0.0001);
    AssertTrue(M[0].Orientation = kioPortrait);
  finally
    B.Free;
  end;
end;

procedure TTestPlatformHelpers.TestExternalBackendWithReceiver;
var
  CB: TKIExternalCallbacks;
  R: TKorgInputReceiver;
  S: TKorgInputSender;
  P: TBytes;
begin
  CB := Default(TKIExternalCallbacks);
  CB.MoveTo := @CbMove;
  CB.GetMonitors := @CbMonitors;
  KISetExternalCallbacks(CB);
  try
    AssertTrue(TKIExternalInjectBackend.IsSupported);
    R := TKorgInputReceiver.Create(KICreateInjectBackend('external'));
    S := TKorgInputSender.Create;
    try
      R.Initialize;
      R.OpenSession(S.SessionID);
      S.ApplyMonitorConfig(R.BuildMonitorConfigMessage);
      S.MoveCoalesceUs := 0;
      Log := '';
      S.MouseMoveTo(500, 1000);
      S.MouseWheel(120);      // not supported by these callbacks
      while S.PopPacket(P) do
        R.ProcessMessage(P);
      AssertEquals('M500,1000;', Log);
      AssertEquals(1, R.Statistics.Snapshot.Rejected[krrBackendError]);
    finally
      S.Free;
      R.Free;
    end;
  finally
    KIClearExternalCallbacks;
  end;
end;

procedure TTestPlatformHelpers.TestRegistry;
var
  E: TKIBackendEntryArray;
  I: Integer;
  Found: Boolean;
  B: TKIInjectBackend;
begin
  E := TKorgInputManager.InjectBackends;
  Found := False;
  for I := 0 to High(E) do
    if E[I].Name = 'recording' then
      Found := True;
  AssertTrue(Found);
  B := KICreateInjectBackend('recording');
  try
    AssertEquals('recording', B.BackendName);
  finally
    B.Free;
  end;
  AssertTrue(Pos('recording', KIDescribeBackends) > 0);
end;

{$IF DEFINED(LINUX)}
procedure TTestPlatformHelpers.TestX11KeysymConversion;
begin
  AssertEquals(Int64(Ord('a')), Int64(KIKeysymToUnicode($61)));
  AssertEquals(Int64($E8), Int64(KIKeysymToUnicode($E8)));             // egrave
  AssertEquals(Int64($20AC), Int64(KIKeysymToUnicode($20AC)));         // EuroSign
  AssertEquals(Int64($1F600), Int64(KIKeysymToUnicode($0101F600)));
  AssertEquals(Int64(0), Int64(KIKeysymToUnicode($FFBE)));             // F1: no character
  AssertEquals(Int64($FF0D), Int64(KIUnicodeToKeysym(10)));
  AssertEquals(Int64($61), Int64(KIUnicodeToKeysym(Ord('a'))));
  AssertEquals(Int64($0101F600), Int64(KIUnicodeToKeysym($1F600)));
  AssertEquals(Int64($20AC), Int64(KIUnicodeToKeysym($20AC)));
end;
{$ENDIF}

initialization
  RegisterTest(TTestPlatformHelpers);
end.
