{ KorgInputLibrary - backend abstraction and registry.

  Two kinds of platform backends:

  * TKIInjectBackend  - reproduces events on the controlled computer
                        through the native API (SendInput, XTest, CGEvent).
                        All coordinates are VIRTUAL physical pixels; the
                        backend converts them to whatever its API needs.
  * TKICaptureBackend - intercepts the local keyboard / mouse globally
                        (low-level hooks, XInput2 raw events) and delivers
                        standardized events on its own thread.

  Backends register themselves (unit initialization of the platform
  units, see KorgInputPlatform) with a priority; KICreateInjectBackend /
  KICreateCaptureBackend return the best one available at runtime.

  Built-in, platform-independent backends:
  * 'recording' (inject): records every call, configurable monitor list
    and layout. Used by tests, dry runs and the demos.
  * 'external'  (inject, KorgInputExternal unit): forwards to callbacks
    implemented by the host (Android JNI, Swift/Obj-C bridge, Wayland
    portal...). }
unit KorgInputManager;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, Classes, SyncObjs, KorgInputTypes, KorgInputEvents, KorgInputUnicode;

type
  TKIBackendCapability = (
    kbcAbsoluteMove, kbcRelativeMove, kbcButtons, kbcSideButtons,
    kbcWheel, kbcHWheel, kbcHighResWheel,
    kbcPhysicalKeys,     // inject by physical key (scancode / evdev / kVK)
    kbcLogicalKeys,      // resolve a logical key in the local layout
    kbcUnicodeText,      // inject arbitrary Unicode text
    kbcLockState,        // read Caps / Num / Scroll lock state
    kbcMonitorEnum,      // enumerate monitors
    kbcCursorPos         // read the pointer position
  );
  TKIBackendCaps = set of TKIBackendCapability;

  TKIInjectBackend = class
  protected
    FOpened: Boolean;
  public
    constructor Create; virtual;
    destructor Destroy; override;
    class function BackendName: string; virtual; abstract;
    class function IsSupported: Boolean; virtual;
    function Platform: TKIPlatform; virtual;
    function Capabilities: TKIBackendCaps; virtual; abstract;
    { Opens native resources; raises EKIBackendUnavailable on failure. }
    procedure Open; virtual;
    procedure Close; virtual;
    function GetMonitors(out M: TKIMonitorInfoArray): Boolean; virtual;
    function GetCursorPos(out X, Y: Integer): Boolean; virtual;
    function GetLockState(out Locks: TKIModifiers): Boolean; virtual;
    { VIRTUAL physical coordinates. }
    function MoveTo(X, Y: Integer): Boolean; virtual; abstract;
    function MoveBy(DX, DY: Integer): Boolean; virtual;
    function Button(B: TKIMouseButton; Down: Boolean): Boolean; virtual; abstract;
    { KI_WHEEL_DELTA units, positive = up / right. }
    function Wheel(Delta: Integer; Horizontal: Boolean): Boolean; virtual; abstract;
    { Physical key (HID usage). }
    function Key(KeyCode: LongWord; Down: Boolean): Boolean; virtual; abstract;
    { Logical key: a character (lower case) or KI_LOGICAL_NAMED key. On
      success UsedKey is the physical key pressed / released (the receiver
      uses it to release the same key later). Default implementation:
      named keys -> physical key, characters -> US layout. }
    function LogicalKey(Logical: LongWord; Down: Boolean; out UsedKey: LongWord): Boolean; virtual;
    { Inserts text: one or more grapheme clusters. }
    function Text(const CPs: TKICodePoints): Boolean; virtual; abstract;
    { Pushes buffered requests to the system (XFlush etc.). }
    procedure Flush; virtual;
    { True when a key held down through this API auto-repeats by itself
      (X server autorepeat): the receiver then drops remote repeats. }
    function NativeAutoRepeat: Boolean; virtual;
    property Opened: Boolean read FOpened;
  end;
  TKIInjectBackendClass = class of TKIInjectBackend;

  TKICaptureBackend = class
  protected
    FCallback: TKIEventCallback;
    FRunning: Boolean;
    FIgnoreInjected: Boolean;
    FOnError: TNotifyEvent;
    procedure Deliver(const E: TKIInputEvent);
  public
    constructor Create; virtual;
    destructor Destroy; override;
    class function BackendName: string; virtual; abstract;
    class function IsSupported: Boolean; virtual;
    function Platform: TKIPlatform; virtual;
    { Starts global capture; Callback is invoked on the capture thread. }
    procedure Start(ACallback: TKIEventCallback); virtual; abstract;
    procedure Stop; virtual; abstract;
    function GetMonitors(out M: TKIMonitorInfoArray): Boolean; virtual;
    property Running: Boolean read FRunning;
    { Skip events synthesized by injection APIs (default True): avoids
      loops when the same machine both captures and injects. }
    property IgnoreInjected: Boolean read FIgnoreInjected write FIgnoreInjected;
  end;
  TKICaptureBackendClass = class of TKICaptureBackend;

  { Recording backend. }
  TKIInjectedActionKind = (kiaMove, kiaMoveBy, kiaButton, kiaWheel, kiaKey, kiaText);
  TKIInjectedAction = record
    Kind: TKIInjectedActionKind;
    X, Y: Integer;
    Button: TKIMouseButton;
    Down: Boolean;
    Delta: Integer;
    Horizontal: Boolean;
    KeyCode: LongWord;
    Text: UTF8String;
    function ToString: string;
  end;
  TKIInjectedActionArray = array of TKIInjectedAction;

  { Maps a character to the physical key + Shift on a simulated layout. }
  TKICharToKeyFunc = function(CP: LongWord; out NeedShift: Boolean): LongWord;

  TKIRecordingInjectBackend = class(TKIInjectBackend)
  private
    FLock: TCriticalSection;
    FActions: TKIInjectedActionArray;
    FMonitors: TKIMonitorInfoArray;
    FCursorX, FCursorY: Integer;
    FLocks: TKIModifiers;
    FCharToKey: TKICharToKeyFunc;
    FFailKeys: Boolean;
    procedure Add(const A: TKIInjectedAction);
  public
    constructor Create; override;
    destructor Destroy; override;
    class function BackendName: string; override;
    function Capabilities: TKIBackendCaps; override;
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
    function Actions: TKIInjectedActionArray;
    function ActionsAsText: string;
    procedure ClearActions;
    procedure SetMonitors(const M: TKIMonitorInfoArray);
    property Locks: TKIModifiers read FLocks write FLocks;
    { Layout used by LogicalKey (default: US). }
    property CharToKey: TKICharToKeyFunc read FCharToKey write FCharToKey;
    { Test hook: Key() fails. }
    property FailKeys: Boolean read FFailKeys write FFailKeys;
  end;

  TKIBackendEntry = record
    Name: string;
    Priority: Integer;
    Supported: Boolean;
  end;
  TKIBackendEntryArray = array of TKIBackendEntry;

  { Facade over the registry. }
  TKorgInputManager = class
  public
    class procedure RegisterInject(AClass: TKIInjectBackendClass; Priority: Integer);
    class procedure RegisterCapture(AClass: TKICaptureBackendClass; Priority: Integer);
    class function InjectBackends: TKIBackendEntryArray;
    class function CaptureBackends: TKIBackendEntryArray;
    { Name = '' -> best supported backend (highest priority) excluding
      'recording'. Raises EKIBackendUnavailable when none. The backend
      is returned NOT opened. }
    class function CreateInject(const Name: string = ''): TKIInjectBackend;
    class function CreateCapture(const Name: string = ''): TKICaptureBackend;
  end;

function KICreateInjectBackend(const Name: string = ''): TKIInjectBackend;
function KICreateCaptureBackend(const Name: string = ''): TKICaptureBackend;

{ Simulated layouts for tests and documentation (character -> key). }
function KIUSCharToKey(CP: LongWord; out NeedShift: Boolean): LongWord;
function KIItalianCharToKey(CP: LongWord; out NeedShift: Boolean): LongWord;
function KIFrenchCharToKey(CP: LongWord; out NeedShift: Boolean): LongWord;
function KIGermanCharToKey(CP: LongWord; out NeedShift: Boolean): LongWord;

implementation

uses
  KorgInputKeyboard;

type
  TInjectReg = record
    C: TKIInjectBackendClass;
    P: Integer;
  end;
  TCaptureReg = record
    C: TKICaptureBackendClass;
    P: Integer;
  end;

var
  InjectRegs: array of TInjectReg;
  CaptureRegs: array of TCaptureReg;

{ TKIInjectBackend }

constructor TKIInjectBackend.Create;
begin
  inherited Create;
end;

destructor TKIInjectBackend.Destroy;
begin
  if FOpened then
    Close;
  inherited Destroy;
end;

class function TKIInjectBackend.IsSupported: Boolean;
begin
  Result := True;
end;

function TKIInjectBackend.Platform: TKIPlatform;
begin
  Result := kipUnknown;
end;

procedure TKIInjectBackend.Open;
begin
  FOpened := True;
end;

procedure TKIInjectBackend.Close;
begin
  FOpened := False;
end;

function TKIInjectBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
begin
  M := nil;
  Result := False;
end;

function TKIInjectBackend.GetCursorPos(out X, Y: Integer): Boolean;
begin
  X := 0;
  Y := 0;
  Result := False;
end;

function TKIInjectBackend.GetLockState(out Locks: TKIModifiers): Boolean;
begin
  Locks := [];
  Result := False;
end;

function TKIInjectBackend.MoveBy(DX, DY: Integer): Boolean;
var
  X, Y: Integer;
begin
  Result := GetCursorPos(X, Y) and MoveTo(X + DX, Y + DY);
end;

function TKIInjectBackend.LogicalKey(Logical: LongWord; Down: Boolean;
  out UsedKey: LongWord): Boolean;
var
  Shift: Boolean;
begin
  if KILogicalIsNamed(Logical) then
    UsedKey := KILogicalNamedKey(Logical)
  else if KILogicalIsChar(Logical) then
    UsedKey := KIUSKeyForChar(Logical, Shift)
  else
    UsedKey := 0;
  Result := (UsedKey <> 0) and Key(UsedKey, Down);
end;

procedure TKIInjectBackend.Flush;
begin
end;

function TKIInjectBackend.NativeAutoRepeat: Boolean;
begin
  Result := False;
end;

{ TKICaptureBackend }

constructor TKICaptureBackend.Create;
begin
  inherited Create;
  FIgnoreInjected := True;
end;

destructor TKICaptureBackend.Destroy;
begin
  if FRunning then
    Stop;
  inherited Destroy;
end;

class function TKICaptureBackend.IsSupported: Boolean;
begin
  Result := True;
end;

function TKICaptureBackend.Platform: TKIPlatform;
begin
  Result := kipUnknown;
end;

function TKICaptureBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
begin
  M := nil;
  Result := False;
end;

procedure TKICaptureBackend.Deliver(const E: TKIInputEvent);
begin
  if Assigned(FCallback) then
    FCallback(E);
end;

{ TKIInjectedAction }

function TKIInjectedAction.ToString: string;
begin
  case Kind of
    kiaMove: Result := Format('move %d,%d', [X, Y]);
    kiaMoveBy: Result := Format('moveby %d,%d', [X, Y]);
    kiaButton: Result := Format('button %s %s', [KIMouseButtonToStr(Button),
      BoolToStr(Down, 'down', 'up')]);
    kiaWheel: Result := Format('%s %d', [BoolToStr(Horizontal, 'hwheel', 'wheel'), Delta]);
    kiaKey: Result := Format('key %s %s', [KIKeyName(KeyCode), BoolToStr(Down, 'down', 'up')]);
    kiaText: Result := Format('text "%s"', [string(Text)]);
  end;
end;

{ TKIRecordingInjectBackend }

constructor TKIRecordingInjectBackend.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FCharToKey := @KIUSCharToKey;
  SetLength(FMonitors, 1);
  FMonitors[0] := KIMonitor(1, 0, 0, 1920, 1080, True, 'recording');
end;

destructor TKIRecordingInjectBackend.Destroy;
begin
  inherited Destroy;
  FLock.Free;
end;

class function TKIRecordingInjectBackend.BackendName: string;
begin
  Result := 'recording';
end;

function TKIRecordingInjectBackend.Capabilities: TKIBackendCaps;
begin
  Result := [Low(TKIBackendCapability)..High(TKIBackendCapability)];
end;

procedure TKIRecordingInjectBackend.Add(const A: TKIInjectedAction);
begin
  FLock.Enter;
  try
    SetLength(FActions, Length(FActions) + 1);
    FActions[High(FActions)] := A;
  finally
    FLock.Leave;
  end;
end;

function TKIRecordingInjectBackend.GetMonitors(out M: TKIMonitorInfoArray): Boolean;
begin
  FLock.Enter;
  M := Copy(FMonitors);
  FLock.Leave;
  Result := True;
end;

procedure TKIRecordingInjectBackend.SetMonitors(const M: TKIMonitorInfoArray);
begin
  FLock.Enter;
  FMonitors := Copy(M);
  FLock.Leave;
end;

function TKIRecordingInjectBackend.GetCursorPos(out X, Y: Integer): Boolean;
begin
  X := FCursorX;
  Y := FCursorY;
  Result := True;
end;

function TKIRecordingInjectBackend.GetLockState(out Locks: TKIModifiers): Boolean;
begin
  Locks := FLocks;
  Result := True;
end;

function TKIRecordingInjectBackend.MoveTo(X, Y: Integer): Boolean;
var
  A: TKIInjectedAction;
begin
  A := Default(TKIInjectedAction);
  A.Kind := kiaMove;
  A.X := X;
  A.Y := Y;
  FCursorX := X;
  FCursorY := Y;
  Add(A);
  Result := True;
end;

function TKIRecordingInjectBackend.MoveBy(DX, DY: Integer): Boolean;
var
  A: TKIInjectedAction;
begin
  A := Default(TKIInjectedAction);
  A.Kind := kiaMoveBy;
  A.X := DX;
  A.Y := DY;
  Inc(FCursorX, DX);
  Inc(FCursorY, DY);
  Add(A);
  Result := True;
end;

function TKIRecordingInjectBackend.Button(B: TKIMouseButton; Down: Boolean): Boolean;
var
  A: TKIInjectedAction;
begin
  A := Default(TKIInjectedAction);
  A.Kind := kiaButton;
  A.Button := B;
  A.Down := Down;
  Add(A);
  Result := True;
end;

function TKIRecordingInjectBackend.Wheel(Delta: Integer; Horizontal: Boolean): Boolean;
var
  A: TKIInjectedAction;
begin
  A := Default(TKIInjectedAction);
  A.Kind := kiaWheel;
  A.Delta := Delta;
  A.Horizontal := Horizontal;
  Add(A);
  Result := True;
end;

function TKIRecordingInjectBackend.Key(KeyCode: LongWord; Down: Boolean): Boolean;
var
  A: TKIInjectedAction;
  M: TKIModifier;
begin
  if FFailKeys then
    Exit(False);
  A := Default(TKIInjectedAction);
  A.Kind := kiaKey;
  A.KeyCode := KeyCode;
  A.Down := Down;
  Add(A);
  { Lock keys toggle on press. }
  if Down and KIIsLockKey(KeyCode) and KIModifierOfKey(KeyCode, M) then
    if M in FLocks then
      Exclude(FLocks, M)
    else
      Include(FLocks, M);
  Result := True;
end;

function TKIRecordingInjectBackend.LogicalKey(Logical: LongWord; Down: Boolean;
  out UsedKey: LongWord): Boolean;
var
  Shift: Boolean;
begin
  if KILogicalIsChar(Logical) and Assigned(FCharToKey) then
  begin
    UsedKey := FCharToKey(Logical, Shift);
    Result := (UsedKey <> 0) and Key(UsedKey, Down);
  end
  else
    Result := inherited LogicalKey(Logical, Down, UsedKey);
end;

function TKIRecordingInjectBackend.Text(const CPs: TKICodePoints): Boolean;
var
  A: TKIInjectedAction;
begin
  A := Default(TKIInjectedAction);
  A.Kind := kiaText;
  A.Text := KICodePointsToUTF8(CPs);
  Add(A);
  Result := True;
end;

function TKIRecordingInjectBackend.Actions: TKIInjectedActionArray;
begin
  FLock.Enter;
  Result := Copy(FActions);
  FLock.Leave;
end;

function TKIRecordingInjectBackend.ActionsAsText: string;
var
  A: TKIInjectedActionArray;
  I: Integer;
begin
  A := Actions;
  Result := '';
  for I := 0 to High(A) do
  begin
    if I > 0 then
      Result := Result + '; ';
    Result := Result + A[I].ToString;
  end;
end;

procedure TKIRecordingInjectBackend.ClearActions;
begin
  FLock.Enter;
  FActions := nil;
  FLock.Leave;
end;

{ simulated layouts }

function KIUSCharToKey(CP: LongWord; out NeedShift: Boolean): LongWord;
begin
  Result := KIUSKeyForChar(CP, NeedShift);
end;

function KIItalianCharToKey(CP: LongWord; out NeedShift: Boolean): LongWord;
begin
  NeedShift := False;
  case CP of
    $E0 {à}: Result := KIK_QUOTE;
    $E8 {è}: Result := KIK_BRACKETLEFT;
    $EC {ì}: Result := KIK_EQUAL;
    $F2 {ò}: Result := KIK_SEMICOLON;
    $F9 {ù}: Result := KIK_BACKSLASH;
    Ord(''''): Result := KIK_MINUS;
    Ord('-'): Result := KIK_SLASH;
    Ord('+'): Result := KIK_BRACKETRIGHT;
    Ord('<'): Result := KIK_INTLBACKSLASH;
  else
    if (CP = Ord('/')) or (CP = Ord(';')) or (CP = Ord('[')) or (CP = Ord(']')) or
      (CP = Ord('=')) or (CP = Ord('\')) or (CP = Ord('`')) then
      Result := 0      // other positions / AltGr on the Italian layout
    else
      Result := KIUSKeyForChar(CP, NeedShift);
  end;
end;

function KIFrenchCharToKey(CP: LongWord; out NeedShift: Boolean): LongWord;
begin
  NeedShift := False;
  case CP of
    Ord('a'): Result := KIK_Q;
    Ord('q'): Result := KIK_A;
    Ord('z'): Result := KIK_W;
    Ord('w'): Result := KIK_Z;
    Ord('m'): Result := KIK_SEMICOLON;
    Ord(','): Result := KIK_M;
    Ord(';'): Result := KIK_COMMA;
    Ord(':'): Result := KIK_PERIOD;
    Ord('!'): Result := KIK_SLASH;
    $E9 {é}: Result := KIK_2;
    $E8 {è}: Result := KIK_7;
    $E7 {ç}: Result := KIK_9;
    $E0 {à}: Result := KIK_0;
    Ord('&'): Result := KIK_1;
  else
    if (CP >= Ord('0')) and (CP <= Ord('9')) then
    begin
      NeedShift := True;
      Result := KIUSKeyForChar(CP, NeedShift);
      NeedShift := True;
    end
    else if (CP >= Ord('a')) and (CP <= Ord('z')) then
      Result := KIUSKeyForChar(CP, NeedShift)
    else
      Result := 0;
  end;
end;

function KIGermanCharToKey(CP: LongWord; out NeedShift: Boolean): LongWord;
begin
  NeedShift := False;
  case CP of
    Ord('y'): Result := KIK_Z;
    Ord('z'): Result := KIK_Y;
    $F6 {ö}: Result := KIK_SEMICOLON;
    $E4 {ä}: Result := KIK_QUOTE;
    $FC {ü}: Result := KIK_BRACKETLEFT;
    $DF {ß}: Result := KIK_MINUS;
    Ord('-'): Result := KIK_SLASH;
    Ord('+'): Result := KIK_BRACKETRIGHT;
    Ord('#'): Result := KIK_BACKSLASH;
    Ord('<'): Result := KIK_INTLBACKSLASH;
  else
    if ((CP >= Ord('a')) and (CP <= Ord('z'))) or ((CP >= Ord('0')) and (CP <= Ord('9'))) or
      (CP = Ord(',')) or (CP = Ord('.')) or (CP = Ord(' ')) then
      Result := KIUSKeyForChar(CP, NeedShift)
    else
      Result := 0;
  end;
end;

{ registry }

class procedure TKorgInputManager.RegisterInject(AClass: TKIInjectBackendClass; Priority: Integer);
begin
  SetLength(InjectRegs, Length(InjectRegs) + 1);
  InjectRegs[High(InjectRegs)].C := AClass;
  InjectRegs[High(InjectRegs)].P := Priority;
end;

class procedure TKorgInputManager.RegisterCapture(AClass: TKICaptureBackendClass; Priority: Integer);
begin
  SetLength(CaptureRegs, Length(CaptureRegs) + 1);
  CaptureRegs[High(CaptureRegs)].C := AClass;
  CaptureRegs[High(CaptureRegs)].P := Priority;
end;

class function TKorgInputManager.InjectBackends: TKIBackendEntryArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(InjectRegs));
  for I := 0 to High(InjectRegs) do
  begin
    Result[I].Name := InjectRegs[I].C.BackendName;
    Result[I].Priority := InjectRegs[I].P;
    Result[I].Supported := InjectRegs[I].C.IsSupported;
  end;
end;

class function TKorgInputManager.CaptureBackends: TKIBackendEntryArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(CaptureRegs));
  for I := 0 to High(CaptureRegs) do
  begin
    Result[I].Name := CaptureRegs[I].C.BackendName;
    Result[I].Priority := CaptureRegs[I].P;
    Result[I].Supported := CaptureRegs[I].C.IsSupported;
  end;
end;

class function TKorgInputManager.CreateInject(const Name: string): TKIInjectBackend;
var
  I, Best: Integer;
begin
  Best := -1;
  for I := 0 to High(InjectRegs) do
    if Name <> '' then
    begin
      if SameText(InjectRegs[I].C.BackendName, Name) then
      begin
        Best := I;
        Break;
      end;
    end
    else if (InjectRegs[I].C <> TKIRecordingInjectBackend) and InjectRegs[I].C.IsSupported and
      ((Best < 0) or (InjectRegs[I].P > InjectRegs[Best].P)) then
      Best := I;
  if Best < 0 then
    if Name <> '' then
      raise EKIBackendUnavailable.CreateFmt('Inject backend "%s" not registered', [Name])
    else
      raise EKIBackendUnavailable.Create('No input injection backend available on this system');
  if not InjectRegs[Best].C.IsSupported then
    raise EKIBackendUnavailable.CreateFmt('Inject backend "%s" not supported here',
      [InjectRegs[Best].C.BackendName]);
  Result := InjectRegs[Best].C.Create;
end;

class function TKorgInputManager.CreateCapture(const Name: string): TKICaptureBackend;
var
  I, Best: Integer;
begin
  Best := -1;
  for I := 0 to High(CaptureRegs) do
    if Name <> '' then
    begin
      if SameText(CaptureRegs[I].C.BackendName, Name) then
      begin
        Best := I;
        Break;
      end;
    end
    else if CaptureRegs[I].C.IsSupported and
      ((Best < 0) or (CaptureRegs[I].P > CaptureRegs[Best].P)) then
      Best := I;
  if Best < 0 then
    if Name <> '' then
      raise EKIBackendUnavailable.CreateFmt('Capture backend "%s" not registered', [Name])
    else
      raise EKIBackendUnavailable.Create('No global input capture backend available on this system');
  if not CaptureRegs[Best].C.IsSupported then
    raise EKIBackendUnavailable.CreateFmt('Capture backend "%s" not supported here',
      [CaptureRegs[Best].C.BackendName]);
  Result := CaptureRegs[Best].C.Create;
end;

function KICreateInjectBackend(const Name: string): TKIInjectBackend;
begin
  Result := TKorgInputManager.CreateInject(Name);
end;

function KICreateCaptureBackend(const Name: string): TKICaptureBackend;
begin
  Result := TKorgInputManager.CreateCapture(Name);
end;

initialization
  TKorgInputManager.RegisterInject(TKIRecordingInjectBackend, 0);
end.
