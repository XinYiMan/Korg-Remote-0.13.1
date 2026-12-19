{ KorgInputLibrary - basic types shared by every module.

  This unit has no dependencies on other library units. It defines the
  OS-independent representation of mouse, keyboard and text events, the
  monitor description (same model as KorgScreenLibrary's TKSMonitorInfo),
  enumerations used on the wire (explicit numeric values that must never
  be reassigned), exceptions and a monotonic clock. }
unit KorgInputTypes;

{$I ../KorgInput.inc}

interface

uses
  SysUtils;

const
  KI_LIBRARY_VERSION = '1.0.0';

  { Wheel units: one detent ("notch") is 120 units, as on Windows.
    High-resolution devices produce fractions of a notch. Positive values
    scroll away from the user (up) or to the right. }
  KI_WHEEL_DELTA = 120;

  { Normalized coordinate range (kcsNormalized): 0..65535 inclusive. }
  KI_NORMALIZED_MAX = 65535;

type
  EKorgInput = class(Exception);
  { Raised by decoders on malformed / untrusted input. }
  EKIInvalidData = class(EKorgInput);
  EKILimitExceeded = class(EKIInvalidData);
  EKIBackendError = class(EKorgInput);
  EKIBackendUnavailable = class(EKIBackendError);

  TKIMonitorID = LongWord;    // same as TKSMonitorID (KorgScreenLibrary)
  TKISessionID = QWord;
  TKISequenceID = QWord;
  { Microseconds of the sender's monotonic clock. Only differences between
    timestamps of the same sender are meaningful. }
  TKITimestamp = QWord;

  { Rectangle with origin and size; coordinates may be negative in
    virtual-desktop space. Same semantics as TKSRect. }
  TKIRect = record
    X, Y, Width, Height: Integer;
    class function Make(AX, AY, AW, AH: Integer): TKIRect; static; inline;
    function Right: Integer; inline;   // exclusive
    function Bottom: Integer; inline;  // exclusive
    function IsEmpty: Boolean; inline;
    function Contains(PX, PY: Integer): Boolean; inline;
    function Union(const B: TKIRect): TKIRect;
    function ToString: string;
  end;

  TKIPoint = record
    X, Y: Integer;
    class function Make(AX, AY: Integer): TKIPoint; static; inline;
  end;

  { Floating point point used by surface / logical conversions. }
  TKIPointF = record
    X, Y: Double;
    class function Make(AX, AY: Double): TKIPointF; static; inline;
  end;

  { Rotation of the monitor content (wire values, identical to
    TKSOrientation of KorgScreenLibrary). }
  TKIOrientation = (
    kioLandscape = 0,          // 0 degrees
    kioPortrait = 1,           // 90 degrees
    kioLandscapeFlipped = 2,   // 180 degrees
    kioPortraitFlipped = 3     // 270 degrees
  );

  { Description of one monitor of the controlled computer.

    Physical model (identical to KorgScreenLibrary): Position/Width/Height
    are PHYSICAL pixels in the virtual desktop, after rotation; Position
    may be negative. This is the space of the images produced by
    KorgScreenLibrary and of the coordinates carried by input events.

    Logical model (extension): the same monitor in the OS "logical" space
    used by APIs that work in points / DIPs (macOS Quartz, Android dp,
    DPI-unaware Windows processes). LogicalWidth = 0 means "unknown":
    the logical rectangle is then derived as Position + Size / Scale. }
  TKIMonitorInfo = record
    MonitorID: TKIMonitorID;
    Name: string;           // UTF-8, informative
    Width, Height: Integer;
    PositionX, PositionY: Integer;
    BitsPerPixel: Integer;
    Primary: Boolean;
    Orientation: TKIOrientation;
    ScaleFactor: Double;    // 1.0 when unknown
    LogicalX, LogicalY: Integer;
    LogicalWidth, LogicalHeight: Integer;
    function Bounds: TKIRect; inline;
    function LogicalBounds: TKIRect;
    function Scale: Double; inline; // ScaleFactor, 1.0 if not positive
    function ToString: string;
  end;
  TKIMonitorInfoArray = array of TKIMonitorInfo;

  { Platform that produced an event (informative, wire values). }
  TKIPlatform = (
    kipUnknown = 0,
    kipWindows = 1,
    kipLinuxX11 = 2,
    kipLinuxWayland = 3,
    kipMacOS = 4,
    kipAndroid = 5,
    kipApplication = 6   // event synthesized by the application (viewer)
  );

  { Modifier keys / lock states. The ordinal is the bit number on the
    wire (u16 bitmask). }
  TKIModifier = (
    kmShiftLeft = 0, kmShiftRight = 1,
    kmCtrlLeft = 2, kmCtrlRight = 3,
    kmAltLeft = 4, kmAltRight = 5,        // AltRight = AltGr on ISO layouts
    kmMetaLeft = 6, kmMetaRight = 7,      // Windows / Command / Super
    kmCapsLock = 8, kmNumLock = 9, kmScrollLock = 10,
    kmFn = 11
  );
  TKIModifiers = set of TKIModifier;

  TKIEventKind = (
    kekMouse = 1,
    kekKeyboard = 2,
    kekText = 3
  );

  TKIMouseEventType = (
    kmeMove = 1,          // absolute position (X, Y in CoordSpace)
    kmeMoveRelative = 2,  // DeltaX / DeltaY in physical pixels (mickeys)
    kmeButtonDown = 3,
    kmeButtonUp = 4,
    kmeWheel = 5,         // vertical wheel, WheelDelta
    kmeHWheel = 6         // horizontal wheel, WheelDelta (positive = right)
  );

  TKIMouseButton = (
    kmbNone = 0,
    kmbLeft = 1,
    kmbRight = 2,
    kmbMiddle = 3,
    kmbX1 = 4,     // "back" side button (button 4)
    kmbX2 = 5      // "forward" side button (button 5)
  );
  TKIMouseButtons = set of TKIMouseButton;

  { Space in which X/Y of an absolute mouse event are expressed. }
  TKICoordSpace = (
    { Physical pixels of the controlled computer's virtual desktop, as
      described by its monitor configuration (ConfigID). Default. }
    kcsVirtual = 0,
    { Physical pixels relative to the top-left corner of MonitorID.
      Survives a change of monitor positions. }
    kcsMonitor = 1,
    { 0..65535 across MonitorID (or the whole virtual desktop when
      MonitorID = 0). Survives resolution changes too. }
    kcsNormalized = 2
  );

  TKIKeyEventType = (
    kkeKeyDown = 1,
    kkeKeyUp = 2
  );

  { Standardized mouse event. }
  TKIMouseEvent = record
    EventType: TKIMouseEventType;
    X, Y: Integer;              // absolute position (kmeMove, also filled for buttons)
    DeltaX, DeltaY: Integer;    // kmeMoveRelative
    Button: TKIMouseButton;     // kmeButtonDown / kmeButtonUp
    WheelDelta: Integer;        // kmeWheel / kmeHWheel, KI_WHEEL_DELTA per notch
    MonitorID: TKIMonitorID;    // destination monitor, 0 = unknown / virtual
    CoordSpace: TKICoordSpace;
    Buttons: TKIMouseButtons;   // buttons held after the event (informative)
    Modifiers: TKIModifiers;    // modifiers held (informative)
    Timestamp: TKITimestamp;
    SequenceID: TKISequenceID;
  end;

  { Standardized keyboard event.

    Three distinct identities are carried:
    1. KeyCode   - PHYSICAL key: USB HID usage (page shl 16 or usage),
                   e.g. $00070004 = the key labelled "A" on a US keyboard,
                   whatever the active layout. OS independent.
    2. VirtualKeyCode - LOGICAL key in the sender's layout: for keys that
                   produce a character, the Unicode code point of the
                   unshifted character (e.g. 'q' for HID KeyA on AZERTY);
                   otherwise KI_LOGICAL_NAMED or KeyCode (see
                   KorgInputKeyboard). OS independent.
    3. UnicodeCodePoint - character actually produced with the current
                   modifiers, 0 when none / unknown.
    ScanCode is the PC/AT set-1 scancode of the physical key in Windows
    notation ($E0xx for extended keys), derived from KeyCode; NativeCode
    is the raw code of the sender's OS (informative, SourcePlatform). }
  TKIKeyboardEvent = record
    EventType: TKIKeyEventType;
    KeyCode: LongWord;
    ScanCode: LongWord;
    VirtualKeyCode: LongWord;
    UnicodeCodePoint: LongWord;
    Modifiers: TKIModifiers;
    IsExtended: Boolean;
    IsRepeat: Boolean;
    NativeCode: LongWord;
    SourcePlatform: TKIPlatform;
    Timestamp: TKITimestamp;
    SequenceID: TKISequenceID;
  end;

  { Text to insert as-is (text mode). May contain any Unicode sequence:
    surrogate pairs, combining marks, emoji ZWJ sequences, several
    grapheme clusters. Encoded as UTF-8. }
  TKITextEvent = record
    Text: UTF8String;
    Timestamp: TKITimestamp;
    SequenceID: TKISequenceID;
  end;

  { Any event. Only the member selected by Kind is meaningful. }
  TKIInputEvent = record
    Kind: TKIEventKind;
    Mouse: TKIMouseEvent;
    Keyboard: TKIKeyboardEvent;
    Text: TKITextEvent;
    function SequenceID: TKISequenceID;
    function Timestamp: TKITimestamp;
    procedure SetStamp(ASeq: TKISequenceID; ATime: TKITimestamp);
  end;
  TKIInputEventArray = array of TKIInputEvent;

  { Names required by the project specification. }
  TMouseEvent = TKIMouseEvent;
  TKeyboardEvent = TKIKeyboardEvent;

  { How keyboard input is reproduced on the controlled computer. }
  TKIKeyboardMode = (
    { Reproduce the physical key (KeyCode): the controlled computer's own
      layout decides the character. Keeps key positions (games, shortcuts
      by position, terminals). }
    kkmPhysical = 0,
    { Insert the Unicode text produced on the controlling computer; keys
      without text (arrows, F-keys, shortcuts with Ctrl/Alt/Meta) are
      reproduced by logical key, falling back to the physical key.
      Correct characters even with different layouts. }
    kkmText = 1
  );

function KIModifiersToWord(M: TKIModifiers): Word; inline;
function KIModifiersFromWord(W: Word): TKIModifiers; inline;
function KIButtonsToByte(B: TKIMouseButtons): Byte; inline;
function KIButtonsFromByte(B: Byte): TKIMouseButtons; inline;
function KIModifiersToStr(M: TKIModifiers): string;
function KIMouseButtonToStr(B: TKIMouseButton): string;
function KIMouseEventTypeToStr(T: TKIMouseEventType): string;
function KIOrientationToStr(O: TKIOrientation): string;
function KIPlatformToStr(P: TKIPlatform): string;

{ Monotonic clock in microseconds (arbitrary origin). }
function KINowMicros: TKITimestamp;

{ Stable 32-bit identifier from a string (FNV-1a, same as KSStableID).
  Never returns 0. }
function KIStableID(const S: string): TKIMonitorID;

function KIMonitor(AID: TKIMonitorID; AX, AY, AW, AH: Integer;
  APrimary: Boolean = False; const AName: string = ''; AScale: Double = 1.0): TKIMonitorInfo;

function KIMouseEvent(AType: TKIMouseEventType; AX, AY: Integer;
  AButton: TKIMouseButton = kmbNone; AWheel: Integer = 0): TKIMouseEvent;

implementation

{$IFDEF WINDOWS}
uses
  Windows;
{$ENDIF}
{$IFDEF LINUX}
uses
  Linux, UnixType;
{$ENDIF}

{ TKIRect }

class function TKIRect.Make(AX, AY, AW, AH: Integer): TKIRect;
begin
  Result.X := AX;
  Result.Y := AY;
  Result.Width := AW;
  Result.Height := AH;
end;

function TKIRect.Right: Integer;
begin
  Result := X + Width;
end;

function TKIRect.Bottom: Integer;
begin
  Result := Y + Height;
end;

function TKIRect.IsEmpty: Boolean;
begin
  Result := (Width <= 0) or (Height <= 0);
end;

function TKIRect.Contains(PX, PY: Integer): Boolean;
begin
  Result := (PX >= X) and (PY >= Y) and (PX < X + Width) and (PY < Y + Height);
end;

function TKIRect.Union(const B: TKIRect): TKIRect;
var
  L, T, R, Bt: Integer;
begin
  if IsEmpty then
    Exit(B);
  if B.IsEmpty then
    Exit(Self);
  L := X; if B.X < L then L := B.X;
  T := Y; if B.Y < T then T := B.Y;
  R := Right; if B.Right > R then R := B.Right;
  Bt := Bottom; if B.Bottom > Bt then Bt := B.Bottom;
  Result := TKIRect.Make(L, T, R - L, Bt - T);
end;

function TKIRect.ToString: string;
begin
  Result := Format('(%d,%d %dx%d)', [X, Y, Width, Height]);
end;

class function TKIPoint.Make(AX, AY: Integer): TKIPoint;
begin
  Result.X := AX;
  Result.Y := AY;
end;

class function TKIPointF.Make(AX, AY: Double): TKIPointF;
begin
  Result.X := AX;
  Result.Y := AY;
end;

{ TKIMonitorInfo }

function TKIMonitorInfo.Bounds: TKIRect;
begin
  Result := TKIRect.Make(PositionX, PositionY, Width, Height);
end;

function TKIMonitorInfo.Scale: Double;
begin
  if ScaleFactor > 0 then
    Result := ScaleFactor
  else
    Result := 1.0;
end;

function TKIMonitorInfo.LogicalBounds: TKIRect;
begin
  if (LogicalWidth > 0) and (LogicalHeight > 0) then
    Result := TKIRect.Make(LogicalX, LogicalY, LogicalWidth, LogicalHeight)
  else
    Result := TKIRect.Make(PositionX, PositionY, Round(Width / Scale), Round(Height / Scale));
end;

function TKIMonitorInfo.ToString: string;
begin
  Result := Format('Monitor %u "%s" %s %s scale=%.2f%s logical=%s',
    [QWord(MonitorID), Name, Bounds.ToString, KIOrientationToStr(Orientation),
     Scale, BoolToStr(Primary, ' primary', ''), LogicalBounds.ToString]);
end;

{ TKIInputEvent }

function TKIInputEvent.SequenceID: TKISequenceID;
begin
  case Kind of
    kekMouse: Result := Mouse.SequenceID;
    kekKeyboard: Result := Keyboard.SequenceID;
  else
    Result := Text.SequenceID;
  end;
end;

function TKIInputEvent.Timestamp: TKITimestamp;
begin
  case Kind of
    kekMouse: Result := Mouse.Timestamp;
    kekKeyboard: Result := Keyboard.Timestamp;
  else
    Result := Text.Timestamp;
  end;
end;

procedure TKIInputEvent.SetStamp(ASeq: TKISequenceID; ATime: TKITimestamp);
begin
  case Kind of
    kekMouse:
      begin
        Mouse.SequenceID := ASeq;
        Mouse.Timestamp := ATime;
      end;
    kekKeyboard:
      begin
        Keyboard.SequenceID := ASeq;
        Keyboard.Timestamp := ATime;
      end;
  else
    Text.SequenceID := ASeq;
    Text.Timestamp := ATime;
  end;
end;

{ helpers }

function KIModifiersToWord(M: TKIModifiers): Word;
var
  X: TKIModifier;
begin
  Result := 0;
  for X in M do
    Result := Result or (Word(1) shl Ord(X));
end;

function KIModifiersFromWord(W: Word): TKIModifiers;
var
  X: TKIModifier;
begin
  Result := [];
  for X := Low(TKIModifier) to High(TKIModifier) do
    if (W and (Word(1) shl Ord(X))) <> 0 then
      Include(Result, X);
end;

function KIButtonsToByte(B: TKIMouseButtons): Byte;
var
  X: TKIMouseButton;
begin
  Result := 0;
  for X in B do
    if X <> kmbNone then
      Result := Result or (1 shl (Ord(X) - 1));
end;

function KIButtonsFromByte(B: Byte): TKIMouseButtons;
var
  X: TKIMouseButton;
begin
  Result := [];
  for X := kmbLeft to High(TKIMouseButton) do
    if (B and (1 shl (Ord(X) - 1))) <> 0 then
      Include(Result, X);
end;

function KIModifiersToStr(M: TKIModifiers): string;
const
  N: array[TKIModifier] of string = ('LShift', 'RShift', 'LCtrl', 'RCtrl',
    'LAlt', 'RAlt', 'LMeta', 'RMeta', 'Caps', 'Num', 'Scroll', 'Fn');
var
  X: TKIModifier;
begin
  Result := '';
  for X in M do
  begin
    if Result <> '' then
      Result := Result + '+';
    Result := Result + N[X];
  end;
end;

function KIMouseButtonToStr(B: TKIMouseButton): string;
const
  N: array[TKIMouseButton] of string = ('none', 'left', 'right', 'middle', 'x1', 'x2');
begin
  Result := N[B];
end;

function KIMouseEventTypeToStr(T: TKIMouseEventType): string;
begin
  case T of
    kmeMove: Result := 'move';
    kmeMoveRelative: Result := 'move-rel';
    kmeButtonDown: Result := 'down';
    kmeButtonUp: Result := 'up';
    kmeWheel: Result := 'wheel';
    kmeHWheel: Result := 'hwheel';
  else
    Result := '?';
  end;
end;

function KIOrientationToStr(O: TKIOrientation): string;
begin
  case O of
    kioLandscape: Result := '0deg';
    kioPortrait: Result := '90deg';
    kioLandscapeFlipped: Result := '180deg';
    kioPortraitFlipped: Result := '270deg';
  else
    Result := '?';
  end;
end;

function KIPlatformToStr(P: TKIPlatform): string;
begin
  case P of
    kipWindows: Result := 'windows';
    kipLinuxX11: Result := 'x11';
    kipLinuxWayland: Result := 'wayland';
    kipMacOS: Result := 'macos';
    kipAndroid: Result := 'android';
    kipApplication: Result := 'application';
  else
    Result := 'unknown';
  end;
end;

{$IFDEF WINDOWS}
var
  QpcFreq: Int64 = 0;

function KINowMicros: TKITimestamp;
var
  C: Int64;
begin
  if QpcFreq = 0 then
    if not QueryPerformanceFrequency(QpcFreq) then
      QpcFreq := -1;
  if (QpcFreq > 0) and QueryPerformanceCounter(C) then
    Result := TKITimestamp((C div QpcFreq) * 1000000 + ((C mod QpcFreq) * 1000000) div QpcFreq)
  else
    Result := TKITimestamp(GetTickCount64) * 1000;
end;
{$ELSE}
{$IFDEF LINUX}
function KINowMicros: TKITimestamp;
var
  T: TTimeSpec;
begin
  if clock_gettime(CLOCK_MONOTONIC, @T) = 0 then
    Result := TKITimestamp(T.tv_sec) * 1000000 + TKITimestamp(T.tv_nsec) div 1000
  else
    Result := TKITimestamp(GetTickCount64) * 1000;
end;
{$ELSE}
function KINowMicros: TKITimestamp;
begin
  Result := TKITimestamp(GetTickCount64) * 1000;
end;
{$ENDIF}
{$ENDIF}

function KIStableID(const S: string): TKIMonitorID;
var
  I: Integer;
  H: LongWord;
begin
  H := 2166136261;
  for I := 1 to Length(S) do
    H := (H xor Byte(S[I])) * 16777619;
  if H = 0 then
    H := 1;
  Result := H;
end;

function KIMonitor(AID: TKIMonitorID; AX, AY, AW, AH: Integer;
  APrimary: Boolean; const AName: string; AScale: Double): TKIMonitorInfo;
begin
  Result := Default(TKIMonitorInfo);
  Result.MonitorID := AID;
  Result.Name := AName;
  Result.PositionX := AX;
  Result.PositionY := AY;
  Result.Width := AW;
  Result.Height := AH;
  Result.BitsPerPixel := 32;
  Result.Primary := APrimary;
  Result.Orientation := kioLandscape;
  Result.ScaleFactor := AScale;
end;

function KIMouseEvent(AType: TKIMouseEventType; AX, AY: Integer;
  AButton: TKIMouseButton; AWheel: Integer): TKIMouseEvent;
begin
  Result := Default(TKIMouseEvent);
  Result.EventType := AType;
  Result.X := AX;
  Result.Y := AY;
  Result.Button := AButton;
  Result.WheelDelta := AWheel;
end;

end.
