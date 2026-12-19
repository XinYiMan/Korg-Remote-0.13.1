{ KorgInputLibrary - OS-independent keyboard model.

  Physical key identity = USB HID usage (page shl 16 or usage id):
  page $07 "Keyboard/Keypad" for ordinary keys, page $0C "Consumer" for
  multimedia keys. HID usages describe the POSITION of a key on the
  keyboard (named after the US layout legend) and never depend on the
  active layout, so they are the natural OS-independent identity.

  The master table maps every supported HID usage to:
    * the W3C UI Events "code" name (KeyA, Digit1, ShiftLeft, ...)
    * the PC/AT set-1 scancode in Windows notation ($E0xx = extended)
    * the Linux evdev code (X11 keycode = evdev + 8, Wayland, uinput)
    * the macOS virtual key code (kVK_*, Carbon HIToolbox/Events.h)
    * the Android KeyEvent.KEYCODE_*
    * the Windows virtual key, only for keys whose VK does not depend on
      the layout (0 for character keys: their VK varies with the layout).

  Logical key (TKIKeyboardEvent.VirtualKeyCode):
    * < $110000            : Unicode code point of the unshifted character
                             produced by the key in the sender's layout
                             (lower case for letters)
    * KI_LOGICAL_NAMED or X: named key without a character; X is the HID
                             usage of the key with that function (Enter,
                             ArrowLeft, F5, ...). }
unit KorgInputKeyboard;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, KorgInputTypes;

const
  KI_HID_PAGE_KEYBOARD = $07;
  KI_HID_PAGE_CONSUMER = $0C;
  KI_LOGICAL_NAMED = LongWord($40000000);
  KI_NO_MAC_KEY = $FFFF;

  { Frequently used physical keys (HID usages). }
  KIK_A = $00070004; KIK_B = $00070005; KIK_C = $00070006; KIK_D = $00070007;
  KIK_E = $00070008; KIK_F = $00070009; KIK_G = $0007000A; KIK_H = $0007000B;
  KIK_I = $0007000C; KIK_J = $0007000D; KIK_K = $0007000E; KIK_L = $0007000F;
  KIK_M = $00070010; KIK_N = $00070011; KIK_O = $00070012; KIK_P = $00070013;
  KIK_Q = $00070014; KIK_R = $00070015; KIK_S = $00070016; KIK_T = $00070017;
  KIK_U = $00070018; KIK_V = $00070019; KIK_W = $0007001A; KIK_X = $0007001B;
  KIK_Y = $0007001C; KIK_Z = $0007001D;
  KIK_1 = $0007001E; KIK_2 = $0007001F; KIK_3 = $00070020; KIK_4 = $00070021;
  KIK_5 = $00070022; KIK_6 = $00070023; KIK_7 = $00070024; KIK_8 = $00070025;
  KIK_9 = $00070026; KIK_0 = $00070027;
  KIK_ENTER = $00070028; KIK_ESCAPE = $00070029; KIK_BACKSPACE = $0007002A;
  KIK_TAB = $0007002B; KIK_SPACE = $0007002C; KIK_MINUS = $0007002D;
  KIK_EQUAL = $0007002E; KIK_BRACKETLEFT = $0007002F; KIK_BRACKETRIGHT = $00070030;
  KIK_BACKSLASH = $00070031; KIK_INTLHASH = $00070032; KIK_SEMICOLON = $00070033;
  KIK_QUOTE = $00070034; KIK_BACKQUOTE = $00070035; KIK_COMMA = $00070036;
  KIK_PERIOD = $00070037; KIK_SLASH = $00070038; KIK_CAPSLOCK = $00070039;
  KIK_F1 = $0007003A; KIK_F2 = $0007003B; KIK_F3 = $0007003C; KIK_F4 = $0007003D;
  KIK_F5 = $0007003E; KIK_F6 = $0007003F; KIK_F7 = $00070040; KIK_F8 = $00070041;
  KIK_F9 = $00070042; KIK_F10 = $00070043; KIK_F11 = $00070044; KIK_F12 = $00070045;
  KIK_PRINTSCREEN = $00070046; KIK_SCROLLLOCK = $00070047; KIK_PAUSE = $00070048;
  KIK_INSERT = $00070049; KIK_HOME = $0007004A; KIK_PAGEUP = $0007004B;
  KIK_DELETE = $0007004C; KIK_END = $0007004D; KIK_PAGEDOWN = $0007004E;
  KIK_ARROWRIGHT = $0007004F; KIK_ARROWLEFT = $00070050; KIK_ARROWDOWN = $00070051;
  KIK_ARROWUP = $00070052; KIK_NUMLOCK = $00070053;
  KIK_NUMPADDIVIDE = $00070054; KIK_NUMPADMULTIPLY = $00070055;
  KIK_NUMPADSUBTRACT = $00070056; KIK_NUMPADADD = $00070057; KIK_NUMPADENTER = $00070058;
  KIK_NUMPAD1 = $00070059; KIK_NUMPAD2 = $0007005A; KIK_NUMPAD3 = $0007005B;
  KIK_NUMPAD4 = $0007005C; KIK_NUMPAD5 = $0007005D; KIK_NUMPAD6 = $0007005E;
  KIK_NUMPAD7 = $0007005F; KIK_NUMPAD8 = $00070060; KIK_NUMPAD9 = $00070061;
  KIK_NUMPAD0 = $00070062; KIK_NUMPADDECIMAL = $00070063;
  KIK_INTLBACKSLASH = $00070064; KIK_CONTEXTMENU = $00070065; KIK_POWER = $00070066;
  KIK_NUMPADEQUAL = $00070067;
  KIK_F13 = $00070068; KIK_F24 = $00070073;
  KIK_CONTROLLEFT = $000700E0; KIK_SHIFTLEFT = $000700E1; KIK_ALTLEFT = $000700E2;
  KIK_METALEFT = $000700E3; KIK_CONTROLRIGHT = $000700E4; KIK_SHIFTRIGHT = $000700E5;
  KIK_ALTRIGHT = $000700E6; KIK_METARIGHT = $000700E7;
  KIK_MEDIA_NEXT = $000C00B5; KIK_MEDIA_PREV = $000C00B6; KIK_MEDIA_STOP = $000C00B7;
  KIK_MEDIA_PLAYPAUSE = $000C00CD; KIK_AUDIO_MUTE = $000C00E2;
  KIK_AUDIO_VOLUMEUP = $000C00E9; KIK_AUDIO_VOLUMEDOWN = $000C00EA;

type
  TKIKeyInfo = record
    KeyCode: LongWord;     // HID usage
    Name: string;          // W3C "code"
    ScanCode: Word;        // set-1, Windows notation, 0 = none
    Evdev: Word;           // Linux input-event-codes.h, 0 = none
    MacVK: Word;           // kVK_*, KI_NO_MAC_KEY = none
    Android: Word;         // KEYCODE_*, 0 = none
    WinVK: Byte;           // layout-independent VK, 0 = depends on layout
  end;

{ Table access }
function KIKeyCount: Integer;
function KIKeyByIndex(I: Integer): TKIKeyInfo;
function KIFindKey(KeyCode: LongWord; out Info: TKIKeyInfo): Boolean;
function KIIsKnownKey(KeyCode: LongWord): Boolean;
function KIKeyName(KeyCode: LongWord): string;
function KIKeyFromName(const Name: string): LongWord;   // 0 = unknown

{ Conversions physical key <-> native codes. 0 = no mapping. }
function KIKeyToScanCode(KeyCode: LongWord): Word;
function KIKeyFromScanCode(ScanCode: Word): LongWord;     // $E0xx for extended
function KIKeyToEvdev(KeyCode: LongWord): Word;
function KIKeyFromEvdev(Code: Word): LongWord;
function KIKeyToMacVK(KeyCode: LongWord): Word;           // KI_NO_MAC_KEY if none
function KIKeyFromMacVK(Code: Word): LongWord;
function KIKeyToAndroid(KeyCode: LongWord): Word;
function KIKeyFromAndroid(Code: Word): LongWord;
function KIKeyToWinVK(KeyCode: LongWord): Byte;
function KIKeyFromWinVK(VK: Byte): LongWord;              // only layout-independent VKs
function KIKeyIsExtended(KeyCode: LongWord): Boolean;
{ Physical key from a Windows / LCL virtual key, assuming the US
  positions for layout-dependent keys (letters, digits, OEM keys).
  Exact for named keys; an approximation for character keys on non-US
  layouts (use text mode, or a capture backend, for those). }
function KIKeyFromVirtualKeyUS(VK: Word): LongWord;

{ Modifiers }
function KIModifierOfKey(KeyCode: LongWord; out M: TKIModifier): Boolean;
function KIKeyOfModifier(M: TKIModifier): LongWord;
function KIIsModifierKey(KeyCode: LongWord): Boolean;
function KIIsLockKey(KeyCode: LongWord): Boolean;
{ True when a shortcut modifier (Ctrl, Alt-left, Meta) is held. AltGr
  (Alt right) is NOT a shortcut modifier: it is used to type characters. }
function KIHasShortcutModifier(M: TKIModifiers): Boolean;

{ Logical keys }
function KILogicalNamed(KeyCode: LongWord): LongWord; inline;
function KILogicalIsChar(L: LongWord): Boolean; inline;
function KILogicalIsNamed(L: LongWord): Boolean; inline;
function KILogicalNamedKey(L: LongWord): LongWord; inline;  // HID usage of a named logical key
function KILogicalToStr(L: LongWord): string;
{ Default logical key of a physical key on a US layout (used when the
  platform cannot report the layout, and for named keys). }
function KIDefaultLogicalKey(KeyCode: LongWord): LongWord;
{ Physical key that produces the character on a US layout (0 = none).
  Fallback for the logical resolution when the target layout is unknown. }
function KIUSKeyForChar(CP: LongWord; out NeedShift: Boolean): LongWord;

function KIKeyEvent(AType: TKIKeyEventType; AKeyCode: LongWord;
  AMods: TKIModifiers = []; AUnicode: LongWord = 0): TKIKeyboardEvent;

implementation

const
  NM = KI_NO_MAC_KEY;
  E = $E000;
  KeyTable: array[0..145] of TKIKeyInfo = (
    (KeyCode: $00070004; Name: 'KeyA'; ScanCode: $1E; Evdev: 30; MacVK: $00; Android: 29; WinVK: 0),
    (KeyCode: $00070005; Name: 'KeyB'; ScanCode: $30; Evdev: 48; MacVK: $0B; Android: 30; WinVK: 0),
    (KeyCode: $00070006; Name: 'KeyC'; ScanCode: $2E; Evdev: 46; MacVK: $08; Android: 31; WinVK: 0),
    (KeyCode: $00070007; Name: 'KeyD'; ScanCode: $20; Evdev: 32; MacVK: $02; Android: 32; WinVK: 0),
    (KeyCode: $00070008; Name: 'KeyE'; ScanCode: $12; Evdev: 18; MacVK: $0E; Android: 33; WinVK: 0),
    (KeyCode: $00070009; Name: 'KeyF'; ScanCode: $21; Evdev: 33; MacVK: $03; Android: 34; WinVK: 0),
    (KeyCode: $0007000A; Name: 'KeyG'; ScanCode: $22; Evdev: 34; MacVK: $05; Android: 35; WinVK: 0),
    (KeyCode: $0007000B; Name: 'KeyH'; ScanCode: $23; Evdev: 35; MacVK: $04; Android: 36; WinVK: 0),
    (KeyCode: $0007000C; Name: 'KeyI'; ScanCode: $17; Evdev: 23; MacVK: $22; Android: 37; WinVK: 0),
    (KeyCode: $0007000D; Name: 'KeyJ'; ScanCode: $24; Evdev: 36; MacVK: $26; Android: 38; WinVK: 0),
    (KeyCode: $0007000E; Name: 'KeyK'; ScanCode: $25; Evdev: 37; MacVK: $28; Android: 39; WinVK: 0),
    (KeyCode: $0007000F; Name: 'KeyL'; ScanCode: $26; Evdev: 38; MacVK: $25; Android: 40; WinVK: 0),
    (KeyCode: $00070010; Name: 'KeyM'; ScanCode: $32; Evdev: 50; MacVK: $2E; Android: 41; WinVK: 0),
    (KeyCode: $00070011; Name: 'KeyN'; ScanCode: $31; Evdev: 49; MacVK: $2D; Android: 42; WinVK: 0),
    (KeyCode: $00070012; Name: 'KeyO'; ScanCode: $18; Evdev: 24; MacVK: $1F; Android: 43; WinVK: 0),
    (KeyCode: $00070013; Name: 'KeyP'; ScanCode: $19; Evdev: 25; MacVK: $23; Android: 44; WinVK: 0),
    (KeyCode: $00070014; Name: 'KeyQ'; ScanCode: $10; Evdev: 16; MacVK: $0C; Android: 45; WinVK: 0),
    (KeyCode: $00070015; Name: 'KeyR'; ScanCode: $13; Evdev: 19; MacVK: $0F; Android: 46; WinVK: 0),
    (KeyCode: $00070016; Name: 'KeyS'; ScanCode: $1F; Evdev: 31; MacVK: $01; Android: 47; WinVK: 0),
    (KeyCode: $00070017; Name: 'KeyT'; ScanCode: $14; Evdev: 20; MacVK: $11; Android: 48; WinVK: 0),
    (KeyCode: $00070018; Name: 'KeyU'; ScanCode: $16; Evdev: 22; MacVK: $20; Android: 49; WinVK: 0),
    (KeyCode: $00070019; Name: 'KeyV'; ScanCode: $2F; Evdev: 47; MacVK: $09; Android: 50; WinVK: 0),
    (KeyCode: $0007001A; Name: 'KeyW'; ScanCode: $11; Evdev: 17; MacVK: $0D; Android: 51; WinVK: 0),
    (KeyCode: $0007001B; Name: 'KeyX'; ScanCode: $2D; Evdev: 45; MacVK: $07; Android: 52; WinVK: 0),
    (KeyCode: $0007001C; Name: 'KeyY'; ScanCode: $15; Evdev: 21; MacVK: $10; Android: 53; WinVK: 0),
    (KeyCode: $0007001D; Name: 'KeyZ'; ScanCode: $2C; Evdev: 44; MacVK: $06; Android: 54; WinVK: 0),
    (KeyCode: $0007001E; Name: 'Digit1'; ScanCode: $02; Evdev: 2; MacVK: $12; Android: 8; WinVK: 0),
    (KeyCode: $0007001F; Name: 'Digit2'; ScanCode: $03; Evdev: 3; MacVK: $13; Android: 9; WinVK: 0),
    (KeyCode: $00070020; Name: 'Digit3'; ScanCode: $04; Evdev: 4; MacVK: $14; Android: 10; WinVK: 0),
    (KeyCode: $00070021; Name: 'Digit4'; ScanCode: $05; Evdev: 5; MacVK: $15; Android: 11; WinVK: 0),
    (KeyCode: $00070022; Name: 'Digit5'; ScanCode: $06; Evdev: 6; MacVK: $17; Android: 12; WinVK: 0),
    (KeyCode: $00070023; Name: 'Digit6'; ScanCode: $07; Evdev: 7; MacVK: $16; Android: 13; WinVK: 0),
    (KeyCode: $00070024; Name: 'Digit7'; ScanCode: $08; Evdev: 8; MacVK: $1A; Android: 14; WinVK: 0),
    (KeyCode: $00070025; Name: 'Digit8'; ScanCode: $09; Evdev: 9; MacVK: $1C; Android: 15; WinVK: 0),
    (KeyCode: $00070026; Name: 'Digit9'; ScanCode: $0A; Evdev: 10; MacVK: $19; Android: 16; WinVK: 0),
    (KeyCode: $00070027; Name: 'Digit0'; ScanCode: $0B; Evdev: 11; MacVK: $1D; Android: 7; WinVK: 0),
    (KeyCode: $00070028; Name: 'Enter'; ScanCode: $1C; Evdev: 28; MacVK: $24; Android: 66; WinVK: $0D),
    (KeyCode: $00070029; Name: 'Escape'; ScanCode: $01; Evdev: 1; MacVK: $35; Android: 111; WinVK: $1B),
    (KeyCode: $0007002A; Name: 'Backspace'; ScanCode: $0E; Evdev: 14; MacVK: $33; Android: 67; WinVK: $08),
    (KeyCode: $0007002B; Name: 'Tab'; ScanCode: $0F; Evdev: 15; MacVK: $30; Android: 61; WinVK: $09),
    (KeyCode: $0007002C; Name: 'Space'; ScanCode: $39; Evdev: 57; MacVK: $31; Android: 62; WinVK: $20),
    (KeyCode: $0007002D; Name: 'Minus'; ScanCode: $0C; Evdev: 12; MacVK: $1B; Android: 69; WinVK: 0),
    (KeyCode: $0007002E; Name: 'Equal'; ScanCode: $0D; Evdev: 13; MacVK: $18; Android: 70; WinVK: 0),
    (KeyCode: $0007002F; Name: 'BracketLeft'; ScanCode: $1A; Evdev: 26; MacVK: $21; Android: 71; WinVK: 0),
    (KeyCode: $00070030; Name: 'BracketRight'; ScanCode: $1B; Evdev: 27; MacVK: $1E; Android: 72; WinVK: 0),
    (KeyCode: $00070031; Name: 'Backslash'; ScanCode: $2B; Evdev: 43; MacVK: $2A; Android: 73; WinVK: 0),
    { ISO key left of Enter: same scancode/evdev as Backslash on PCs. }
    (KeyCode: $00070032; Name: 'IntlHash'; ScanCode: $2B; Evdev: 43; MacVK: $2A; Android: 73; WinVK: 0),
    (KeyCode: $00070033; Name: 'Semicolon'; ScanCode: $27; Evdev: 39; MacVK: $29; Android: 74; WinVK: 0),
    (KeyCode: $00070034; Name: 'Quote'; ScanCode: $28; Evdev: 40; MacVK: $27; Android: 75; WinVK: 0),
    (KeyCode: $00070035; Name: 'Backquote'; ScanCode: $29; Evdev: 41; MacVK: $32; Android: 68; WinVK: 0),
    (KeyCode: $00070036; Name: 'Comma'; ScanCode: $33; Evdev: 51; MacVK: $2B; Android: 55; WinVK: 0),
    (KeyCode: $00070037; Name: 'Period'; ScanCode: $34; Evdev: 52; MacVK: $2F; Android: 56; WinVK: 0),
    (KeyCode: $00070038; Name: 'Slash'; ScanCode: $35; Evdev: 53; MacVK: $2C; Android: 76; WinVK: 0),
    (KeyCode: $00070039; Name: 'CapsLock'; ScanCode: $3A; Evdev: 58; MacVK: $39; Android: 115; WinVK: $14),
    (KeyCode: $0007003A; Name: 'F1'; ScanCode: $3B; Evdev: 59; MacVK: $7A; Android: 131; WinVK: $70),
    (KeyCode: $0007003B; Name: 'F2'; ScanCode: $3C; Evdev: 60; MacVK: $78; Android: 132; WinVK: $71),
    (KeyCode: $0007003C; Name: 'F3'; ScanCode: $3D; Evdev: 61; MacVK: $63; Android: 133; WinVK: $72),
    (KeyCode: $0007003D; Name: 'F4'; ScanCode: $3E; Evdev: 62; MacVK: $76; Android: 134; WinVK: $73),
    (KeyCode: $0007003E; Name: 'F5'; ScanCode: $3F; Evdev: 63; MacVK: $60; Android: 135; WinVK: $74),
    (KeyCode: $0007003F; Name: 'F6'; ScanCode: $40; Evdev: 64; MacVK: $61; Android: 136; WinVK: $75),
    (KeyCode: $00070040; Name: 'F7'; ScanCode: $41; Evdev: 65; MacVK: $62; Android: 137; WinVK: $76),
    (KeyCode: $00070041; Name: 'F8'; ScanCode: $42; Evdev: 66; MacVK: $64; Android: 138; WinVK: $77),
    (KeyCode: $00070042; Name: 'F9'; ScanCode: $43; Evdev: 67; MacVK: $65; Android: 139; WinVK: $78),
    (KeyCode: $00070043; Name: 'F10'; ScanCode: $44; Evdev: 68; MacVK: $6D; Android: 140; WinVK: $79),
    (KeyCode: $00070044; Name: 'F11'; ScanCode: $57; Evdev: 87; MacVK: $67; Android: 141; WinVK: $7A),
    (KeyCode: $00070045; Name: 'F12'; ScanCode: $58; Evdev: 88; MacVK: $6F; Android: 142; WinVK: $7B),
    (KeyCode: $00070046; Name: 'PrintScreen'; ScanCode: E or $37; Evdev: 99; MacVK: NM; Android: 120; WinVK: $2C),
    (KeyCode: $00070047; Name: 'ScrollLock'; ScanCode: $46; Evdev: 70; MacVK: NM; Android: 116; WinVK: $91),
    { Windows notation: Pause is $45 (the E1 1D 45 sequence is
      reported as $45 without the extended flag), NumLock is $E045. }
    (KeyCode: $00070048; Name: 'Pause'; ScanCode: $45; Evdev: 119; MacVK: NM; Android: 121; WinVK: $13),
    (KeyCode: $00070049; Name: 'Insert'; ScanCode: E or $52; Evdev: 110; MacVK: $72; Android: 124; WinVK: $2D),
    (KeyCode: $0007004A; Name: 'Home'; ScanCode: E or $47; Evdev: 102; MacVK: $73; Android: 122; WinVK: $24),
    (KeyCode: $0007004B; Name: 'PageUp'; ScanCode: E or $49; Evdev: 104; MacVK: $74; Android: 92; WinVK: $21),
    (KeyCode: $0007004C; Name: 'Delete'; ScanCode: E or $53; Evdev: 111; MacVK: $75; Android: 112; WinVK: $2E),
    (KeyCode: $0007004D; Name: 'End'; ScanCode: E or $4F; Evdev: 107; MacVK: $77; Android: 123; WinVK: $23),
    (KeyCode: $0007004E; Name: 'PageDown'; ScanCode: E or $51; Evdev: 109; MacVK: $79; Android: 93; WinVK: $22),
    (KeyCode: $0007004F; Name: 'ArrowRight'; ScanCode: E or $4D; Evdev: 106; MacVK: $7C; Android: 22; WinVK: $27),
    (KeyCode: $00070050; Name: 'ArrowLeft'; ScanCode: E or $4B; Evdev: 105; MacVK: $7B; Android: 21; WinVK: $25),
    (KeyCode: $00070051; Name: 'ArrowDown'; ScanCode: E or $50; Evdev: 108; MacVK: $7D; Android: 20; WinVK: $28),
    (KeyCode: $00070052; Name: 'ArrowUp'; ScanCode: E or $48; Evdev: 103; MacVK: $7E; Android: 19; WinVK: $26),
    (KeyCode: $00070053; Name: 'NumLock'; ScanCode: E or $45; Evdev: 69; MacVK: $47; Android: 143; WinVK: $90),
    (KeyCode: $00070054; Name: 'NumpadDivide'; ScanCode: E or $35; Evdev: 98; MacVK: $4B; Android: 154; WinVK: $6F),
    (KeyCode: $00070055; Name: 'NumpadMultiply'; ScanCode: $37; Evdev: 55; MacVK: $43; Android: 155; WinVK: $6A),
    (KeyCode: $00070056; Name: 'NumpadSubtract'; ScanCode: $4A; Evdev: 74; MacVK: $4E; Android: 156; WinVK: $6D),
    (KeyCode: $00070057; Name: 'NumpadAdd'; ScanCode: $4E; Evdev: 78; MacVK: $45; Android: 157; WinVK: $6B),
    (KeyCode: $00070058; Name: 'NumpadEnter'; ScanCode: E or $1C; Evdev: 96; MacVK: $4C; Android: 160; WinVK: $0D),
    (KeyCode: $00070059; Name: 'Numpad1'; ScanCode: $4F; Evdev: 79; MacVK: $53; Android: 145; WinVK: $61),
    (KeyCode: $0007005A; Name: 'Numpad2'; ScanCode: $50; Evdev: 80; MacVK: $54; Android: 146; WinVK: $62),
    (KeyCode: $0007005B; Name: 'Numpad3'; ScanCode: $51; Evdev: 81; MacVK: $55; Android: 147; WinVK: $63),
    (KeyCode: $0007005C; Name: 'Numpad4'; ScanCode: $4B; Evdev: 75; MacVK: $56; Android: 148; WinVK: $64),
    (KeyCode: $0007005D; Name: 'Numpad5'; ScanCode: $4C; Evdev: 76; MacVK: $57; Android: 149; WinVK: $65),
    (KeyCode: $0007005E; Name: 'Numpad6'; ScanCode: $4D; Evdev: 77; MacVK: $58; Android: 150; WinVK: $66),
    (KeyCode: $0007005F; Name: 'Numpad7'; ScanCode: $47; Evdev: 71; MacVK: $59; Android: 151; WinVK: $67),
    (KeyCode: $00070060; Name: 'Numpad8'; ScanCode: $48; Evdev: 72; MacVK: $5B; Android: 152; WinVK: $68),
    (KeyCode: $00070061; Name: 'Numpad9'; ScanCode: $49; Evdev: 73; MacVK: $5C; Android: 153; WinVK: $69),
    (KeyCode: $00070062; Name: 'Numpad0'; ScanCode: $52; Evdev: 82; MacVK: $52; Android: 144; WinVK: $60),
    (KeyCode: $00070063; Name: 'NumpadDecimal'; ScanCode: $53; Evdev: 83; MacVK: $41; Android: 158; WinVK: $6E),
    (KeyCode: $00070064; Name: 'IntlBackslash'; ScanCode: $56; Evdev: 86; MacVK: $0A; Android: 0; WinVK: 0),
    (KeyCode: $00070065; Name: 'ContextMenu'; ScanCode: E or $5D; Evdev: 127; MacVK: $6E; Android: 82; WinVK: $5D),
    (KeyCode: $00070066; Name: 'Power'; ScanCode: E or $5E; Evdev: 116; MacVK: NM; Android: 26; WinVK: 0),
    (KeyCode: $00070067; Name: 'NumpadEqual'; ScanCode: $59; Evdev: 117; MacVK: $51; Android: 161; WinVK: 0),
    (KeyCode: $00070068; Name: 'F13'; ScanCode: $64; Evdev: 183; MacVK: $69; Android: 0; WinVK: $7C),
    (KeyCode: $00070069; Name: 'F14'; ScanCode: $65; Evdev: 184; MacVK: $6B; Android: 0; WinVK: $7D),
    (KeyCode: $0007006A; Name: 'F15'; ScanCode: $66; Evdev: 185; MacVK: $71; Android: 0; WinVK: $7E),
    (KeyCode: $0007006B; Name: 'F16'; ScanCode: $67; Evdev: 186; MacVK: $6A; Android: 0; WinVK: $7F),
    (KeyCode: $0007006C; Name: 'F17'; ScanCode: $68; Evdev: 187; MacVK: $40; Android: 0; WinVK: $80),
    (KeyCode: $0007006D; Name: 'F18'; ScanCode: $69; Evdev: 188; MacVK: $4F; Android: 0; WinVK: $81),
    (KeyCode: $0007006E; Name: 'F19'; ScanCode: $6A; Evdev: 189; MacVK: $50; Android: 0; WinVK: $82),
    (KeyCode: $0007006F; Name: 'F20'; ScanCode: $6B; Evdev: 190; MacVK: $5A; Android: 0; WinVK: $83),
    (KeyCode: $00070070; Name: 'F21'; ScanCode: $6C; Evdev: 191; MacVK: NM; Android: 0; WinVK: $84),
    (KeyCode: $00070071; Name: 'F22'; ScanCode: $6D; Evdev: 192; MacVK: NM; Android: 0; WinVK: $85),
    (KeyCode: $00070072; Name: 'F23'; ScanCode: $6E; Evdev: 193; MacVK: NM; Android: 0; WinVK: $86),
    (KeyCode: $00070073; Name: 'F24'; ScanCode: $76; Evdev: 194; MacVK: NM; Android: 0; WinVK: $87),
    (KeyCode: $00070085; Name: 'NumpadComma'; ScanCode: $7E; Evdev: 121; MacVK: $5F; Android: 159; WinVK: 0),
    (KeyCode: $00070087; Name: 'IntlRo'; ScanCode: $73; Evdev: 89; MacVK: $5E; Android: 217; WinVK: 0),
    (KeyCode: $00070088; Name: 'KanaMode'; ScanCode: $70; Evdev: 93; MacVK: NM; Android: 218; WinVK: 0),
    (KeyCode: $00070089; Name: 'IntlYen'; ScanCode: $7D; Evdev: 124; MacVK: $5D; Android: 216; WinVK: 0),
    (KeyCode: $0007008A; Name: 'Convert'; ScanCode: $79; Evdev: 92; MacVK: NM; Android: 214; WinVK: $1C),
    (KeyCode: $0007008B; Name: 'NonConvert'; ScanCode: $7B; Evdev: 94; MacVK: NM; Android: 213; WinVK: $1D),
    (KeyCode: $00070090; Name: 'Lang1'; ScanCode: $72; Evdev: 122; MacVK: $68; Android: 0; WinVK: 0),
    (KeyCode: $00070091; Name: 'Lang2'; ScanCode: $71; Evdev: 123; MacVK: $66; Android: 0; WinVK: 0),
    (KeyCode: $000700E0; Name: 'ControlLeft'; ScanCode: $1D; Evdev: 29; MacVK: $3B; Android: 113; WinVK: $A2),
    (KeyCode: $000700E1; Name: 'ShiftLeft'; ScanCode: $2A; Evdev: 42; MacVK: $38; Android: 59; WinVK: $A0),
    (KeyCode: $000700E2; Name: 'AltLeft'; ScanCode: $38; Evdev: 56; MacVK: $3A; Android: 57; WinVK: $A4),
    (KeyCode: $000700E3; Name: 'MetaLeft'; ScanCode: E or $5B; Evdev: 125; MacVK: $37; Android: 117; WinVK: $5B),
    (KeyCode: $000700E4; Name: 'ControlRight'; ScanCode: E or $1D; Evdev: 97; MacVK: $3E; Android: 114; WinVK: $A3),
    (KeyCode: $000700E5; Name: 'ShiftRight'; ScanCode: $36; Evdev: 54; MacVK: $3C; Android: 60; WinVK: $A1),
    (KeyCode: $000700E6; Name: 'AltRight'; ScanCode: E or $38; Evdev: 100; MacVK: $3D; Android: 58; WinVK: $A5),
    (KeyCode: $000700E7; Name: 'MetaRight'; ScanCode: E or $5C; Evdev: 126; MacVK: $36; Android: 118; WinVK: $5C),
    { Consumer page (multimedia / browser keys) }
    (KeyCode: $000C00B5; Name: 'MediaTrackNext'; ScanCode: E or $19; Evdev: 163; MacVK: NM; Android: 87; WinVK: $B0),
    (KeyCode: $000C00B6; Name: 'MediaTrackPrevious'; ScanCode: E or $10; Evdev: 165; MacVK: NM; Android: 88; WinVK: $B1),
    (KeyCode: $000C00B7; Name: 'MediaStop'; ScanCode: E or $24; Evdev: 166; MacVK: NM; Android: 86; WinVK: $B2),
    (KeyCode: $000C00CD; Name: 'MediaPlayPause'; ScanCode: E or $22; Evdev: 164; MacVK: NM; Android: 85; WinVK: $B3),
    (KeyCode: $000C00E2; Name: 'AudioVolumeMute'; ScanCode: E or $20; Evdev: 113; MacVK: $4A; Android: 164; WinVK: $AD),
    (KeyCode: $000C00E9; Name: 'AudioVolumeUp'; ScanCode: E or $30; Evdev: 115; MacVK: $48; Android: 24; WinVK: $AF),
    (KeyCode: $000C00EA; Name: 'AudioVolumeDown'; ScanCode: E or $2E; Evdev: 114; MacVK: $49; Android: 25; WinVK: $AE),
    (KeyCode: $000C0183; Name: 'MediaSelect'; ScanCode: E or $6D; Evdev: 226; MacVK: NM; Android: 0; WinVK: $B5),
    (KeyCode: $000C018A; Name: 'LaunchMail'; ScanCode: E or $6C; Evdev: 155; MacVK: NM; Android: 65; WinVK: $B4),
    (KeyCode: $000C0192; Name: 'LaunchApp2'; ScanCode: E or $21; Evdev: 140; MacVK: NM; Android: 210; WinVK: $B7),
    (KeyCode: $000C0194; Name: 'LaunchApp1'; ScanCode: E or $6B; Evdev: 157; MacVK: NM; Android: 0; WinVK: $B6),
    (KeyCode: $000C0221; Name: 'BrowserSearch'; ScanCode: E or $65; Evdev: 217; MacVK: NM; Android: 84; WinVK: $AA),
    (KeyCode: $000C0223; Name: 'BrowserHome'; ScanCode: E or $32; Evdev: 172; MacVK: NM; Android: 0; WinVK: $AC),
    (KeyCode: $000C0224; Name: 'BrowserBack'; ScanCode: E or $6A; Evdev: 158; MacVK: NM; Android: 4; WinVK: $A6),
    (KeyCode: $000C0225; Name: 'BrowserForward'; ScanCode: E or $69; Evdev: 159; MacVK: NM; Android: 125; WinVK: $A7),
    (KeyCode: $000C0226; Name: 'BrowserStop'; ScanCode: E or $68; Evdev: 128; MacVK: NM; Android: 0; WinVK: $A9),
    (KeyCode: $000C0227; Name: 'BrowserRefresh'; ScanCode: E or $67; Evdev: 173; MacVK: NM; Android: 0; WinVK: $A8),
    (KeyCode: $000C022A; Name: 'BrowserFavorites'; ScanCode: E or $66; Evdev: 156; MacVK: NM; Android: 0; WinVK: $AB)
  );

  { US layout: unshifted / shifted characters of the character keys. }
  USChars: array[0..46] of record K: LongWord; N, S: Char; end = (
    (K: $00070004; N: 'a'; S: 'A'), (K: $00070005; N: 'b'; S: 'B'),
    (K: $00070006; N: 'c'; S: 'C'), (K: $00070007; N: 'd'; S: 'D'),
    (K: $00070008; N: 'e'; S: 'E'), (K: $00070009; N: 'f'; S: 'F'),
    (K: $0007000A; N: 'g'; S: 'G'), (K: $0007000B; N: 'h'; S: 'H'),
    (K: $0007000C; N: 'i'; S: 'I'), (K: $0007000D; N: 'j'; S: 'J'),
    (K: $0007000E; N: 'k'; S: 'K'), (K: $0007000F; N: 'l'; S: 'L'),
    (K: $00070010; N: 'm'; S: 'M'), (K: $00070011; N: 'n'; S: 'N'),
    (K: $00070012; N: 'o'; S: 'O'), (K: $00070013; N: 'p'; S: 'P'),
    (K: $00070014; N: 'q'; S: 'Q'), (K: $00070015; N: 'r'; S: 'R'),
    (K: $00070016; N: 's'; S: 'S'), (K: $00070017; N: 't'; S: 'T'),
    (K: $00070018; N: 'u'; S: 'U'), (K: $00070019; N: 'v'; S: 'V'),
    (K: $0007001A; N: 'w'; S: 'W'), (K: $0007001B; N: 'x'; S: 'X'),
    (K: $0007001C; N: 'y'; S: 'Y'), (K: $0007001D; N: 'z'; S: 'Z'),
    (K: $0007001E; N: '1'; S: '!'), (K: $0007001F; N: '2'; S: '@'),
    (K: $00070020; N: '3'; S: '#'), (K: $00070021; N: '4'; S: '$'),
    (K: $00070022; N: '5'; S: '%'), (K: $00070023; N: '6'; S: '^'),
    (K: $00070024; N: '7'; S: '&'), (K: $00070025; N: '8'; S: '*'),
    (K: $00070026; N: '9'; S: '('), (K: $00070027; N: '0'; S: ')'),
    (K: $0007002C; N: ' '; S: ' '),
    (K: $0007002D; N: '-'; S: '_'), (K: $0007002E; N: '='; S: '+'),
    (K: $0007002F; N: '['; S: '{'), (K: $00070030; N: ']'; S: '}'),
    (K: $00070031; N: '\'; S: '|'), (K: $00070033; N: ';'; S: ':'),
    (K: $00070034; N: ''''; S: '"'), (K: $00070035; N: '`'; S: '~'),
    (K: $00070036; N: ','; S: '<'), (K: $00070037; N: '.'; S: '>')
  );
  USCharSlash: array[0..0] of record K: LongWord; N, S: Char; end = (
    (K: $00070038; N: '/'; S: '?')
  );

var
  { Reverse indexes built at initialization. Values are table index + 1. }
  IdxScan: array[0..511] of Word;      // (ScanCode and $FF) + 256 if extended
  IdxEvdev: array[0..511] of Word;
  IdxMac: array[0..255] of Word;
  IdxAndroid: array[0..511] of Word;
  IdxWinVK: array[0..255] of Word;

function KIKeyCount: Integer;
begin
  Result := Length(KeyTable);
end;

function KIKeyByIndex(I: Integer): TKIKeyInfo;
begin
  if (I < 0) or (I > High(KeyTable)) then
    raise EKorgInput.CreateFmt('Key index %d out of range', [I]);
  Result := KeyTable[I];
end;

function IndexOfKey(KeyCode: LongWord): Integer;
var
  Lo, Hi, Mid: Integer;
begin
  { The table is sorted by KeyCode (verified by the tests). }
  Lo := 0;
  Hi := High(KeyTable);
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if KeyTable[Mid].KeyCode = KeyCode then
      Exit(Mid)
    else if KeyTable[Mid].KeyCode < KeyCode then
      Lo := Mid + 1
    else
      Hi := Mid - 1;
  end;
  Result := -1;
end;

function KIFindKey(KeyCode: LongWord; out Info: TKIKeyInfo): Boolean;
var
  I: Integer;
begin
  I := IndexOfKey(KeyCode);
  Result := I >= 0;
  if Result then
    Info := KeyTable[I]
  else
    Info := Default(TKIKeyInfo);
end;

function KIIsKnownKey(KeyCode: LongWord): Boolean;
begin
  Result := IndexOfKey(KeyCode) >= 0;
end;

function KIKeyName(KeyCode: LongWord): string;
var
  I: Integer;
begin
  I := IndexOfKey(KeyCode);
  if I >= 0 then
    Result := KeyTable[I].Name
  else
    Result := Format('HID_%.8x', [KeyCode]);
end;

function KIKeyFromName(const Name: string): LongWord;
var
  I: Integer;
begin
  for I := 0 to High(KeyTable) do
    if SameText(KeyTable[I].Name, Name) then
      Exit(KeyTable[I].KeyCode);
  Result := 0;
end;

function ScanSlot(ScanCode: Word): Integer; inline;
begin
  Result := ScanCode and $FF;
  if (ScanCode and $FF00) = $E000 then
    Inc(Result, 256);
end;

function KIKeyToScanCode(KeyCode: LongWord): Word;
var
  I: Integer;
begin
  I := IndexOfKey(KeyCode);
  if I >= 0 then
    Result := KeyTable[I].ScanCode
  else
    Result := 0;
end;

function KIKeyFromScanCode(ScanCode: Word): LongWord;
var
  V: Word;
begin
  if ((ScanCode and $FF00) <> 0) and ((ScanCode and $FF00) <> $E000) then
    Exit(0);
  V := IdxScan[ScanSlot(ScanCode)];
  if V > 0 then
    Result := KeyTable[V - 1].KeyCode
  else
    Result := 0;
end;

function KIKeyToEvdev(KeyCode: LongWord): Word;
var
  I: Integer;
begin
  I := IndexOfKey(KeyCode);
  if I >= 0 then
    Result := KeyTable[I].Evdev
  else
    Result := 0;
end;

function KIKeyFromEvdev(Code: Word): LongWord;
begin
  if (Code = 0) or (Code > High(IdxEvdev)) or (IdxEvdev[Code] = 0) then
    Exit(0);
  Result := KeyTable[IdxEvdev[Code] - 1].KeyCode;
end;

function KIKeyToMacVK(KeyCode: LongWord): Word;
var
  I: Integer;
begin
  I := IndexOfKey(KeyCode);
  if I >= 0 then
    Result := KeyTable[I].MacVK
  else
    Result := KI_NO_MAC_KEY;
end;

function KIKeyFromMacVK(Code: Word): LongWord;
begin
  if (Code > High(IdxMac)) or (IdxMac[Code] = 0) then
    Exit(0);
  Result := KeyTable[IdxMac[Code] - 1].KeyCode;
end;

function KIKeyToAndroid(KeyCode: LongWord): Word;
var
  I: Integer;
begin
  I := IndexOfKey(KeyCode);
  if I >= 0 then
    Result := KeyTable[I].Android
  else
    Result := 0;
end;

function KIKeyFromAndroid(Code: Word): LongWord;
begin
  if (Code = 0) or (Code > High(IdxAndroid)) or (IdxAndroid[Code] = 0) then
    Exit(0);
  Result := KeyTable[IdxAndroid[Code] - 1].KeyCode;
end;

function KIKeyToWinVK(KeyCode: LongWord): Byte;
var
  I: Integer;
begin
  I := IndexOfKey(KeyCode);
  if I >= 0 then
    Result := KeyTable[I].WinVK
  else
    Result := 0;
end;

function KIKeyFromWinVK(VK: Byte): LongWord;
begin
  if IdxWinVK[VK] = 0 then
    Exit(0);
  Result := KeyTable[IdxWinVK[VK] - 1].KeyCode;
end;

function KIKeyIsExtended(KeyCode: LongWord): Boolean;
begin
  Result := (KIKeyToScanCode(KeyCode) and $FF00) = $E000;
end;

function KIKeyFromVirtualKeyUS(VK: Word): LongWord;
begin
  case VK of
    Ord('A')..Ord('Z'): Result := KIK_A + (VK - Ord('A'));
    Ord('1')..Ord('9'): Result := KIK_1 + (VK - Ord('1'));
    Ord('0'): Result := KIK_0;
    $BA: Result := KIK_SEMICOLON;
    $BB: Result := KIK_EQUAL;
    $BC: Result := KIK_COMMA;
    $BD: Result := KIK_MINUS;
    $BE: Result := KIK_PERIOD;
    $BF: Result := KIK_SLASH;
    $C0: Result := KIK_BACKQUOTE;
    $DB: Result := KIK_BRACKETLEFT;
    $DC: Result := KIK_BACKSLASH;
    $DD: Result := KIK_BRACKETRIGHT;
    $DE: Result := KIK_QUOTE;
    $E2: Result := KIK_INTLBACKSLASH;
  else
    if VK <= $FF then
      Result := KIKeyFromWinVK(VK)
    else
      Result := 0;
  end;
end;

function KIModifierOfKey(KeyCode: LongWord; out M: TKIModifier): Boolean;
begin
  Result := True;
  case KeyCode of
    KIK_SHIFTLEFT: M := kmShiftLeft;
    KIK_SHIFTRIGHT: M := kmShiftRight;
    KIK_CONTROLLEFT: M := kmCtrlLeft;
    KIK_CONTROLRIGHT: M := kmCtrlRight;
    KIK_ALTLEFT: M := kmAltLeft;
    KIK_ALTRIGHT: M := kmAltRight;
    KIK_METALEFT: M := kmMetaLeft;
    KIK_METARIGHT: M := kmMetaRight;
    KIK_CAPSLOCK: M := kmCapsLock;
    KIK_NUMLOCK: M := kmNumLock;
    KIK_SCROLLLOCK: M := kmScrollLock;
  else
    M := kmFn;
    Result := False;
  end;
end;

function KIKeyOfModifier(M: TKIModifier): LongWord;
begin
  case M of
    kmShiftLeft: Result := KIK_SHIFTLEFT;
    kmShiftRight: Result := KIK_SHIFTRIGHT;
    kmCtrlLeft: Result := KIK_CONTROLLEFT;
    kmCtrlRight: Result := KIK_CONTROLRIGHT;
    kmAltLeft: Result := KIK_ALTLEFT;
    kmAltRight: Result := KIK_ALTRIGHT;
    kmMetaLeft: Result := KIK_METALEFT;
    kmMetaRight: Result := KIK_METARIGHT;
    kmCapsLock: Result := KIK_CAPSLOCK;
    kmNumLock: Result := KIK_NUMLOCK;
    kmScrollLock: Result := KIK_SCROLLLOCK;
  else
    Result := 0;
  end;
end;

function KIIsModifierKey(KeyCode: LongWord): Boolean;
begin
  Result := (KeyCode >= KIK_CONTROLLEFT) and (KeyCode <= KIK_METARIGHT);
end;

function KIIsLockKey(KeyCode: LongWord): Boolean;
begin
  Result := (KeyCode = KIK_CAPSLOCK) or (KeyCode = KIK_NUMLOCK) or (KeyCode = KIK_SCROLLLOCK);
end;

function KIHasShortcutModifier(M: TKIModifiers): Boolean;
begin
  Result := M * [kmCtrlLeft, kmCtrlRight, kmAltLeft, kmMetaLeft, kmMetaRight] <> [];
end;

function KILogicalNamed(KeyCode: LongWord): LongWord;
begin
  Result := KI_LOGICAL_NAMED or (KeyCode and $00FFFFFF);
end;

function KILogicalIsChar(L: LongWord): Boolean;
begin
  Result := (L > 0) and (L < $110000);
end;

function KILogicalIsNamed(L: LongWord): Boolean;
begin
  Result := (L and KI_LOGICAL_NAMED) <> 0;
end;

function KILogicalNamedKey(L: LongWord): LongWord;
begin
  Result := L and $00FFFFFF;
end;

function KILogicalToStr(L: LongWord): string;
begin
  if KILogicalIsNamed(L) then
    Result := KIKeyName(KILogicalNamedKey(L))
  else if KILogicalIsChar(L) then
    Result := Format('U+%.4X', [L])
  else
    Result := 'none';
end;

function KIDefaultLogicalKey(KeyCode: LongWord): LongWord;
var
  I: Integer;
begin
  for I := 0 to High(USChars) do
    if USChars[I].K = KeyCode then
      Exit(Ord(USChars[I].N));
  if KeyCode = USCharSlash[0].K then
    Exit(Ord(USCharSlash[0].N));
  if KIIsKnownKey(KeyCode) then
    Result := KILogicalNamed(KeyCode)
  else
    Result := 0;
end;

function KIUSKeyForChar(CP: LongWord; out NeedShift: Boolean): LongWord;
var
  I: Integer;
begin
  NeedShift := False;
  for I := 0 to High(USChars) do
  begin
    if Ord(USChars[I].N) = CP then
      Exit(USChars[I].K);
    if Ord(USChars[I].S) = CP then
    begin
      NeedShift := CP <> 32;
      Exit(USChars[I].K);
    end;
  end;
  if CP = Ord('/') then
    Exit(USCharSlash[0].K);
  if CP = Ord('?') then
  begin
    NeedShift := True;
    Exit(USCharSlash[0].K);
  end;
  case CP of
    9: Result := KIK_TAB;
    10, 13: Result := KIK_ENTER;
    8: Result := KIK_BACKSPACE;
    27: Result := KIK_ESCAPE;
  else
    Result := 0;
  end;
end;

function KIKeyEvent(AType: TKIKeyEventType; AKeyCode: LongWord;
  AMods: TKIModifiers; AUnicode: LongWord): TKIKeyboardEvent;
begin
  Result := Default(TKIKeyboardEvent);
  Result.EventType := AType;
  Result.KeyCode := AKeyCode;
  Result.ScanCode := KIKeyToScanCode(AKeyCode);
  Result.IsExtended := KIKeyIsExtended(AKeyCode);
  Result.VirtualKeyCode := KIDefaultLogicalKey(AKeyCode);
  Result.UnicodeCodePoint := AUnicode;
  Result.Modifiers := AMods;
  Result.SourcePlatform := kipApplication;
end;

procedure BuildIndexes;
var
  I: Integer;
  K: TKIKeyInfo;
begin
  for I := 0 to High(KeyTable) do
  begin
    K := KeyTable[I];
    { First entry wins: Backslash before IntlHash. }
    if (K.ScanCode <> 0) and (IdxScan[ScanSlot(K.ScanCode)] = 0) then
      IdxScan[ScanSlot(K.ScanCode)] := I + 1;
    if (K.Evdev <> 0) and (K.Evdev <= High(IdxEvdev)) and (IdxEvdev[K.Evdev] = 0) then
      IdxEvdev[K.Evdev] := I + 1;
    if (K.MacVK <= High(IdxMac)) and (IdxMac[K.MacVK] = 0) then
      IdxMac[K.MacVK] := I + 1;
    if (K.Android <> 0) and (K.Android <= High(IdxAndroid)) and (IdxAndroid[K.Android] = 0) then
      IdxAndroid[K.Android] := I + 1;
    if (K.WinVK <> 0) and (IdxWinVK[K.WinVK] = 0) then
      IdxWinVK[K.WinVK] := I + 1;
  end;
  { Generic Windows VKs reported by some APIs. }
  if IdxWinVK[$10] = 0 then IdxWinVK[$10] := IndexOfKey(KIK_SHIFTLEFT) + 1;
  if IdxWinVK[$11] = 0 then IdxWinVK[$11] := IndexOfKey(KIK_CONTROLLEFT) + 1;
  if IdxWinVK[$12] = 0 then IdxWinVK[$12] := IndexOfKey(KIK_ALTLEFT) + 1;
end;

initialization
  BuildIndexes;
end.
