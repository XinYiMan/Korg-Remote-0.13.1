{ KorgInputLibrary - coordinate model and conversions.

  Spaces (see docs/COORDINATES.md):

  * VIRTUAL (global, physical): pixels of the controlled computer's
    virtual desktop, exactly as described by its monitor list - the same
    space as KorgScreenLibrary's monitor positions and images. The origin
    is the OS origin (usually the primary monitor top-left) and other
    monitors may have negative coordinates.
  * MONITOR-LOCAL: physical pixels relative to one monitor's top-left.
  * NORMALIZED: 0..65535 across a monitor (or the whole virtual desktop).
  * LOGICAL: the OS logical space (points / DIPs) used by some injection
    APIs, per monitor: Logical = LogicalOrigin + Local / Scale.
  * SURFACE: pixels of the control that displays the remote desktop on the
    controlling computer (TKISurfaceView: zoom, letterbox, scrolling).

  The class holds only a copy of the monitor list (the shared data format
  TKIMonitorInfo, convertible from/to KorgScreenLibrary's TKSMonitorInfo
  through KorgInputScreenBridge); it does not enumerate monitors itself. }
unit KorgInputCoordinates;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, Math, KorgInputTypes;

type
  TKISurfaceFit = (
    ksfStretch,     // fill the view, aspect ratio not preserved
    ksfFit,         // largest size that fits, centred (letterbox)
    ksfZoom         // fixed Zoom factor, ScrollX/ScrollY offset (scrollbars)
  );

  { How the controlling side displays (a part of) the remote desktop. }
  TKISurfaceView = record
    { Region of the remote VIRTUAL desktop shown in the view: usually the
      virtual bounds or the bounds of one monitor. }
    Source: TKIRect;
    ViewWidth, ViewHeight: Integer;  // control client size, view pixels
    Fit: TKISurfaceFit;
    Zoom: Double;                    // ksfZoom: view pixels per remote pixel
    ScrollX, ScrollY: Integer;       // ksfZoom: view pixels scrolled
    { View pixels per unit of the coordinates given to SurfaceToVirtual
      (e.g. 2.0 when the UI toolkit reports points on a Retina display). }
    InputScale: Double;
    class function Make(const ASource: TKIRect; AViewW, AViewH: Integer;
      AFit: TKISurfaceFit = ksfFit): TKISurfaceView; static;
    { Rectangle (view pixels) where Source is drawn. }
    function DestRect(out DX, DY, DW, DH: Double): Boolean;
  end;

  TKorgInputCoordinates = class
  private
    FMonitors: TKIMonitorInfoArray;
    FConfigID: LongWord;
    function GetCount: Integer; inline;
    function GetMonitor(I: Integer): TKIMonitorInfo;
  public
    constructor Create; overload;
    constructor Create(const AMonitors: TKIMonitorInfoArray; AConfigID: LongWord = 0); overload;
    { Replaces the layout. Validates it (raises EKorgInput). }
    procedure SetMonitors(const AMonitors: TKIMonitorInfoArray; AConfigID: LongWord);
    procedure Assign(Src: TKorgInputCoordinates);
    function ToArray: TKIMonitorInfoArray;
    function IndexOf(AID: TKIMonitorID): Integer;
    function Find(AID: TKIMonitorID; out Info: TKIMonitorInfo): Boolean;
    function PrimaryIndex: Integer;
    function VirtualBounds: TKIRect;
    function LogicalVirtualBounds: TKIRect;

    { Monitor containing the point (-1 = none, e.g. gaps between monitors). }
    function MonitorAt(X, Y: Integer): Integer;
    { Monitor nearest to the point (distance to the rectangle). }
    function NearestMonitor(X, Y: Integer): Integer;
    { Moves a point that falls outside every monitor onto the nearest
      monitor edge. Returns False if it was already inside. }
    function ClampToDesktop(var X, Y: Integer): Boolean;

    function VirtualToMonitor(X, Y: Integer; out AID: TKIMonitorID;
      out LX, LY: Integer): Boolean;
    function MonitorToVirtual(AID: TKIMonitorID; LX, LY: Integer;
      out X, Y: Integer): Boolean;
    function NormalizedToVirtual(AID: TKIMonitorID; NX, NY: Integer;
      out X, Y: Integer): Boolean;
    function VirtualToNormalized(AID: TKIMonitorID; X, Y: Integer;
      out NX, NY: Integer): Boolean;
    { Converts the absolute coordinates of an event (any CoordSpace) to
      VIRTUAL. MonitorID is set to the monitor that contains the result
      (0 if none). Returns False if the referenced monitor is unknown. }
    function ResolveToVirtual(const E: TKIMouseEvent; out X, Y: Integer;
      out AID: TKIMonitorID): Boolean;

    { Physical <-> logical (DPI scaling), per monitor. }
    function PhysicalToLogical(X, Y: Integer; out L: TKIPointF): Boolean;
    function LogicalToPhysical(const L: TKIPointF; out X, Y: Integer): Boolean;

    { Surface (viewer control) <-> remote VIRTUAL. SurfaceToVirtual returns
      False when the point is in the letterbox area or outside Source. }
    function SurfaceToVirtual(const View: TKISurfaceView; SX, SY: Double;
      out X, Y: Integer): Boolean;
    function VirtualToSurface(const View: TKISurfaceView; X, Y: Integer;
      out SX, SY: Double): Boolean;

    function ToString: string; override;
    property Count: Integer read GetCount;
    property Monitors[I: Integer]: TKIMonitorInfo read GetMonitor; default;
    { Generation of the layout (same meaning as TKSMonitorLayout.ConfigID). }
    property ConfigID: LongWord read FConfigID;
  end;

procedure KIValidateMonitors(const AMonitors: TKIMonitorInfoArray);
{ Makes IDs unique by incrementing duplicates (same algorithm as
  KSMakeIDsUnique, so both libraries derive identical IDs). }
procedure KIMakeIDsUnique(var AMonitors: TKIMonitorInfoArray);

{ Rotation helpers for devices that report coordinates of the unrotated
  panel (touch digitizers, some tablets). NativeW/NativeH are the panel
  size at 0 degrees; the result is in the rotated (desktop) space. }
procedure KIRotateToDesktop(O: TKIOrientation; NativeW, NativeH: Integer;
  var X, Y: Integer);
procedure KIRotateToNative(O: TKIOrientation; NativeW, NativeH: Integer;
  var X, Y: Integer);
{ Rotates a relative motion vector (dx, dy) the same way. }
procedure KIRotateDelta(O: TKIOrientation; var DX, DY: Integer);

implementation

procedure KIValidateMonitors(const AMonitors: TKIMonitorInfoArray);
var
  I, J: Integer;
begin
  for I := 0 to High(AMonitors) do
  begin
    if AMonitors[I].MonitorID = 0 then
      raise EKorgInput.Create('MonitorID 0 is reserved');
    if (AMonitors[I].Width <= 0) or (AMonitors[I].Height <= 0) then
      raise EKorgInput.CreateFmt('Monitor %u has invalid size %dx%d',
        [QWord(AMonitors[I].MonitorID), AMonitors[I].Width, AMonitors[I].Height]);
    if (AMonitors[I].LogicalWidth < 0) or (AMonitors[I].LogicalHeight < 0) then
      raise EKorgInput.CreateFmt('Monitor %u has invalid logical size',
        [QWord(AMonitors[I].MonitorID)]);
    for J := 0 to I - 1 do
      if AMonitors[J].MonitorID = AMonitors[I].MonitorID then
        raise EKorgInput.CreateFmt('Duplicate MonitorID %u', [QWord(AMonitors[I].MonitorID)]);
  end;
end;

procedure KIMakeIDsUnique(var AMonitors: TKIMonitorInfoArray);
var
  I, J: Integer;
  Clash: Boolean;
begin
  for I := 0 to High(AMonitors) do
  begin
    if AMonitors[I].MonitorID = 0 then
      AMonitors[I].MonitorID := 1;
    repeat
      Clash := False;
      for J := 0 to I - 1 do
        if AMonitors[J].MonitorID = AMonitors[I].MonitorID then
        begin
          Clash := True;
          Inc(AMonitors[I].MonitorID);
          if AMonitors[I].MonitorID = 0 then
            AMonitors[I].MonitorID := 1;
          Break;
        end;
    until not Clash;
  end;
end;

{ TKISurfaceView }

class function TKISurfaceView.Make(const ASource: TKIRect; AViewW, AViewH: Integer;
  AFit: TKISurfaceFit): TKISurfaceView;
begin
  Result := Default(TKISurfaceView);
  Result.Source := ASource;
  Result.ViewWidth := AViewW;
  Result.ViewHeight := AViewH;
  Result.Fit := AFit;
  Result.Zoom := 1.0;
  Result.InputScale := 1.0;
end;

function TKISurfaceView.DestRect(out DX, DY, DW, DH: Double): Boolean;
var
  S: Double;
begin
  DX := 0; DY := 0; DW := 0; DH := 0;
  if Source.IsEmpty or (ViewWidth <= 0) or (ViewHeight <= 0) then
    Exit(False);
  case Fit of
    ksfStretch:
      begin
        DW := ViewWidth;
        DH := ViewHeight;
      end;
    ksfFit:
      begin
        S := Min(ViewWidth / Source.Width, ViewHeight / Source.Height);
        DW := Source.Width * S;
        DH := Source.Height * S;
        DX := (ViewWidth - DW) / 2;
        DY := (ViewHeight - DH) / 2;
      end;
    ksfZoom:
      begin
        S := Zoom;
        if S <= 0 then
          S := 1.0;
        DW := Source.Width * S;
        DH := Source.Height * S;
        DX := -ScrollX;
        DY := -ScrollY;
        { Smaller than the view: centred, scroll ignored. }
        if DW < ViewWidth then
          DX := (ViewWidth - DW) / 2;
        if DH < ViewHeight then
          DY := (ViewHeight - DH) / 2;
      end;
  end;
  Result := True;
end;

{ TKorgInputCoordinates }

constructor TKorgInputCoordinates.Create;
begin
  inherited Create;
end;

constructor TKorgInputCoordinates.Create(const AMonitors: TKIMonitorInfoArray;
  AConfigID: LongWord);
begin
  Create;
  SetMonitors(AMonitors, AConfigID);
end;

procedure TKorgInputCoordinates.SetMonitors(const AMonitors: TKIMonitorInfoArray;
  AConfigID: LongWord);
begin
  KIValidateMonitors(AMonitors);
  FMonitors := Copy(AMonitors);
  FConfigID := AConfigID;
end;

procedure TKorgInputCoordinates.Assign(Src: TKorgInputCoordinates);
begin
  FMonitors := Copy(Src.FMonitors);
  FConfigID := Src.FConfigID;
end;

function TKorgInputCoordinates.ToArray: TKIMonitorInfoArray;
begin
  Result := Copy(FMonitors);
end;

function TKorgInputCoordinates.GetCount: Integer;
begin
  Result := Length(FMonitors);
end;

function TKorgInputCoordinates.GetMonitor(I: Integer): TKIMonitorInfo;
begin
  if (I < 0) or (I > High(FMonitors)) then
    raise EKorgInput.CreateFmt('Monitor index %d out of range', [I]);
  Result := FMonitors[I];
end;

function TKorgInputCoordinates.IndexOf(AID: TKIMonitorID): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FMonitors) do
    if FMonitors[I].MonitorID = AID then
      Exit(I);
  Result := -1;
end;

function TKorgInputCoordinates.Find(AID: TKIMonitorID; out Info: TKIMonitorInfo): Boolean;
var
  I: Integer;
begin
  I := IndexOf(AID);
  Result := I >= 0;
  if Result then
    Info := FMonitors[I]
  else
    Info := Default(TKIMonitorInfo);
end;

function TKorgInputCoordinates.PrimaryIndex: Integer;
var
  I: Integer;
begin
  for I := 0 to High(FMonitors) do
    if FMonitors[I].Primary then
      Exit(I);
  if Length(FMonitors) > 0 then
    Result := 0
  else
    Result := -1;
end;

function TKorgInputCoordinates.VirtualBounds: TKIRect;
var
  I: Integer;
begin
  Result := TKIRect.Make(0, 0, 0, 0);
  for I := 0 to High(FMonitors) do
    Result := Result.Union(FMonitors[I].Bounds);
end;

function TKorgInputCoordinates.LogicalVirtualBounds: TKIRect;
var
  I: Integer;
begin
  Result := TKIRect.Make(0, 0, 0, 0);
  for I := 0 to High(FMonitors) do
    Result := Result.Union(FMonitors[I].LogicalBounds);
end;

function TKorgInputCoordinates.MonitorAt(X, Y: Integer): Integer;
var
  I: Integer;
begin
  { Primary first, so overlapping (cloned) monitors resolve to it. }
  I := PrimaryIndex;
  if (I >= 0) and FMonitors[I].Bounds.Contains(X, Y) then
    Exit(I);
  for I := 0 to High(FMonitors) do
    if FMonitors[I].Bounds.Contains(X, Y) then
      Exit(I);
  Result := -1;
end;

function DistSq(const R: TKIRect; X, Y: Integer): Int64;
var
  DX, DY: Int64;
begin
  DX := 0;
  DY := 0;
  if X < R.X then DX := R.X - X
  else if X >= R.Right then DX := Int64(X) - (R.Right - 1);
  if Y < R.Y then DY := R.Y - Y
  else if Y >= R.Bottom then DY := Int64(Y) - (R.Bottom - 1);
  Result := DX * DX + DY * DY;
end;

function TKorgInputCoordinates.NearestMonitor(X, Y: Integer): Integer;
var
  I: Integer;
  D, Best: Int64;
begin
  Result := MonitorAt(X, Y);
  if Result >= 0 then
    Exit;
  Best := High(Int64);
  for I := 0 to High(FMonitors) do
  begin
    D := DistSq(FMonitors[I].Bounds, X, Y);
    if D < Best then
    begin
      Best := D;
      Result := I;
    end;
  end;
end;

function TKorgInputCoordinates.ClampToDesktop(var X, Y: Integer): Boolean;
var
  I: Integer;
  R: TKIRect;
begin
  Result := False;
  if MonitorAt(X, Y) >= 0 then
    Exit;
  I := NearestMonitor(X, Y);
  if I < 0 then
    Exit;
  R := FMonitors[I].Bounds;
  X := EnsureRange(X, R.X, R.Right - 1);
  Y := EnsureRange(Y, R.Y, R.Bottom - 1);
  Result := True;
end;

function TKorgInputCoordinates.VirtualToMonitor(X, Y: Integer;
  out AID: TKIMonitorID; out LX, LY: Integer): Boolean;
var
  I: Integer;
begin
  I := MonitorAt(X, Y);
  Result := I >= 0;
  if Result then
  begin
    AID := FMonitors[I].MonitorID;
    LX := X - FMonitors[I].PositionX;
    LY := Y - FMonitors[I].PositionY;
  end
  else
  begin
    AID := 0;
    LX := 0;
    LY := 0;
  end;
end;

function TKorgInputCoordinates.MonitorToVirtual(AID: TKIMonitorID; LX, LY: Integer;
  out X, Y: Integer): Boolean;
var
  I: Integer;
begin
  I := IndexOf(AID);
  Result := I >= 0;
  if Result then
  begin
    X := FMonitors[I].PositionX + LX;
    Y := FMonitors[I].PositionY + LY;
  end
  else
  begin
    X := 0;
    Y := 0;
  end;
end;

function TKorgInputCoordinates.NormalizedToVirtual(AID: TKIMonitorID; NX, NY: Integer;
  out X, Y: Integer): Boolean;
var
  R: TKIRect;
  I: Integer;
begin
  X := 0;
  Y := 0;
  if AID = 0 then
    R := VirtualBounds
  else
  begin
    I := IndexOf(AID);
    if I < 0 then
      Exit(False);
    R := FMonitors[I].Bounds;
  end;
  if R.IsEmpty then
    Exit(False);
  NX := EnsureRange(NX, 0, KI_NORMALIZED_MAX);
  NY := EnsureRange(NY, 0, KI_NORMALIZED_MAX);
  { Maps 0..65535 onto the pixel centres 0..W-1. }
  X := R.X + Round(Int64(NX) * (R.Width - 1) / KI_NORMALIZED_MAX);
  Y := R.Y + Round(Int64(NY) * (R.Height - 1) / KI_NORMALIZED_MAX);
  Result := True;
end;

function TKorgInputCoordinates.VirtualToNormalized(AID: TKIMonitorID; X, Y: Integer;
  out NX, NY: Integer): Boolean;
var
  R: TKIRect;
  I: Integer;
begin
  NX := 0;
  NY := 0;
  if AID = 0 then
    R := VirtualBounds
  else
  begin
    I := IndexOf(AID);
    if I < 0 then
      Exit(False);
    R := FMonitors[I].Bounds;
  end;
  if R.IsEmpty then
    Exit(False);
  if R.Width > 1 then
    NX := EnsureRange(Round(Int64(X - R.X) * KI_NORMALIZED_MAX / (R.Width - 1)), 0, KI_NORMALIZED_MAX);
  if R.Height > 1 then
    NY := EnsureRange(Round(Int64(Y - R.Y) * KI_NORMALIZED_MAX / (R.Height - 1)), 0, KI_NORMALIZED_MAX);
  Result := True;
end;

function TKorgInputCoordinates.ResolveToVirtual(const E: TKIMouseEvent;
  out X, Y: Integer; out AID: TKIMonitorID): Boolean;
var
  I: Integer;
begin
  case E.CoordSpace of
    kcsMonitor:
      Result := MonitorToVirtual(E.MonitorID, E.X, E.Y, X, Y);
    kcsNormalized:
      Result := NormalizedToVirtual(E.MonitorID, E.X, E.Y, X, Y);
  else
    X := E.X;
    Y := E.Y;
    Result := True;
  end;
  AID := 0;
  if Result then
  begin
    I := MonitorAt(X, Y);
    if I >= 0 then
      AID := FMonitors[I].MonitorID;
  end;
end;

function TKorgInputCoordinates.PhysicalToLogical(X, Y: Integer; out L: TKIPointF): Boolean;
var
  I: Integer;
  M: TKIMonitorInfo;
  LB: TKIRect;
begin
  I := NearestMonitor(X, Y);
  Result := I >= 0;
  if not Result then
  begin
    L := TKIPointF.Make(X, Y);
    Exit;
  end;
  M := FMonitors[I];
  LB := M.LogicalBounds;
  L.X := LB.X + (X - M.PositionX) * (LB.Width / M.Width);
  L.Y := LB.Y + (Y - M.PositionY) * (LB.Height / M.Height);
end;

function TKorgInputCoordinates.LogicalToPhysical(const L: TKIPointF; out X, Y: Integer): Boolean;
var
  I, Best: Integer;
  LB: TKIRect;
  D, BestD: Double;
  CX, CY: Double;
begin
  Best := -1;
  BestD := MaxDouble;
  for I := 0 to High(FMonitors) do
  begin
    LB := FMonitors[I].LogicalBounds;
    CX := EnsureRange(L.X, LB.X, LB.Right);
    CY := EnsureRange(L.Y, LB.Y, LB.Bottom);
    D := Sqr(CX - L.X) + Sqr(CY - L.Y);
    if (D < BestD) or ((D = BestD) and FMonitors[I].Primary) then
    begin
      BestD := D;
      Best := I;
    end;
  end;
  Result := Best >= 0;
  if not Result then
  begin
    X := Round(L.X);
    Y := Round(L.Y);
    Exit;
  end;
  LB := FMonitors[Best].LogicalBounds;
  X := FMonitors[Best].PositionX + Floor((L.X - LB.X) * FMonitors[Best].Width / LB.Width);
  Y := FMonitors[Best].PositionY + Floor((L.Y - LB.Y) * FMonitors[Best].Height / LB.Height);
end;

function TKorgInputCoordinates.SurfaceToVirtual(const View: TKISurfaceView;
  SX, SY: Double; out X, Y: Integer): Boolean;
var
  DX, DY, DW, DH, S: Double;
begin
  X := 0;
  Y := 0;
  if not View.DestRect(DX, DY, DW, DH) then
    Exit(False);
  S := View.InputScale;
  if S <= 0 then
    S := 1.0;
  SX := SX * S;
  SY := SY * S;
  if (SX < DX) or (SY < DY) or (SX >= DX + DW) or (SY >= DY + DH) then
    Exit(False);
  X := View.Source.X + Floor((SX - DX) * View.Source.Width / DW);
  Y := View.Source.Y + Floor((SY - DY) * View.Source.Height / DH);
  X := EnsureRange(X, View.Source.X, View.Source.Right - 1);
  Y := EnsureRange(Y, View.Source.Y, View.Source.Bottom - 1);
  Result := True;
end;

function TKorgInputCoordinates.VirtualToSurface(const View: TKISurfaceView;
  X, Y: Integer; out SX, SY: Double): Boolean;
var
  DX, DY, DW, DH, S: Double;
begin
  SX := 0;
  SY := 0;
  if not View.DestRect(DX, DY, DW, DH) then
    Exit(False);
  S := View.InputScale;
  if S <= 0 then
    S := 1.0;
  { Centre of the remote pixel. }
  SX := (DX + (X - View.Source.X + 0.5) * DW / View.Source.Width) / S;
  SY := (DY + (Y - View.Source.Y + 0.5) * DH / View.Source.Height) / S;
  Result := View.Source.Contains(X, Y);
end;

function TKorgInputCoordinates.ToString: string;
var
  I: Integer;
begin
  Result := Format('Layout config=%u monitors=%d virtual=%s',
    [QWord(FConfigID), Count, VirtualBounds.ToString]);
  for I := 0 to High(FMonitors) do
    Result := Result + LineEnding + '  ' + FMonitors[I].ToString;
end;

{ rotation }

procedure KIRotateToDesktop(O: TKIOrientation; NativeW, NativeH: Integer;
  var X, Y: Integer);
var
  T: Integer;
begin
  case O of
    kioPortrait:            // 90 deg clockwise: desktop is NativeH x NativeW
      begin
        T := X;
        X := NativeH - 1 - Y;
        Y := T;
      end;
    kioLandscapeFlipped:
      begin
        X := NativeW - 1 - X;
        Y := NativeH - 1 - Y;
      end;
    kioPortraitFlipped:
      begin
        T := X;
        X := Y;
        Y := NativeW - 1 - T;
      end;
  end;
end;

procedure KIRotateToNative(O: TKIOrientation; NativeW, NativeH: Integer;
  var X, Y: Integer);
var
  T: Integer;
begin
  case O of
    kioPortrait:
      begin
        T := Y;
        Y := NativeH - 1 - X;
        X := T;
      end;
    kioLandscapeFlipped:
      begin
        X := NativeW - 1 - X;
        Y := NativeH - 1 - Y;
      end;
    kioPortraitFlipped:
      begin
        T := Y;
        Y := X;
        X := NativeW - 1 - T;
      end;
  end;
end;

procedure KIRotateDelta(O: TKIOrientation; var DX, DY: Integer);
var
  T: Integer;
begin
  case O of
    kioPortrait:
      begin
        T := DX;
        DX := -DY;
        DY := T;
      end;
    kioLandscapeFlipped:
      begin
        DX := -DX;
        DY := -DY;
      end;
    kioPortraitFlipped:
      begin
        T := DX;
        DX := DY;
        DY := -T;
      end;
  end;
end;

end.
