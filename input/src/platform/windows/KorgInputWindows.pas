{ KorgInputLibrary - Windows 10 / 11 backends.

  Injection ('sendinput'):
  * pointer: SendInput MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK with
    the exact normalization of the virtual screen (no off-by-one pixel);
  * buttons incl. XBUTTON1/2, vertical and horizontal wheel (any delta,
    high-resolution supported natively);
  * physical keys: KEYEVENTF_SCANCODE (+ EXTENDEDKEY) from the set-1
    scancode of the HID usage; Pause, NumLock and multimedia keys by VK;
  * logical keys: VkKeyScanExW in the layout of the foreground window;
  * text: KEYEVENTF_UNICODE, UTF-16 units (surrogate pairs) of a whole
    grapheme cluster in ONE SendInput call; CR/LF and TAB as keys.

  Capture ('lowlevelhook'): WH_KEYBOARD_LL + WH_MOUSE_LL on a dedicated
  thread with its own message loop. Injected events (LLKHF_INJECTED /
  LLMHF_INJECTED) are skipped when IgnoreInjected is set. Characters come
  from ToUnicodeEx (flag 4: keyboard state, including dead keys, is not
  modified) in the layout of the foreground window.

  Monitor enumeration: identical to KorgScreenLibrary's GDI backend
  (EnumDisplayMonitors, EnumDisplaySettingsW, GetDpiForMonitor, ID =
  FNV-1a of 'gdi:' + device interface name).

  The process must be per-monitor DPI aware (manifest PerMonitorV2, or
  KIEnableDpiAwareness before creating windows), otherwise coordinates
  are virtualized by Windows on scaled monitors.

  Limitations (docs/PLATFORMS.md): UIPI (no injection into elevated
  windows from a non-elevated process), secure desktop / UAC / lock
  screen (Ctrl+Alt+Del requires SendSAS from a service), session 0. }
unit KorgInputWindows;

{$I ../../KorgInput.inc}
{$PACKRECORDS C}

interface

{$IFDEF MSWINDOWS}
uses
  Windows, SysUtils, Classes, SyncObjs, KorgInputTypes, KorgInputEvents,
  KorgInputManager, KorgInputUnicode;

type
  { SendInput structures (WinUser.h), declared here so the layout does
    not depend on the RTL version. }
  TKIWinMouseInput = record
    dx, dy: LONG;
    mouseData: DWORD;
    dwFlags: DWORD;
    time: DWORD;
    dwExtraInfo: ULONG_PTR;
  end;
  TKIWinKeybdInput = record
    wVk: WORD;
    wScan: WORD;
    dwFlags: DWORD;
    time: DWORD;
    dwExtraInfo: ULONG_PTR;
  end;
  TKIWinHardwareInput = record
    uMsg: DWORD;
    wParamL, wParamH: WORD;
  end;
  TKIWinInput = record
    _Type: DWORD;
    case Integer of
      0: (mi: TKIWinMouseInput);
      1: (ki: TKIWinKeybdInput);
      2: (hi: TKIWinHardwareInput);
  end;
  PKIWinInput = ^TKIWinInput;

  TKIWinInjectBackend = class(TKIInjectBackend)
  private
    function SendInputs(const Inputs: array of TKIWinInput): Boolean;
    function KeyByVK(VK: Byte; Extended: Boolean; Down: Boolean): Boolean;
    function KeyByScan(Scan: Word; Down: Boolean): Boolean;
  public
    class function BackendName: string; override;
    class function IsSupported: Boolean; override;
    function Platform: TKIPlatform; override;
    function Capabilities: TKIBackendCaps; override;
    procedure Open; override;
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

  TKIWinCaptureBackend = class(TKICaptureBackend)
  private
    FThread: TThread;
  public
    class function BackendName: string; override;
    function Platform: TKIPlatform; override;
    procedure Start(ACallback: TKIEventCallback); override;
    procedure Stop; override;
    function GetMonitors(out M: TKIMonitorInfoArray): Boolean; override;
  end;

{ Per-monitor DPI awareness (V2 on Windows 10 1703+, else SetProcessDPIAware). }
function KIEnableDpiAwareness: Boolean;
function KIWinEnumMonitors: TKIMonitorInfoArray;
{$ENDIF}

implementation

{$IFDEF MSWINDOWS}
uses
  KorgInputKeyboard, KorgInputCoordinates;

type
  HMONITOR = THandle;

  TMonitorInfoExW = record
    cbSize: DWORD;
    rcMonitor: TRect;
    rcWork: TRect;
    dwFlags: DWORD;
    szDevice: array[0..CCHDEVICENAME - 1] of WideChar;
  end;

  TDisplayDeviceW = record
    cb: DWORD;
    DeviceName: array[0..31] of WideChar;
    DeviceString: array[0..127] of WideChar;
    StateFlags: DWORD;
    DeviceID: array[0..127] of WideChar;
    DeviceKey: array[0..127] of WideChar;
  end;

  TMonitorEnumProc = function(hMon: HMONITOR; hdcMon: HDC; lprcMonitor: PRect;
    dwData: LPARAM): BOOL; stdcall;
  TGetDpiForMonitor = function(hmonitor: HMONITOR; dpiType: Integer;
    out dpiX, dpiY: UINT): HRESULT; stdcall;
  TSetProcessDpiAwarenessContext = function(value: THandle): BOOL; stdcall;
  TSetProcessDPIAware = function: BOOL; stdcall;

  { Low-level hook structures (WinUser.h). }
  PKBDLLHookStruct = ^TKBDLLHookStruct;
  TKBDLLHookStruct = record
    vkCode: DWORD;
    scanCode: DWORD;
    flags: DWORD;
    time: DWORD;
    dwExtraInfo: ULONG_PTR;
  end;
  PMSLLHookStruct = ^TMSLLHookStruct;
  TMSLLHookStruct = record
    pt: TPoint;
    mouseData: DWORD;
    flags: DWORD;
    time: DWORD;
    dwExtraInfo: ULONG_PTR;
  end;

{ Layouts must match WinUser.h exactly. }
{$IFDEF CPU64}
  {$IF SizeOf(TKIWinInput) <> 40} {$ERROR TKIWinInput layout} {$ENDIF}
  {$IF SizeOf(TKBDLLHookStruct) <> 24} {$ERROR KBDLLHOOKSTRUCT layout} {$ENDIF}
  {$IF SizeOf(TMSLLHookStruct) <> 32} {$ERROR MSLLHOOKSTRUCT layout} {$ENDIF}
{$ELSE}
  {$IF SizeOf(TKIWinInput) <> 28} {$ERROR TKIWinInput layout} {$ENDIF}
  {$IF SizeOf(TKBDLLHookStruct) <> 20} {$ERROR KBDLLHOOKSTRUCT layout} {$ENDIF}
  {$IF SizeOf(TMSLLHookStruct) <> 24} {$ERROR MSLLHOOKSTRUCT layout} {$ENDIF}
{$ENDIF}

const
  MONITORINFOF_PRIMARY = 1;
  EDD_GET_DEVICE_INTERFACE_NAME = 1;
  MDT_EFFECTIVE_DPI = 0;
  DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = THandle(-4);
  DMDO_90 = 1;
  DMDO_180 = 2;
  DMDO_270 = 3;

  INPUT_MOUSE_ = 0;
  INPUT_KEYBOARD_ = 1;
  MEF_MOVE = $0001;
  MEF_LEFTDOWN = $0002;
  MEF_LEFTUP = $0004;
  MEF_RIGHTDOWN = $0008;
  MEF_RIGHTUP = $0010;
  MEF_MIDDLEDOWN = $0020;
  MEF_MIDDLEUP = $0040;
  MEF_XDOWN = $0080;
  MEF_XUP = $0100;
  MEF_WHEEL = $0800;
  MEF_HWHEEL = $1000;
  MEF_VIRTUALDESK = $4000;
  MEF_ABSOLUTE = $8000;
  KEF_EXTENDEDKEY = $0001;
  KEF_KEYUP = $0002;
  KEF_UNICODE = $0004;
  KEF_SCANCODE = $0008;
  XBUTTON1_ = 1;
  XBUTTON2_ = 2;
  MAPVK_VK_TO_CHAR_ = 2;
  MAPVK_VK_TO_VSC_EX_ = 4;

  WH_KEYBOARD_LL_ = 13;
  WH_MOUSE_LL_ = 14;
  LLKHF_EXTENDED_ = $01;
  LLKHF_INJECTED_ = $10;
  LLKHF_UP_ = $80;
  LLMHF_INJECTED_ = $01;
  WM_MOUSEHWHEEL_ = $020E;
  WM_XBUTTONDOWN_ = $020B;
  WM_XBUTTONUP_ = $020C;
  WM_MOUSEWHEEL_ = $020A;

  { Marker in dwExtraInfo of our own SendInput events. }
  KI_INJECT_MARK = ULONG_PTR($4B494E50);

function EnumDisplayMonitors(hdc: HDC; lprcClip: PRect; lpfnEnum: TMonitorEnumProc;
  dwData: LPARAM): BOOL; stdcall; external 'user32' name 'EnumDisplayMonitors';
function GetMonitorInfoW(hMon: HMONITOR; var lpmi: TMonitorInfoExW): BOOL; stdcall;
  external 'user32' name 'GetMonitorInfoW';
function EnumDisplayDevicesW(lpDevice: PWideChar; iDevNum: DWORD;
  var lpDisplayDevice: TDisplayDeviceW; dwFlags: DWORD): BOOL; stdcall;
  external 'user32' name 'EnumDisplayDevicesW';
function SendInput_(cInputs: UINT; pInputs: PKIWinInput; cbSize: Integer): UINT; stdcall;
  external 'user32' name 'SendInput';
function ToUnicodeEx_(wVirtKey, wScanCode: UINT; lpKeyState: PByte; pwszBuff: PWideChar;
  cchBuff: Integer; wFlags: UINT; dwhkl: HKL): Integer; stdcall;
  external 'user32' name 'ToUnicodeEx';
function VkKeyScanExW_(ch: WideChar; dwhkl: HKL): SHORT; stdcall;
  external 'user32' name 'VkKeyScanExW';
function MapVirtualKeyExW_(uCode, uMapType: UINT; dwhkl: HKL): UINT; stdcall;
  external 'user32' name 'MapVirtualKeyExW';

var
  ShcoreLib: HMODULE = 0;
  pGetDpiForMonitor: TGetDpiForMonitor = nil;

function KIEnableDpiAwareness: Boolean;
var
  U: HMODULE;
  P1: TSetProcessDpiAwarenessContext;
  P2: TSetProcessDPIAware;
begin
  Result := False;
  U := GetModuleHandle('user32.dll');
  if U = 0 then
    Exit;
  Pointer(P1) := GetProcAddress(U, 'SetProcessDpiAwarenessContext');
  if Assigned(P1) then
    Result := P1(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  if not Result then
  begin
    Pointer(P2) := GetProcAddress(U, 'SetProcessDPIAware');
    if Assigned(P2) then
      Result := P2();
  end;
end;

type
  TEnumCtx = record
    Handles: array of HMONITOR;
  end;
  PEnumCtx = ^TEnumCtx;

function EnumProc(hMon: HMONITOR; hdcMon: HDC; lprcMonitor: PRect;
  dwData: LPARAM): BOOL; stdcall;
var
  C: PEnumCtx;
begin
  C := PEnumCtx(dwData);
  SetLength(C^.Handles, Length(C^.Handles) + 1);
  C^.Handles[High(C^.Handles)] := hMon;
  Result := True;
end;

function MonitorIdentity(const Device: UnicodeString): string;
var
  DD: TDisplayDeviceW;
begin
  FillChar(DD, SizeOf(DD), 0);
  DD.cb := SizeOf(DD);
  if EnumDisplayDevicesW(PWideChar(Device), 0, DD, EDD_GET_DEVICE_INTERFACE_NAME) and
    (DD.DeviceID[0] <> #0) then
    Result := UTF8Encode(UnicodeString(PWideChar(@DD.DeviceID[0])))
  else
    Result := UTF8Encode(Device);
end;

function KIWinEnumMonitors: TKIMonitorInfoArray;
var
  Ctx: TEnumCtx;
  I: Integer;
  MI: TMonitorInfoExW;
  DM: TDeviceModeW;
  Info: TKIMonitorInfo;
  Dev: UnicodeString;
  DpiX, DpiY: UINT;
begin
  Result := nil;
  if ShcoreLib = 0 then
  begin
    ShcoreLib := LoadLibrary('shcore.dll');
    if ShcoreLib <> 0 then
      Pointer(pGetDpiForMonitor) := GetProcAddress(ShcoreLib, 'GetDpiForMonitor');
  end;
  Ctx.Handles := nil;
  EnumDisplayMonitors(0, nil, @EnumProc, LPARAM(@Ctx));
  for I := 0 to High(Ctx.Handles) do
  begin
    FillChar(MI, SizeOf(MI), 0);
    MI.cbSize := SizeOf(MI);
    if not GetMonitorInfoW(Ctx.Handles[I], MI) then
      Continue;
    Dev := UnicodeString(PWideChar(@MI.szDevice[0]));
    Info := KIMonitor(0, MI.rcMonitor.Left, MI.rcMonitor.Top,
      MI.rcMonitor.Right - MI.rcMonitor.Left, MI.rcMonitor.Bottom - MI.rcMonitor.Top,
      (MI.dwFlags and MONITORINFOF_PRIMARY) <> 0, UTF8Encode(Dev));
    FillChar(DM, SizeOf(DM), 0);
    DM.dmSize := SizeOf(DM);
    if EnumDisplaySettingsW(PWideChar(Dev), ENUM_CURRENT_SETTINGS, DM) then
    begin
      Info.Width := DM.dmPelsWidth;
      Info.Height := DM.dmPelsHeight;
      Info.PositionX := DM.dmPosition.x;
      Info.PositionY := DM.dmPosition.y;
      Info.BitsPerPixel := DM.dmBitsPerPel;
      case DM.dmDisplayOrientation of
        DMDO_90: Info.Orientation := kioPortrait;
        DMDO_180: Info.Orientation := kioLandscapeFlipped;
        DMDO_270: Info.Orientation := kioPortraitFlipped;
      else
        Info.Orientation := kioLandscape;
      end;
    end;
    if Assigned(pGetDpiForMonitor) and
      (pGetDpiForMonitor(Ctx.Handles[I], MDT_EFFECTIVE_DPI, DpiX, DpiY) = S_OK) and (DpiX > 0) then
      Info.ScaleFactor := DpiX / 96;
    Info.MonitorID := KIStableID('gdi:' + MonitorIdentity(Dev));
    if (Info.Width <= 0) or (Info.Height <= 0) then
      Continue;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Info;
  end;
  KIMakeIDsUnique(Result);
end;

function ForegroundLayout: HKL;
var
  W: HWND;
begin
  W := GetForegroundWindow;
  if W <> 0 then
    Result := GetKeyboardLayout(GetWindowThreadProcessId(W, nil))
  else
    Result := GetKeyboardLayout(0);
end;

{ ---- TKIWinInjectBackend ---- }

class function TKIWinInjectBackend.BackendName: string;
begin
  Result := 'sendinput';
end;

class function TKIWinInjectBackend.IsSupported: Boolean;
begin
  Result := True;
end;

function TKIWinInjectBackend.Platform: TKIPlatform;
begin
  Result := kipWindows;
end;

function TKIWinInjectBackend.Capabilities: TKIBackendCaps;
begin
  Result := [kbcAbsoluteMove, kbcRelativeMove, kbcButtons, kbcSideButtons, kbcWheel,
    kbcHWheel, kbcHighResWheel, kbcPhysicalKeys, kbcLogicalKeys, kbcUnicodeText,
    kbcLockState, kbcMonitorEnum, kbcCursorPos];
end;

procedure TKIWinInjectBackend.Open;
begin
  KIEnableDpiAwareness;
  inherited Open;
end;

function TKIWinInjectBackend.SendInputs(const Inputs: array of TKIWinInput): Boolean;
begin
  if Length(Inputs) = 0 then
    Exit(True);
  Result := SendInput_(Length(Inputs), @Inputs[0], SizeOf(TKIWinInput)) = UINT(Length(Inputs));
end;

function TKIWinInjectBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
begin
  M := KIWinEnumMonitors;
  Result := Length(M) > 0;
end;

function TKIWinInjectBackend.GetCursorPos(out X, Y: Integer): Boolean;
var
  P: TPoint;
begin
  Result := Windows.GetCursorPos(P);
  X := P.X;
  Y := P.Y;
end;

function TKIWinInjectBackend.GetLockState(out Locks: TKIModifiers): Boolean;
begin
  Locks := [];
  if (GetKeyState(VK_CAPITAL) and 1) <> 0 then Include(Locks, kmCapsLock);
  if (GetKeyState(VK_NUMLOCK) and 1) <> 0 then Include(Locks, kmNumLock);
  if (GetKeyState(VK_SCROLL) and 1) <> 0 then Include(Locks, kmScrollLock);
  Result := True;
end;

function TKIWinInjectBackend.MoveTo(X, Y: Integer): Boolean;
var
  I: TKIWinInput;
  VX, VY, VW, VH: Int64;
begin
  VX := GetSystemMetrics(SM_XVIRTUALSCREEN);
  VY := GetSystemMetrics(SM_YVIRTUALSCREEN);
  VW := GetSystemMetrics(SM_CXVIRTUALSCREEN);
  VH := GetSystemMetrics(SM_CYVIRTUALSCREEN);
  if (VW <= 0) or (VH <= 0) then
    Exit(False);
  FillChar(I, SizeOf(I), 0);
  I._Type := INPUT_MOUSE_;
  { Windows maps n -> n * size / 65536 (truncated): the smallest n that
    lands on pixel p is ceil(p * 65536 / size). }
  I.mi.dx := ((Int64(X) - VX) * 65536 + VW - 1) div VW;
  I.mi.dy := ((Int64(Y) - VY) * 65536 + VH - 1) div VH;
  I.mi.dwFlags := MEF_MOVE or MEF_ABSOLUTE or MEF_VIRTUALDESK;
  I.mi.dwExtraInfo := KI_INJECT_MARK;
  Result := SendInputs([I]);
end;

function TKIWinInjectBackend.MoveBy(DX, DY: Integer): Boolean;
var
  I: TKIWinInput;
begin
  { Relative SendInput moves are subject to pointer acceleration
    ("Enhance pointer precision"): positions are exact with MoveTo. }
  FillChar(I, SizeOf(I), 0);
  I._Type := INPUT_MOUSE_;
  I.mi.dx := DX;
  I.mi.dy := DY;
  I.mi.dwFlags := MEF_MOVE;
  I.mi.dwExtraInfo := KI_INJECT_MARK;
  Result := SendInputs([I]);
end;

function TKIWinInjectBackend.Button(B: TKIMouseButton; Down: Boolean): Boolean;
var
  I: TKIWinInput;
begin
  FillChar(I, SizeOf(I), 0);
  I._Type := INPUT_MOUSE_;
  I.mi.dwExtraInfo := KI_INJECT_MARK;
  case B of
    kmbLeft: if Down then I.mi.dwFlags := MEF_LEFTDOWN else I.mi.dwFlags := MEF_LEFTUP;
    kmbRight: if Down then I.mi.dwFlags := MEF_RIGHTDOWN else I.mi.dwFlags := MEF_RIGHTUP;
    kmbMiddle: if Down then I.mi.dwFlags := MEF_MIDDLEDOWN else I.mi.dwFlags := MEF_MIDDLEUP;
    kmbX1, kmbX2:
      begin
        if Down then I.mi.dwFlags := MEF_XDOWN else I.mi.dwFlags := MEF_XUP;
        if B = kmbX1 then I.mi.mouseData := XBUTTON1_ else I.mi.mouseData := XBUTTON2_;
      end;
  else
    Exit(False);
  end;
  Result := SendInputs([I]);
end;

function TKIWinInjectBackend.Wheel(Delta: Integer; Horizontal: Boolean): Boolean;
var
  I: TKIWinInput;
begin
  FillChar(I, SizeOf(I), 0);
  I._Type := INPUT_MOUSE_;
  I.mi.mouseData := DWORD(Delta);
  if Horizontal then
    I.mi.dwFlags := MEF_HWHEEL
  else
    I.mi.dwFlags := MEF_WHEEL;
  I.mi.dwExtraInfo := KI_INJECT_MARK;
  Result := SendInputs([I]);
end;

function TKIWinInjectBackend.KeyByVK(VK: Byte; Extended: Boolean; Down: Boolean): Boolean;
var
  I: TKIWinInput;
begin
  FillChar(I, SizeOf(I), 0);
  I._Type := INPUT_KEYBOARD_;
  I.ki.wVk := VK;
  I.ki.wScan := MapVirtualKeyExW_(VK, MAPVK_VK_TO_VSC_EX_, ForegroundLayout) and $FF;
  if Extended then
    I.ki.dwFlags := KEF_EXTENDEDKEY;
  if not Down then
    I.ki.dwFlags := I.ki.dwFlags or KEF_KEYUP;
  I.ki.dwExtraInfo := KI_INJECT_MARK;
  Result := SendInputs([I]);
end;

function TKIWinInjectBackend.KeyByScan(Scan: Word; Down: Boolean): Boolean;
var
  I: TKIWinInput;
begin
  FillChar(I, SizeOf(I), 0);
  I._Type := INPUT_KEYBOARD_;
  I.ki.wScan := Scan and $FF;
  I.ki.dwFlags := KEF_SCANCODE;
  if (Scan and $FF00) = $E000 then
    I.ki.dwFlags := I.ki.dwFlags or KEF_EXTENDEDKEY;
  if not Down then
    I.ki.dwFlags := I.ki.dwFlags or KEF_KEYUP;
  I.ki.dwExtraInfo := KI_INJECT_MARK;
  Result := SendInputs([I]);
end;

function TKIWinInjectBackend.Key(KeyCode: LongWord; Down: Boolean): Boolean;
var
  Info: TKIKeyInfo;
begin
  if not KIFindKey(KeyCode, Info) then
    Exit(False);
  { Keys whose scancode injection is unreliable go through their VK. }
  if (Info.WinVK <> 0) and ((KeyCode = KIK_PAUSE) or (KeyCode = KIK_NUMLOCK) or
    ((KeyCode shr 16) = KI_HID_PAGE_CONSUMER)) then
    Exit(KeyByVK(Info.WinVK, (Info.ScanCode and $FF00) = $E000, Down));
  if Info.ScanCode = 0 then
  begin
    if Info.WinVK <> 0 then
      Exit(KeyByVK(Info.WinVK, False, Down));
    Exit(False);
  end;
  Result := KeyByScan(Info.ScanCode, Down);
end;

function TKIWinInjectBackend.LogicalKey(Logical: LongWord; Down: Boolean;
  out UsedKey: LongWord): Boolean;
var
  R: SHORT;
  HK: HKL;
  Sc: UINT;
begin
  if not KILogicalIsChar(Logical) or (Logical > $FFFF) then
    Exit(inherited LogicalKey(Logical, Down, UsedKey));
  HK := ForegroundLayout;
  R := VkKeyScanExW_(WideChar(Logical), HK);
  UsedKey := 0;
  { Low byte = VK, high byte = shift state; only unshifted positions. }
  if (R = -1) or (((R shr 8) and $FF) <> 0) then
    Exit(False);
  Sc := MapVirtualKeyExW_(R and $FF, MAPVK_VK_TO_VSC_EX_, HK);
  if Sc = 0 then
    Exit(False);
  if (Sc and $FF00) = $E000 then
    UsedKey := KIKeyFromScanCode(Sc)
  else
    UsedKey := KIKeyFromScanCode(Sc and $FF);
  Result := (UsedKey <> 0) and Key(UsedKey, Down);
end;

function TKIWinInjectBackend.Text(const CPs: TKICodePoints): Boolean;
var
  Clusters: specialize TArray<TKICodePoints>;
  U: TKIUTF16;
  Inputs: array of TKIWinInput;
  C, J, N: Integer;
begin
  Result := True;
  Clusters := KISplitGraphemes(CPs);
  for C := 0 to High(Clusters) do
  begin
    if (Length(Clusters[C]) = 1) and (Clusters[C][0] in [9, 10, 13]) then
    begin
      if Clusters[C][0] = 9 then
        Result := Key(KIK_TAB, True) and Key(KIK_TAB, False) and Result
      else
        Result := Key(KIK_ENTER, True) and Key(KIK_ENTER, False) and Result;
      Continue;
    end;
    U := KICodePointsToUTF16(Clusters[C]);
    SetLength(Inputs, Length(U) * 2);
    FillChar(Inputs[0], Length(Inputs) * SizeOf(TKIWinInput), 0);
    N := 0;
    { All key-downs of the cluster, then all key-ups: surrogate pairs
      reach the application as consecutive WM_CHAR messages. }
    for J := 0 to High(U) do
    begin
      Inputs[N]._Type := INPUT_KEYBOARD_;
      Inputs[N].ki.wScan := U[J];
      Inputs[N].ki.dwFlags := KEF_UNICODE;
      Inputs[N].ki.dwExtraInfo := KI_INJECT_MARK;
      Inc(N);
    end;
    for J := 0 to High(U) do
    begin
      Inputs[N]._Type := INPUT_KEYBOARD_;
      Inputs[N].ki.wScan := U[J];
      Inputs[N].ki.dwFlags := KEF_UNICODE or KEF_KEYUP;
      Inputs[N].ki.dwExtraInfo := KI_INJECT_MARK;
      Inc(N);
    end;
    Result := SendInputs(Inputs) and Result;
  end;
end;

{ ---- capture ---- }

type
  TWinCaptureThread = class(TThread)
  protected
    procedure Execute; override;
  public
    Owner: TKIWinCaptureBackend;
    Error: string;
    Ready: TEvent;
    KbdHook, MouseHook: HHOOK;
    Pressed: array[0..255] of Boolean;
    Held: TKIModifiers;
    constructor Create(AOwner: TKIWinCaptureBackend);
    destructor Destroy; override;
  end;

var
  ActiveCapture: TWinCaptureThread = nil;

function KeyboardProc(nCode: Integer; wParam: WPARAM; lParam: LPARAM): LRESULT; stdcall;
var
  H: PKBDLLHookStruct;
  K: TKIKeyboardEvent;
  T: TWinCaptureThread;
  Scan: Word;
  State: array[0..255] of Byte;
  Buf: array[0..7] of WideChar;
  N: Integer;
  HK: HKL;
  Ch: UINT;
  M: TKIModifier;
begin
  T := ActiveCapture;
  if (nCode = HC_ACTION) and (T <> nil) then
  begin
    H := PKBDLLHookStruct(lParam);
    if not (((H^.flags and LLKHF_INJECTED_) <> 0) and T.Owner.IgnoreInjected) then
    begin
      K := Default(TKIKeyboardEvent);
      if (H^.flags and LLKHF_UP_) <> 0 then
        K.EventType := kkeKeyUp
      else
        K.EventType := kkeKeyDown;
      K.SourcePlatform := kipWindows;
      K.NativeCode := H^.vkCode;
      Scan := H^.scanCode and $FF;
      if (H^.flags and LLKHF_EXTENDED_) <> 0 then
        Scan := Scan or $E000;
      case H^.vkCode of
        VK_RSHIFT: K.KeyCode := KIK_SHIFTRIGHT;
        VK_LSHIFT: K.KeyCode := KIK_SHIFTLEFT;
        VK_PAUSE: K.KeyCode := KIK_PAUSE;
        VK_NUMLOCK: K.KeyCode := KIK_NUMLOCK;
      else
        K.KeyCode := KIKeyFromScanCode(Scan);
        if K.KeyCode = 0 then
          K.KeyCode := KIKeyFromWinVK(H^.vkCode and $FF);
      end;
      if K.KeyCode <> 0 then
      begin
        K.ScanCode := KIKeyToScanCode(K.KeyCode);
        K.IsExtended := (Scan and $FF00) = $E000;
        K.IsRepeat := (K.EventType = kkeKeyDown) and T.Pressed[H^.vkCode and $FF];
        T.Pressed[H^.vkCode and $FF] := K.EventType = kkeKeyDown;
        HK := ForegroundLayout;
        Ch := MapVirtualKeyExW_(H^.vkCode, MAPVK_VK_TO_CHAR_, HK) and $FFFF;
        if (Ch >= 32) and (Ch <> 127) and ((Ch and $8000) = 0) then
          K.VirtualKeyCode := KILowerCodePoint(Ch)
        else
          K.VirtualKeyCode := KILogicalNamed(K.KeyCode);
        if KIModifierOfKey(K.KeyCode, M) and not KIIsLockKey(K.KeyCode) then
          if K.EventType = kkeKeyDown then
            Include(T.Held, M)
          else
            Exclude(T.Held, M);
        K.Modifiers := T.Held;
        if (GetKeyState(VK_CAPITAL) and 1) <> 0 then Include(K.Modifiers, kmCapsLock);
        if (GetKeyState(VK_NUMLOCK) and 1) <> 0 then Include(K.Modifiers, kmNumLock);
        if (GetKeyState(VK_SCROLL) and 1) <> 0 then Include(K.Modifiers, kmScrollLock);
        if K.EventType = kkeKeyDown then
        begin
          FillChar(State, SizeOf(State), 0);
          if T.Held * [kmShiftLeft, kmShiftRight] <> [] then State[VK_SHIFT] := $80;
          if T.Held * [kmCtrlLeft, kmCtrlRight] <> [] then State[VK_CONTROL] := $80;
          if T.Held * [kmAltLeft, kmAltRight] <> [] then State[VK_MENU] := $80;
          if kmAltRight in T.Held then
          begin
            State[VK_CONTROL] := $80;  // AltGr = Ctrl + Alt
            State[VK_MENU] := $80;
          end;
          if kmCapsLock in K.Modifiers then State[VK_CAPITAL] := 1;
          { flag 4: do not change the keyboard state (dead keys). }
          N := ToUnicodeEx_(H^.vkCode, H^.scanCode, @State[0], @Buf[0], Length(Buf), 4, HK);
          if N = 1 then
            K.UnicodeCodePoint := Ord(Buf[0])
          else if (N = 2) and (Ord(Buf[0]) >= $D800) and (Ord(Buf[0]) <= $DBFF) then
            K.UnicodeCodePoint := $10000 + ((Ord(Buf[0]) - $D800) shl 10) + (Ord(Buf[1]) - $DC00);
          if (K.UnicodeCodePoint < 32) or (K.UnicodeCodePoint = 127) then
            K.UnicodeCodePoint := 0;
        end;
        K.Timestamp := KINowMicros;
        T.Owner.Deliver(KIKeyInputEvent(K));
      end;
    end;
  end;
  Result := CallNextHookEx(0, nCode, wParam, lParam);
end;

function MouseProc(nCode: Integer; wParam: WPARAM; lParam: LPARAM): LRESULT; stdcall;
var
  H: PMSLLHookStruct;
  M: TKIMouseEvent;
  T: TWinCaptureThread;
  Send: Boolean;
begin
  T := ActiveCapture;
  if (nCode = HC_ACTION) and (T <> nil) then
  begin
    H := PMSLLHookStruct(lParam);
    if not (((H^.flags and LLMHF_INJECTED_) <> 0) and T.Owner.IgnoreInjected) then
    begin
      M := KIMouseEvent(kmeMove, H^.pt.X, H^.pt.Y);
      Send := True;
      case wParam of
        WM_MOUSEMOVE: ;
        WM_LBUTTONDOWN: begin M.EventType := kmeButtonDown; M.Button := kmbLeft; end;
        WM_LBUTTONUP: begin M.EventType := kmeButtonUp; M.Button := kmbLeft; end;
        WM_RBUTTONDOWN: begin M.EventType := kmeButtonDown; M.Button := kmbRight; end;
        WM_RBUTTONUP: begin M.EventType := kmeButtonUp; M.Button := kmbRight; end;
        WM_MBUTTONDOWN: begin M.EventType := kmeButtonDown; M.Button := kmbMiddle; end;
        WM_MBUTTONUP: begin M.EventType := kmeButtonUp; M.Button := kmbMiddle; end;
        WM_XBUTTONDOWN_, WM_XBUTTONUP_:
          begin
            if wParam = WM_XBUTTONDOWN_ then
              M.EventType := kmeButtonDown
            else
              M.EventType := kmeButtonUp;
            if (H^.mouseData shr 16) = XBUTTON1_ then
              M.Button := kmbX1
            else
              M.Button := kmbX2;
          end;
        WM_MOUSEWHEEL_:
          begin
            M.EventType := kmeWheel;
            M.WheelDelta := SmallInt(H^.mouseData shr 16);
          end;
        WM_MOUSEHWHEEL_:
          begin
            M.EventType := kmeHWheel;
            M.WheelDelta := SmallInt(H^.mouseData shr 16);
          end;
      else
        Send := False;
      end;
      if Send then
      begin
        M.Modifiers := T.Held;
        M.Timestamp := KINowMicros;
        T.Owner.Deliver(KIMouseInputEvent(M));
      end;
    end;
  end;
  Result := CallNextHookEx(0, nCode, wParam, lParam);
end;

constructor TWinCaptureThread.Create(AOwner: TKIWinCaptureBackend);
begin
  Owner := AOwner;
  Ready := TEvent.Create(nil, True, False, '');
  inherited Create(False);
end;

destructor TWinCaptureThread.Destroy;
begin
  Ready.Free;
  inherited Destroy;
end;

procedure TWinCaptureThread.Execute;
var
  Msg: TMsg;
begin
  { Create the message queue before signalling readiness. }
  PeekMessage(Msg, 0, WM_USER, WM_USER, PM_NOREMOVE);
  ActiveCapture := Self;
  KbdHook := SetWindowsHookExW(WH_KEYBOARD_LL_, @KeyboardProc, HInstance, 0);
  MouseHook := SetWindowsHookExW(WH_MOUSE_LL_, @MouseProc, HInstance, 0);
  if (KbdHook = 0) or (MouseHook = 0) then
  begin
    Error := Format('SetWindowsHookEx failed (%d)', [GetLastError]);
    if KbdHook <> 0 then UnhookWindowsHookEx(KbdHook);
    if MouseHook <> 0 then UnhookWindowsHookEx(MouseHook);
    ActiveCapture := nil;
    Ready.SetEvent;
    Exit;
  end;
  Ready.SetEvent;
  while (not Terminated) and GetMessage(Msg, 0, 0, 0) do
  begin
    TranslateMessage(Msg);
    DispatchMessage(Msg);
  end;
  UnhookWindowsHookEx(KbdHook);
  UnhookWindowsHookEx(MouseHook);
  ActiveCapture := nil;
end;

class function TKIWinCaptureBackend.BackendName: string;
begin
  Result := 'lowlevelhook';
end;

function TKIWinCaptureBackend.Platform: TKIPlatform;
begin
  Result := kipWindows;
end;

procedure TKIWinCaptureBackend.Start(ACallback: TKIEventCallback);
var
  T: TWinCaptureThread;
  Err: string;
begin
  if FRunning then
    Exit;
  if ActiveCapture <> nil then
    raise EKIBackendError.Create('Another low-level hook capture is active in this process');
  FCallback := ACallback;
  T := TWinCaptureThread.Create(Self);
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

procedure TKIWinCaptureBackend.Stop;
begin
  if FThread <> nil then
  begin
    FThread.Terminate;
    PostThreadMessage(FThread.ThreadID, WM_QUIT, 0, 0);
    FThread.WaitFor;
    FreeAndNil(FThread);
  end;
  FRunning := False;
end;

function TKIWinCaptureBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
begin
  M := KIWinEnumMonitors;
  Result := Length(M) > 0;
end;

initialization
  TKorgInputManager.RegisterInject(TKIWinInjectBackend, 100);
  TKorgInputManager.RegisterCapture(TKIWinCaptureBackend, 100);
{$ENDIF}
end.
