unit TestKRCore;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, fpcunit, testregistry,
  KRBinary, KRTypes, KRGeometry, KRConfig;

type
  TTestKRBinary = class(TTestCase)
  published
    procedure TestRoundTrip;
    procedure TestLittleEndianLayout;
    procedure TestTruncationRaises;
    procedure TestLimits;
    procedure TestReaderRange;
  end;

  TTestKRTypes = class(TTestCase)
  published
    procedure TestSessionIdText;
    procedure TestDeviceIds;
    procedure TestPermissionBits;
    procedure TestRolePermissions;
    procedure TestCapabilityBits;
    procedure TestNominalSessionFlows;
    procedure TestInvalidTransitions;
    procedure TestCloseReasons;
  end;

  TTestKRGeometry = class(TTestCase)
  published
    procedure TestVirtualBoundsNegative;
    procedure TestMonitorAtAndGaps;
    procedure TestValidate;
    procedure TestSourceRect;
  end;

  TTestKRConfig = class(TTestCase)
  private
    FDir: string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestDefaultsValid;
    procedure TestMissingFileGivesDefaults;
    procedure TestSaveLoadRoundTrip;
    procedure TestInvalidValuesFallBack;
    procedure TestCrossFieldRules;
  end;

implementation

{ --- binary --- }

procedure TTestKRBinary.TestRoundTrip;
var
  W: TKRWriter;
  R: TKRReader;
  B: TBytes;
begin
  W := TKRWriter.Create(1); // forces growth
  try
    W.WriteU8($AB);
    W.WriteU16($1234);
    W.WriteU32($89ABCDEF);
    W.WriteU64(QWord($0102030405060708));
    W.WriteI32(-5);
    W.WriteBool(True);
    W.WriteString('èé€😀');
    W.WriteBytes(TBytes.Create(1, 2, 3));
    B := W.ToBytes;
  finally
    W.Free;
  end;
  R := TKRReader.Create(B);
  try
    AssertEquals($AB, R.ReadU8);
    AssertEquals($1234, R.ReadU16);
    AssertEquals(QWord($89ABCDEF), QWord(R.ReadU32));
    AssertEquals(QWord($0102030405060708), R.ReadU64);
    AssertEquals(-5, R.ReadI32);
    AssertTrue(R.ReadBool);
    AssertEquals('èé€😀', R.ReadString);
    AssertEquals(3, Length(R.ReadBytes(10)));
    AssertTrue(R.Eof);
  finally
    R.Free;
  end;
end;

procedure TTestKRBinary.TestLittleEndianLayout;
var
  W: TKRWriter;
  B: TBytes;
begin
  W := TKRWriter.Create;
  try
    W.WriteU32($11223344);
    W.WriteString('A');
    B := W.ToBytes;
  finally
    W.Free;
  end;
  AssertEquals(7, Length(B));
  AssertEquals($44, B[0]);
  AssertEquals($11, B[3]);
  AssertEquals(1, B[4]);   // u16 length, little-endian
  AssertEquals(0, B[5]);
  AssertEquals(Ord('A'), B[6]);
end;

procedure TTestKRBinary.TestTruncationRaises;
var
  R: TKRReader;
  Raised: Boolean;
begin
  R := TKRReader.Create(TBytes.Create(1, 2, 3));
  try
    Raised := False;
    try
      R.ReadU32;
    except
      on EKRProtocolError do Raised := True;
    end;
    AssertTrue('u32 from 3 bytes', Raised);
  finally
    R.Free;
  end;
  // declared string length larger than the buffer
  R := TKRReader.Create(TBytes.Create(10, 0, 65));
  try
    Raised := False;
    try
      R.ReadString;
    except
      on EKRProtocolError do Raised := True;
    end;
    AssertTrue('string length beyond buffer', Raised);
  finally
    R.Free;
  end;
end;

procedure TTestKRBinary.TestLimits;
var
  R: TKRReader;
  Raised: Boolean;
begin
  // block declared as 4 GB-1: rejected by the limit, no allocation
  R := TKRReader.Create(TBytes.Create($FF, $FF, $FF, $FF));
  try
    Raised := False;
    try
      R.ReadBytes(1024);
    except
      on EKRProtocolError do Raised := True;
    end;
    AssertTrue(Raised);
  finally
    R.Free;
  end;
  R := TKRReader.Create(TBytes.Create(3, 0, 65, 66, 67));
  try
    Raised := False;
    try
      R.ReadString(2);
    except
      on EKRProtocolError do Raised := True;
    end;
    AssertTrue('string longer than its limit', Raised);
  finally
    R.Free;
  end;
  R := TKRReader.Create(TBytes.Create(2));
  try
    Raised := False;
    try
      R.ReadBool;
    except
      on EKRProtocolError do Raised := True;
    end;
    AssertTrue('boolean other than 0/1', Raised);
  finally
    R.Free;
  end;
end;

procedure TTestKRBinary.TestReaderRange;
var
  R: TKRReader;
  Raised: Boolean;
begin
  R := TKRReader.Create(TBytes.Create(9, 1, 2, 9), 1, 2);
  try
    AssertEquals($0201, R.ReadU16);
    AssertTrue(R.Eof);
  finally
    R.Free;
  end;
  Raised := False;
  try
    TKRReader.Create(TBytes.Create(1, 2), 1, 5).Free;
  except
    on EKRProtocolError do Raised := True;
  end;
  AssertTrue('range outside the buffer', Raised);
end;

{ --- types --- }

procedure TTestKRTypes.TestSessionIdText;
var
  A, B: TKRSessionId;
  I: Integer;
begin
  for I := 0 to High(A) do A[I] := I * 17;
  AssertEquals(32, Length(KRSessionIdToString(A)));
  AssertTrue(KRTryParseSessionId(KRSessionIdToString(A), B));
  AssertTrue(KRSameSessionId(A, B));
  AssertFalse(KRTryParseSessionId('zz', B));
  AssertFalse(KRTryParseSessionId(StringOfChar('g', 32), B));
  FillChar(B, SizeOf(B), 0);
  AssertTrue(KRIsNullSessionId(B));
  AssertFalse(KRIsNullSessionId(A));
end;

procedure TTestKRTypes.TestDeviceIds;
begin
  AssertTrue(KRIsValidDeviceId('KR-123-456-789'));
  AssertFalse(KRIsValidDeviceId('KR-123-456-78A'));
  AssertFalse(KRIsValidDeviceId('KR-1234-56-789'));
  AssertFalse(KRIsValidDeviceId('kr-123-456-789'));
  AssertEquals('KR-123-456-789', KRNormalizeDeviceId('kr 123 456 789'));
  AssertEquals('KR-123-456-789', KRNormalizeDeviceId('123456789'));
  AssertEquals('KR-123-456-789', KRNormalizeDeviceId(' KR-123.456_789 '));
  AssertEquals('', KRNormalizeDeviceId('12345678'));
  AssertEquals('', KRNormalizeDeviceId('KR-123-456-789x'));
  AssertEquals('KR-000-000-042', KRDeviceIdFromNumber(42));
  AssertTrue(KRIsValidDeviceId(KRDeviceIdFromNumber(High(LongWord))));
end;

procedure TTestKRTypes.TestPermissionBits;
var
  P: TKRPermissions;
begin
  P := [krpViewScreen, krpControlKeyboard, krpFileTransfer];
  AssertTrue(KRPermissionsFromBits(KRPermissionsToBits(P)) = P);
  AssertEquals(LongWord(1), KRPermissionsToBits([krpViewScreen]));
  // bits of permissions of a newer version are ignored, known ones kept
  AssertTrue(KRPermissionsFromBits($80000001) = [krpViewScreen]);
  AssertEquals('none', KRPermissionsToText([]));
  AssertEquals('view-screen,control-mouse', KRPermissionsToText([krpViewScreen, krpControlMouse]));
end;

procedure TTestKRTypes.TestRolePermissions;
begin
  AssertTrue(KRRolePermissions(krrViewer) = [krpViewScreen]);
  AssertFalse(krpManageConfig in KRRolePermissions(krrOperator));
  AssertTrue(krpControlKeyboard in KRRolePermissions(krrOperator));
  AssertTrue(krpManageConfig in KRRolePermissions(krrAdministrator));
end;

procedure TTestKRTypes.TestCapabilityBits;
var
  C: TKRCapabilities;
begin
  C := [kcapScreen, kcapCursor];
  AssertTrue(KRCapabilitiesFromBits(KRCapabilitiesToBits(C)) = C);
end;

procedure TTestKRTypes.TestNominalSessionFlows;

  procedure Flow(const Steps: array of TKRSessionState; const AName: string);
  var
    I: Integer;
  begin
    for I := 1 to High(Steps) do
      AssertTrue(Format('%s: %s -> %s', [AName, KRSessionStateName(Steps[I - 1]),
        KRSessionStateName(Steps[I])]), KRIsValidTransition(Steps[I - 1], Steps[I]));
  end;

begin
  Flow([kssDisconnected, kssConnecting, kssAuthenticating, kssWaitingForApproval,
    kssConnected, kssActive, kssPaused, kssActive, kssClosing, kssClosed], 'attended');
  Flow([kssDisconnected, kssConnecting, kssAuthenticating, kssConnected, kssActive,
    kssClosing, kssClosed], 'unattended');
  Flow([kssActive, kssReconnecting, kssConnecting, kssReconnecting, kssConnecting,
    kssAuthenticating, kssConnected, kssActive], 'reconnection with a failed attempt');
  Flow([kssWaitingForApproval, kssClosing, kssClosed], 'rejected by the user');
  Flow([kssAuthenticating, kssError, kssClosed], 'security error');
  Flow([kssReconnecting, kssClosing, kssClosed], 'reconnect window expired');
end;

procedure TTestKRTypes.TestInvalidTransitions;
var
  S: TKRSessionState;
begin
  AssertFalse('skip authentication', KRIsValidTransition(kssConnecting, kssConnected));
  AssertFalse('input before approval', KRIsValidTransition(kssWaitingForApproval, kssActive));
  AssertFalse('straight to active', KRIsValidTransition(kssDisconnected, kssActive));
  AssertFalse('closed is terminal', KRIsValidTransition(kssClosed, kssConnecting));
  for S := Low(TKRSessionState) to High(TKRSessionState) do
  begin
    AssertFalse('self transition ' + KRSessionStateName(S), KRIsValidTransition(S, S));
    AssertFalse('leave Closed ' + KRSessionStateName(S), KRIsValidTransition(kssClosed, S));
  end;
  AssertTrue(KRStateAllowsInput(kssActive));
  AssertFalse(KRStateAllowsInput(kssPaused));
  AssertFalse(KRStateAllowsInput(kssReconnecting));
end;

procedure TTestKRTypes.TestCloseReasons;
var
  R: TKRCloseReason;
begin
  for R := Low(TKRCloseReason) to High(TKRCloseReason) do
    AssertTrue(KRCloseReasonText(R) <> '?');
  AssertTrue(KRTryCloseReasonFromByte(Ord(kcrBusy), R));
  AssertTrue(R = kcrBusy);
  AssertFalse(KRTryCloseReasonFromByte(250, R));
end;

{ --- geometry --- }

procedure TTestKRGeometry.TestVirtualBoundsNegative;
var
  M: TKRMonitorArray;
  R: TKRRect;
begin
  SetLength(M, 3);
  M[0] := KRMonitor(1, 'left', -1920, 0, 1920, 1080);
  M[1] := KRMonitor(2, 'main', 0, 0, 2560, 1440, True);
  M[2] := KRMonitor(3, 'portrait', 2560, -400, 1080, 1920);
  R := KRVirtualBounds(M);
  AssertEquals(-1920, R.Left);
  AssertEquals(-400, R.Top);
  AssertEquals(1920 + 2560 + 1080, Integer(R.Width));
  AssertEquals(1920, Integer(R.Height));
  R := KRVirtualBounds(nil);
  AssertEquals(0, Integer(R.Width));
end;

procedure TTestKRGeometry.TestMonitorAtAndGaps;
var
  M: TKRMonitorArray;
  I: Integer;
begin
  SetLength(M, 2);
  M[0] := KRMonitor(10, 'a', 0, 0, 100, 100);
  M[1] := KRMonitor(20, 'b', 100, 50, 100, 100);
  AssertTrue(KRMonitorAt(M, 99, 99, I));
  AssertEquals(0, I);
  AssertTrue(KRMonitorAt(M, 100, 50, I));
  AssertEquals(1, I);
  AssertFalse('gap below monitor a', KRMonitorAt(M, 50, 120, I));
  AssertTrue(KRPrimaryMonitor(M, I));
  AssertEquals('no primary flag: first monitor', 0, I);
end;

procedure TTestKRGeometry.TestValidate;
var
  M: TKRMonitorArray;
  E: string;
begin
  SetLength(M, 2);
  M[0] := KRMonitor(1, 'a', 0, 0, 100, 100);
  M[1] := KRMonitor(1, 'b', 100, 0, 100, 100);
  AssertFalse(KRValidateMonitors(M, E));
  AssertEquals('duplicate monitor id', E);
  M[1].MonitorID := 0;
  AssertFalse(KRValidateMonitors(M, E));
  M[1].MonitorID := 2;
  M[1].Width := 0;
  AssertFalse(KRValidateMonitors(M, E));
  M[1].Width := 100;
  AssertTrue(KRValidateMonitors(M, E));
end;

procedure TTestKRGeometry.TestSourceRect;
var
  M: TKRMonitorArray;
  R: TKRRect;
begin
  SetLength(M, 2);
  M[0] := KRMonitor(1, 'a', -100, 0, 100, 100);
  M[1] := KRMonitor(2, 'b', 0, 0, 200, 100);
  AssertTrue(KRSourceRect(M, 2, R));
  AssertEquals(0, R.Left);
  AssertEquals(200, Integer(R.Width));
  AssertTrue(KRSourceRect(M, 0, R));
  AssertEquals(-100, R.Left);
  AssertEquals(300, Integer(R.Width));
  AssertFalse(KRSourceRect(M, 99, R));
  AssertTrue(KRSameLayout(M, Copy(M)));
end;

{ --- config --- }

procedure TTestKRConfig.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'krcfgtest-' +
    IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(FDir);
end;

procedure TTestKRConfig.TearDown;
begin
  DeleteFile(FDir + 'a.ini');
  DeleteFile(FDir + 'b.ini');
  RemoveDir(FDir);
end;

procedure TTestKRConfig.TestDefaultsValid;
var
  E: string;
begin
  AssertTrue(E, KRValidateConfig(KRDefaultConfig, E));
  AssertFalse('unattended disabled by default', KRDefaultConfig.AllowUnattended);
  AssertFalse('insecure development mode disabled by default',
    KRDefaultConfig.AllowInsecureDevelopment);
end;

procedure TTestKRConfig.TestMissingFileGivesDefaults;
var
  C: TKRConfig;
  W: TStringList;
begin
  W := TStringList.Create;
  try
    C := KRLoadConfig(FDir + 'does-not-exist.ini', W);
    AssertEquals(0, W.Count);
    AssertEquals(KR_DEFAULT_RENDEZVOUS_TCP_PORT, C.RendezvousTcpPort);
  finally
    W.Free;
  end;
end;

procedure TTestKRConfig.TestSaveLoadRoundTrip;
var
  C, L: TKRConfig;
  W: TStringList;
begin
  C := KRDefaultConfig;
  C.RendezvousHost := 'rdv.example.local';
  C.RendezvousTcpPort := 7000;
  C.MaxFps := 60;
  C.QualityProfile := kqpQuality;
  C.AllowUnattended := True;
  C.LogDirectory := '/var/log/korgremote';
  C.AllowInsecureDevelopment := True;
  C.Transport := ktmRelay;
  KRSaveConfig(FDir + 'a.ini', C);
  W := TStringList.Create;
  try
    L := KRLoadConfig(FDir + 'a.ini', W);
    AssertEquals(W.Text, 0, W.Count);
  finally
    W.Free;
  end;
  AssertEquals('rdv.example.local', L.RendezvousHost);
  AssertEquals(7000, L.RendezvousTcpPort);
  AssertEquals(60, Integer(L.MaxFps));
  AssertTrue(L.QualityProfile = kqpQuality);
  AssertTrue(L.AllowUnattended);
  AssertEquals('/var/log/korgremote', L.LogDirectory);
  AssertTrue(L.AllowInsecureDevelopment);
  AssertTrue('transport', L.Transport = ktmRelay);
end;

procedure TTestKRConfig.TestInvalidValuesFallBack;
var
  S: TStringList;
  C: TKRConfig;
  W: TStringList;
begin
  S := TStringList.Create;
  W := TStringList.Create;
  try
    S.Add('[Server]');
    S.Add('RendezvousTcpPort=99999');
    S.Add('[Screen]');
    S.Add('MaxFps=abc');
    S.Add('QualityProfile=ultra');
    S.Add('[Host]');
    S.Add('AllowUnattended=maybe');
    S.SaveToFile(FDir + 'b.ini');
    C := KRLoadConfig(FDir + 'b.ini', W);
    AssertEquals(KR_DEFAULT_RENDEZVOUS_TCP_PORT, C.RendezvousTcpPort);
    AssertEquals(30, Integer(C.MaxFps));
    AssertTrue(C.QualityProfile = kqpAuto);
    AssertFalse('invalid flag falls back to the safe default', C.AllowUnattended);
    AssertEquals(W.Text, 4, W.Count);
  finally
    W.Free;
    S.Free;
  end;
end;

procedure TTestKRConfig.TestCrossFieldRules;
var
  S, W: TStringList;
  C: TKRConfig;
begin
  S := TStringList.Create;
  W := TStringList.Create;
  try
    S.Add('[Session]');
    S.Add('HeartbeatIntervalMs=10000');
    S.Add('HeartbeatTimeoutMs=12000');
    S.Add('MaxSessions=2');
    S.Add('MaxControllingSessions=5');
    S.SaveToFile(FDir + 'b.ini');
    C := KRLoadConfig(FDir + 'b.ini', W);
    AssertEquals(3000, Integer(C.HeartbeatIntervalMs));
    AssertEquals(12000, Integer(C.HeartbeatTimeoutMs));
    AssertEquals(2, Integer(C.MaxControllingSessions));
    AssertEquals(W.Text, 2, W.Count);
  finally
    W.Free;
    S.Free;
  end;
end;

initialization
  RegisterTest(TTestKRBinary);
  RegisterTest(TTestKRTypes);
  RegisterTest(TTestKRGeometry);
  RegisterTest(TTestKRConfig);
end.
