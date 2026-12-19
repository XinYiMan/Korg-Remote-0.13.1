{ KorgInputLibrary - 'external' injection backend.

  Forwards every injection request to callbacks installed by the host
  application. It is the integration point for platforms whose input
  APIs are not callable from plain native code, or not implemented in
  Pascal in this version:

  * Android: an AccessibilityService (dispatchGesture for pointer
    strokes, performGlobalAction, ACTION_SET_TEXT) or an InputMethodService
    (sendKeyEvent / commitText) written in Java/Kotlin, reached via JNI;
  * Linux Wayland: xdg-desktop-portal RemoteDesktop (D-Bus) or libei;
  * any custom / test environment.

  The callbacks are plain cdecl functions with a user pointer, so they
  can be implemented in C, in a JNI bridge or in Pascal. All coordinates
  are VIRTUAL physical pixels (the bridge converts to dp / points with
  TKorgInputCoordinates.PhysicalToLogical if needed). Unset callbacks
  make the corresponding capability unavailable. }
unit KorgInputExternal;

{$I ../../KorgInput.inc}

interface

uses
  SysUtils, KorgInputTypes, KorgInputManager, KorgInputUnicode;

type
  { Plain C layout of a monitor for the bridge. }
  TKIExternalMonitor = record
    MonitorID: LongWord;
    X, Y, Width, Height: LongInt;
    Primary: LongInt;          // 0 / 1
    Orientation: LongInt;      // TKIOrientation
    ScaleX1000: LongInt;       // 1000 = 100 %
    LogicalX, LogicalY, LogicalWidth, LogicalHeight: LongInt;  // 0 = unknown
  end;
  PKIExternalMonitor = ^TKIExternalMonitor;

  TKIExternalCallbacks = record
    UserData: Pointer;
    MoveTo: function(UserData: Pointer; X, Y: LongInt): LongBool; cdecl;
    MoveBy: function(UserData: Pointer; DX, DY: LongInt): LongBool; cdecl;
    { Button: TKIMouseButton ordinal (1 left, 2 right, 3 middle, 4 x1, 5 x2) }
    Button: function(UserData: Pointer; Button: LongInt; Down: LongBool): LongBool; cdecl;
    Wheel: function(UserData: Pointer; Delta: LongInt; Horizontal: LongBool): LongBool; cdecl;
    { KeyCode = HID usage; NativeCode = Android KEYCODE_* on Android,
      Linux evdev code elsewhere (0 when unknown). }
    Key: function(UserData: Pointer; KeyCode, NativeCode: LongWord; Down: LongBool): LongBool; cdecl;
    { UTF-8 text, not NUL-terminated. }
    Text: function(UserData: Pointer; Utf8: PAnsiChar; Len: LongInt): LongBool; cdecl;
    { Fills up to Max monitors, returns the number written (0 = unknown). }
    GetMonitors: function(UserData: Pointer; Buf: PKIExternalMonitor; Max: LongInt): LongInt; cdecl;
    GetCursorPos: function(UserData: Pointer; X, Y: PLongInt): LongBool; cdecl;
  end;
  PKIExternalCallbacks = ^TKIExternalCallbacks;

  TKIExternalInjectBackend = class(TKIInjectBackend)
  private
    FCB: TKIExternalCallbacks;
  public
    constructor Create; overload; override;
    constructor Create(const ACallbacks: TKIExternalCallbacks); reintroduce; overload;
    class function BackendName: string; override;
    { True once KISetExternalCallbacks installed callbacks. }
    class function IsSupported: Boolean; override;
    function Platform: TKIPlatform; override;
    function Capabilities: TKIBackendCaps; override;
    function GetMonitors(out M: TKIMonitorInfoArray): Boolean; override;
    function GetCursorPos(out X, Y: Integer): Boolean; override;
    function MoveTo(X, Y: Integer): Boolean; override;
    function MoveBy(DX, DY: Integer): Boolean; override;
    function Button(B: TKIMouseButton; Down: Boolean): Boolean; override;
    function Wheel(Delta: Integer; Horizontal: Boolean): Boolean; override;
    function Key(KeyCode: LongWord; Down: Boolean): Boolean; override;
    function Text(const CPs: TKICodePoints): Boolean; override;
  end;

{ Installs the process-wide callbacks used by backends created through
  the registry (KICreateInjectBackend('external') or automatic choice
  when no native backend exists). }
procedure KISetExternalCallbacks(const ACallbacks: TKIExternalCallbacks);
procedure KIClearExternalCallbacks;

implementation

uses
  KorgInputKeyboard;

var
  GlobalCB: TKIExternalCallbacks;
  GlobalSet: Boolean = False;

procedure KISetExternalCallbacks(const ACallbacks: TKIExternalCallbacks);
begin
  GlobalCB := ACallbacks;
  GlobalSet := True;
end;

procedure KIClearExternalCallbacks;
begin
  GlobalCB := Default(TKIExternalCallbacks);
  GlobalSet := False;
end;

constructor TKIExternalInjectBackend.Create;
begin
  inherited Create;
  FCB := GlobalCB;
end;

constructor TKIExternalInjectBackend.Create(const ACallbacks: TKIExternalCallbacks);
begin
  inherited Create;
  FCB := ACallbacks;
end;

class function TKIExternalInjectBackend.BackendName: string;
begin
  Result := 'external';
end;

class function TKIExternalInjectBackend.IsSupported: Boolean;
begin
  Result := GlobalSet;
end;

function TKIExternalInjectBackend.Platform: TKIPlatform;
begin
  {$IFDEF ANDROID}
  Result := kipAndroid;
  {$ELSE}
  Result := kipUnknown;
  {$ENDIF}
end;

function TKIExternalInjectBackend.Capabilities: TKIBackendCaps;
begin
  Result := [];
  if Assigned(FCB.MoveTo) then Include(Result, kbcAbsoluteMove);
  if Assigned(FCB.MoveBy) then Include(Result, kbcRelativeMove);
  if Assigned(FCB.Button) then Result := Result + [kbcButtons, kbcSideButtons];
  if Assigned(FCB.Wheel) then Result := Result + [kbcWheel, kbcHWheel, kbcHighResWheel];
  if Assigned(FCB.Key) then Include(Result, kbcPhysicalKeys);
  if Assigned(FCB.Text) then Include(Result, kbcUnicodeText);
  if Assigned(FCB.GetMonitors) then Include(Result, kbcMonitorEnum);
  if Assigned(FCB.GetCursorPos) then Include(Result, kbcCursorPos);
end;

function TKIExternalInjectBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
var
  Buf: array[0..31] of TKIExternalMonitor;
  N, I: Integer;
  Mon: TKIMonitorInfo;
begin
  M := nil;
  if not Assigned(FCB.GetMonitors) then
    Exit(False);
  FillChar(Buf, SizeOf(Buf), 0);
  N := FCB.GetMonitors(FCB.UserData, @Buf[0], Length(Buf));
  if N > Length(Buf) then
    N := Length(Buf);
  SetLength(M, 0);
  for I := 0 to N - 1 do
  begin
    if (Buf[I].MonitorID = 0) or (Buf[I].Width <= 0) or (Buf[I].Height <= 0) then
      Continue;
    Mon := KIMonitor(Buf[I].MonitorID, Buf[I].X, Buf[I].Y, Buf[I].Width,
      Buf[I].Height, Buf[I].Primary <> 0, '');
    if (Buf[I].Orientation >= 0) and (Buf[I].Orientation <= Ord(High(TKIOrientation))) then
      Mon.Orientation := TKIOrientation(Buf[I].Orientation);
    if Buf[I].ScaleX1000 > 0 then
      Mon.ScaleFactor := Buf[I].ScaleX1000 / 1000;
    if (Buf[I].LogicalWidth > 0) and (Buf[I].LogicalHeight > 0) then
    begin
      Mon.LogicalX := Buf[I].LogicalX;
      Mon.LogicalY := Buf[I].LogicalY;
      Mon.LogicalWidth := Buf[I].LogicalWidth;
      Mon.LogicalHeight := Buf[I].LogicalHeight;
    end;
    SetLength(M, Length(M) + 1);
    M[High(M)] := Mon;
  end;
  Result := Length(M) > 0;
end;

function TKIExternalInjectBackend.GetCursorPos(out X, Y: Integer): Boolean;
var
  LX, LY: LongInt;
begin
  X := 0;
  Y := 0;
  if not Assigned(FCB.GetCursorPos) then
    Exit(False);
  LX := 0;
  LY := 0;
  Result := FCB.GetCursorPos(FCB.UserData, @LX, @LY);
  X := LX;
  Y := LY;
end;

function TKIExternalInjectBackend.MoveTo(X, Y: Integer): Boolean;
begin
  Result := Assigned(FCB.MoveTo) and FCB.MoveTo(FCB.UserData, X, Y);
end;

function TKIExternalInjectBackend.MoveBy(DX, DY: Integer): Boolean;
begin
  if Assigned(FCB.MoveBy) then
    Result := FCB.MoveBy(FCB.UserData, DX, DY)
  else
    Result := inherited MoveBy(DX, DY);
end;

function TKIExternalInjectBackend.Button(B: TKIMouseButton; Down: Boolean): Boolean;
begin
  Result := Assigned(FCB.Button) and FCB.Button(FCB.UserData, Ord(B), Down);
end;

function TKIExternalInjectBackend.Wheel(Delta: Integer; Horizontal: Boolean): Boolean;
begin
  Result := Assigned(FCB.Wheel) and FCB.Wheel(FCB.UserData, Delta, Horizontal);
end;

function TKIExternalInjectBackend.Key(KeyCode: LongWord; Down: Boolean): Boolean;
var
  Native: LongWord;
begin
  if not Assigned(FCB.Key) then
    Exit(False);
  {$IFDEF ANDROID}
  Native := KIKeyToAndroid(KeyCode);
  {$ELSE}
  Native := KIKeyToEvdev(KeyCode);
  {$ENDIF}
  Result := FCB.Key(FCB.UserData, KeyCode, Native, Down);
end;

function TKIExternalInjectBackend.Text(const CPs: TKICodePoints): Boolean;
var
  S: UTF8String;
begin
  if not Assigned(FCB.Text) then
    Exit(False);
  S := KICodePointsToUTF8(CPs);
  Result := (S <> '') and FCB.Text(FCB.UserData, PAnsiChar(S), Length(S));
end;

initialization
  TKorgInputManager.RegisterInject(TKIExternalInjectBackend, 10);
end.
