{ Compiled only with -dKI_WITH_SCREEN and the KorgScreenLibrary sources
  on the unit path (tests/build.sh does it when ../screen exists). }
unit TestScreenBridge;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpcunit, testregistry, KorgScreenTypes, KorgScreenMonitor, KorgScreenProtocol,
  KorgInputTypes, KorgInputCoordinates, KorgInputProtocol, KorgInputSerializer,
  KorgInputScreenBridge;

type
  TTestScreenBridge = class(TTestCase)
  published
    procedure TestStableIDsIdentical;
    procedure TestMakeIDsUniqueIdentical;
    procedure TestConversionRoundTrip;
    procedure TestAssignLayout;
    procedure TestMonitorRecordReadableByKorgScreen;
  end;

implementation

procedure TTestScreenBridge.TestStableIDsIdentical;
const
  Names: array[0..4] of string = ('x11:eDP-1', 'x11:HDMI-1', 'gdi:\\?\DISPLAY#DEL1234',
    'x11:screen0', '');
var
  I: Integer;
begin
  for I := 0 to High(Names) do
    AssertEquals(Names[I], KSStableID(Names[I]), KIStableID(Names[I]));
end;

procedure TTestScreenBridge.TestMakeIDsUniqueIdentical;
var
  A: TKSMonitorInfoArray;
  B: TKIMonitorInfoArray;
  I: Integer;
begin
  SetLength(A, 4);
  for I := 0 to 3 do
    A[I] := KSMonitor(5, I * 100, 0, 100, 100);
  A[3].MonitorID := 6;
  B := KIFromKSMonitors(A);
  KSMakeIDsUnique(A);
  KIMakeIDsUnique(B);
  for I := 0 to 3 do
    AssertEquals(A[I].MonitorID, B[I].MonitorID);
end;

procedure TTestScreenBridge.TestConversionRoundTrip;
var
  K: TKSMonitorInfo;
  I: TKIMonitorInfo;
  O: TKSOrientation;
begin
  for O := Low(TKSOrientation) to High(TKSOrientation) do
  begin
    K := KSMonitor(123, -1920, -200, 1080, 1920, True, 'X');
    K.Orientation := O;
    K.ScaleFactor := 1.75;
    I := KIFromKSMonitor(K);
    AssertEquals(Ord(O), Ord(I.Orientation));
    AssertEquals(-1920, I.PositionX);
    AssertEquals(1.75, I.ScaleFactor, 0.0001);
    AssertTrue(KIToKSMonitor(I).SameGeometry(K));
  end;
end;

procedure TTestScreenBridge.TestAssignLayout;
var
  L: TKSMonitorLayout;
  A: TKSMonitorInfoArray;
  C: TKorgInputCoordinates;
begin
  SetLength(A, 2);
  A[0] := KSMonitor(1, 0, 0, 1920, 1080, True);
  A[1] := KSMonitor(2, -1280, 0, 1280, 1024);
  L := TKSMonitorLayout.Create(A);
  C := TKorgInputCoordinates.Create;
  try
    L.ConfigID := 42;
    KIAssignLayout(C, L);
    AssertEquals(42, C.ConfigID);
    AssertEquals(L.VirtualBounds.X, C.VirtualBounds.X);
    AssertEquals(L.VirtualBounds.Width, C.VirtualBounds.Width);
  finally
    C.Free;
    L.Free;
  end;
end;

procedure TTestScreenBridge.TestMonitorRecordReadableByKorgScreen;
var
  C: TKIMonitorConfigMsg;
  B, KS: TBytes;
  R: TKSReader;
  M: TKSMonitorConfigMsg;
begin
  { KorgInput MonitorConfig payload = u64 SessionID + (ConfigID, Count,
    records). KorgScreen payload = u32 StreamID + (ConfigID, Count,
    records). Replacing the header, KorgScreen's own parser must read
    our records (it skips the logical-rectangle extension by RecLen). }
  C := Default(TKIMonitorConfigMsg);
  C.ConfigID := 9;
  SetLength(C.Monitors, 2);
  C.Monitors[0] := KIMonitor($AABBCCDD, -100, 50, 2560, 1440, True, 'eDP-1', 1.25);
  C.Monitors[1] := KIMonitor(7, 2560, 0, 1080, 1920, False, 'HDMI');
  C.Monitors[1].Orientation := kioPortraitFlipped;
  C.Monitors[1].LogicalWidth := 1080;
  C.Monitors[1].LogicalHeight := 1920;
  B := KIEncodeMonitorConfig(C, False);
  SetLength(KS, 4 + Length(B) - KI_ENVELOPE_SIZE - 8);
  KS[0] := 1; KS[1] := 0; KS[2] := 0; KS[3] := 0;     // StreamID = 1
  Move(B[KI_ENVELOPE_SIZE + 8], KS[4], Length(KS) - 4);
  R.Init(@KS[0], Length(KS));
  M := KSDeserializeMonitorConfig(R, TKSDecodeLimits.Default);
  AssertEquals(9, M.ConfigID);
  AssertEquals(2, Length(M.Monitors));
  AssertEquals(QWord($AABBCCDD), QWord(M.Monitors[0].MonitorID));
  AssertEquals(-100, M.Monitors[0].PositionX);
  AssertEquals(1.25, M.Monitors[0].ScaleFactor, 0.0001);
  AssertEquals('eDP-1', M.Monitors[0].Name);
  AssertTrue(M.Monitors[1].Orientation = koPortraitFlipped);
  AssertEquals(1920, M.Monitors[1].Height);
end;

initialization
  RegisterTest(TTestScreenBridge);
end.
