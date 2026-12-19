unit TestCoordinates;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpcunit, testregistry, KorgInputTypes, KorgInputCoordinates;

type
  TTestCoordinates = class(TTestCase)
  private
    FC: TKorgInputCoordinates;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestVirtualBoundsNegative;
    procedure TestMonitorAt;
    procedure TestGapClamp;
    procedure TestMonitorLocal;
    procedure TestNormalized;
    procedure TestResolveEvent;
    procedure TestSurfaceFitLetterbox;
    procedure TestSurfaceStretchAndZoom;
    procedure TestSurfaceInputScale;
    procedure TestSurfaceSingleMonitor;
    procedure TestLogicalPhysicalMixedDPI;
    procedure TestRotation;
    procedure TestValidation;
    procedure TestPrimaryNotAtOrigin;
  end;

implementation

{ Layout used by most tests:

      (-1920,-300)
      +-----------+ (0,0)
      |   L 1920  +-------------+
      |   x1080   |  P 2560x1440 | primary, scale 1.25
      +-----------+              |
                  +-------------+
                  | V 1080x1920 | (portrait, below-right, gap at left)
                  | at (2560-1080=1480, 1440)                         }

procedure TTestCoordinates.SetUp;
var
  M: TKIMonitorInfoArray;
begin
  SetLength(M, 3);
  M[0] := KIMonitor(1, 0, 0, 2560, 1440, True, 'P', 1.25);
  M[1] := KIMonitor(2, -1920, -300, 1920, 1080, False, 'L');
  M[2] := KIMonitor(3, 1480, 1440, 1080, 1920, False, 'V');
  M[2].Orientation := kioPortrait;
  FC := TKorgInputCoordinates.Create(M, 5);
end;

procedure TTestCoordinates.TearDown;
begin
  FC.Free;
end;

procedure TTestCoordinates.TestVirtualBoundsNegative;
var
  R: TKIRect;
begin
  R := FC.VirtualBounds;
  AssertEquals(-1920, R.X);
  AssertEquals(-300, R.Y);
  AssertEquals(2560 + 1920, R.Width);
  AssertEquals(300 + 1440 + 1920, R.Height);
end;

procedure TTestCoordinates.TestMonitorAt;
begin
  AssertEquals(0, FC.MonitorAt(0, 0));
  AssertEquals(1, FC.MonitorAt(-1, 0));
  AssertEquals(1, FC.MonitorAt(-1920, -300));
  AssertEquals(-1, FC.MonitorAt(-1921, 0));
  AssertEquals(2, FC.MonitorAt(1480, 1440));
  AssertEquals(-1, FC.MonitorAt(100, 2000));   // gap below the primary
  AssertEquals(0, FC.NearestMonitor(100, 2000));
  AssertEquals(2, FC.NearestMonitor(1400, 3000));
end;

procedure TTestCoordinates.TestGapClamp;
var
  X, Y: Integer;
begin
  X := 100;
  Y := 2000;
  AssertTrue(FC.ClampToDesktop(X, Y));
  AssertEquals(100, X);       // nearest: bottom edge of the primary
  AssertEquals(1439, Y);
  X := 1400;
  Y := 3000;
  AssertTrue(FC.ClampToDesktop(X, Y));
  AssertEquals(1480, X);      // nearest: left edge of the portrait monitor
  AssertEquals(3000, Y);
  X := 10;
  Y := 10;
  AssertFalse(FC.ClampToDesktop(X, Y));
  X := 99999;
  Y := -99999;
  AssertTrue(FC.ClampToDesktop(X, Y));
  AssertEquals(2559, X);
  AssertEquals(0, Y);
end;

procedure TTestCoordinates.TestMonitorLocal;
var
  ID: TKIMonitorID;
  LX, LY, X, Y: Integer;
begin
  AssertTrue(FC.VirtualToMonitor(-1000, 200, ID, LX, LY));
  AssertEquals(2, ID);
  AssertEquals(920, LX);
  AssertEquals(500, LY);
  AssertTrue(FC.MonitorToVirtual(2, LX, LY, X, Y));
  AssertEquals(-1000, X);
  AssertEquals(200, Y);
  AssertFalse(FC.MonitorToVirtual(99, 0, 0, X, Y));
end;

procedure TTestCoordinates.TestNormalized;
var
  X, Y, NX, NY: Integer;
begin
  AssertTrue(FC.NormalizedToVirtual(3, 0, 0, X, Y));
  AssertEquals(1480, X);
  AssertEquals(1440, Y);
  AssertTrue(FC.NormalizedToVirtual(3, KI_NORMALIZED_MAX, KI_NORMALIZED_MAX, X, Y));
  AssertEquals(1480 + 1079, X);
  AssertEquals(1440 + 1919, Y);
  AssertTrue(FC.VirtualToNormalized(3, 1480 + 540, 1440 + 960, NX, NY));
  AssertTrue(FC.NormalizedToVirtual(3, NX, NY, X, Y));
  AssertEquals(1480 + 540, X);
  AssertEquals(1440 + 960, Y);
  { whole virtual desktop }
  AssertTrue(FC.NormalizedToVirtual(0, 0, 0, X, Y));
  AssertEquals(-1920, X);
  AssertEquals(-300, Y);
end;

procedure TTestCoordinates.TestResolveEvent;
var
  E: TKIMouseEvent;
  X, Y: Integer;
  ID: TKIMonitorID;
begin
  E := KIMouseEvent(kmeMove, 10, 20);
  E.CoordSpace := kcsMonitor;
  E.MonitorID := 3;
  AssertTrue(FC.ResolveToVirtual(E, X, Y, ID));
  AssertEquals(1490, X);
  AssertEquals(1460, Y);
  AssertEquals(3, ID);
  E.MonitorID := 42;
  AssertFalse(FC.ResolveToVirtual(E, X, Y, ID));
  E := KIMouseEvent(kmeMove, -5, -5);
  AssertTrue(FC.ResolveToVirtual(E, X, Y, ID));
  AssertEquals(2, ID);
end;

procedure TTestCoordinates.TestSurfaceFitLetterbox;
var
  V: TKISurfaceView;
  X, Y: Integer;
  SX, SY: Double;
begin
  { Virtual desktop 4480 x 3660 in a 896 x 1000 view: scale 0.2,
    image 896 x 732 centred vertically (letterbox 134 px top/bottom). }
  V := TKISurfaceView.Make(FC.VirtualBounds, 896, 1000, ksfFit);
  AssertFalse('letterbox', FC.SurfaceToVirtual(V, 100, 50, X, Y));
  AssertTrue(FC.SurfaceToVirtual(V, 0, 134, X, Y));
  AssertEquals(-1920, X);
  AssertEquals(-300, Y);
  { click on the top-left pixel of the primary: virtual (0,0) at
    surface (1920*0.2, 300*0.2+134) = (384, 194) }
  AssertTrue(FC.SurfaceToVirtual(V, 384.1, 194.1, X, Y));
  AssertEquals(0, X);
  AssertEquals(0, Y);
  AssertTrue(FC.VirtualToSurface(V, 0, 0, SX, SY));
  AssertEquals(384.1, SX, 0.01);
  AssertEquals(194.1, SY, 0.01);
end;

procedure TTestCoordinates.TestSurfaceStretchAndZoom;
var
  V: TKISurfaceView;
  X, Y: Integer;
begin
  V := TKISurfaceView.Make(TKIRect.Make(0, 0, 2560, 1440), 1280, 360, ksfStretch);
  AssertTrue(FC.SurfaceToVirtual(V, 640, 180, X, Y));
  AssertEquals(1280, X);
  AssertEquals(720, Y);
  V := TKISurfaceView.Make(TKIRect.Make(0, 0, 2560, 1440), 800, 600, ksfZoom);
  V.Zoom := 1.0;
  V.ScrollX := 1000;
  V.ScrollY := 500;
  AssertTrue(FC.SurfaceToVirtual(V, 10, 20, X, Y));
  AssertEquals(1010, X);
  AssertEquals(520, Y);
  { last pixel never overflows }
  V := TKISurfaceView.Make(TKIRect.Make(0, 0, 2560, 1440), 1280, 720, ksfStretch);
  AssertTrue(FC.SurfaceToVirtual(V, 1279.999, 719.999, X, Y));
  AssertEquals(2559, X);
  AssertEquals(1439, Y);
end;

procedure TTestCoordinates.TestSurfaceInputScale;
var
  V: TKISurfaceView;
  X, Y: Integer;
begin
  { Toolkit reports points on a 2x display: 640 points = 1280 pixels. }
  V := TKISurfaceView.Make(TKIRect.Make(0, 0, 2560, 1440), 1280, 720, ksfStretch);
  V.InputScale := 2.0;
  AssertTrue(FC.SurfaceToVirtual(V, 320, 180, X, Y));
  AssertEquals(1280, X);
  AssertEquals(720, Y);
end;

procedure TTestCoordinates.TestSurfaceSingleMonitor;
var
  V: TKISurfaceView;
  M: TKIMonitorInfo;
  X, Y: Integer;
begin
  AssertTrue(FC.Find(2, M));
  V := TKISurfaceView.Make(M.Bounds, 960, 540, ksfFit);
  AssertTrue(FC.SurfaceToVirtual(V, 480, 270, X, Y));
  AssertEquals(-960, X);
  AssertEquals(240, Y);
end;

procedure TTestCoordinates.TestLogicalPhysicalMixedDPI;
var
  L: TKIPointF;
  X, Y: Integer;
  M: TKIMonitorInfoArray;
  C: TKorgInputCoordinates;
begin
  { Primary scale 1.25 without explicit logical rect: logical size derived. }
  AssertTrue(FC.PhysicalToLogical(1500, 300, L));
  AssertEquals(1200, L.X, 0.001);
  AssertEquals(240, L.Y, 0.001);
  AssertTrue(FC.LogicalToPhysical(L, X, Y));
  AssertEquals(1500, X);
  AssertEquals(300, Y);
  { macOS-like layout with explicit logical rectangles: Retina 2x main
    display 1440x900 points, external 1x display at x=1440 points. }
  SetLength(M, 2);
  M[0] := KIMonitor(1, 0, 0, 2880, 1800, True, 'retina', 2.0);
  M[0].LogicalWidth := 1440;
  M[0].LogicalHeight := 900;
  M[1] := KIMonitor(2, 2880, 0, 1920, 1080, False, 'ext', 1.0);
  M[1].LogicalX := 1440;
  M[1].LogicalWidth := 1920;
  M[1].LogicalHeight := 1080;
  C := TKorgInputCoordinates.Create(M, 1);
  try
    AssertTrue(C.PhysicalToLogical(2880 + 100, 50, L));
    AssertEquals(1540, L.X, 0.001);
    AssertEquals(50, L.Y, 0.001);
    AssertTrue(C.PhysicalToLogical(1000, 1000, L));
    AssertEquals(500, L.X, 0.001);
    AssertTrue(C.LogicalToPhysical(TKIPointF.Make(1540, 50), X, Y));
    AssertEquals(2980, X);
    AssertEquals(50, Y);
    AssertTrue(C.LogicalToPhysical(TKIPointF.Make(720.25, 450), X, Y));
    AssertEquals(1440, X);
    AssertEquals(900, Y);
  finally
    C.Free;
  end;
end;

procedure TTestCoordinates.TestRotation;
var
  O: TKIOrientation;
  X, Y, DX, DY: Integer;
begin
  for O := Low(TKIOrientation) to High(TKIOrientation) do
  begin
    X := 10;
    Y := 20;
    KIRotateToDesktop(O, 1920, 1080, X, Y);
    KIRotateToNative(O, 1920, 1080, X, Y);
    AssertEquals('x ' + KIOrientationToStr(O), 10, X);
    AssertEquals('y ' + KIOrientationToStr(O), 20, Y);
  end;
  { 90 deg: native top-left corner becomes desktop top-right. }
  X := 0;
  Y := 0;
  KIRotateToDesktop(kioPortrait, 1920, 1080, X, Y);
  AssertEquals(1079, X);
  AssertEquals(0, Y);
  DX := 5;
  DY := 0;
  KIRotateDelta(kioLandscapeFlipped, DX, DY);
  AssertEquals(-5, DX);
end;

procedure TTestCoordinates.TestValidation;
var
  M: TKIMonitorInfoArray;
  Raised: Boolean;
begin
  SetLength(M, 2);
  M[0] := KIMonitor(1, 0, 0, 100, 100);
  M[1] := KIMonitor(1, 100, 0, 100, 100);
  Raised := False;
  try
    FC.SetMonitors(M, 9);
  except
    on EKorgInput do
      Raised := True;
  end;
  AssertTrue('duplicate id', Raised);
  M[1].MonitorID := 0;
  Raised := False;
  try
    FC.SetMonitors(M, 9);
  except
    on EKorgInput do
      Raised := True;
  end;
  AssertTrue('id 0', Raised);
  AssertEquals('layout unchanged', 3, FC.Count);
end;

procedure TTestCoordinates.TestPrimaryNotAtOrigin;
var
  M: TKIMonitorInfoArray;
  C: TKorgInputCoordinates;
begin
  { Primary at (1920, 0): (0,0) belongs to the secondary. }
  SetLength(M, 2);
  M[0] := KIMonitor(7, 0, 0, 1920, 1080, False);
  M[1] := KIMonitor(8, 1920, 0, 1920, 1080, True);
  C := TKorgInputCoordinates.Create(M, 1);
  try
    AssertEquals(1, C.PrimaryIndex);
    AssertEquals(0, C.MonitorAt(0, 0));
    AssertEquals(1, C.MonitorAt(1920, 0));
  finally
    C.Free;
  end;
end;

initialization
  RegisterTest(TTestCoordinates);
end.
