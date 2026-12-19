{ KorgScreenLibrary - screen capture backends.

  TKSCaptureBackend is the common interface implemented by every
  platform backend. Backends are registered in a registry with a
  priority; KSCreateBestBackend picks the highest-priority backend whose
  IsSupported returns True at runtime (e.g. X11 only when a display can be
  opened). Platform units register themselves in their initialization
  section; KorgScreenPlatform pulls in the right units for the target OS.

  Backends provided by this unit (all platforms):
   * TKSImageCaptureBackend: monitors and images supplied by the
     application (images loaded from files, synthetic test content).
     This is what makes the engine testable without native capture.
   * TKSPushCaptureBackend: frames pushed by external native code
     (Android MediaProjection via JNI, macOS ScreenCaptureKit via a
     Swift/Objective-C bridge, Wayland PipeWire, ...). Thread-safe. }
unit KorgScreenCapture;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, Classes, SyncObjs, KorgScreenTypes, KorgScreenBuffer, KorgScreenMonitor;

type
  TKSCaptureResult = (
    kcrOK,            // Dst holds a new image
    kcrNoChange,      // no frame available in time; Dst untouched, capture skipped
    kcrLayoutChanged, // monitor configuration changed: call GetMonitors
    kcrAccessLost,    // temporary loss (desktop switch, permission revoked)
    kcrError
  );

  TKSCaptureBackend = class
  protected
    FLastError: string;
  public
    constructor Create; virtual;
    class function BackendName: string; virtual; abstract;
    { Runtime check that the backend can work on this system. }
    class function IsSupported: Boolean; virtual;
    procedure Open; virtual;
    procedure Close; virtual;
    function GetMonitors: TKSMonitorInfoArray; virtual; abstract;
    { Captures monitor AID into Dst (resized to the monitor size, BGRA32,
      alpha = 255). On kcrOK Dst always holds the COMPLETE current image.
      Hints: rectangles (monitor coordinates) that may have changed since
      the previous successful capture of this monitor; HintsValid=True
      with no hints means "nothing changed"; HintsValid=False means
      "unknown, scan everything". }
    function CaptureMonitor(AID: TKSMonitorID; Dst: TKSImage;
      out Hints: TKSRectArray; out HintsValid: Boolean): TKSCaptureResult; virtual; abstract;
    { Captures a rectangle in virtual-desktop coordinates (may span
      several monitors; areas outside every monitor are black). The
      default implementation captures the monitors involved and crops. }
    function CaptureRegion(const R: TKSRect; Dst: TKSImage): TKSCaptureResult; virtual;
    { Cheap check for configuration changes; default compares
      GetMonitors with the previous call. }
    function LayoutChanged(const Current: TKSMonitorInfoArray): Boolean; virtual;
    property LastError: string read FLastError;
  end;
  TKSCaptureBackendClass = class of TKSCaptureBackend;

  { Application-supplied content. }
  TKSImageCaptureBackend = class(TKSCaptureBackend)
  private
    FLock: TCriticalSection;
    FMonitors: TKSMonitorInfoArray;
    FImages: array of TKSImage;
    FHints: array of TKSRectArray;
    FHintsValid: array of Boolean;
    FChanged: array of Boolean;
    function IndexOf(AID: TKSMonitorID): Integer;
  public
    constructor Create; override;
    destructor Destroy; override;
    class function BackendName: string; override;
    procedure SetMonitors(const AMonitors: TKSMonitorInfoArray);
    { Copies Img as the content of monitor AID (must match its size). }
    procedure SetMonitorImage(AID: TKSMonitorID; Img: TKSImage);
    { Direct access for in-place modification; call MarkChanged after. }
    function MonitorImage(AID: TKSMonitorID): TKSImage;
    procedure MarkChanged(AID: TKSMonitorID; const R: TKSRect);
    procedure MarkAllChanged(AID: TKSMonitorID);
    function GetMonitors: TKSMonitorInfoArray; override;
    function CaptureMonitor(AID: TKSMonitorID; Dst: TKSImage;
      out Hints: TKSRectArray; out HintsValid: Boolean): TKSCaptureResult; override;
  end;

  { Frames pushed by native code from any thread. }
  TKSPushCaptureBackend = class(TKSCaptureBackend)
  private
    FLock: TCriticalSection;
    FMonitors: TKSMonitorInfoArray;
    FImages: array of TKSImage;
    FFresh: array of Boolean;
    FLayoutDirty: Boolean;
    FFrameEvent: TEvent;
    function IndexOf(AID: TKSMonitorID): Integer;
  public
    constructor Create; override;
    destructor Destroy; override;
    class function BackendName: string; override;
    procedure SetMonitors(const AMonitors: TKSMonitorInfoArray);
    { Copies a frame (any TKSPixelFormat, rows Stride bytes apart).
      Width/Height must match the monitor, otherwise the monitor is
      resized and a layout change is signalled. }
    procedure PushFrame(AID: TKSMonitorID; Data: PByte; AWidth, AHeight: Integer;
      AStride: PtrInt; AFormat: TKSPixelFormat);
    { Waits up to TimeoutMs for a pushed frame. }
    function WaitForFrame(TimeoutMs: Cardinal): Boolean;
    function GetMonitors: TKSMonitorInfoArray; override;
    function LayoutChanged(const Current: TKSMonitorInfoArray): Boolean; override;
    function CaptureMonitor(AID: TKSMonitorID; Dst: TKSImage;
      out Hints: TKSRectArray; out HintsValid: Boolean): TKSCaptureResult; override;
  end;

procedure KSRegisterBackend(AClass: TKSCaptureBackendClass; APriority: Integer);
{ Names of the registered backends, highest priority first. }
function KSBackendNames: TStringArray;
function KSFindBackend(const AName: string): TKSCaptureBackendClass;
{ Highest-priority supported backend, excluding the Image/Push backends
  (which need application input). nil if none. }
function KSCreateBestBackend: TKSCaptureBackend;
function KSCreateBackend(const AName: string): TKSCaptureBackend;

{ Forces alpha = 255 on Count pixels (backends with undefined alpha). }
procedure KSSetOpaque(P: PByte; Count: PtrInt);
{ Copies Count BGRX pixels setting alpha = 255 in the same pass. }
procedure KSCopyOpaque(Src, Dst: PByte; Count: PtrInt);

implementation

type
  TBackendEntry = record
    Cls: TKSCaptureBackendClass;
    Priority: Integer;
  end;

var
  Backends: array of TBackendEntry;

procedure KSRegisterBackend(AClass: TKSCaptureBackendClass; APriority: Integer);
var
  I, N: Integer;
begin
  for I := 0 to High(Backends) do
    if SameText(Backends[I].Cls.BackendName, AClass.BackendName) then
    begin
      Backends[I].Cls := AClass;
      Backends[I].Priority := APriority;
      Exit;
    end;
  N := Length(Backends);
  SetLength(Backends, N + 1);
  { insertion sorted by priority, descending }
  I := N;
  while (I > 0) and (Backends[I - 1].Priority < APriority) do
  begin
    Backends[I] := Backends[I - 1];
    Dec(I);
  end;
  Backends[I].Cls := AClass;
  Backends[I].Priority := APriority;
end;

function KSBackendNames: TStringArray;
var
  I: Integer;
begin
  SetLength(Result, Length(Backends));
  for I := 0 to High(Backends) do
    Result[I] := Backends[I].Cls.BackendName;
end;

function KSFindBackend(const AName: string): TKSCaptureBackendClass;
var
  I: Integer;
begin
  for I := 0 to High(Backends) do
    if SameText(Backends[I].Cls.BackendName, AName) then
      Exit(Backends[I].Cls);
  Result := nil;
end;

function KSCreateBestBackend: TKSCaptureBackend;
var
  I: Integer;
begin
  for I := 0 to High(Backends) do
    if (Backends[I].Priority > 0) and Backends[I].Cls.IsSupported then
      Exit(Backends[I].Cls.Create);
  Result := nil;
end;

function KSCreateBackend(const AName: string): TKSCaptureBackend;
var
  C: TKSCaptureBackendClass;
begin
  C := KSFindBackend(AName);
  if C = nil then
    raise EKSBackendUnavailable.CreateFmt('Unknown capture backend "%s"', [AName]);
  if not C.IsSupported then
    raise EKSBackendUnavailable.CreateFmt('Capture backend "%s" not supported here', [AName]);
  Result := C.Create;
end;

procedure KSSetOpaque(P: PByte; Count: PtrInt);
var
  I: PtrInt;
begin
  Inc(P, 3);
  for I := 0 to Count - 1 do
  begin
    P^ := 255;
    Inc(P, 4);
  end;
end;

procedure KSCopyOpaque(Src, Dst: PByte; Count: PtrInt);
const
  {$IFDEF ENDIAN_LITTLE}
  A2: QWord = QWord($FF000000FF000000);
  A1: LongWord = $FF000000;
  {$ELSE}
  A2: QWord = QWord($000000FF000000FF);
  A1: LongWord = $000000FF;
  {$ENDIF}
begin
  while Count >= 4 do
  begin
    PQWord(Dst)[0] := unaligned(PQWord(Src)[0]) or A2;
    PQWord(Dst)[1] := unaligned(PQWord(Src)[1]) or A2;
    Inc(Src, 16);
    Inc(Dst, 16);
    Dec(Count, 4);
  end;
  while Count > 0 do
  begin
    PLongWord(Dst)^ := unaligned(PLongWord(Src)^) or A1;
    Inc(Src, 4);
    Inc(Dst, 4);
    Dec(Count);
  end;
end;

{ TKSCaptureBackend }

constructor TKSCaptureBackend.Create;
begin
  inherited Create;
end;

class function TKSCaptureBackend.IsSupported: Boolean;
begin
  Result := True;
end;

procedure TKSCaptureBackend.Open;
begin
end;

procedure TKSCaptureBackend.Close;
begin
end;

function TKSCaptureBackend.CaptureRegion(const R: TKSRect; Dst: TKSImage): TKSCaptureResult;
var
  Mons: TKSMonitorInfoArray;
  I: Integer;
  Tmp: TKSImage;
  Hints: TKSRectArray;
  HV: Boolean;
  Part: TKSRect;
  Res: TKSCaptureResult;
begin
  Dst.SetSizeAndClear(R.Width, R.Height, KS_COLOR_BLACK);
  Mons := GetMonitors;
  Result := kcrOK;
  Tmp := TKSImage.Create;
  try
    for I := 0 to High(Mons) do
    begin
      Part := Mons[I].Bounds.Intersect(R);
      if Part.IsEmpty then
        Continue;
      Res := CaptureMonitor(Mons[I].MonitorID, Tmp, Hints, HV);
      if Res <> kcrOK then
        Exit(Res);
      Dst.CopyRectFrom(Tmp, Part.Offset(-Mons[I].PositionX, -Mons[I].PositionY),
        Part.X - R.X, Part.Y - R.Y);
    end;
  finally
    Tmp.Free;
  end;
end;

function TKSCaptureBackend.LayoutChanged(const Current: TKSMonitorInfoArray): Boolean;
var
  NewList: TKSMonitorInfoArray;
begin
  NewList := GetMonitors;
  Result := (Length(NewList) <> Length(Current)) or
    (KSCompareLayouts(Current, NewList) <> []);
end;

{ TKSImageCaptureBackend }

constructor TKSImageCaptureBackend.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TKSImageCaptureBackend.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FImages) do
    FImages[I].Free;
  FLock.Free;
  inherited Destroy;
end;

class function TKSImageCaptureBackend.BackendName: string;
begin
  Result := 'image';
end;

function TKSImageCaptureBackend.IndexOf(AID: TKSMonitorID): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FMonitors) do
    if FMonitors[I].MonitorID = AID then
      Exit(I);
  Result := -1;
end;

procedure TKSImageCaptureBackend.SetMonitors(const AMonitors: TKSMonitorInfoArray);
var
  I: Integer;
begin
  KSValidateMonitors(AMonitors);
  FLock.Acquire;
  try
    for I := 0 to High(FImages) do
      FImages[I].Free;
    FMonitors := Copy(AMonitors);
    SetLength(FImages, Length(FMonitors));
    SetLength(FHints, Length(FMonitors));
    SetLength(FHintsValid, Length(FMonitors));
    SetLength(FChanged, Length(FMonitors));
    for I := 0 to High(FMonitors) do
    begin
      FImages[I] := TKSImage.Create(FMonitors[I].Width, FMonitors[I].Height);
      FHints[I] := nil;
      FHintsValid[I] := False;
      FChanged[I] := True;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TKSImageCaptureBackend.SetMonitorImage(AID: TKSMonitorID; Img: TKSImage);
var
  I: Integer;
begin
  FLock.Acquire;
  try
    I := IndexOf(AID);
    if I < 0 then
      raise EKorgScreen.CreateFmt('Unknown monitor %u', [QWord(AID)]);
    if (Img.Width <> FMonitors[I].Width) or (Img.Height <> FMonitors[I].Height) then
      raise EKorgScreen.CreateFmt('Image %dx%d does not match monitor %u (%dx%d)',
        [Img.Width, Img.Height, QWord(AID), FMonitors[I].Width, FMonitors[I].Height]);
    FImages[I].Assign(Img);
    FHintsValid[I] := False;
    FChanged[I] := True;
  finally
    FLock.Release;
  end;
end;

function TKSImageCaptureBackend.MonitorImage(AID: TKSMonitorID): TKSImage;
var
  I: Integer;
begin
  I := IndexOf(AID);
  if I < 0 then
    Result := nil
  else
    Result := FImages[I];
end;

procedure TKSImageCaptureBackend.MarkChanged(AID: TKSMonitorID; const R: TKSRect);
var
  I, N: Integer;
begin
  FLock.Acquire;
  try
    I := IndexOf(AID);
    if I < 0 then
      Exit;
    if FChanged[I] and not FHintsValid[I] then
      Exit;  // already "everything"
    if not FChanged[I] then
    begin
      FHints[I] := nil;
      FHintsValid[I] := True;
    end;
    N := Length(FHints[I]);
    SetLength(FHints[I], N + 1);
    FHints[I][N] := R;
    FChanged[I] := True;
  finally
    FLock.Release;
  end;
end;

procedure TKSImageCaptureBackend.MarkAllChanged(AID: TKSMonitorID);
var
  I: Integer;
begin
  FLock.Acquire;
  try
    I := IndexOf(AID);
    if I >= 0 then
    begin
      FChanged[I] := True;
      FHintsValid[I] := False;
    end;
  finally
    FLock.Release;
  end;
end;

function TKSImageCaptureBackend.GetMonitors: TKSMonitorInfoArray;
begin
  FLock.Acquire;
  try
    Result := Copy(FMonitors);
  finally
    FLock.Release;
  end;
end;

function TKSImageCaptureBackend.CaptureMonitor(AID: TKSMonitorID; Dst: TKSImage;
  out Hints: TKSRectArray; out HintsValid: Boolean): TKSCaptureResult;
var
  I: Integer;
begin
  Hints := nil;
  HintsValid := False;
  FLock.Acquire;
  try
    I := IndexOf(AID);
    if I < 0 then
      Exit(kcrLayoutChanged);
    if not FChanged[I] then
    begin
      HintsValid := True;   // nothing changed: empty hint list
      Dst.Assign(FImages[I]);
      Exit(kcrOK);
    end;
    Dst.Assign(FImages[I]);
    Hints := FHints[I];
    HintsValid := FHintsValid[I];
    FHints[I] := nil;
    FHintsValid[I] := False;
    FChanged[I] := False;
    Result := kcrOK;
  finally
    FLock.Release;
  end;
end;

{ TKSPushCaptureBackend }

constructor TKSPushCaptureBackend.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FFrameEvent := TEvent.Create(nil, False, False, '');
end;

destructor TKSPushCaptureBackend.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FImages) do
    FImages[I].Free;
  FFrameEvent.Free;
  FLock.Free;
  inherited Destroy;
end;

class function TKSPushCaptureBackend.BackendName: string;
begin
  Result := 'push';
end;

function TKSPushCaptureBackend.IndexOf(AID: TKSMonitorID): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FMonitors) do
    if FMonitors[I].MonitorID = AID then
      Exit(I);
  Result := -1;
end;

procedure TKSPushCaptureBackend.SetMonitors(const AMonitors: TKSMonitorInfoArray);
var
  I: Integer;
begin
  KSValidateMonitors(AMonitors);
  FLock.Acquire;
  try
    for I := 0 to High(FImages) do
      FImages[I].Free;
    FMonitors := Copy(AMonitors);
    SetLength(FImages, Length(FMonitors));
    SetLength(FFresh, Length(FMonitors));
    for I := 0 to High(FMonitors) do
    begin
      FImages[I] := TKSImage.Create(FMonitors[I].Width, FMonitors[I].Height);
      FFresh[I] := False;
    end;
    FLayoutDirty := True;
  finally
    FLock.Release;
  end;
end;

procedure TKSPushCaptureBackend.PushFrame(AID: TKSMonitorID; Data: PByte;
  AWidth, AHeight: Integer; AStride: PtrInt; AFormat: TKSPixelFormat);
var
  I, Y: Integer;
  Bpp: Integer;
begin
  Bpp := KSBytesPerPixel(AFormat);
  if (Data = nil) or (AWidth <= 0) or (AHeight <= 0) or (Bpp = 0) or
    (AStride < PtrInt(AWidth) * Bpp) then
    raise EKorgScreen.Create('PushFrame: invalid frame');
  FLock.Acquire;
  try
    I := IndexOf(AID);
    if I < 0 then
      raise EKorgScreen.CreateFmt('PushFrame: unknown monitor %u', [QWord(AID)]);
    if (FMonitors[I].Width <> AWidth) or (FMonitors[I].Height <> AHeight) then
    begin
      FMonitors[I].Width := AWidth;
      FMonitors[I].Height := AHeight;
      FLayoutDirty := True;
    end;
    FImages[I].SetSize(AWidth, AHeight);
    for Y := 0 to AHeight - 1 do
      KSConvertToBGRA(Data + PtrInt(Y) * AStride, FImages[I].ScanLine(Y), AWidth, AFormat);
    if AFormat in [kpfBGRA32, kpfRGBA32] then
      for Y := 0 to AHeight - 1 do
        KSSetOpaque(FImages[I].ScanLine(Y), AWidth);
    FFresh[I] := True;
  finally
    FLock.Release;
  end;
  FFrameEvent.SetEvent;
end;

function TKSPushCaptureBackend.WaitForFrame(TimeoutMs: Cardinal): Boolean;
begin
  Result := FFrameEvent.WaitFor(TimeoutMs) = wrSignaled;
end;

function TKSPushCaptureBackend.GetMonitors: TKSMonitorInfoArray;
begin
  FLock.Acquire;
  try
    Result := Copy(FMonitors);
    FLayoutDirty := False;
  finally
    FLock.Release;
  end;
end;

function TKSPushCaptureBackend.LayoutChanged(const Current: TKSMonitorInfoArray): Boolean;
begin
  FLock.Acquire;
  try
    Result := FLayoutDirty or (Length(Current) <> Length(FMonitors)) or
      (KSCompareLayouts(Current, FMonitors) <> []);
  finally
    FLock.Release;
  end;
end;

function TKSPushCaptureBackend.CaptureMonitor(AID: TKSMonitorID; Dst: TKSImage;
  out Hints: TKSRectArray; out HintsValid: Boolean): TKSCaptureResult;
var
  I: Integer;
begin
  Hints := nil;
  HintsValid := False;
  FLock.Acquire;
  try
    I := IndexOf(AID);
    if I < 0 then
      Exit(kcrLayoutChanged);
    Dst.Assign(FImages[I]);
    { Not fresh: same content as last time -> valid, empty hint list. }
    HintsValid := not FFresh[I];
    FFresh[I] := False;
    Result := kcrOK;
  finally
    FLock.Release;
  end;
end;

initialization
  { Priority 0: never chosen automatically. }
  KSRegisterBackend(TKSImageCaptureBackend, 0);
  KSRegisterBackend(TKSPushCaptureBackend, 0);

end.
