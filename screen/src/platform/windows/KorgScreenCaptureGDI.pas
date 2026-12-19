{ KorgScreenLibrary - Windows GDI capture backend ("gdi").

  * Monitors: EnumDisplayMonitors + GetMonitorInfoW; resolution, depth,
    position and orientation from EnumDisplaySettingsW(ENUM_CURRENT_SETTINGS)
    (physical pixels, independent of DPI virtualization); scale factor
    from GetDpiForMonitor (shcore.dll, Windows 8.1+, loaded dynamically).
    MonitorID = stable hash of the monitor device interface name
    (EnumDisplayDevicesW + EDD_GET_DEVICE_INTERFACE_NAME), falling back
    to the adapter device name (\\.\DISPLAYn).
  * Pixels: BitBlt(SRCCOPY or CAPTUREBLT) from the screen DC into a
    top-down 32 bpp DIB section per monitor, then copied to BGRA32 with
    alpha forced to 255.

  Requirements / limitations (docs/PLATFORMS.md):
  * The process must be per-monitor DPI aware (manifest or
    SetProcessDpiAwarenessContext); otherwise Windows scales coordinates
    and captures are blurred / misplaced on scaled monitors. Call
    KSEnableDpiAwareness before creating any window if no manifest is used.
  * GDI cannot capture the secure desktop (UAC, lock screen), and
    hardware-overlay / DRM-protected video may appear black.
  * No change hints: every capture is fully hashed. Desktop Duplication
    (DXGI) - which provides dirty/move rectangles and lower CPU usage -
    is planned as a separate backend with higher priority.

  STATUS: compiled against the Win64 RTL; not yet executed on Windows. }
unit KorgScreenCaptureGDI;

{$I ../../KorgScreen.inc}

interface

{$IFDEF WINDOWS}
uses
  Windows, SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenMonitor,
  KorgScreenCapture;

type
  TKSGDIMonitor = record
    Info: TKSMonitorInfo;
    Device: UnicodeString;
    MemDC: HDC;
    Bitmap: HBITMAP;
    OldBitmap: HGDIOBJ;
    Bits: PByte;
    BmpW, BmpH: Integer;
  end;

  TKSGDICaptureBackend = class(TKSCaptureBackend)
  private
    FMonitors: array of TKSGDIMonitor;
    FUseCaptureBlt: Boolean;
    procedure FreeBitmap(var M: TKSGDIMonitor);
    function EnsureBitmap(var M: TKSGDIMonitor; ScreenDC: HDC): Boolean;
    procedure SyncMonitors;
    function IndexOf(AID: TKSMonitorID): Integer;
  public
    destructor Destroy; override;
    class function BackendName: string; override;
    class function IsSupported: Boolean; override;
    procedure Open; override;
    procedure Close; override;
    function GetMonitors: TKSMonitorInfoArray; override;
    function CaptureMonitor(AID: TKSMonitorID; Dst: TKSImage;
      out Hints: TKSRectArray; out HintsValid: Boolean): TKSCaptureResult; override;
    { Include layered windows (CAPTUREBLT). Default True. }
    property UseCaptureBlt: Boolean read FUseCaptureBlt write FUseCaptureBlt;
  end;

{ Makes the process per-monitor DPI aware (Windows 10 1703+: V2 context,
  older: SetProcessDPIAware). Returns True on success. }
function KSEnableDpiAwareness: Boolean;
{$ENDIF}

implementation

{$IFDEF WINDOWS}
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

const
  MONITORINFOF_PRIMARY = 1;
  EDD_GET_DEVICE_INTERFACE_NAME = 1;
  CAPTUREBLT_ROP = $40000000;
  MDT_EFFECTIVE_DPI = 0;
  DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = THandle(-4);
  DMDO_90 = 1;
  DMDO_180 = 2;
  DMDO_270 = 3;

function EnumDisplayMonitors(hdc: HDC; lprcClip: PRect; lpfnEnum: TMonitorEnumProc;
  dwData: LPARAM): BOOL; stdcall; external 'user32' name 'EnumDisplayMonitors';
function GetMonitorInfoW(hMon: HMONITOR; var lpmi: TMonitorInfoExW): BOOL; stdcall;
  external 'user32' name 'GetMonitorInfoW';
function EnumDisplayDevicesW(lpDevice: PWideChar; iDevNum: DWORD;
  var lpDisplayDevice: TDisplayDeviceW; dwFlags: DWORD): BOOL; stdcall;
  external 'user32' name 'EnumDisplayDevicesW';

var
  ShcoreLib: HMODULE = 0;
  pGetDpiForMonitor: TGetDpiForMonitor = nil;

function KSEnableDpiAwareness: Boolean;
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
  N: Integer;
begin
  C := PEnumCtx(dwData);
  N := Length(C^.Handles);
  SetLength(C^.Handles, N + 1);
  C^.Handles[N] := hMon;
  Result := True;
end;

{ TKSGDICaptureBackend }

destructor TKSGDICaptureBackend.Destroy;
begin
  Close;
  inherited Destroy;
end;

class function TKSGDICaptureBackend.BackendName: string;
begin
  Result := 'gdi';
end;

class function TKSGDICaptureBackend.IsSupported: Boolean;
var
  DC: HDC;
begin
  DC := GetDC(0);
  Result := DC <> 0;
  if Result then
    ReleaseDC(0, DC);
end;

procedure TKSGDICaptureBackend.Open;
begin
  FUseCaptureBlt := True;
  if ShcoreLib = 0 then
  begin
    ShcoreLib := LoadLibrary('shcore.dll');
    if ShcoreLib <> 0 then
      Pointer(pGetDpiForMonitor) := GetProcAddress(ShcoreLib, 'GetDpiForMonitor');
  end;
  SyncMonitors;
end;

procedure TKSGDICaptureBackend.Close;
var
  I: Integer;
begin
  for I := 0 to High(FMonitors) do
    FreeBitmap(FMonitors[I]);
  FMonitors := nil;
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

procedure TKSGDICaptureBackend.SyncMonitors;
var
  Ctx: TEnumCtx;
  I, J, N: Integer;
  MI: TMonitorInfoExW;
  DM: TDeviceModeW;
  Info: TKSMonitorInfo;
  Dev: UnicodeString;
  DpiX, DpiY: UINT;
  NewList: array of TKSGDIMonitor;
  Infos: TKSMonitorInfoArray;
begin
  Ctx.Handles := nil;
  EnumDisplayMonitors(0, nil, @EnumProc, LPARAM(@Ctx));
  NewList := nil;
  N := 0;
  for I := 0 to High(Ctx.Handles) do
  begin
    FillChar(MI, SizeOf(MI), 0);
    MI.cbSize := SizeOf(MI);
    if not GetMonitorInfoW(Ctx.Handles[I], MI) then
      Continue;
    Dev := UnicodeString(PWideChar(@MI.szDevice[0]));
    Info := KSMonitor(0, MI.rcMonitor.Left, MI.rcMonitor.Top,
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
        DMDO_90: Info.Orientation := koPortrait;
        DMDO_180: Info.Orientation := koLandscapeFlipped;
        DMDO_270: Info.Orientation := koPortraitFlipped;
      else
        Info.Orientation := koLandscape;
      end;
    end;
    if Assigned(pGetDpiForMonitor) and
      (pGetDpiForMonitor(Ctx.Handles[I], MDT_EFFECTIVE_DPI, DpiX, DpiY) = S_OK) and (DpiX > 0) then
      Info.ScaleFactor := DpiX / 96;
    Info.MonitorID := KSStableID('gdi:' + MonitorIdentity(Dev));
    if (Info.Width <= 0) or (Info.Height <= 0) then
      Continue;
    SetLength(NewList, N + 1);
    NewList[N] := Default(TKSGDIMonitor);
    NewList[N].Info := Info;
    NewList[N].Device := Dev;
    Inc(N);
  end;
  SetLength(Infos, N);
  for I := 0 to N - 1 do
    Infos[I] := NewList[I].Info;
  KSMakeIDsUnique(Infos);
  for I := 0 to N - 1 do
    NewList[I].Info.MonitorID := Infos[I].MonitorID;
  { keep GDI objects of unchanged monitors }
  for I := 0 to N - 1 do
    for J := 0 to High(FMonitors) do
      if (FMonitors[J].Bitmap <> 0) and FMonitors[J].Info.SameGeometry(NewList[I].Info) then
      begin
        NewList[I].MemDC := FMonitors[J].MemDC;
        NewList[I].Bitmap := FMonitors[J].Bitmap;
        NewList[I].OldBitmap := FMonitors[J].OldBitmap;
        NewList[I].Bits := FMonitors[J].Bits;
        NewList[I].BmpW := FMonitors[J].BmpW;
        NewList[I].BmpH := FMonitors[J].BmpH;
        FMonitors[J].Bitmap := 0;
        FMonitors[J].MemDC := 0;
        Break;
      end;
  for J := 0 to High(FMonitors) do
    FreeBitmap(FMonitors[J]);
  FMonitors := NewList;
end;

procedure TKSGDICaptureBackend.FreeBitmap(var M: TKSGDIMonitor);
begin
  if M.MemDC <> 0 then
  begin
    if M.OldBitmap <> 0 then
      SelectObject(M.MemDC, M.OldBitmap);
    DeleteDC(M.MemDC);
  end;
  if M.Bitmap <> 0 then
    DeleteObject(M.Bitmap);
  M.MemDC := 0;
  M.Bitmap := 0;
  M.OldBitmap := 0;
  M.Bits := nil;
end;

function TKSGDICaptureBackend.EnsureBitmap(var M: TKSGDIMonitor; ScreenDC: HDC): Boolean;
var
  BI: TBitmapInfo;
  Bits: Pointer;
begin
  if (M.Bitmap <> 0) and (M.BmpW = M.Info.Width) and (M.BmpH = M.Info.Height) then
    Exit(True);
  FreeBitmap(M);
  FillChar(BI, SizeOf(BI), 0);
  BI.bmiHeader.biSize := SizeOf(BI.bmiHeader);
  BI.bmiHeader.biWidth := M.Info.Width;
  BI.bmiHeader.biHeight := -M.Info.Height;   // top-down
  BI.bmiHeader.biPlanes := 1;
  BI.bmiHeader.biBitCount := 32;
  BI.bmiHeader.biCompression := BI_RGB;
  Bits := nil;
  M.Bitmap := CreateDIBSection(ScreenDC, BI, DIB_RGB_COLORS, Bits, 0, 0);
  if (M.Bitmap = 0) or (Bits = nil) then
  begin
    M.Bitmap := 0;
    Exit(False);
  end;
  M.MemDC := CreateCompatibleDC(ScreenDC);
  M.OldBitmap := SelectObject(M.MemDC, M.Bitmap);
  M.Bits := Bits;
  M.BmpW := M.Info.Width;
  M.BmpH := M.Info.Height;
  Result := True;
end;

function TKSGDICaptureBackend.GetMonitors: TKSMonitorInfoArray;
var
  I: Integer;
begin
  SyncMonitors;
  SetLength(Result, Length(FMonitors));
  for I := 0 to High(FMonitors) do
    Result[I] := FMonitors[I].Info;
end;

function TKSGDICaptureBackend.IndexOf(AID: TKSMonitorID): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FMonitors) do
    if FMonitors[I].Info.MonitorID = AID then
      Exit(I);
  Result := -1;
end;

function TKSGDICaptureBackend.CaptureMonitor(AID: TKSMonitorID; Dst: TKSImage;
  out Hints: TKSRectArray; out HintsValid: Boolean): TKSCaptureResult;
var
  I, Y: Integer;
  ScreenDC: HDC;
  Rop: DWORD;
  Ok: Boolean;
  RowBytes: PtrInt;
begin
  Hints := nil;
  HintsValid := False;
  I := IndexOf(AID);
  if I < 0 then
    Exit(kcrLayoutChanged);
  ScreenDC := GetDC(0);
  if ScreenDC = 0 then
  begin
    FLastError := 'GetDC failed';
    Exit(kcrAccessLost);
  end;
  try
    if not EnsureBitmap(FMonitors[I], ScreenDC) then
    begin
      FLastError := 'CreateDIBSection failed';
      Exit(kcrError);
    end;
    Rop := SRCCOPY;
    if FUseCaptureBlt then
      Rop := Rop or CAPTUREBLT_ROP;
    Ok := BitBlt(FMonitors[I].MemDC, 0, 0, FMonitors[I].Info.Width, FMonitors[I].Info.Height,
      ScreenDC, FMonitors[I].Info.PositionX, FMonitors[I].Info.PositionY, Rop);
  finally
    ReleaseDC(0, ScreenDC);
  end;
  if not Ok then
  begin
    { Typically the secure desktop is active (UAC / lock screen). }
    FLastError := Format('BitBlt failed (%d)', [GetLastError]);
    Exit(kcrAccessLost);
  end;
  GdiFlush;
  Dst.SetSize(FMonitors[I].Info.Width, FMonitors[I].Info.Height);
  RowBytes := PtrInt(FMonitors[I].Info.Width) * 4;
  for Y := 0 to FMonitors[I].Info.Height - 1 do
  begin
    KSCopyOpaque(FMonitors[I].Bits + PtrInt(Y) * RowBytes, Dst.ScanLine(Y),
      FMonitors[I].Info.Width);
  end;
  Result := kcrOK;
end;

initialization
  KSRegisterBackend(TKSGDICaptureBackend, 50);
{$ENDIF}

end.
