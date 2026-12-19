{ KorgInputLibrary - macOS backends (Quartz Event Services).

  STATUS: implemented against the documented C APIs, type-checked by
  compiling on Linux with -dKI_CHECK_MACOS; NEVER compiled for Darwin nor
  executed (no macOS toolchain in the development environment).
  Validate on macOS before use (docs/PLATFORMS.md).

  Frameworks are loaded at runtime (dlopen) so no link-time framework
  dependency is needed.

  Injection ('quartz'):
  * CGEventCreateMouseEvent / CGEventPost(kCGHIDEventTap); moves while a
    button is held are sent as *Dragged events; click count
    (kCGMouseEventClickState) computed for double / triple clicks;
  * CGEventCreateScrollWheelEvent2 in pixel units (120 = 1 line);
  * physical keys by macOS virtual keycode (kVK_*); modifier keys as
    kCGEventFlagsChanged with the accumulated modifier flags;
  * logical keys: reverse map of the current layout built with
    UCKeyTranslate (TISCopyCurrentKeyboardLayoutInputSource);
  * text: CGEventKeyboardSetUnicodeString, UTF-16 chunks of <= 20 units
    split on grapheme boundaries.
  Coordinates: Quartz uses global POINTS (top-left of the main display,
  y down). The physical virtual desktop exposed by this backend places
  each monitor at Position = LogicalOrigin * MaxScale (no overlap with
  mixed scale factors); the logical rectangles are carried in the
  monitor info, so TKorgInputCoordinates converts exactly.

  Capture ('quartz'): CGEventTapCreate (listen-only, session tap) on a
  thread running its own CFRunLoop.

  Permissions: injection requires Accessibility (AXIsProcessTrusted),
  capture requires Input Monitoring; without them Open/Start raise
  EKIBackendUnavailable. }
unit KorgInputMacOS;

{$I ../../KorgInput.inc}
{$PACKRECORDS C}

interface

{$IF DEFINED(DARWIN) OR DEFINED(KI_CHECK_MACOS)}
uses
  SysUtils, Classes, SyncObjs, ctypes, dynlibs, KorgInputTypes, KorgInputEvents,
  KorgInputManager, KorgInputUnicode, KorgInputCoordinates;

type
  TKIMacInjectBackend = class(TKIInjectBackend)
  private
    FSource: Pointer;
    FCoords: TKorgInputCoordinates;
    FButtons: TKIMouseButtons;
    FFlags: QWord;
    FLastClickTime: QWord;
    FLastClickX, FLastClickY: Double;
    FLastClickButton: TKIMouseButton;
    FClickCount: Integer;
    FCharToVK: array of record CP: LongWord; VK: Word; end;
    procedure RefreshLayout;
    procedure BuildCharMap;
    function ToPoint(X, Y: Integer; out PX, PY: Double): Boolean;
    function CurrentPos(out PX, PY: Double): Boolean;
    function PostMouse(EvType: LongWord; PX, PY: Double; Btn: LongWord; ClickState: Integer): Boolean;
  public
    constructor Create; override;
    destructor Destroy; override;
    class function BackendName: string; override;
    class function IsSupported: Boolean; override;
    function Platform: TKIPlatform; override;
    function Capabilities: TKIBackendCaps; override;
    procedure Open; override;
    procedure Close; override;
    function GetMonitors(out M: TKIMonitorInfoArray): Boolean; override;
    function GetCursorPos(out X, Y: Integer): Boolean; override;
    function GetLockState(out Locks: TKIModifiers): Boolean; override;
    function MoveTo(X, Y: Integer): Boolean; override;
    function MoveBy(DX, DY: Integer): Boolean; override;
    function Button(B: TKIMouseButton; Down: Boolean): Boolean; override;
    function Wheel(Delta: Integer; Horizontal: Boolean): Boolean; override;
    function Key(KeyCode: LongWord; Down: Boolean): Boolean; override;
    function LogicalKey(Logical: LongWord; Down: Boolean; out UsedKey: LongWord): Boolean; override;
    function Text(const CPs: TKICodePoints): Boolean; override;
  end;

  TKIMacCaptureBackend = class(TKICaptureBackend)
  private
    FThread: TThread;
  public
    class function BackendName: string; override;
    class function IsSupported: Boolean; override;
    function Platform: TKIPlatform; override;
    procedure Start(ACallback: TKIEventCallback); override;
    procedure Stop; override;
    function GetMonitors(out M: TKIMonitorInfoArray): Boolean; override;
  end;

function KIMacEnumMonitors: TKIMonitorInfoArray;
{$ENDIF}

implementation

{$IF DEFINED(DARWIN) OR DEFINED(KI_CHECK_MACOS)}
uses
  KorgInputKeyboard;

type
  CGFloat = Double;
  TCGPoint = record
    x, y: CGFloat;
  end;
  TCGSize = record
    width, height: CGFloat;
  end;
  TCGRect = record
    origin: TCGPoint;
    size: TCGSize;
  end;
  CGEventRef = Pointer;
  CGDirectDisplayID = UInt32;
  PCGDirectDisplayID = ^CGDirectDisplayID;
  TCGEventTapCallBack = function(proxy: Pointer; etype: UInt32; event: CGEventRef;
    userInfo: Pointer): CGEventRef; cdecl;

const
  AppServicesPath = '/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices';
  CoreFoundationPath = '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation';
  CarbonPath = '/System/Library/Frameworks/Carbon.framework/Carbon';

  kCGEventSourceStateHIDSystemState = 1;
  kCGHIDEventTap = 0;
  kCGSessionEventTap = 1;
  kCGHeadInsertEventTap = 0;
  kCGEventTapOptionListenOnly = 1;

  kCGEventLeftMouseDown = 1;
  kCGEventLeftMouseUp = 2;
  kCGEventRightMouseDown = 3;
  kCGEventRightMouseUp = 4;
  kCGEventMouseMoved = 5;
  kCGEventLeftMouseDragged = 6;
  kCGEventRightMouseDragged = 7;
  kCGEventKeyDown = 10;
  kCGEventKeyUp = 11;
  kCGEventFlagsChanged = 12;
  kCGEventScrollWheel = 22;
  kCGEventOtherMouseDown = 25;
  kCGEventOtherMouseUp = 26;
  kCGEventOtherMouseDragged = 27;
  kCGEventTapDisabledByTimeout = $FFFFFFFE;
  kCGEventTapDisabledByUserInput = $FFFFFFFF;

  kCGMouseEventClickState = 1;
  kCGMouseEventButtonNumber = 3;
  kCGKeyboardEventAutorepeat = 8;
  kCGKeyboardEventKeycode = 9;
  kCGScrollWheelEventDeltaAxis1 = 11;
  kCGScrollWheelEventDeltaAxis2 = 12;
  kCGScrollWheelEventPointDeltaAxis1 = 96;
  kCGScrollWheelEventPointDeltaAxis2 = 97;
  kCGEventSourceUserData = 42;
  kCGScrollEventUnitPixel = 0;

  kCGEventFlagMaskAlphaShift = $00010000;
  kCGEventFlagMaskShift = $00020000;
  kCGEventFlagMaskControl = $00040000;
  kCGEventFlagMaskAlternate = $00080000;
  kCGEventFlagMaskCommand = $00100000;
  kCGEventFlagMaskSecondaryFn = $00800000;
  NX_DEVICELCTLKEYMASK = $00000001;
  NX_DEVICELSHIFTKEYMASK = $00000002;
  NX_DEVICERSHIFTKEYMASK = $00000004;
  NX_DEVICELCMDKEYMASK = $00000008;
  NX_DEVICERCMDKEYMASK = $00000010;
  NX_DEVICELALTKEYMASK = $00000020;
  NX_DEVICERALTKEYMASK = $00000040;
  NX_DEVICERCTLKEYMASK = $00002000;

  kUCKeyActionDisplay = 3;
  kUCKeyTranslateNoDeadKeysMask = 1;

  KI_MAC_INJECT_MARK = $4B494E50;
  DoubleClickMs = 500;
  DoubleClickDist = 4.0;

var
  Loaded: Boolean = False;
  LoadOk: Boolean = False;
  CaptureOk: Boolean = False;
  LayoutOk: Boolean = False;

  CGEventSourceCreate: function(state: Int32): Pointer; cdecl;
  CGEventCreate: function(source: Pointer): CGEventRef; cdecl;
  CGEventCreateMouseEvent: function(source: Pointer; mouseType: UInt32; pos: TCGPoint;
    button: UInt32): CGEventRef; cdecl;
  CGEventCreateKeyboardEvent: function(source: Pointer; vk: UInt16; down: Boolean): CGEventRef; cdecl;
  CGEventCreateScrollWheelEvent2: function(source: Pointer; units: UInt32; wheelCount: UInt32;
    wheel1, wheel2, wheel3: Int32): CGEventRef; cdecl;
  CGEventKeyboardSetUnicodeString: procedure(event: CGEventRef; len: culong; str: PWideChar); cdecl;
  CGEventKeyboardGetUnicodeString: procedure(event: CGEventRef; maxLen: culong;
    actualLen: pculong; str: PWideChar); cdecl;
  CGEventSetIntegerValueField: procedure(event: CGEventRef; field: UInt32; value: Int64); cdecl;
  CGEventGetIntegerValueField: function(event: CGEventRef; field: UInt32): Int64; cdecl;
  CGEventSetFlags: procedure(event: CGEventRef; flags: UInt64); cdecl;
  CGEventGetFlags: function(event: CGEventRef): UInt64; cdecl;
  CGEventSetType: procedure(event: CGEventRef; etype: UInt32); cdecl;
  CGEventGetLocation: function(event: CGEventRef): TCGPoint; cdecl;
  CGEventPost: procedure(tap: UInt32; event: CGEventRef); cdecl;
  CGEventSourceFlagsState: function(state: Int32): UInt64; cdecl;
  CGGetActiveDisplayList: function(maxDisplays: UInt32; displays: PCGDirectDisplayID;
    count: PUInt32): Int32; cdecl;
  CGDisplayBounds: function(display: CGDirectDisplayID): TCGRect; cdecl;
  CGDisplayPixelsWide: function(display: CGDirectDisplayID): csize_t; cdecl;
  CGDisplayPixelsHigh: function(display: CGDirectDisplayID): csize_t; cdecl;
  CGDisplayIsMain: function(display: CGDirectDisplayID): UInt32; cdecl;
  CGDisplayRotation: function(display: CGDirectDisplayID): Double; cdecl;
  CGDisplayVendorNumber: function(display: CGDirectDisplayID): UInt32; cdecl;
  CGDisplayModelNumber: function(display: CGDirectDisplayID): UInt32; cdecl;
  CGDisplaySerialNumber: function(display: CGDirectDisplayID): UInt32; cdecl;
  CGDisplayUnitNumber: function(display: CGDirectDisplayID): UInt32; cdecl;
  CGEventTapCreate: function(tap, place, options: UInt32; mask: UInt64;
    callback: TCGEventTapCallBack; userInfo: Pointer): Pointer; cdecl;
  CGEventTapEnable: procedure(tap: Pointer; enable: Boolean); cdecl;
  AXIsProcessTrusted: function: Boolean; cdecl;
  CFRelease: procedure(cf: Pointer); cdecl;
  CFRunLoopGetCurrent: function: Pointer; cdecl;
  CFMachPortCreateRunLoopSource: function(alloc, port: Pointer; order: clong): Pointer; cdecl;
  CFRunLoopAddSource: procedure(rl, source, mode: Pointer); cdecl;
  CFRunLoopRunInMode: function(mode: Pointer; seconds: Double; returnAfterSourceHandled: Boolean): Int32; cdecl;
  CFDataGetBytePtr: function(data: Pointer): Pointer; cdecl;
  pkCFRunLoopDefaultMode: PPointer;
  pkCFRunLoopCommonModes: PPointer;
  TISCopyCurrentKeyboardLayoutInputSource: function: Pointer; cdecl;
  TISGetInputSourceProperty: function(src: Pointer; key: Pointer): Pointer; cdecl;
  pkTISPropertyUnicodeKeyLayoutData: PPointer;
  LMGetKbdType: function: Byte; cdecl;
  UCKeyTranslate: function(layout: Pointer; vk: UInt16; action: UInt16; modifiers: UInt32;
    kbdType: UInt32; options: UInt32; deadKeyState: PUInt32; maxLen: culong;
    actualLen: pculong; str: PWideChar): Int32; cdecl;

function Bind(H: TLibHandle; const N: string; var Ok: Boolean): Pointer;
begin
  Result := GetProcedureAddress(H, N);
  if Result = nil then
    Ok := False;
end;

function LoadQuartz: Boolean;
var
  H, HCF, HC: TLibHandle;
  Ok: Boolean;
begin
  if Loaded then
    Exit(LoadOk);
  Loaded := True;
  H := LoadLibrary(AppServicesPath);
  HCF := LoadLibrary(CoreFoundationPath);
  if (H = NilHandle) or (HCF = NilHandle) then
    Exit(False);
  Ok := True;
  Pointer(CGEventSourceCreate) := Bind(H, 'CGEventSourceCreate', Ok);
  Pointer(CGEventCreate) := Bind(H, 'CGEventCreate', Ok);
  Pointer(CGEventCreateMouseEvent) := Bind(H, 'CGEventCreateMouseEvent', Ok);
  Pointer(CGEventCreateKeyboardEvent) := Bind(H, 'CGEventCreateKeyboardEvent', Ok);
  Pointer(CGEventCreateScrollWheelEvent2) := Bind(H, 'CGEventCreateScrollWheelEvent2', Ok);
  Pointer(CGEventKeyboardSetUnicodeString) := Bind(H, 'CGEventKeyboardSetUnicodeString', Ok);
  Pointer(CGEventKeyboardGetUnicodeString) := Bind(H, 'CGEventKeyboardGetUnicodeString', Ok);
  Pointer(CGEventSetIntegerValueField) := Bind(H, 'CGEventSetIntegerValueField', Ok);
  Pointer(CGEventGetIntegerValueField) := Bind(H, 'CGEventGetIntegerValueField', Ok);
  Pointer(CGEventSetFlags) := Bind(H, 'CGEventSetFlags', Ok);
  Pointer(CGEventGetFlags) := Bind(H, 'CGEventGetFlags', Ok);
  Pointer(CGEventSetType) := Bind(H, 'CGEventSetType', Ok);
  Pointer(CGEventGetLocation) := Bind(H, 'CGEventGetLocation', Ok);
  Pointer(CGEventPost) := Bind(H, 'CGEventPost', Ok);
  Pointer(CGEventSourceFlagsState) := Bind(H, 'CGEventSourceFlagsState', Ok);
  Pointer(CGGetActiveDisplayList) := Bind(H, 'CGGetActiveDisplayList', Ok);
  Pointer(CGDisplayBounds) := Bind(H, 'CGDisplayBounds', Ok);
  Pointer(CGDisplayPixelsWide) := Bind(H, 'CGDisplayPixelsWide', Ok);
  Pointer(CGDisplayPixelsHigh) := Bind(H, 'CGDisplayPixelsHigh', Ok);
  Pointer(CGDisplayIsMain) := Bind(H, 'CGDisplayIsMain', Ok);
  Pointer(CGDisplayRotation) := Bind(H, 'CGDisplayRotation', Ok);
  Pointer(CGDisplayVendorNumber) := Bind(H, 'CGDisplayVendorNumber', Ok);
  Pointer(CGDisplayModelNumber) := Bind(H, 'CGDisplayModelNumber', Ok);
  Pointer(CGDisplaySerialNumber) := Bind(H, 'CGDisplaySerialNumber', Ok);
  Pointer(CGDisplayUnitNumber) := Bind(H, 'CGDisplayUnitNumber', Ok);
  Pointer(AXIsProcessTrusted) := Bind(H, 'AXIsProcessTrusted', Ok);
  Pointer(CFRelease) := Bind(HCF, 'CFRelease', Ok);
  Pointer(CFDataGetBytePtr) := Bind(HCF, 'CFDataGetBytePtr', Ok);
  LoadOk := Ok;
  if not Ok then
    Exit(False);

  CaptureOk := True;
  Pointer(CGEventTapCreate) := Bind(H, 'CGEventTapCreate', CaptureOk);
  Pointer(CGEventTapEnable) := Bind(H, 'CGEventTapEnable', CaptureOk);
  Pointer(CFRunLoopGetCurrent) := Bind(HCF, 'CFRunLoopGetCurrent', CaptureOk);
  Pointer(CFMachPortCreateRunLoopSource) := Bind(HCF, 'CFMachPortCreateRunLoopSource', CaptureOk);
  Pointer(CFRunLoopAddSource) := Bind(HCF, 'CFRunLoopAddSource', CaptureOk);
  Pointer(CFRunLoopRunInMode) := Bind(HCF, 'CFRunLoopRunInMode', CaptureOk);
  pkCFRunLoopDefaultMode := Bind(HCF, 'kCFRunLoopDefaultMode', CaptureOk);
  pkCFRunLoopCommonModes := Bind(HCF, 'kCFRunLoopCommonModes', CaptureOk);

  HC := LoadLibrary(CarbonPath);
  if HC <> NilHandle then
  begin
    LayoutOk := True;
    Pointer(TISCopyCurrentKeyboardLayoutInputSource) := Bind(HC, 'TISCopyCurrentKeyboardLayoutInputSource', LayoutOk);
    Pointer(TISGetInputSourceProperty) := Bind(HC, 'TISGetInputSourceProperty', LayoutOk);
    pkTISPropertyUnicodeKeyLayoutData := Bind(HC, 'kTISPropertyUnicodeKeyLayoutData', LayoutOk);
    Pointer(LMGetKbdType) := Bind(HC, 'LMGetKbdType', LayoutOk);
    Pointer(UCKeyTranslate) := Bind(HC, 'UCKeyTranslate', LayoutOk);
  end;
  Result := True;
end;

function KIMacEnumMonitors: TKIMonitorInfoArray;
var
  IDs: array[0..31] of CGDirectDisplayID;
  N, I: UInt32;
  R: TCGRect;
  PW, PH: Integer;
  Scale, MaxScale, Rot: Double;
  Info: TKIMonitorInfo;
begin
  Result := nil;
  if not LoadQuartz then
    Exit;
  N := 0;
  if CGGetActiveDisplayList(Length(IDs), @IDs[0], @N) <> 0 then
    Exit;
  MaxScale := 1.0;
  for I := 0 to N - 1 do
  begin
    R := CGDisplayBounds(IDs[I]);
    if R.size.width > 0 then
    begin
      Scale := CGDisplayPixelsWide(IDs[I]) / R.size.width;
      if Scale > MaxScale then
        MaxScale := Scale;
    end;
  end;
  for I := 0 to N - 1 do
  begin
    R := CGDisplayBounds(IDs[I]);
    PW := CGDisplayPixelsWide(IDs[I]);
    PH := CGDisplayPixelsHigh(IDs[I]);
    if (PW <= 0) or (PH <= 0) or (R.size.width <= 0) then
      Continue;
    Info := KIMonitor(KIStableID(Format('cg:%u:%u:%u:%u', [CGDisplayVendorNumber(IDs[I]),
      CGDisplayModelNumber(IDs[I]), CGDisplaySerialNumber(IDs[I]), CGDisplayUnitNumber(IDs[I])])),
      Round(R.origin.x * MaxScale), Round(R.origin.y * MaxScale), PW, PH,
      CGDisplayIsMain(IDs[I]) <> 0, Format('display-%u', [IDs[I]]));
    Info.ScaleFactor := PW / R.size.width;
    Info.LogicalX := Round(R.origin.x);
    Info.LogicalY := Round(R.origin.y);
    Info.LogicalWidth := Round(R.size.width);
    Info.LogicalHeight := Round(R.size.height);
    Rot := CGDisplayRotation(IDs[I]);
    if Abs(Rot - 90) < 1 then Info.Orientation := kioPortrait
    else if Abs(Rot - 180) < 1 then Info.Orientation := kioLandscapeFlipped
    else if Abs(Rot - 270) < 1 then Info.Orientation := kioPortraitFlipped;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Info;
  end;
  KIMakeIDsUnique(Result);
end;

{ ---- TKIMacInjectBackend ---- }

constructor TKIMacInjectBackend.Create;
begin
  inherited Create;
  FCoords := TKorgInputCoordinates.Create;
end;

destructor TKIMacInjectBackend.Destroy;
begin
  inherited Destroy;
  FCoords.Free;
end;

class function TKIMacInjectBackend.BackendName: string;
begin
  Result := 'quartz';
end;

class function TKIMacInjectBackend.IsSupported: Boolean;
begin
  Result := LoadQuartz;
end;

function TKIMacInjectBackend.Platform: TKIPlatform;
begin
  Result := kipMacOS;
end;

function TKIMacInjectBackend.Capabilities: TKIBackendCaps;
begin
  Result := [kbcAbsoluteMove, kbcRelativeMove, kbcButtons, kbcSideButtons, kbcWheel,
    kbcHWheel, kbcHighResWheel, kbcPhysicalKeys, kbcUnicodeText, kbcLockState,
    kbcMonitorEnum, kbcCursorPos];
  if LayoutOk then
    Include(Result, kbcLogicalKeys);
end;

procedure TKIMacInjectBackend.Open;
begin
  if FOpened then
    Exit;
  if not LoadQuartz then
    raise EKIBackendUnavailable.Create('ApplicationServices framework not available');
  if not AXIsProcessTrusted() then
    raise EKIBackendUnavailable.Create('Accessibility permission not granted ' +
      '(System Settings > Privacy & Security > Accessibility)');
  FSource := CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
  RefreshLayout;
  BuildCharMap;
  FButtons := [];
  FFlags := 0;
  inherited Open;
end;

procedure TKIMacInjectBackend.Close;
begin
  if FSource <> nil then
  begin
    CFRelease(FSource);
    FSource := nil;
  end;
  inherited Close;
end;

procedure TKIMacInjectBackend.RefreshLayout;
var
  M: TKIMonitorInfoArray;
begin
  M := KIMacEnumMonitors;
  if Length(M) > 0 then
    FCoords.SetMonitors(M, FCoords.ConfigID + 1);
end;

procedure TKIMacInjectBackend.BuildCharMap;
var
  Src, Data, Layout: Pointer;
  VK: Word;
  Dead: UInt32;
  Len: culong;
  Buf: array[0..3] of WideChar;
  KbdType: UInt32;
begin
  FCharToVK := nil;
  if not LayoutOk then
    Exit;
  Src := TISCopyCurrentKeyboardLayoutInputSource();
  if Src = nil then
    Exit;
  try
    Data := TISGetInputSourceProperty(Src, pkTISPropertyUnicodeKeyLayoutData^);
    if Data = nil then
      Exit;
    Layout := CFDataGetBytePtr(Data);
    KbdType := LMGetKbdType();
    for VK := 0 to 127 do
    begin
      Dead := 0;
      Len := 0;
      if (UCKeyTranslate(Layout, VK, kUCKeyActionDisplay, 0, KbdType,
        kUCKeyTranslateNoDeadKeysMask, @Dead, Length(Buf), @Len, @Buf[0]) = 0) and
        (Len = 1) and (Ord(Buf[0]) >= 32) then
      begin
        SetLength(FCharToVK, Length(FCharToVK) + 1);
        FCharToVK[High(FCharToVK)].CP := KILowerCodePoint(Ord(Buf[0]));
        FCharToVK[High(FCharToVK)].VK := VK;
      end;
    end;
  finally
    CFRelease(Src);
  end;
end;

function TKIMacInjectBackend.ToPoint(X, Y: Integer; out PX, PY: Double): Boolean;
var
  L: TKIPointF;
begin
  Result := FCoords.PhysicalToLogical(X, Y, L);
  PX := L.X;
  PY := L.Y;
end;

function TKIMacInjectBackend.CurrentPos(out PX, PY: Double): Boolean;
var
  E: CGEventRef;
  P: TCGPoint;
begin
  E := CGEventCreate(nil);
  Result := E <> nil;
  if Result then
  begin
    P := CGEventGetLocation(E);
    CFRelease(E);
    PX := P.x;
    PY := P.y;
  end
  else
  begin
    PX := 0;
    PY := 0;
  end;
end;

function TKIMacInjectBackend.PostMouse(EvType: LongWord; PX, PY: Double; Btn: LongWord;
  ClickState: Integer): Boolean;
var
  E: CGEventRef;
  P: TCGPoint;
begin
  P.x := PX;
  P.y := PY;
  E := CGEventCreateMouseEvent(FSource, EvType, P, Btn);
  if E = nil then
    Exit(False);
  if ClickState > 0 then
    CGEventSetIntegerValueField(E, kCGMouseEventClickState, ClickState);
  CGEventSetIntegerValueField(E, kCGEventSourceUserData, KI_MAC_INJECT_MARK);
  CGEventSetFlags(E, FFlags);
  CGEventPost(kCGHIDEventTap, E);
  CFRelease(E);
  Result := True;
end;

function TKIMacInjectBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
begin
  M := KIMacEnumMonitors;
  if Length(M) > 0 then
    FCoords.SetMonitors(M, FCoords.ConfigID + 1);
  Result := Length(M) > 0;
end;

function TKIMacInjectBackend.GetCursorPos(out X, Y: Integer): Boolean;
var
  PX, PY: Double;
  L: TKIPointF;
begin
  X := 0;
  Y := 0;
  Result := CurrentPos(PX, PY);
  if Result then
  begin
    L := TKIPointF.Make(PX, PY);
    Result := FCoords.LogicalToPhysical(L, X, Y);
  end;
end;

function TKIMacInjectBackend.GetLockState(out Locks: TKIModifiers): Boolean;
begin
  Locks := [];
  if (CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState) and kCGEventFlagMaskAlphaShift) <> 0 then
    Include(Locks, kmCapsLock);
  Result := True;
end;

function DragType(B: TKIMouseButtons): LongWord;
begin
  if kmbLeft in B then
    Result := kCGEventLeftMouseDragged
  else if kmbRight in B then
    Result := kCGEventRightMouseDragged
  else if B * [kmbMiddle, kmbX1, kmbX2] <> [] then
    Result := kCGEventOtherMouseDragged
  else
    Result := kCGEventMouseMoved;
end;

function MacButton(B: TKIMouseButton): LongWord;
begin
  case B of
    kmbLeft: Result := 0;
    kmbRight: Result := 1;
    kmbMiddle: Result := 2;
    kmbX1: Result := 3;
  else
    Result := 4;
  end;
end;

function TKIMacInjectBackend.MoveTo(X, Y: Integer): Boolean;
var
  PX, PY: Double;
begin
  if FSource = nil then
    Exit(False);
  if FCoords.Count = 0 then
    RefreshLayout;
  ToPoint(X, Y, PX, PY);
  Result := PostMouse(DragType(FButtons), PX, PY, 0, 0);
end;

function TKIMacInjectBackend.MoveBy(DX, DY: Integer): Boolean;
var
  X, Y: Integer;
begin
  Result := GetCursorPos(X, Y) and MoveTo(X + DX, Y + DY);
end;

function TKIMacInjectBackend.Button(B: TKIMouseButton; Down: Boolean): Boolean;
var
  PX, PY: Double;
  T: LongWord;
  Now: QWord;
begin
  if (FSource = nil) or (B = kmbNone) or not CurrentPos(PX, PY) then
    Exit(False);
  if Down then
  begin
    Now := GetTickCount64;
    if (B = FLastClickButton) and (Now - FLastClickTime <= DoubleClickMs) and
      (Abs(PX - FLastClickX) <= DoubleClickDist) and (Abs(PY - FLastClickY) <= DoubleClickDist) then
      Inc(FClickCount)
    else
      FClickCount := 1;
    FLastClickTime := Now;
    FLastClickX := PX;
    FLastClickY := PY;
    FLastClickButton := B;
    Include(FButtons, B);
  end
  else
    Exclude(FButtons, B);
  case B of
    kmbLeft: if Down then T := kCGEventLeftMouseDown else T := kCGEventLeftMouseUp;
    kmbRight: if Down then T := kCGEventRightMouseDown else T := kCGEventRightMouseUp;
  else
    if Down then T := kCGEventOtherMouseDown else T := kCGEventOtherMouseUp;
  end;
  Result := PostMouse(T, PX, PY, MacButton(B), FClickCount);
end;

function TKIMacInjectBackend.Wheel(Delta: Integer; Horizontal: Boolean): Boolean;
var
  E: CGEventRef;
  Px: Int32;
begin
  if FSource = nil then
    Exit(False);
  { 120 units = one line ~ 10 pixels on macOS. }
  Px := Round(Delta / KI_WHEEL_DELTA * 10);
  if Px = 0 then
    if Delta > 0 then Px := 1 else Px := -1;
  if Horizontal then
    { Quartz: positive axis-2 scrolls left; KorgInput: positive = right. }
    E := CGEventCreateScrollWheelEvent2(FSource, kCGScrollEventUnitPixel, 2, 0, -Px, 0)
  else
    E := CGEventCreateScrollWheelEvent2(FSource, kCGScrollEventUnitPixel, 1, Px, 0, 0);
  if E = nil then
    Exit(False);
  CGEventSetIntegerValueField(E, kCGEventSourceUserData, KI_MAC_INJECT_MARK);
  CGEventPost(kCGHIDEventTap, E);
  CFRelease(E);
  Result := True;
end;

function ModifierFlagBits(KeyCode: LongWord; out Generic, Device: QWord): Boolean;
begin
  Result := True;
  case KeyCode of
    KIK_SHIFTLEFT: begin Generic := kCGEventFlagMaskShift; Device := NX_DEVICELSHIFTKEYMASK; end;
    KIK_SHIFTRIGHT: begin Generic := kCGEventFlagMaskShift; Device := NX_DEVICERSHIFTKEYMASK; end;
    KIK_CONTROLLEFT: begin Generic := kCGEventFlagMaskControl; Device := NX_DEVICELCTLKEYMASK; end;
    KIK_CONTROLRIGHT: begin Generic := kCGEventFlagMaskControl; Device := NX_DEVICERCTLKEYMASK; end;
    KIK_ALTLEFT: begin Generic := kCGEventFlagMaskAlternate; Device := NX_DEVICELALTKEYMASK; end;
    KIK_ALTRIGHT: begin Generic := kCGEventFlagMaskAlternate; Device := NX_DEVICERALTKEYMASK; end;
    KIK_METALEFT: begin Generic := kCGEventFlagMaskCommand; Device := NX_DEVICELCMDKEYMASK; end;
    KIK_METARIGHT: begin Generic := kCGEventFlagMaskCommand; Device := NX_DEVICERCMDKEYMASK; end;
  else
    Generic := 0;
    Device := 0;
    Result := False;
  end;
end;

function TKIMacInjectBackend.Key(KeyCode: LongWord; Down: Boolean): Boolean;
var
  VK: Word;
  E: CGEventRef;
  G, D: QWord;
  IsMod: Boolean;
begin
  VK := KIKeyToMacVK(KeyCode);
  if (FSource = nil) or (VK = KI_NO_MAC_KEY) then
    Exit(False);
  IsMod := ModifierFlagBits(KeyCode, G, D);
  if IsMod then
  begin
    if Down then
      FFlags := FFlags or G or D
    else
    begin
      FFlags := FFlags and not D;
      { The generic bit stays while the other side is held. }
      if (G = kCGEventFlagMaskShift) and ((FFlags and (NX_DEVICELSHIFTKEYMASK or NX_DEVICERSHIFTKEYMASK)) = 0) or
        (G = kCGEventFlagMaskControl) and ((FFlags and (NX_DEVICELCTLKEYMASK or NX_DEVICERCTLKEYMASK)) = 0) or
        (G = kCGEventFlagMaskAlternate) and ((FFlags and (NX_DEVICELALTKEYMASK or NX_DEVICERALTKEYMASK)) = 0) or
        (G = kCGEventFlagMaskCommand) and ((FFlags and (NX_DEVICELCMDKEYMASK or NX_DEVICERCMDKEYMASK)) = 0) then
        FFlags := FFlags and not G;
    end;
  end;
  E := CGEventCreateKeyboardEvent(FSource, VK, Down);
  if E = nil then
    Exit(False);
  if IsMod then
    CGEventSetType(E, kCGEventFlagsChanged);
  CGEventSetFlags(E, FFlags);
  CGEventSetIntegerValueField(E, kCGEventSourceUserData, KI_MAC_INJECT_MARK);
  CGEventPost(kCGHIDEventTap, E);
  CFRelease(E);
  Result := True;
end;

function TKIMacInjectBackend.LogicalKey(Logical: LongWord; Down: Boolean;
  out UsedKey: LongWord): Boolean;
var
  I: Integer;
begin
  if KILogicalIsChar(Logical) and (Length(FCharToVK) > 0) then
  begin
    for I := 0 to High(FCharToVK) do
      if FCharToVK[I].CP = Logical then
      begin
        UsedKey := KIKeyFromMacVK(FCharToVK[I].VK);
        Exit((UsedKey <> 0) and Key(UsedKey, Down));
      end;
    UsedKey := 0;
    Exit(False);
  end;
  Result := inherited LogicalKey(Logical, Down, UsedKey);
end;

function TKIMacInjectBackend.Text(const CPs: TKICodePoints): Boolean;
var
  Clusters: specialize TArray<TKICodePoints>;
  Chunk: TKICodePoints;
  U: TKIUTF16;
  C, N: Integer;

  function PostChunk(const CP: TKICodePoints): Boolean;
  var
    E: CGEventRef;
    Down: Boolean;
  begin
    Result := True;
    if Length(CP) = 0 then
      Exit;
    U := KICodePointsToUTF16(CP);
    for Down := True downto False do
    begin
      E := CGEventCreateKeyboardEvent(FSource, 0, Down);
      if E = nil then
        Exit(False);
      CGEventKeyboardSetUnicodeString(E, Length(U), @U[0]);
      CGEventSetFlags(E, 0);
      CGEventSetIntegerValueField(E, kCGEventSourceUserData, KI_MAC_INJECT_MARK);
      CGEventPost(kCGHIDEventTap, E);
      CFRelease(E);
    end;
  end;

begin
  if FSource = nil then
    Exit(False);
  Result := True;
  Clusters := KISplitGraphemes(CPs);
  Chunk := nil;
  N := 0;
  for C := 0 to High(Clusters) do
  begin
    if (Length(Clusters[C]) = 1) and (Clusters[C][0] in [9, 10, 13]) then
    begin
      Result := PostChunk(Chunk) and Result;
      Chunk := nil;
      N := 0;
      if Clusters[C][0] = 9 then
        Result := Key(KIK_TAB, True) and Key(KIK_TAB, False) and Result
      else
        Result := Key(KIK_ENTER, True) and Key(KIK_ENTER, False) and Result;
      Continue;
    end;
    { At most 20 UTF-16 units per event, never splitting a cluster. }
    if (N > 0) and (N + Length(KICodePointsToUTF16(Clusters[C])) > 20) then
    begin
      Result := PostChunk(Chunk) and Result;
      Chunk := nil;
      N := 0;
    end;
    Chunk := Concat(Chunk, Clusters[C]);
    Inc(N, Length(KICodePointsToUTF16(Clusters[C])));
  end;
  Result := PostChunk(Chunk) and Result;
end;

{ ---- capture ---- }

type
  TMacCaptureThread = class(TThread)
  protected
    procedure Execute; override;
  public
    Owner: TKIMacCaptureBackend;
    Tap: Pointer;
    Error: string;
    Ready: TEvent;
    Coords: TKorgInputCoordinates;
    constructor Create(AOwner: TKIMacCaptureBackend);
    destructor Destroy; override;
  end;

function FlagsToModifiers(F: UInt64): TKIModifiers;
begin
  Result := [];
  if (F and NX_DEVICELSHIFTKEYMASK) <> 0 then Include(Result, kmShiftLeft);
  if (F and NX_DEVICERSHIFTKEYMASK) <> 0 then Include(Result, kmShiftRight);
  if (F and NX_DEVICELCTLKEYMASK) <> 0 then Include(Result, kmCtrlLeft);
  if (F and NX_DEVICERCTLKEYMASK) <> 0 then Include(Result, kmCtrlRight);
  if (F and NX_DEVICELALTKEYMASK) <> 0 then Include(Result, kmAltLeft);
  if (F and NX_DEVICERALTKEYMASK) <> 0 then Include(Result, kmAltRight);
  if (F and NX_DEVICELCMDKEYMASK) <> 0 then Include(Result, kmMetaLeft);
  if (F and NX_DEVICERCMDKEYMASK) <> 0 then Include(Result, kmMetaRight);
  if (F and kCGEventFlagMaskAlphaShift) <> 0 then Include(Result, kmCapsLock);
  if (F and kCGEventFlagMaskSecondaryFn) <> 0 then Include(Result, kmFn);
end;

function TapCallback(proxy: Pointer; etype: UInt32; event: CGEventRef;
  userInfo: Pointer): CGEventRef; cdecl;
var
  T: TMacCaptureThread;
  K: TKIKeyboardEvent;
  M: TKIMouseEvent;
  P: TCGPoint;
  X, Y: Integer;
  Buf: array[0..7] of WideChar;
  Len: culong;
  G, D: QWord;
  Flags: UInt64;
  L: TKIPointF;
begin
  Result := event;
  T := TMacCaptureThread(userInfo);
  if (etype = kCGEventTapDisabledByTimeout) or (etype = kCGEventTapDisabledByUserInput) then
  begin
    CGEventTapEnable(T.Tap, True);
    Exit;
  end;
  if T.Owner.IgnoreInjected and
    (CGEventGetIntegerValueField(event, kCGEventSourceUserData) = KI_MAC_INJECT_MARK) then
    Exit;
  Flags := CGEventGetFlags(event);
  case etype of
    kCGEventKeyDown, kCGEventKeyUp, kCGEventFlagsChanged:
      begin
        K := Default(TKIKeyboardEvent);
        K.SourcePlatform := kipMacOS;
        K.NativeCode := CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        K.KeyCode := KIKeyFromMacVK(K.NativeCode);
        if K.KeyCode = 0 then
          Exit;
        if etype = kCGEventFlagsChanged then
        begin
          if not ModifierFlagBits(K.KeyCode, G, D) then
          begin
            if K.KeyCode <> KIK_CAPSLOCK then
              Exit;
            D := kCGEventFlagMaskAlphaShift;
          end;
          if (Flags and D) <> 0 then
            K.EventType := kkeKeyDown
          else
            K.EventType := kkeKeyUp;
        end
        else if etype = kCGEventKeyDown then
          K.EventType := kkeKeyDown
        else
          K.EventType := kkeKeyUp;
        K.ScanCode := KIKeyToScanCode(K.KeyCode);
        K.IsExtended := KIKeyIsExtended(K.KeyCode);
        K.IsRepeat := CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat) <> 0;
        K.Modifiers := FlagsToModifiers(Flags);
        K.VirtualKeyCode := KIDefaultLogicalKey(K.KeyCode);
        if etype = kCGEventKeyDown then
        begin
          Len := 0;
          CGEventKeyboardGetUnicodeString(event, Length(Buf), @Len, @Buf[0]);
          if (Len = 1) and (Ord(Buf[0]) >= 32) and (Ord(Buf[0]) <> 127) and
            ((Ord(Buf[0]) < $F700) or (Ord(Buf[0]) > $F8FF)) then   // function-key private range
            K.UnicodeCodePoint := Ord(Buf[0])
          else if (Len = 2) and (Ord(Buf[0]) >= $D800) and (Ord(Buf[0]) <= $DBFF) then
            K.UnicodeCodePoint := $10000 + ((Ord(Buf[0]) - $D800) shl 10) + (Ord(Buf[1]) - $DC00);
        end;
        K.Timestamp := KINowMicros;
        T.Owner.Deliver(KIKeyInputEvent(K));
      end;
  else
    P := CGEventGetLocation(event);
    L := TKIPointF.Make(P.x, P.y);
    T.Coords.LogicalToPhysical(L, X, Y);
    M := KIMouseEvent(kmeMove, X, Y);
    case etype of
      kCGEventMouseMoved, kCGEventLeftMouseDragged, kCGEventRightMouseDragged,
      kCGEventOtherMouseDragged: ;
      kCGEventLeftMouseDown: begin M.EventType := kmeButtonDown; M.Button := kmbLeft; end;
      kCGEventLeftMouseUp: begin M.EventType := kmeButtonUp; M.Button := kmbLeft; end;
      kCGEventRightMouseDown: begin M.EventType := kmeButtonDown; M.Button := kmbRight; end;
      kCGEventRightMouseUp: begin M.EventType := kmeButtonUp; M.Button := kmbRight; end;
      kCGEventOtherMouseDown, kCGEventOtherMouseUp:
        begin
          if etype = kCGEventOtherMouseDown then
            M.EventType := kmeButtonDown
          else
            M.EventType := kmeButtonUp;
          case CGEventGetIntegerValueField(event, kCGMouseEventButtonNumber) of
            2: M.Button := kmbMiddle;
            3: M.Button := kmbX1;
            4: M.Button := kmbX2;
          else
            Exit;
          end;
        end;
      kCGEventScrollWheel:
        begin
          { Pixel deltas -> KorgInput units (10 px = 1 line = 120). }
          M.WheelDelta := CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1) * 12;
          if M.WheelDelta <> 0 then
          begin
            M.EventType := kmeWheel;
            M.Modifiers := FlagsToModifiers(Flags);
            M.Timestamp := KINowMicros;
            T.Owner.Deliver(KIMouseInputEvent(M));
          end;
          M.WheelDelta := -CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis2) * 12;
          if M.WheelDelta = 0 then
            Exit;
          M.EventType := kmeHWheel;
        end;
    else
      Exit;
    end;
    M.Modifiers := FlagsToModifiers(Flags);
    M.Timestamp := KINowMicros;
    T.Owner.Deliver(KIMouseInputEvent(M));
  end;
end;

constructor TMacCaptureThread.Create(AOwner: TKIMacCaptureBackend);
var
  Mons: TKIMonitorInfoArray;
begin
  Owner := AOwner;
  Ready := TEvent.Create(nil, True, False, '');
  Coords := TKorgInputCoordinates.Create;
  Mons := KIMacEnumMonitors;
  if Length(Mons) > 0 then
    Coords.SetMonitors(Mons, 1);
  inherited Create(False);
end;

destructor TMacCaptureThread.Destroy;
begin
  Coords.Free;
  Ready.Free;
  inherited Destroy;
end;

procedure TMacCaptureThread.Execute;
var
  Mask: UInt64;
  Src: Pointer;
  T: UInt32;
begin
  Mask := 0;
  for T in [kCGEventLeftMouseDown, kCGEventLeftMouseUp, kCGEventRightMouseDown,
    kCGEventRightMouseUp, kCGEventMouseMoved, kCGEventLeftMouseDragged,
    kCGEventRightMouseDragged, kCGEventKeyDown, kCGEventKeyUp, kCGEventFlagsChanged,
    kCGEventScrollWheel, kCGEventOtherMouseDown, kCGEventOtherMouseUp,
    kCGEventOtherMouseDragged] do
    Mask := Mask or (UInt64(1) shl T);
  Tap := CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap,
    kCGEventTapOptionListenOnly, Mask, @TapCallback, Self);
  if Tap = nil then
  begin
    Error := 'CGEventTapCreate failed (Input Monitoring permission not granted?)';
    Ready.SetEvent;
    Exit;
  end;
  Src := CFMachPortCreateRunLoopSource(nil, Tap, 0);
  CFRunLoopAddSource(CFRunLoopGetCurrent(), Src, pkCFRunLoopCommonModes^);
  CGEventTapEnable(Tap, True);
  Ready.SetEvent;
  while not Terminated do
    CFRunLoopRunInMode(pkCFRunLoopDefaultMode^, 0.1, True);
  CGEventTapEnable(Tap, False);
  CFRelease(Src);
  CFRelease(Tap);
end;

class function TKIMacCaptureBackend.BackendName: string;
begin
  Result := 'quartz';
end;

class function TKIMacCaptureBackend.IsSupported: Boolean;
begin
  Result := LoadQuartz and CaptureOk;
end;

function TKIMacCaptureBackend.Platform: TKIPlatform;
begin
  Result := kipMacOS;
end;

procedure TKIMacCaptureBackend.Start(ACallback: TKIEventCallback);
var
  T: TMacCaptureThread;
  Err: string;
begin
  if FRunning then
    Exit;
  if not IsSupported then
    raise EKIBackendUnavailable.Create('Quartz event taps not available');
  FCallback := ACallback;
  T := TMacCaptureThread.Create(Self);
  T.Ready.WaitFor(5000);
  if T.Error <> '' then
  begin
    Err := T.Error;
    T.WaitFor;
    T.Free;
    raise EKIBackendUnavailable.Create(Err);
  end;
  FThread := T;
  FRunning := True;
end;

procedure TKIMacCaptureBackend.Stop;
begin
  if FThread <> nil then
  begin
    FThread.Terminate;
    FThread.WaitFor;
    FreeAndNil(FThread);
  end;
  FRunning := False;
end;

function TKIMacCaptureBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
begin
  M := KIMacEnumMonitors;
  Result := Length(M) > 0;
end;

initialization
  TKorgInputManager.RegisterInject(TKIMacInjectBackend, 100);
  TKorgInputManager.RegisterCapture(TKIMacCaptureBackend, 100);
{$ENDIF}
end.
