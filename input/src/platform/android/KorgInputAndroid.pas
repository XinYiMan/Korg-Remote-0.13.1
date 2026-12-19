{ KorgInputLibrary - Android helpers.

  Android as CONTROLLING device (implemented, pure Pascal): converts the
  values of android.view.KeyEvent / MotionEvent, passed from Java/Kotlin
  through JNI, into standardized events for TKorgInputSender.

  Android as CONTROLLED device: an ordinary application cannot inject
  input into other applications from native code (INJECT_EVENTS is a
  signature permission). The supported routes are an AccessibilityService
  (dispatchGesture, performGlobalAction, ACTION_SET_TEXT) or an
  InputMethodService (sendKeyEvent / commitText) written in Java/Kotlin;
  they plug into the library through the 'external' backend
  (KorgInputExternal). See src/platform/android/README.md. }
unit KorgInputAndroid;

{$I ../../KorgInput.inc}

interface

uses
  SysUtils, KorgInputTypes;

const
  { KeyEvent.ACTION_* }
  AKEY_ACTION_DOWN = 0;
  AKEY_ACTION_UP = 1;
  { KeyEvent.META_* }
  AMETA_ALT_LEFT_ON = $10;
  AMETA_ALT_RIGHT_ON = $20;
  AMETA_SHIFT_LEFT_ON = $40;
  AMETA_SHIFT_RIGHT_ON = $80;
  AMETA_FUNCTION_ON = $8;
  AMETA_CTRL_LEFT_ON = $2000;
  AMETA_CTRL_RIGHT_ON = $4000;
  AMETA_META_LEFT_ON = $20000;
  AMETA_META_RIGHT_ON = $40000;
  AMETA_CAPS_LOCK_ON = $100000;
  AMETA_NUM_LOCK_ON = $200000;
  AMETA_SCROLL_LOCK_ON = $400000;
  { MotionEvent.BUTTON_* }
  AMOTION_BUTTON_PRIMARY = 1;
  AMOTION_BUTTON_SECONDARY = 2;
  AMOTION_BUTTON_TERTIARY = 4;
  AMOTION_BUTTON_BACK = 8;
  AMOTION_BUTTON_FORWARD = 16;

{ KeyEvent -> TKIKeyboardEvent. UnicodeChar = KeyEvent.getUnicodeChar()
  (0 = none; values with the COMBINING_ACCENT bit are dead keys and give 0). }
function KIAndroidKeyEvent(Action, KeyCode, MetaState: LongInt; UnicodeChar: LongInt;
  RepeatCount: LongInt; ScanCode: LongInt = 0): TKIKeyboardEvent;
function KIAndroidMetaToModifiers(MetaState: LongInt): TKIModifiers;
{ MotionEvent.getButtonState() -> buttons. }
function KIAndroidButtons(ButtonState: LongInt): TKIMouseButtons;
{ AXIS_VSCROLL / AXIS_HSCROLL (1.0 = one notch) -> KorgInput wheel delta
  (Android: positive VSCROLL = up, positive HSCROLL = right). }
function KIAndroidScrollToWheel(Axis: Single): Integer;

implementation

uses
  KorgInputKeyboard, KorgInputUnicode;

function KIAndroidMetaToModifiers(MetaState: LongInt): TKIModifiers;
begin
  Result := [];
  if (MetaState and AMETA_SHIFT_LEFT_ON) <> 0 then Include(Result, kmShiftLeft);
  if (MetaState and AMETA_SHIFT_RIGHT_ON) <> 0 then Include(Result, kmShiftRight);
  if (MetaState and AMETA_CTRL_LEFT_ON) <> 0 then Include(Result, kmCtrlLeft);
  if (MetaState and AMETA_CTRL_RIGHT_ON) <> 0 then Include(Result, kmCtrlRight);
  if (MetaState and AMETA_ALT_LEFT_ON) <> 0 then Include(Result, kmAltLeft);
  if (MetaState and AMETA_ALT_RIGHT_ON) <> 0 then Include(Result, kmAltRight);
  if (MetaState and AMETA_META_LEFT_ON) <> 0 then Include(Result, kmMetaLeft);
  if (MetaState and AMETA_META_RIGHT_ON) <> 0 then Include(Result, kmMetaRight);
  if (MetaState and AMETA_CAPS_LOCK_ON) <> 0 then Include(Result, kmCapsLock);
  if (MetaState and AMETA_NUM_LOCK_ON) <> 0 then Include(Result, kmNumLock);
  if (MetaState and AMETA_SCROLL_LOCK_ON) <> 0 then Include(Result, kmScrollLock);
  if (MetaState and AMETA_FUNCTION_ON) <> 0 then Include(Result, kmFn);
end;

function KIAndroidKeyEvent(Action, KeyCode, MetaState: LongInt; UnicodeChar: LongInt;
  RepeatCount: LongInt; ScanCode: LongInt): TKIKeyboardEvent;
begin
  Result := Default(TKIKeyboardEvent);
  if Action = AKEY_ACTION_UP then
    Result.EventType := kkeKeyUp
  else
    Result.EventType := kkeKeyDown;
  Result.SourcePlatform := kipAndroid;
  Result.NativeCode := LongWord(KeyCode);
  { The Linux scancode (evdev) of hardware keyboards is the most precise
    physical identity; the Android keycode is the fallback. }
  if ScanCode > 0 then
    Result.KeyCode := KIKeyFromEvdev(ScanCode);
  if (Result.KeyCode = 0) and (KeyCode > 0) and (KeyCode <= High(Word)) then
    Result.KeyCode := KIKeyFromAndroid(KeyCode);
  if Result.KeyCode <> 0 then
  begin
    Result.ScanCode := KIKeyToScanCode(Result.KeyCode);
    Result.IsExtended := KIKeyIsExtended(Result.KeyCode);
  end;
  Result.Modifiers := KIAndroidMetaToModifiers(MetaState);
  Result.IsRepeat := RepeatCount > 0;
  { COMBINING_ACCENT = $80000000: dead key. }
  if (UnicodeChar > 0) and ((LongWord(UnicodeChar) and $80000000) = 0) and
    KIIsValidCodePoint(UnicodeChar) and (UnicodeChar >= 32) then
    Result.UnicodeCodePoint := UnicodeChar;
  if Result.KeyCode <> 0 then
    Result.VirtualKeyCode := KIDefaultLogicalKey(Result.KeyCode)
  else if Result.UnicodeCodePoint <> 0 then
    Result.VirtualKeyCode := KILowerCodePoint(Result.UnicodeCodePoint);
end;

function KIAndroidButtons(ButtonState: LongInt): TKIMouseButtons;
begin
  Result := [];
  if (ButtonState and AMOTION_BUTTON_PRIMARY) <> 0 then Include(Result, kmbLeft);
  if (ButtonState and AMOTION_BUTTON_SECONDARY) <> 0 then Include(Result, kmbRight);
  if (ButtonState and AMOTION_BUTTON_TERTIARY) <> 0 then Include(Result, kmbMiddle);
  if (ButtonState and AMOTION_BUTTON_BACK) <> 0 then Include(Result, kmbX1);
  if (ButtonState and AMOTION_BUTTON_FORWARD) <> 0 then Include(Result, kmbX2);
end;

function KIAndroidScrollToWheel(Axis: Single): Integer;
begin
  Result := Round(Axis * KI_WHEEL_DELTA);
end;

end.
