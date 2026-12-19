{ KorgScreenLibrary - minimal dynamic bindings for Xlib, MIT-SHM, RandR.

  The libraries are loaded at runtime (dlopen), so programs using the
  library start on systems without X11 (pure Wayland, headless servers)
  and simply report the X11 backend as unsupported. Only the handful of
  entry points used by KorgScreenCaptureX11 are declared; structure
  layouts follow Xlib.h / XShm.h / Xrandr.h (C alignment). }
unit KorgScreenX11Api;

{$I ../../KorgScreen.inc}
{$PACKRECORDS C}

interface

{$IFDEF UNIX}
uses
  ctypes, dynlibs;

type
  PDisplay = Pointer;
  PVisual = Pointer;
  TXID = culong;
  TWindow = TXID;
  TDrawable = TXID;
  TAtom = culong;
  TTime = culong;
  TRROutput = TXID;
  TRRCrtc = TXID;
  TRRMode = TXID;
  TBool = cint;
  TStatus = cint;

  PXImage = ^TXImage;
  TXImageFuncs = record
    create_image: Pointer;
    destroy_image: function(img: PXImage): cint; cdecl;
    get_pixel: Pointer;
    put_pixel: Pointer;
    sub_image: Pointer;
    add_pixel: Pointer;
  end;
  TXImage = record
    width, height: cint;
    xoffset: cint;
    format: cint;
    data: PByte;
    byte_order: cint;
    bitmap_unit: cint;
    bitmap_bit_order: cint;
    bitmap_pad: cint;
    depth: cint;
    bytes_per_line: cint;
    bits_per_pixel: cint;
    red_mask: culong;
    green_mask: culong;
    blue_mask: culong;
    obdata: Pointer;
    f: TXImageFuncs;
  end;

  PXShmSegmentInfo = ^TXShmSegmentInfo;
  TXShmSegmentInfo = record
    shmseg: culong;
    shmid: cint;
    shmaddr: PByte;
    readOnly: TBool;
  end;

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

const
  ZPixmap = 2;
  LSBFirst = 0;
  AllPlanes = culong(not culong(0));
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
  XDefaultVisual: function(d: PDisplay; scr: cint): PVisual; cdecl;
  XDefaultDepth: function(d: PDisplay; scr: cint): cint; cdecl;
  XDisplayWidth: function(d: PDisplay; scr: cint): cint; cdecl;
  XDisplayHeight: function(d: PDisplay; scr: cint): cint; cdecl;
  XGetImage: function(d: PDisplay; dr: TDrawable; x, y: cint; w, h: cuint;
    plane_mask: culong; format: cint): PXImage; cdecl;
  XFree: function(p: Pointer): cint; cdecl;
  XSync: function(d: PDisplay; discard: TBool): cint; cdecl;
  XSetErrorHandler: function(h: TXErrorHandler): TXErrorHandler; cdecl;
  XGetAtomName: function(d: PDisplay; a: TAtom): PChar; cdecl;
  { libXext (MIT-SHM) }
  XShmQueryExtension: function(d: PDisplay): TBool; cdecl;
  XShmCreateImage: function(d: PDisplay; v: PVisual; depth: cuint; format: cint;
    data: PByte; info: PXShmSegmentInfo; w, h: cuint): PXImage; cdecl;
  XShmAttach: function(d: PDisplay; info: PXShmSegmentInfo): TBool; cdecl;
  XShmDetach: function(d: PDisplay; info: PXShmSegmentInfo): TBool; cdecl;
  XShmGetImage: function(d: PDisplay; dr: TDrawable; img: PXImage; x, y: cint;
    plane_mask: culong): TBool; cdecl;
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

{ Loads the libraries once. X11 is mandatory; Xext and Xrandr optional. }
function KSLoadX11: Boolean;
function KSX11ShmAvailable: Boolean;
function KSX11RandRAvailable: Boolean;
{$ENDIF}

implementation

{$IFDEF UNIX}
var
  Loaded: Boolean = False;
  LoadOk: Boolean = False;
  HX11, HXext, HXrandr: TLibHandle;
  ShmOk, RandROk: Boolean;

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

function KSLoadX11: Boolean;
var
  Ok: Boolean;
begin
  if Loaded then
    Exit(LoadOk);
  Loaded := True;
  HX11 := TryLoad(['libX11.so.6', 'libX11.so']);
  if HX11 = NilHandle then
    Exit(False);
  Ok := True;
  Pointer(XOpenDisplay) := Bind(HX11, 'XOpenDisplay', Ok);
  Pointer(XCloseDisplay) := Bind(HX11, 'XCloseDisplay', Ok);
  Pointer(XDefaultScreen) := Bind(HX11, 'XDefaultScreen', Ok);
  Pointer(XRootWindow) := Bind(HX11, 'XRootWindow', Ok);
  Pointer(XDefaultVisual) := Bind(HX11, 'XDefaultVisual', Ok);
  Pointer(XDefaultDepth) := Bind(HX11, 'XDefaultDepth', Ok);
  Pointer(XDisplayWidth) := Bind(HX11, 'XDisplayWidth', Ok);
  Pointer(XDisplayHeight) := Bind(HX11, 'XDisplayHeight', Ok);
  Pointer(XGetImage) := Bind(HX11, 'XGetImage', Ok);
  Pointer(XFree) := Bind(HX11, 'XFree', Ok);
  Pointer(XSync) := Bind(HX11, 'XSync', Ok);
  Pointer(XSetErrorHandler) := Bind(HX11, 'XSetErrorHandler', Ok);
  Pointer(XGetAtomName) := Bind(HX11, 'XGetAtomName', Ok);
  if not Ok then
    Exit(False);
  LoadOk := True;

  HXext := TryLoad(['libXext.so.6', 'libXext.so']);
  if HXext <> NilHandle then
  begin
    ShmOk := True;
    Pointer(XShmQueryExtension) := Bind(HXext, 'XShmQueryExtension', ShmOk);
    Pointer(XShmCreateImage) := Bind(HXext, 'XShmCreateImage', ShmOk);
    Pointer(XShmAttach) := Bind(HXext, 'XShmAttach', ShmOk);
    Pointer(XShmDetach) := Bind(HXext, 'XShmDetach', ShmOk);
    Pointer(XShmGetImage) := Bind(HXext, 'XShmGetImage', ShmOk);
  end;

  HXrandr := TryLoad(['libXrandr.so.2', 'libXrandr.so']);
  if HXrandr <> NilHandle then
  begin
    RandROk := True;
    Pointer(XRRQueryVersion) := Bind(HXrandr, 'XRRQueryVersion', RandROk);
    Pointer(XRRGetMonitors) := Bind(HXrandr, 'XRRGetMonitors', RandROk);
    Pointer(XRRFreeMonitors) := Bind(HXrandr, 'XRRFreeMonitors', RandROk);
    Pointer(XRRGetScreenResourcesCurrent) := Bind(HXrandr, 'XRRGetScreenResourcesCurrent', RandROk);
    Pointer(XRRFreeScreenResources) := Bind(HXrandr, 'XRRFreeScreenResources', RandROk);
    Pointer(XRRGetOutputInfo) := Bind(HXrandr, 'XRRGetOutputInfo', RandROk);
    Pointer(XRRFreeOutputInfo) := Bind(HXrandr, 'XRRFreeOutputInfo', RandROk);
    Pointer(XRRGetCrtcInfo) := Bind(HXrandr, 'XRRGetCrtcInfo', RandROk);
    Pointer(XRRFreeCrtcInfo) := Bind(HXrandr, 'XRRFreeCrtcInfo', RandROk);
  end;
  Result := True;
end;

function KSX11ShmAvailable: Boolean;
begin
  Result := KSLoadX11 and ShmOk;
end;

function KSX11RandRAvailable: Boolean;
begin
  Result := KSLoadX11 and RandROk;
end;
{$ENDIF}

end.
