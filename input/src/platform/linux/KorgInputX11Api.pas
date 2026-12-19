{ KorgInputLibrary - minimal dynamic bindings for Xlib, XKB, XTest,
  XInput2, RandR and (optionally) libxkbcommon.

  The libraries are loaded at runtime (dlopen): programs start on
  systems without X11 (pure Wayland, headless) and the X11 backends just
  report "not supported". Only the entry points used by KorgInputX11 are
  declared; layouts follow Xlib.h, XKBlib.h, XTest.h, XInput2.h,
  Xrandr.h (C alignment, LP64 and ILP32). }
unit KorgInputX11Api;

{$I ../../KorgInput.inc}
{$PACKRECORDS C}

interface

{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(ANDROID)}
uses
  ctypes, dynlibs;

type
  PDisplay = Pointer;
  TXID = culong;
  TWindow = TXID;
  PWindow = ^TWindow;
  TAtom = culong;
  TTime = culong;
  TKeySym = culong;
  PKeySym = ^TKeySym;
  TKeyCode = cuchar;
  TBool = cint;
  TStatus = cint;
  TRROutput = TXID;
  TRRCrtc = TXID;
  TRRMode = TXID;

  PXErrorEvent = ^TXErrorEvent;
  TXErrorEvent = record
    _type: cint;
    display: PDisplay;
    resourceid: TXID;
    serial: culong;
    error_code: cuchar;
    request_code: cuchar;
    minor_code: cuchar;
  end;
  TXErrorHandler = function(d: PDisplay; e: PXErrorEvent): cint; cdecl;

  TXGenericEventCookie = record
    _type: cint;
    serial: culong;
    send_event: TBool;
    display: PDisplay;
    extension: cint;
    evtype: cint;
    cookie: cuint;
    data: Pointer;
  end;

  PXEvent = ^TXEvent;
  TXEvent = record
    case cint of
      0: (_type: cint);
      1: (xcookie: TXGenericEventCookie);
      2: (pad: array[0..23] of clong);
  end;

  TXIEventMask = record
    deviceid: cint;
    mask_len: cint;
    mask: pcuchar;
  end;
  PXIEventMask = ^TXIEventMask;

  TXIValuatorState = record
    mask_len: cint;
    mask: pcuchar;
    values: pcdouble;
  end;

  PXIRawEvent = ^TXIRawEvent;
  TXIRawEvent = record
    _type: cint;
    serial: culong;
    send_event: TBool;
    display: PDisplay;
    extension: cint;
    evtype: cint;
    time: TTime;
    deviceid: cint;
    sourceid: cint;
    detail: cint;
    flags: cint;
    valuators: TXIValuatorState;
    raw_values: pcdouble;
  end;

  PXIDeviceInfo = ^TXIDeviceInfo;
  TXIDeviceInfo = record
    deviceid: cint;
    name: PChar;
    use: cint;
    attachment: cint;
    enabled: TBool;
    num_classes: cint;
    classes: Pointer;
  end;

  PXRRMonitorInfo = ^TXRRMonitorInfo;
  TXRRMonitorInfo = record
    name: TAtom;
    primary: TBool;
    automatic: TBool;
    noutput: cint;
    x, y: cint;
    width, height: cint;
    mwidth, mheight: cint;
    outputs: ^TRROutput;
  end;

  PXRRScreenResources = Pointer;

  PXRROutputInfo = ^TXRROutputInfo;
  TXRROutputInfo = record
    timestamp: TTime;
    crtc: TRRCrtc;
    name: PChar;
    nameLen: cint;
    mm_width: culong;
    mm_height: culong;
    connection: cushort;
    subpixel_order: cushort;
    ncrtc: cint;
    crtcs: ^TRRCrtc;
    nclone: cint;
    clones: ^TRROutput;
    nmode: cint;
    npreferred: cint;
    modes: ^TRRMode;
  end;

  PXRRCrtcInfo = ^TXRRCrtcInfo;
  TXRRCrtcInfo = record
    timestamp: TTime;
    x, y: cint;
    width, height: cuint;
    mode: TRRMode;
    rotation: cushort;
    noutput: cint;
    outputs: ^TRROutput;
    rotations: cushort;
    npossible: cint;
    possible: ^TRROutput;
  end;

  { XkbStateRec (XKBlib.h) }
  TXkbStateRec = record
    group: cuchar;
    locked_group: cuchar;
    base_group: cushort;
    latched_group: cushort;
    mods: cuchar;
    base_mods: cuchar;
    latched_mods: cuchar;
    locked_mods: cuchar;
    compat_state: cuchar;
    grab_mods: cuchar;
    compat_grab_mods: cuchar;
    lookup_mods: cuchar;
    compat_lookup_mods: cuchar;
    ptr_buttons: cushort;
  end;

const
  NoSymbol = 0;
  GenericEvent = 35;
  ShiftMask = 1;
  LockMask = 2;
  ControlMask = 4;
  Mod1Mask = 8;
  Mod2Mask = 16;
  Mod4Mask = 64;
  Mod5Mask = 128;
  XkbUseCoreKbd = $0100;

  XIAllDevices = 0;
  XIAllMasterDevices = 1;
  XIMasterPointer = 1;
  XIMasterKeyboard = 2;
  XISlavePointer = 3;
  XISlaveKeyboard = 4;
  XIFloatingSlave = 5;
  XI_HierarchyChanged = 11;
  XI_RawKeyPress = 13;
  XI_RawKeyRelease = 14;
  XI_RawButtonPress = 15;
  XI_RawButtonRelease = 16;
  XI_RawMotion = 17;
  XIPointerEmulated = 1 shl 16;

  RR_Rotate_0 = 1;
  RR_Rotate_90 = 2;
  RR_Rotate_180 = 4;
  RR_Rotate_270 = 8;

var
  { libX11 }
  XOpenDisplay: function(name: PChar): PDisplay; cdecl;
  XCloseDisplay: function(d: PDisplay): cint; cdecl;
  XDefaultScreen: function(d: PDisplay): cint; cdecl;
  XRootWindow: function(d: PDisplay; scr: cint): TWindow; cdecl;
  XDisplayWidth: function(d: PDisplay; scr: cint): cint; cdecl;
  XDisplayHeight: function(d: PDisplay; scr: cint): cint; cdecl;
  XDefaultDepth: function(d: PDisplay; scr: cint): cint; cdecl;
  XFlush: function(d: PDisplay): cint; cdecl;
  XSync: function(d: PDisplay; discard: TBool): cint; cdecl;
  XFree: function(p: Pointer): cint; cdecl;
  XSetErrorHandler: function(h: TXErrorHandler): TXErrorHandler; cdecl;
  XGetAtomName: function(d: PDisplay; a: TAtom): PChar; cdecl;
  XQueryPointer: function(d: PDisplay; w: TWindow; root_ret, child_ret: PWindow;
    root_x, root_y, win_x, win_y: pcint; mask: pcuint): TBool; cdecl;
  XDisplayKeycodes: function(d: PDisplay; min_kc, max_kc: pcint): cint; cdecl;
  XGetKeyboardMapping: function(d: PDisplay; first: TKeyCode; count: cint;
    keysyms_per_keycode: pcint): PKeySym; cdecl;
  XChangeKeyboardMapping: function(d: PDisplay; first: cint; keysyms_per_keycode: cint;
    keysyms: PKeySym; num_codes: cint): cint; cdecl;
  XKeysymToKeycode: function(d: PDisplay; ks: TKeySym): TKeyCode; cdecl;
  XkbKeycodeToKeysym: function(d: PDisplay; kc: TKeyCode; group, level: cint): TKeySym; cdecl;
  XkbGetState: function(d: PDisplay; device_spec: cuint; state: Pointer): TStatus; cdecl;
  XQueryExtension: function(d: PDisplay; name: PChar; major_opcode, first_event,
    first_error: pcint): TBool; cdecl;
  XPending: function(d: PDisplay): cint; cdecl;
  XNextEvent: function(d: PDisplay; ev: PXEvent): cint; cdecl;
  XGetEventData: function(d: PDisplay; cookie: Pointer): TBool; cdecl;
  XFreeEventData: procedure(d: PDisplay; cookie: Pointer); cdecl;
  XConnectionNumber: function(d: PDisplay): cint; cdecl;
  XGrabKeyboard: function(d: PDisplay; w: TWindow; owner_events: TBool; pointer_mode,
    keyboard_mode: cint; time: TTime): cint; cdecl;
  XUngrabKeyboard: function(d: PDisplay; time: TTime): cint; cdecl;
  { libXtst }
  XTestQueryExtension: function(d: PDisplay; ev_base, err_base, major, minor: pcint): TBool; cdecl;
  XTestFakeMotionEvent: function(d: PDisplay; screen, x, y: cint; delay: culong): cint; cdecl;
  XTestFakeRelativeMotionEvent: function(d: PDisplay; dx, dy: cint; delay: culong): cint; cdecl;
  XTestFakeButtonEvent: function(d: PDisplay; button: cuint; is_press: TBool; delay: culong): cint; cdecl;
  XTestFakeKeyEvent: function(d: PDisplay; keycode: cuint; is_press: TBool; delay: culong): cint; cdecl;
  { libXi }
  XIQueryVersion: function(d: PDisplay; major, minor: pcint): TStatus; cdecl;
  XISelectEvents: function(d: PDisplay; win: TWindow; masks: PXIEventMask; num: cint): cint; cdecl;
  XIQueryDevice: function(d: PDisplay; deviceid: cint; ndevices: pcint): PXIDeviceInfo; cdecl;
  XIFreeDeviceInfo: procedure(info: PXIDeviceInfo); cdecl;
  { libXrandr }
  XRRQueryVersion: function(d: PDisplay; major, minor: pcint): TStatus; cdecl;
  XRRGetMonitors: function(d: PDisplay; w: TWindow; get_active: TBool;
    nmonitors: pcint): PXRRMonitorInfo; cdecl;
  XRRFreeMonitors: procedure(m: PXRRMonitorInfo); cdecl;
  XRRGetScreenResourcesCurrent: function(d: PDisplay; w: TWindow): PXRRScreenResources; cdecl;
  XRRFreeScreenResources: procedure(r: PXRRScreenResources); cdecl;
  XRRGetOutputInfo: function(d: PDisplay; r: PXRRScreenResources; o: TRROutput): PXRROutputInfo; cdecl;
  XRRFreeOutputInfo: procedure(o: PXRROutputInfo); cdecl;
  XRRGetCrtcInfo: function(d: PDisplay; r: PXRRScreenResources; c: TRRCrtc): PXRRCrtcInfo; cdecl;
  XRRFreeCrtcInfo: procedure(c: PXRRCrtcInfo); cdecl;
  { libxkbcommon (optional, keysym <-> Unicode) }
  xkb_keysym_to_utf32: function(ks: cuint32): cuint32; cdecl;
  xkb_utf32_to_keysym: function(ucs: cuint32): cuint32; cdecl;

{ libX11 + XKB mandatory; XTest, XInput2, RandR, xkbcommon optional. }
function KILoadX11: Boolean;
function KIX11TestAvailable: Boolean;
function KIX11XIAvailable: Boolean;
function KIX11RandRAvailable: Boolean;
function KIX11XkbCommonAvailable: Boolean;
{$ENDIF}

implementation

{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(ANDROID)}
var
  Loaded: Boolean = False;
  LoadOk: Boolean = False;
  TestOk, XIOk, RandROk, XkbCommonOk: Boolean;

function TryLoad(const Names: array of string): TLibHandle;
var
  I: Integer;
begin
  for I := Low(Names) to High(Names) do
  begin
    Result := LoadLibrary(Names[I]);
    if Result <> NilHandle then
      Exit;
  end;
  Result := NilHandle;
end;

function Bind(H: TLibHandle; const N: string; var Ok: Boolean): Pointer;
begin
  Result := GetProcedureAddress(H, N);
  if Result = nil then
    Ok := False;
end;

function KILoadX11: Boolean;
var
  Ok: Boolean;
  H: TLibHandle;
begin
  if Loaded then
    Exit(LoadOk);
  Loaded := True;
  H := TryLoad(['libX11.so.6', 'libX11.so']);
  if H = NilHandle then
    Exit(False);
  Ok := True;
  Pointer(XOpenDisplay) := Bind(H, 'XOpenDisplay', Ok);
  Pointer(XCloseDisplay) := Bind(H, 'XCloseDisplay', Ok);
  Pointer(XDefaultScreen) := Bind(H, 'XDefaultScreen', Ok);
  Pointer(XRootWindow) := Bind(H, 'XRootWindow', Ok);
  Pointer(XDisplayWidth) := Bind(H, 'XDisplayWidth', Ok);
  Pointer(XDisplayHeight) := Bind(H, 'XDisplayHeight', Ok);
  Pointer(XDefaultDepth) := Bind(H, 'XDefaultDepth', Ok);
  Pointer(XFlush) := Bind(H, 'XFlush', Ok);
  Pointer(XSync) := Bind(H, 'XSync', Ok);
  Pointer(XFree) := Bind(H, 'XFree', Ok);
  Pointer(XSetErrorHandler) := Bind(H, 'XSetErrorHandler', Ok);
  Pointer(XGetAtomName) := Bind(H, 'XGetAtomName', Ok);
  Pointer(XQueryPointer) := Bind(H, 'XQueryPointer', Ok);
  Pointer(XDisplayKeycodes) := Bind(H, 'XDisplayKeycodes', Ok);
  Pointer(XGetKeyboardMapping) := Bind(H, 'XGetKeyboardMapping', Ok);
  Pointer(XChangeKeyboardMapping) := Bind(H, 'XChangeKeyboardMapping', Ok);
  Pointer(XKeysymToKeycode) := Bind(H, 'XKeysymToKeycode', Ok);
  Pointer(XkbKeycodeToKeysym) := Bind(H, 'XkbKeycodeToKeysym', Ok);
  Pointer(XkbGetState) := Bind(H, 'XkbGetState', Ok);
  Pointer(XQueryExtension) := Bind(H, 'XQueryExtension', Ok);
  Pointer(XPending) := Bind(H, 'XPending', Ok);
  Pointer(XNextEvent) := Bind(H, 'XNextEvent', Ok);
  Pointer(XGetEventData) := Bind(H, 'XGetEventData', Ok);
  Pointer(XFreeEventData) := Bind(H, 'XFreeEventData', Ok);
  Pointer(XConnectionNumber) := Bind(H, 'XConnectionNumber', Ok);
  Pointer(XGrabKeyboard) := Bind(H, 'XGrabKeyboard', Ok);
  Pointer(XUngrabKeyboard) := Bind(H, 'XUngrabKeyboard', Ok);
  if not Ok then
    Exit(False);
  LoadOk := True;

  H := TryLoad(['libXtst.so.6', 'libXtst.so']);
  if H <> NilHandle then
  begin
    TestOk := True;
    Pointer(XTestQueryExtension) := Bind(H, 'XTestQueryExtension', TestOk);
    Pointer(XTestFakeMotionEvent) := Bind(H, 'XTestFakeMotionEvent', TestOk);
    Pointer(XTestFakeRelativeMotionEvent) := Bind(H, 'XTestFakeRelativeMotionEvent', TestOk);
    Pointer(XTestFakeButtonEvent) := Bind(H, 'XTestFakeButtonEvent', TestOk);
    Pointer(XTestFakeKeyEvent) := Bind(H, 'XTestFakeKeyEvent', TestOk);
  end;

  H := TryLoad(['libXi.so.6', 'libXi.so']);
  if H <> NilHandle then
  begin
    XIOk := True;
    Pointer(XIQueryVersion) := Bind(H, 'XIQueryVersion', XIOk);
    Pointer(XISelectEvents) := Bind(H, 'XISelectEvents', XIOk);
    Pointer(XIQueryDevice) := Bind(H, 'XIQueryDevice', XIOk);
    Pointer(XIFreeDeviceInfo) := Bind(H, 'XIFreeDeviceInfo', XIOk);
  end;

  H := TryLoad(['libXrandr.so.2', 'libXrandr.so']);
  if H <> NilHandle then
  begin
    RandROk := True;
    Pointer(XRRQueryVersion) := Bind(H, 'XRRQueryVersion', RandROk);
    Pointer(XRRGetMonitors) := Bind(H, 'XRRGetMonitors', RandROk);
    Pointer(XRRFreeMonitors) := Bind(H, 'XRRFreeMonitors', RandROk);
    Pointer(XRRGetScreenResourcesCurrent) := Bind(H, 'XRRGetScreenResourcesCurrent', RandROk);
    Pointer(XRRFreeScreenResources) := Bind(H, 'XRRFreeScreenResources', RandROk);
    Pointer(XRRGetOutputInfo) := Bind(H, 'XRRGetOutputInfo', RandROk);
    Pointer(XRRFreeOutputInfo) := Bind(H, 'XRRFreeOutputInfo', RandROk);
    Pointer(XRRGetCrtcInfo) := Bind(H, 'XRRGetCrtcInfo', RandROk);
    Pointer(XRRFreeCrtcInfo) := Bind(H, 'XRRFreeCrtcInfo', RandROk);
  end;

  H := TryLoad(['libxkbcommon.so.0', 'libxkbcommon.so']);
  if H <> NilHandle then
  begin
    XkbCommonOk := True;
    Pointer(xkb_keysym_to_utf32) := Bind(H, 'xkb_keysym_to_utf32', XkbCommonOk);
    Pointer(xkb_utf32_to_keysym) := Bind(H, 'xkb_utf32_to_keysym', XkbCommonOk);
  end;
  Result := True;
end;

function KIX11TestAvailable: Boolean;
begin
  Result := KILoadX11 and TestOk;
end;

function KIX11XIAvailable: Boolean;
begin
  Result := KILoadX11 and XIOk;
end;

function KIX11RandRAvailable: Boolean;
begin
  Result := KILoadX11 and RandROk;
end;

function KIX11XkbCommonAvailable: Boolean;
begin
  Result := KILoadX11 and XkbCommonOk;
end;
{$ENDIF}

end.
