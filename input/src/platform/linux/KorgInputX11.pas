{ KorgInputLibrary - Linux / X11 backends.

  Injection ('x11', XTest extension):
  * pointer: XTestFakeMotionEvent on root coordinates. The X11 root
    window IS the virtual desktop: RandR monitor positions are
    root-relative, exactly as reported by KorgScreenLibrary's X11 backend;
  * buttons 1/2/3, side buttons 8/9, wheel = buttons 4/5 (vertical) and
    6/7 (horizontal), fractional deltas accumulated into notches;
  * physical keys: X11 keycode = evdev code + 8 (evdev XKB rules, the
    default of Xorg and Xwayland);
  * logical keys: the keycode that produces the character at level 1 of
    the CURRENT XKB group;
  * text: for every code point the keysym is bound temporarily to a
    spare keycode (XChangeKeyboardMapping), pressed and released; spare
    keycodes are rotated and restored on Close.

  Capture ('x11', XInput 2 raw events on the root window): key / button
  / motion events of every slave device, without grabbing the keyboard
  (other applications keep working). Events produced by the XTEST
  devices (our own injection) are skipped when IgnoreInjected is set.

  Monitor enumeration: RandR 1.5 XRRGetMonitors with the same stable IDs
  as KorgScreenLibrary (FNV-1a of 'x11:' + monitor name).

  Limitations: see docs/PLATFORMS.md (Wayland, Scroll Lock state, dead
  keys / input methods during capture). }
unit KorgInputX11;

{$I ../../KorgInput.inc}

interface

{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(ANDROID)}
uses
  SysUtils, Classes, SyncObjs, ctypes, BaseUnix, KorgInputTypes, KorgInputEvents,
  KorgInputManager, KorgInputUnicode, KorgInputX11Api;

type
  TKIX11InjectBackend = class(TKIInjectBackend)
  private
    FDisplay: PDisplay;
    FScreen: cint;
    FRoot: TWindow;
    FMinKC, FMaxKC: cint;
    FSpare: array of TKeyCode;
    FSpareSym: array of TKeySym;
    FSpareNext: Integer;
    FWheelV, FWheelH: Integer;
    FLock: TCriticalSection;
    procedure FindSpareKeycodes;
    procedure RestoreSpareKeycodes;
    function PressKeycode(KC: TKeyCode; Down: Boolean): Boolean;
    function CurrentState(out Group, Mods: Integer): Boolean;
    function FindKeycodeInGroup(Sym: TKeySym; Group: Integer; out KC: TKeyCode;
      out Level: Integer): Boolean;
    function TypeKeysym(Sym: TKeySym): Boolean;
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
    procedure Flush; override;
    function NativeAutoRepeat: Boolean; override;
  end;

  TKIX11CaptureBackend = class(TKICaptureBackend)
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

{ Helpers (exported for tests and tools). }
function KIX11EnumMonitors(D: PDisplay; Root: TWindow; Screen: cint): TKIMonitorInfoArray;
function KIKeysymToUnicode(Sym: TKeySym): LongWord;
function KIUnicodeToKeysym(CP: LongWord): TKeySym;
{ True when running inside a Wayland session (XTest then reaches only
  X11 clients through Xwayland). }
function KIIsWaylandSession: Boolean;
{ True when another client holds an active keyboard grab (screen locker,
  open menu, games...): injected keys then go to that client. Useful for
  diagnostics and to avoid typing into a lock screen during tests. }
function KIX11KeyboardGrabbedByOther: Boolean;
{$ENDIF}

implementation

{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(ANDROID)}
uses
  KorgInputKeyboard, KorgInputMouse, KorgInputCoordinates;

{ ---- X error handling: errors are counted, never fatal ---- }

var
  ErrLock: TCriticalSection;
  ErrCount: Integer = 0;

function IgnoreErrors(d: PDisplay; e: PXErrorEvent): cint; cdecl;
begin
  Inc(ErrCount);
  Result := 0;
end;

procedure InstallErrorHandler;
begin
  ErrLock.Enter;
  try
    XSetErrorHandler(@IgnoreErrors);
  finally
    ErrLock.Leave;
  end;
end;

function KIIsWaylandSession: Boolean;
begin
  Result := (GetEnvironmentVariable('XDG_SESSION_TYPE') = 'wayland') or
    ((GetEnvironmentVariable('WAYLAND_DISPLAY') <> '') and
     (GetEnvironmentVariable('XDG_SESSION_TYPE') <> 'x11'));
end;

function KIX11KeyboardGrabbedByOther: Boolean;
const
  GrabModeAsync = 1;
  AlreadyGrabbed = 1;
var
  D: PDisplay;
begin
  Result := False;
  if not KILoadX11 then
    Exit;
  D := XOpenDisplay(nil);
  if D = nil then
    Exit;
  try
    if XGrabKeyboard(D, XRootWindow(D, XDefaultScreen(D)), 0, GrabModeAsync,
      GrabModeAsync, 0) = AlreadyGrabbed then
      Result := True
    else
      XUngrabKeyboard(D, 0);
  finally
    XCloseDisplay(D);
  end;
end;

{ ---- keysyms ---- }

function KIKeysymToUnicode(Sym: TKeySym): LongWord;
begin
  if Sym = NoSymbol then
    Exit(0);
  if KIX11XkbCommonAvailable then
    Exit(xkb_keysym_to_utf32(cuint32(Sym)));
  case Sym of
    $20..$7E, $A0..$FF: Result := Sym;
    $01000100..$0110FFFF: Result := Sym - $01000000;
    $FF08: Result := 8;
    $FF09: Result := 9;
    $FF0D, $FF8D: Result := 13;
    $FF1B: Result := 27;
    $FFFF: Result := 127;
    $FFB0..$FFB9: Result := Ord('0') + (Sym - $FFB0);
    $FFAA: Result := Ord('*');
    $FFAB: Result := Ord('+');
    $FFAD: Result := Ord('-');
    $FFAE: Result := Ord('.');
    $FFAF: Result := Ord('/');
    $FF80: Result := 32;
  else
    Result := 0;
  end;
end;

function KIUnicodeToKeysym(CP: LongWord): TKeySym;
begin
  case CP of
    8: Exit($FF08);
    9: Exit($FF09);
    10, 13: Exit($FF0D);
    27: Exit($FF1B);
    127: Exit($FFFF);
  end;
  if KIX11XkbCommonAvailable then
  begin
    Result := xkb_utf32_to_keysym(CP);
    if Result <> NoSymbol then
      Exit;
  end;
  if ((CP >= $20) and (CP <= $7E)) or ((CP >= $A0) and (CP <= $FF)) then
    Result := CP
  else
    Result := $01000000 + CP;
end;

{ ---- monitors ---- }

function KIX11EnumMonitors(D: PDisplay; Root: TWindow; Screen: cint): TKIMonitorInfoArray;
var
  N, I: cint;
  Mons, P: PXRRMonitorInfo;
  NamePtr: PChar;
  Name: string;
  Res: PXRRScreenResources;
  OutInfo: PXRROutputInfo;
  Crtc: PXRRCrtcInfo;
  Major, Minor: cint;
  Info: TKIMonitorInfo;
begin
  Result := nil;
  if KIX11RandRAvailable then
  begin
    Major := 0;
    Minor := 0;
    if (XRRQueryVersion(D, @Major, @Minor) <> 0) and
      ((Major > 1) or ((Major = 1) and (Minor >= 5))) then
    begin
      N := 0;
      Mons := XRRGetMonitors(D, Root, 1, @N);
      if Mons <> nil then
      begin
        Res := XRRGetScreenResourcesCurrent(D, Root);
        SetLength(Result, N);
        for I := 0 to N - 1 do
        begin
          P := Mons + I;
          NamePtr := XGetAtomName(D, P^.name);
          if NamePtr <> nil then
          begin
            Name := StrPas(NamePtr);
            XFree(NamePtr);
          end
          else
            Name := Format('monitor-%d', [I]);
          Info := KIMonitor(KIStableID('x11:' + Name), P^.x, P^.y, P^.width, P^.height,
            P^.primary <> 0, Name);
          Info.BitsPerPixel := XDefaultDepth(D, Screen);
          if (Res <> nil) and (P^.noutput > 0) then
          begin
            OutInfo := XRRGetOutputInfo(D, Res, P^.outputs[0]);
            if OutInfo <> nil then
            begin
              if OutInfo^.crtc <> 0 then
              begin
                Crtc := XRRGetCrtcInfo(D, Res, OutInfo^.crtc);
                if Crtc <> nil then
                begin
                  case Crtc^.rotation and $0F of
                    RR_Rotate_90: Info.Orientation := kioPortrait;
                    RR_Rotate_180: Info.Orientation := kioLandscapeFlipped;
                    RR_Rotate_270: Info.Orientation := kioPortraitFlipped;
                  else
                    Info.Orientation := kioLandscape;
                  end;
                  XRRFreeCrtcInfo(Crtc);
                end;
              end;
              XRRFreeOutputInfo(OutInfo);
            end;
          end;
          Result[I] := Info;
        end;
        if Res <> nil then
          XRRFreeScreenResources(Res);
        XRRFreeMonitors(Mons);
      end;
    end;
  end;
  if Length(Result) = 0 then
  begin
    SetLength(Result, 1);
    Result[0] := KIMonitor(KIStableID('x11:screen0'), 0, 0,
      XDisplayWidth(D, Screen), XDisplayHeight(D, Screen), True, 'screen0');
    Result[0].BitsPerPixel := XDefaultDepth(D, Screen);
  end;
  for I := High(Result) downto 0 do
    if (Result[I].Width <= 0) or (Result[I].Height <= 0) then
      Delete(Result, I, 1);
  KIMakeIDsUnique(Result);
end;

{ ---- TKIX11InjectBackend ---- }

var
  SupportChecked: Boolean = False;
  SupportResult: Boolean = False;

constructor TKIX11InjectBackend.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TKIX11InjectBackend.Destroy;
begin
  inherited Destroy;   // closes
  FLock.Free;
end;

class function TKIX11InjectBackend.BackendName: string;
begin
  Result := 'x11';
end;

class function TKIX11InjectBackend.IsSupported: Boolean;
var
  D: PDisplay;
  A, B, C, E: cint;
begin
  if SupportChecked then
    Exit(SupportResult);
  SupportChecked := True;
  SupportResult := False;
  if KIIsWaylandSession and (GetEnvironmentVariable('KORG_INPUT_FORCE_X11') <> '1') then
    Exit;
  if not KIX11TestAvailable then
    Exit;
  D := XOpenDisplay(nil);
  if D = nil then
    Exit;
  SupportResult := XTestQueryExtension(D, @A, @B, @C, @E) <> 0;
  XCloseDisplay(D);
  Result := SupportResult;
end;

function TKIX11InjectBackend.Platform: TKIPlatform;
begin
  Result := kipLinuxX11;
end;

function TKIX11InjectBackend.Capabilities: TKIBackendCaps;
begin
  Result := [kbcAbsoluteMove, kbcRelativeMove, kbcButtons, kbcSideButtons, kbcWheel,
    kbcHWheel, kbcPhysicalKeys, kbcLogicalKeys, kbcUnicodeText, kbcLockState,
    kbcMonitorEnum, kbcCursorPos];
end;

procedure TKIX11InjectBackend.Open;
var
  A, B, C, E: cint;
begin
  if FOpened then
    Exit;
  if not KIX11TestAvailable then
    raise EKIBackendUnavailable.Create('libX11 / libXtst not available');
  FDisplay := XOpenDisplay(nil);
  if FDisplay = nil then
    raise EKIBackendUnavailable.Create('Cannot open X display (DISPLAY not set?)');
  if XTestQueryExtension(FDisplay, @A, @B, @C, @E) = 0 then
  begin
    XCloseDisplay(FDisplay);
    FDisplay := nil;
    raise EKIBackendUnavailable.Create('XTEST extension not available');
  end;
  InstallErrorHandler;
  FScreen := XDefaultScreen(FDisplay);
  FRoot := XRootWindow(FDisplay, FScreen);
  XDisplayKeycodes(FDisplay, @FMinKC, @FMaxKC);
  FindSpareKeycodes;
  FWheelV := 0;
  FWheelH := 0;
  inherited Open;
end;

procedure TKIX11InjectBackend.Close;
begin
  if FDisplay <> nil then
  begin
    RestoreSpareKeycodes;
    XSync(FDisplay, 0);
    XCloseDisplay(FDisplay);
    FDisplay := nil;
  end;
  inherited Close;
end;

procedure TKIX11InjectBackend.FindSpareKeycodes;
var
  Syms: PKeySym;
  PerKC, I, J: cint;
  Empty: Boolean;
begin
  FSpare := nil;
  PerKC := 0;
  Syms := XGetKeyboardMapping(FDisplay, FMinKC, FMaxKC - FMinKC + 1, @PerKC);
  if Syms = nil then
    Exit;
  { Highest unused keycodes first (keycodes > 255 do not exist in core X). }
  for I := FMaxKC downto FMinKC do
  begin
    Empty := True;
    for J := 0 to PerKC - 1 do
      if Syms[(I - FMinKC) * PerKC + J] <> NoSymbol then
      begin
        Empty := False;
        Break;
      end;
    if Empty then
    begin
      SetLength(FSpare, Length(FSpare) + 1);
      FSpare[High(FSpare)] := I;
      if Length(FSpare) = 4 then
        Break;
    end;
  end;
  XFree(Syms);
  SetLength(FSpareSym, Length(FSpare));
  for I := 0 to High(FSpareSym) do
    FSpareSym[I] := NoSymbol;
  FSpareNext := 0;
end;

procedure TKIX11InjectBackend.RestoreSpareKeycodes;
var
  I: Integer;
  Syms: array[0..1] of TKeySym;
begin
  Syms[0] := NoSymbol;
  Syms[1] := NoSymbol;
  for I := 0 to High(FSpare) do
    if FSpareSym[I] <> NoSymbol then
    begin
      XChangeKeyboardMapping(FDisplay, FSpare[I], 2, @Syms[0], 1);
      FSpareSym[I] := NoSymbol;
    end;
end;

function TKIX11InjectBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
begin
  M := nil;
  if FDisplay = nil then
    Exit(False);
  FLock.Enter;
  try
    M := KIX11EnumMonitors(FDisplay, FRoot, FScreen);
  finally
    FLock.Leave;
  end;
  Result := Length(M) > 0;
end;

function TKIX11InjectBackend.GetCursorPos(out X, Y: Integer): Boolean;
var
  R, C: TWindow;
  RX, RY, WX, WY: cint;
  Mask: cuint;
begin
  X := 0;
  Y := 0;
  if FDisplay = nil then
    Exit(False);
  FLock.Enter;
  try
    Result := XQueryPointer(FDisplay, FRoot, @R, @C, @RX, @RY, @WX, @WY, @Mask) <> 0;
  finally
    FLock.Leave;
  end;
  if Result then
  begin
    X := RX;
    Y := RY;
  end;
end;

function TKIX11InjectBackend.CurrentState(out Group, Mods: Integer): Boolean;
var
  S: TXkbStateRec;
begin
  S := Default(TXkbStateRec);
  Result := XkbGetState(FDisplay, XkbUseCoreKbd, @S) = 0;
  if Result then
  begin
    Group := S.group;
    Mods := S.mods;
  end
  else
  begin
    Group := 0;
    Mods := 0;
  end;
end;

function TKIX11InjectBackend.GetLockState(out Locks: TKIModifiers): Boolean;
var
  S: TXkbStateRec;
begin
  Locks := [];
  if FDisplay = nil then
    Exit(False);
  S := Default(TXkbStateRec);
  FLock.Enter;
  try
    Result := XkbGetState(FDisplay, XkbUseCoreKbd, @S) = 0;
  finally
    FLock.Leave;
  end;
  if Result then
  begin
    if (S.locked_mods and LockMask) <> 0 then
      Include(Locks, kmCapsLock);
    { Num_Lock is bound to Mod2 by every standard XKB configuration. }
    if (S.locked_mods and Mod2Mask) <> 0 then
      Include(Locks, kmNumLock);
  end;
end;

function TKIX11InjectBackend.MoveTo(X, Y: Integer): Boolean;
begin
  if FDisplay = nil then
    Exit(False);
  FLock.Enter;
  try
    Result := XTestFakeMotionEvent(FDisplay, FScreen, X, Y, 0) <> 0;
  finally
    FLock.Leave;
  end;
end;

function TKIX11InjectBackend.MoveBy(DX, DY: Integer): Boolean;
begin
  if FDisplay = nil then
    Exit(False);
  FLock.Enter;
  try
    Result := XTestFakeRelativeMotionEvent(FDisplay, DX, DY, 0) <> 0;
  finally
    FLock.Leave;
  end;
end;

function TKIX11InjectBackend.Button(B: TKIMouseButton; Down: Boolean): Boolean;
var
  N: Integer;
begin
  N := KIButtonToX11(B);
  if (FDisplay = nil) or (N = 0) then
    Exit(False);
  FLock.Enter;
  try
    Result := XTestFakeButtonEvent(FDisplay, N, Ord(Down), 0) <> 0;
  finally
    FLock.Leave;
  end;
end;

function TKIX11InjectBackend.Wheel(Delta: Integer; Horizontal: Boolean): Boolean;
var
  Acc: TKIWheelAccumulator;
  Notches, I, Btn: Integer;
begin
  if FDisplay = nil then
    Exit(False);
  FLock.Enter;
  try
    if Horizontal then
      Acc.Rest := FWheelH
    else
      Acc.Rest := FWheelV;
    Notches := Acc.Add(Delta);
    if Horizontal then
      FWheelH := Acc.Rest
    else
      FWheelV := Acc.Rest;
    if Horizontal then
    begin
      if Notches > 0 then Btn := 7 else Btn := 6;
    end
    else if Notches > 0 then
      Btn := 4
    else
      Btn := 5;
    Result := True;
    for I := 1 to Abs(Notches) do
      Result := (XTestFakeButtonEvent(FDisplay, Btn, 1, 0) <> 0) and
        (XTestFakeButtonEvent(FDisplay, Btn, 0, 0) <> 0) and Result;
  finally
    FLock.Leave;
  end;
end;

function TKIX11InjectBackend.PressKeycode(KC: TKeyCode; Down: Boolean): Boolean;
begin
  Result := (KC >= FMinKC) and (KC <= FMaxKC) and
    (XTestFakeKeyEvent(FDisplay, KC, Ord(Down), 0) <> 0);
end;

function TKIX11InjectBackend.Key(KeyCode: LongWord; Down: Boolean): Boolean;
var
  Ev: Word;
begin
  Ev := KIKeyToEvdev(KeyCode);
  if (FDisplay = nil) or (Ev = 0) or (Ev + 8 > 255) then
    Exit(False);
  FLock.Enter;
  try
    Result := PressKeycode(Ev + 8, Down);
  finally
    FLock.Leave;
  end;
end;

function TKIX11InjectBackend.FindKeycodeInGroup(Sym: TKeySym; Group: Integer;
  out KC: TKeyCode; out Level: Integer): Boolean;
var
  I, L: Integer;
begin
  for L := 0 to 1 do
    for I := FMinKC to FMaxKC do
      if XkbKeycodeToKeysym(FDisplay, I, Group, L) = Sym then
      begin
        KC := I;
        Level := L;
        Exit(True);
      end;
  KC := 0;
  Level := 0;
  Result := False;
end;

function TKIX11InjectBackend.LogicalKey(Logical: LongWord; Down: Boolean;
  out UsedKey: LongWord): Boolean;
var
  Group, Mods, Level: Integer;
  KC: TKeyCode;
begin
  if (FDisplay = nil) or not KILogicalIsChar(Logical) then
    Exit(inherited LogicalKey(Logical, Down, UsedKey));
  FLock.Enter;
  try
    CurrentState(Group, Mods);
    { Level 1 only: the shortcut modifiers come from the sender. }
    if FindKeycodeInGroup(KIUnicodeToKeysym(Logical), Group, KC, Level) and (Level = 0) then
    begin
      UsedKey := KIKeyFromEvdev(KC - 8);
      Result := (UsedKey <> 0) and PressKeycode(KC, Down);
      Exit;
    end;
  finally
    FLock.Leave;
  end;
  { Not on this layout at level 1: physical fallback in the receiver. }
  UsedKey := 0;
  Result := False;
end;

function TKIX11InjectBackend.TypeKeysym(Sym: TKeySym): Boolean;
var
  Group, Mods, Level, I: Integer;
  KC: TKeyCode;
  Syms: array[0..1] of TKeySym;
  ShiftKC: TKeyCode;
begin
  CurrentState(Group, Mods);
  { 1) Already on the keyboard in the current group with compatible
       Shift state: press it (no mapping change). }
  if FindKeycodeInGroup(Sym, Group, KC, Level) and
    ((Mods and (ControlMask or Mod1Mask or Mod4Mask or Mod5Mask or LockMask)) = 0) then
  begin
    if (Level = 0) and ((Mods and ShiftMask) = 0) then
      Exit(PressKeycode(KC, True) and PressKeycode(KC, False));
    if (Level = 1) and ((Mods and ShiftMask) = 0) then
    begin
      ShiftKC := KIKeyToEvdev(KIK_SHIFTLEFT) + 8;
      Result := PressKeycode(ShiftKC, True);
      Result := PressKeycode(KC, True) and PressKeycode(KC, False) and Result;
      PressKeycode(ShiftKC, False);
      Exit;
    end;
  end;
  { 2) Bind the keysym to a spare keycode (both levels, so Shift held by
       the remote user does not change it). }
  if Length(FSpare) = 0 then
    Exit(False);
  I := -1;
  for Level := 0 to High(FSpare) do
    if FSpareSym[Level] = Sym then
      I := Level;
  if I < 0 then
  begin
    I := FSpareNext;
    FSpareNext := (FSpareNext + 1) mod Length(FSpare);
    Syms[0] := Sym;
    Syms[1] := Sym;
    XChangeKeyboardMapping(FDisplay, FSpare[I], 2, @Syms[0], 1);
    FSpareSym[I] := Sym;
    XSync(FDisplay, 0);
  end;
  Result := PressKeycode(FSpare[I], True) and PressKeycode(FSpare[I], False);
  XSync(FDisplay, 0);
end;

function TKIX11InjectBackend.Text(const CPs: TKICodePoints): Boolean;
var
  I: Integer;
begin
  if FDisplay = nil then
    Exit(False);
  Result := True;
  FLock.Enter;
  try
    for I := 0 to High(CPs) do
      if not TypeKeysym(KIUnicodeToKeysym(CPs[I])) then
        Result := False;
  finally
    FLock.Leave;
  end;
end;

procedure TKIX11InjectBackend.Flush;
begin
  if FDisplay <> nil then
  begin
    FLock.Enter;
    try
      XFlush(FDisplay);
    finally
      FLock.Leave;
    end;
  end;
end;

function TKIX11InjectBackend.NativeAutoRepeat: Boolean;
begin
  { The X server auto-repeats keys held through XTest. }
  Result := True;
end;

{ ---- capture thread ---- }

type
  TX11CaptureThread = class(TThread)
  private
    FOwner: TKIX11CaptureBackend;
    FDisplay: PDisplay;
    FRoot: TWindow;
    FScreen: cint;
    FXIOpcode: cint;
    FDevices: array of record
      ID: cint;
      Master: Boolean;
      XTest: Boolean;
    end;
    FHeld: TKIModifiers;
    FLastX, FLastY: Integer;
    FHasPos: Boolean;
    procedure RefreshDevices;
    function Skip(DeviceID: cint): Boolean;
    procedure HandleRaw(R: PXIRawEvent);
    procedure EmitKey(KC: cint; Down: Boolean);
    procedure EmitPointer;
  protected
    procedure Execute; override;
  public
    Error: string;
    Ready: TEvent;
    constructor Create(AOwner: TKIX11CaptureBackend);
    destructor Destroy; override;
  end;

constructor TX11CaptureThread.Create(AOwner: TKIX11CaptureBackend);
begin
  FOwner := AOwner;
  Ready := TEvent.Create(nil, True, False, '');
  inherited Create(False);
end;

destructor TX11CaptureThread.Destroy;
begin
  Ready.Free;
  inherited Destroy;
end;

procedure TX11CaptureThread.RefreshDevices;
var
  Info, P: PXIDeviceInfo;
  N, I: cint;
  Name: string;
begin
  FDevices := nil;
  N := 0;
  Info := XIQueryDevice(FDisplay, XIAllDevices, @N);
  if Info = nil then
    Exit;
  SetLength(FDevices, N);
  for I := 0 to N - 1 do
  begin
    P := Info + I;
    Name := StrPas(P^.name);
    FDevices[I].ID := P^.deviceid;
    FDevices[I].Master := P^.use in [XIMasterPointer, XIMasterKeyboard];
    FDevices[I].XTest := Pos('XTEST', UpperCase(Name)) > 0;
  end;
  XIFreeDeviceInfo(Info);
end;

function TX11CaptureThread.Skip(DeviceID: cint): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(FDevices) do
    if FDevices[I].ID = DeviceID then
      Exit(FDevices[I].Master or (FDevices[I].XTest and FOwner.IgnoreInjected));
  Result := False;
end;

procedure TX11CaptureThread.EmitKey(KC: cint; Down: Boolean);
var
  K: TKIKeyboardEvent;
  S: TXkbStateRec;
  Level, Group: Integer;
  Sym, BaseSym: TKeySym;
  M: TKIModifier;
  CP, CP1: LongWord;
  IsLetter: Boolean;
begin
  K := Default(TKIKeyboardEvent);
  if Down then
    K.EventType := kkeKeyDown
  else
    K.EventType := kkeKeyUp;
  K.NativeCode := KC;
  K.SourcePlatform := kipLinuxX11;
  K.KeyCode := KIKeyFromEvdev(KC - 8);
  if K.KeyCode = 0 then
    Exit;     // key without HID equivalent
  K.ScanCode := KIKeyToScanCode(K.KeyCode);
  K.IsExtended := KIKeyIsExtended(K.KeyCode);
  S := Default(TXkbStateRec);
  XkbGetState(FDisplay, XkbUseCoreKbd, @S);
  Group := S.group;
  BaseSym := XkbKeycodeToKeysym(FDisplay, KC, Group, 0);
  CP := KIKeysymToUnicode(BaseSym);
  if (CP >= 32) and (CP <> 127) then
    K.VirtualKeyCode := KILowerCodePoint(CP)
  else
    K.VirtualKeyCode := KILogicalNamed(K.KeyCode);
  if Down then
  begin
    { Level: Shift xor (CapsLock for letters), + 2 with ISO_Level3 (Mod5). }
    CP1 := KIKeysymToUnicode(XkbKeycodeToKeysym(FDisplay, KC, Group, 1));
    IsLetter := (CP1 <> CP) and (KILowerCodePoint(CP1) = CP);
    Level := Ord(((S.mods and ShiftMask) <> 0) xor (((S.mods and LockMask) <> 0) and IsLetter));
    if (S.mods and Mod5Mask) <> 0 then
      Inc(Level, 2);
    Sym := XkbKeycodeToKeysym(FDisplay, KC, Group, Level);
    if Sym = NoSymbol then
      Sym := BaseSym;
    CP := KIKeysymToUnicode(Sym);
    if (CP >= 32) and (CP <> 127) then
      K.UnicodeCodePoint := CP;
  end;
  if KIModifierOfKey(K.KeyCode, M) and not KIIsLockKey(K.KeyCode) then
    if Down then
      Include(FHeld, M)
    else
      Exclude(FHeld, M);
  K.Modifiers := FHeld;
  if (S.locked_mods and LockMask) <> 0 then Include(K.Modifiers, kmCapsLock);
  if (S.locked_mods and Mod2Mask) <> 0 then Include(K.Modifiers, kmNumLock);
  K.Timestamp := KINowMicros;
  FOwner.Deliver(KIKeyInputEvent(K));
end;

procedure TX11CaptureThread.EmitPointer;
var
  R, C: TWindow;
  RX, RY, WX, WY: cint;
  Mask: cuint;
  M: TKIMouseEvent;
begin
  if XQueryPointer(FDisplay, FRoot, @R, @C, @RX, @RY, @WX, @WY, @Mask) = 0 then
    Exit;
  if FHasPos and (RX = FLastX) and (RY = FLastY) then
    Exit;
  FLastX := RX;
  FLastY := RY;
  FHasPos := True;
  M := KIMouseEvent(kmeMove, RX, RY);
  M.Timestamp := KINowMicros;
  FOwner.Deliver(KIMouseInputEvent(M));
end;

procedure TX11CaptureThread.HandleRaw(R: PXIRawEvent);
var
  M: TKIMouseEvent;
  B: TKIMouseButton;
begin
  if Skip(R^.deviceid) then
    Exit;
  case R^.evtype of
    XI_RawKeyPress: EmitKey(R^.detail, True);
    XI_RawKeyRelease: EmitKey(R^.detail, False);
    XI_RawMotion: EmitPointer;
    XI_RawButtonPress, XI_RawButtonRelease:
      begin
        case R^.detail of
          4..7:
            begin
              if R^.evtype = XI_RawButtonRelease then
                Exit;
              if R^.detail in [4, 5] then
                M := KIMouseEvent(kmeWheel, FLastX, FLastY)
              else
                M := KIMouseEvent(kmeHWheel, FLastX, FLastY);
              if R^.detail in [4, 7] then
                M.WheelDelta := KI_WHEEL_DELTA
              else
                M.WheelDelta := -KI_WHEEL_DELTA;
            end;
        else
          if not KIButtonFromX11(R^.detail, B) then
            Exit;
          EmitPointer;
          if R^.evtype = XI_RawButtonPress then
            M := KIMouseEvent(kmeButtonDown, FLastX, FLastY, B)
          else
            M := KIMouseEvent(kmeButtonUp, FLastX, FLastY, B);
        end;
        M.Modifiers := FHeld;
        M.Timestamp := KINowMicros;
        FOwner.Deliver(KIMouseInputEvent(M));
      end;
  end;
end;

procedure TX11CaptureThread.Execute;
var
  Ev, Err, Major, Minor: cint;
  MaskBytes: array[0..3] of cuchar;
  Mask: TXIEventMask;
  E: TXEvent;
  FDS: TFDSet;
  TV: TTimeVal;
  Fd: cint;
begin
  try
    FDisplay := XOpenDisplay(nil);
    if FDisplay = nil then
      raise EKIBackendUnavailable.Create('Cannot open X display');
    try
      if XQueryExtension(FDisplay, 'XInputExtension', @FXIOpcode, @Ev, @Err) = 0 then
        raise EKIBackendUnavailable.Create('XInput extension not available');
      Major := 2;
      Minor := 0;
      if XIQueryVersion(FDisplay, @Major, @Minor) <> 0 then
        raise EKIBackendUnavailable.Create('XInput 2 not supported by the server');
      FScreen := XDefaultScreen(FDisplay);
      FRoot := XRootWindow(FDisplay, FScreen);
      FillChar(MaskBytes, SizeOf(MaskBytes), 0);
      { bit n of the mask = event type n }
      MaskBytes[XI_HierarchyChanged shr 3] := MaskBytes[XI_HierarchyChanged shr 3] or (1 shl (XI_HierarchyChanged and 7));
      MaskBytes[XI_RawKeyPress shr 3] := MaskBytes[XI_RawKeyPress shr 3] or (1 shl (XI_RawKeyPress and 7));
      MaskBytes[XI_RawKeyRelease shr 3] := MaskBytes[XI_RawKeyRelease shr 3] or (1 shl (XI_RawKeyRelease and 7));
      MaskBytes[XI_RawButtonPress shr 3] := MaskBytes[XI_RawButtonPress shr 3] or (1 shl (XI_RawButtonPress and 7));
      MaskBytes[XI_RawButtonRelease shr 3] := MaskBytes[XI_RawButtonRelease shr 3] or (1 shl (XI_RawButtonRelease and 7));
      MaskBytes[XI_RawMotion shr 3] := MaskBytes[XI_RawMotion shr 3] or (1 shl (XI_RawMotion and 7));
      Mask.deviceid := XIAllDevices;
      Mask.mask_len := SizeOf(MaskBytes);
      Mask.mask := @MaskBytes[0];
      XISelectEvents(FDisplay, FRoot, @Mask, 1);
      RefreshDevices;
      XSync(FDisplay, 0);
      EmitPointer;
      Ready.SetEvent;
      Fd := XConnectionNumber(FDisplay);
      while not Terminated do
      begin
        if XPending(FDisplay) = 0 then
        begin
          fpFD_ZERO(FDS);
          fpFD_SET(Fd, FDS);
          TV.tv_sec := 0;
          TV.tv_usec := 50000;
          fpSelect(Fd + 1, @FDS, nil, nil, @TV);
          Continue;
        end;
        XNextEvent(FDisplay, @E);
        if (E.xcookie._type = GenericEvent) and (E.xcookie.extension = FXIOpcode) and
          (XGetEventData(FDisplay, @E.xcookie) <> 0) then
        begin
          try
            if E.xcookie.evtype = XI_HierarchyChanged then
              RefreshDevices
            else
              HandleRaw(PXIRawEvent(E.xcookie.data));
          finally
            XFreeEventData(FDisplay, @E.xcookie);
          end;
        end;
      end;
    finally
      XCloseDisplay(FDisplay);
      FDisplay := nil;
    end;
  except
    on Ex: Exception do
    begin
      Error := Ex.Message;
      Ready.SetEvent;
    end;
  end;
end;

{ ---- TKIX11CaptureBackend ---- }

class function TKIX11CaptureBackend.BackendName: string;
begin
  Result := 'x11';
end;

class function TKIX11CaptureBackend.IsSupported: Boolean;
begin
  Result := TKIX11InjectBackend.IsSupported and KIX11XIAvailable;
end;

function TKIX11CaptureBackend.Platform: TKIPlatform;
begin
  Result := kipLinuxX11;
end;

procedure TKIX11CaptureBackend.Start(ACallback: TKIEventCallback);
var
  T: TX11CaptureThread;
  Err: string;
begin
  if FRunning then
    Exit;
  if not KIX11XIAvailable then
    raise EKIBackendUnavailable.Create('libXi not available');
  FCallback := ACallback;
  T := TX11CaptureThread.Create(Self);
  T.Ready.WaitFor(5000);
  if T.Error <> '' then
  begin
    Err := T.Error;
    T.Terminate;
    T.WaitFor;
    T.Free;
    raise EKIBackendUnavailable.Create(Err);
  end;
  FThread := T;
  FRunning := True;
end;

procedure TKIX11CaptureBackend.Stop;
begin
  if FThread <> nil then
  begin
    FThread.Terminate;
    FThread.WaitFor;
    FreeAndNil(FThread);
  end;
  FRunning := False;
end;

function TKIX11CaptureBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
var
  D: PDisplay;
  S: cint;
begin
  M := nil;
  if not KILoadX11 then
    Exit(False);
  D := XOpenDisplay(nil);
  if D = nil then
    Exit(False);
  try
    S := XDefaultScreen(D);
    M := KIX11EnumMonitors(D, XRootWindow(D, S), S);
  finally
    XCloseDisplay(D);
  end;
  Result := Length(M) > 0;
end;

initialization
  ErrLock := TCriticalSection.Create;
  TKorgInputManager.RegisterInject(TKIX11InjectBackend, 100);
  TKorgInputManager.RegisterCapture(TKIX11CaptureBackend, 100);
finalization
  ErrLock.Free;
{$ENDIF}
end.
