unit TestKeyboard;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpcunit, testregistry, KorgInputTypes, KorgInputKeyboard;

type
  TTestKeyboard = class(TTestCase)
  published
    procedure TestTableSortedAndUnique;
    procedure TestNamesUnique;
    procedure TestScanCodeRoundTrip;
    procedure TestEvdevRoundTrip;
    procedure TestMacRoundTrip;
    procedure TestAndroidRoundTrip;
    procedure TestWindowsNotation;
    procedure TestRequiredKeysPresent;
    procedure TestLogicalKeys;
    procedure TestModifiers;
    procedure TestVirtualKeyUS;
    procedure TestUSCharToKey;
  end;

implementation

procedure TTestKeyboard.TestTableSortedAndUnique;
var
  I: Integer;
begin
  for I := 1 to KIKeyCount - 1 do
    AssertTrue(Format('table sorted at %d (%s)', [I, KIKeyByIndex(I).Name]),
      KIKeyByIndex(I - 1).KeyCode < KIKeyByIndex(I).KeyCode);
end;

procedure TTestKeyboard.TestNamesUnique;
var
  I: Integer;
begin
  for I := 0 to KIKeyCount - 1 do
    AssertEquals(KIKeyByIndex(I).Name, KIKeyByIndex(I).KeyCode,
      KIKeyFromName(KIKeyByIndex(I).Name));
end;

procedure TTestKeyboard.TestScanCodeRoundTrip;
var
  I: Integer;
  K: TKIKeyInfo;
begin
  for I := 0 to KIKeyCount - 1 do
  begin
    K := KIKeyByIndex(I);
    if (K.ScanCode = 0) or (K.KeyCode = KIK_INTLHASH) then
      Continue;   // IntlHash shares the scancode of Backslash
    AssertEquals('scan ' + K.Name, K.KeyCode, KIKeyFromScanCode(K.ScanCode));
  end;
  AssertEquals(KIK_BACKSLASH, KIKeyFromScanCode($2B));
  AssertEquals(0, KIKeyFromScanCode($E1FF));
end;

procedure TTestKeyboard.TestEvdevRoundTrip;
var
  I: Integer;
  K: TKIKeyInfo;
begin
  for I := 0 to KIKeyCount - 1 do
  begin
    K := KIKeyByIndex(I);
    if (K.Evdev = 0) or (K.KeyCode = KIK_INTLHASH) then
      Continue;
    AssertEquals('evdev ' + K.Name, K.KeyCode, KIKeyFromEvdev(K.Evdev));
  end;
  { X11 keycodes of common keys on evdev systems: keycode - 8. }
  AssertEquals(KIK_A, KIKeyFromEvdev(38 - 8));
  AssertEquals(KIK_SHIFTLEFT, KIKeyFromEvdev(50 - 8));
  AssertEquals(KIK_ARROWUP, KIKeyFromEvdev(111 - 8));
end;

procedure TTestKeyboard.TestMacRoundTrip;
var
  I: Integer;
  K: TKIKeyInfo;
begin
  for I := 0 to KIKeyCount - 1 do
  begin
    K := KIKeyByIndex(I);
    if (K.MacVK = KI_NO_MAC_KEY) or (K.KeyCode = KIK_INTLHASH) then
      Continue;
    AssertEquals('mac ' + K.Name, K.KeyCode, KIKeyFromMacVK(K.MacVK));
  end;
  AssertEquals(KIK_A, KIKeyFromMacVK(0));    // kVK_ANSI_A = 0
  AssertEquals(KIK_METALEFT, KIKeyFromMacVK($37));
end;

procedure TTestKeyboard.TestAndroidRoundTrip;
var
  I: Integer;
  K: TKIKeyInfo;
begin
  for I := 0 to KIKeyCount - 1 do
  begin
    K := KIKeyByIndex(I);
    if (K.Android = 0) or (K.KeyCode = KIK_INTLHASH) then
      Continue;
    AssertEquals('android ' + K.Name, K.KeyCode, KIKeyFromAndroid(K.Android));
  end;
end;

procedure TTestKeyboard.TestWindowsNotation;
begin
  AssertEquals($E01D, KIKeyToScanCode(KIK_CONTROLRIGHT));
  AssertTrue(KIKeyIsExtended(KIK_CONTROLRIGHT));
  AssertFalse(KIKeyIsExtended(KIK_CONTROLLEFT));
  AssertEquals($E045, KIKeyToScanCode(KIK_NUMLOCK));
  AssertEquals($0045, KIKeyToScanCode(KIK_PAUSE));
  AssertEquals(KIK_NUMPADENTER, KIKeyFromScanCode($E01C));
  AssertEquals(KIK_ENTER, KIKeyFromScanCode($1C));
  AssertEquals(KIK_ALTRIGHT, KIKeyFromScanCode($E038));
end;

procedure TTestKeyboard.TestRequiredKeysPresent;
const
  Names: array[0..47] of string = ('F1', 'F12', 'F13', 'F24', 'ArrowLeft', 'ArrowRight',
    'ArrowUp', 'ArrowDown', 'Home', 'End', 'PageUp', 'PageDown', 'Insert', 'Delete',
    'Backspace', 'Tab', 'Enter', 'Escape', 'Space', 'ShiftLeft', 'ShiftRight',
    'ControlLeft', 'ControlRight', 'AltLeft', 'AltRight', 'MetaLeft', 'MetaRight',
    'CapsLock', 'NumLock', 'ScrollLock', 'Numpad0', 'Numpad9', 'NumpadAdd',
    'NumpadSubtract', 'NumpadMultiply', 'NumpadDivide', 'NumpadDecimal', 'NumpadEnter',
    'AudioVolumeUp', 'AudioVolumeDown', 'AudioVolumeMute', 'MediaPlayPause',
    'MediaTrackNext', 'MediaTrackPrevious', 'MediaStop', 'PrintScreen', 'ContextMenu',
    'IntlBackslash');
var
  I: Integer;
begin
  for I := 0 to High(Names) do
    AssertTrue(Names[I], KIKeyFromName(Names[I]) <> 0);
end;

procedure TTestKeyboard.TestLogicalKeys;
begin
  AssertEquals(Ord('a'), KIDefaultLogicalKey(KIK_A));
  AssertEquals(Ord('1'), KIDefaultLogicalKey(KIK_1));
  AssertTrue(KILogicalIsNamed(KIDefaultLogicalKey(KIK_F5)));
  AssertEquals(KIK_F5, KILogicalNamedKey(KIDefaultLogicalKey(KIK_F5)));
  AssertTrue(KILogicalIsChar(Ord('z')));
  AssertFalse(KILogicalIsChar(KILogicalNamed(KIK_ENTER)));
  AssertEquals('ArrowLeft', KILogicalToStr(KILogicalNamed(KIK_ARROWLEFT)));
  AssertEquals('U+00E8', KILogicalToStr($E8));
end;

procedure TTestKeyboard.TestModifiers;
var
  M, M2: TKIModifier;
  W: Word;
begin
  AssertTrue(KIModifierOfKey(KIK_ALTRIGHT, M));
  AssertTrue(M = kmAltRight);
  AssertFalse(KIModifierOfKey(KIK_A, M));
  AssertTrue(KIIsModifierKey(KIK_METARIGHT));
  AssertTrue(KIIsLockKey(KIK_CAPSLOCK));
  AssertFalse(KIHasShortcutModifier([kmShiftLeft, kmAltRight]));   // AltGr types characters
  AssertTrue(KIHasShortcutModifier([kmCtrlLeft]));
  W := KIModifiersToWord([kmShiftLeft, kmMetaRight, kmCapsLock]);
  AssertEquals(1 or (1 shl 7) or (1 shl 8), W);
  AssertTrue(KIModifiersFromWord(W) = [kmShiftLeft, kmMetaRight, kmCapsLock]);
  for M := Low(TKIModifier) to kmScrollLock do
    if KIKeyOfModifier(M) <> 0 then
    begin
      AssertTrue(KIModifierOfKey(KIKeyOfModifier(M), M2));
      AssertTrue(M2 = M);
    end;
end;

procedure TTestKeyboard.TestVirtualKeyUS;
begin
  AssertEquals(KIK_A, KIKeyFromVirtualKeyUS(Ord('A')));
  AssertEquals(KIK_0, KIKeyFromVirtualKeyUS(Ord('0')));
  AssertEquals(KIK_F1, KIKeyFromVirtualKeyUS($70));
  AssertEquals(KIK_SEMICOLON, KIKeyFromVirtualKeyUS($BA));
  AssertEquals(KIK_SHIFTLEFT, KIKeyFromVirtualKeyUS($10));
  AssertEquals(KIK_NUMPAD5, KIKeyFromVirtualKeyUS($65));
end;

procedure TTestKeyboard.TestUSCharToKey;
var
  Shift: Boolean;
begin
  AssertEquals(KIK_A, KIUSKeyForChar(Ord('A'), Shift));
  AssertTrue(Shift);
  AssertEquals(KIK_SLASH, KIUSKeyForChar(Ord('?'), Shift));
  AssertTrue(Shift);
  AssertEquals(KIK_SPACE, KIUSKeyForChar(32, Shift));
  AssertFalse(Shift);
  AssertEquals(0, KIUSKeyForChar($E8, Shift));
end;

initialization
  RegisterTest(TTestKeyboard);
end.
