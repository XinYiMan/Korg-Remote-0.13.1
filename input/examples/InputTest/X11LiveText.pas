{ InputTest - live verification of X11 text / physical / logical
  injection. A small private window is created and focused, events are
  injected with TKIX11InjectBackend and the keysyms received by the
  window are compared with the expected characters. The previous focus
  is restored. Nothing is typed into other applications (as long as the
  user does not type during the ~1 s of the test). }
unit X11LiveText;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

function RunX11LiveText: Boolean;

implementation

{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
uses
  SysUtils, ctypes, KorgInputX11Api, xlib, x, xutil, KorgInputTypes, KorgInputKeyboard,
  KorgInputUnicode, KorgInputX11;

function RunX11LiveText: Boolean;
const
  Sample: UTF8String = 'aZ€è😀ñ';
var
  D: PDisplay;
  W, OldFocus, Focus: TWindow;
  I: Integer;
  Syms: PKeySym;
  PerKC: cint;
  Revert: cint;
  Ev: TXEvent;
  B: TKIX11InjectBackend;
  CPs: TKICodePoints;
  Got: UTF8String;
  Ks: TKeySym;
  Buf: array[0..31] of Char;
  T0: QWord;
  Mapped: Boolean;
  Used: LongWord;
  Expected: UTF8String;
begin
  Result := False;
  D := XOpenDisplay(nil);
  if D = nil then
  begin
    WriteLn('cannot open display');
    Exit;
  end;
  B := TKIX11InjectBackend.Create;
  try
    B.Open;
    XGetInputFocus(D, @OldFocus, @Revert);
    W := XCreateSimpleWindow(D, XDefaultRootWindow(D), 10, 10, 240, 80, 1, 0, $FFFFFF);
    XStoreName(D, W, 'KorgInput live test');
    XSelectInput(D, W, KeyPressMask or ExposureMask or StructureNotifyMask);
    XMapRaised(D, W);
    Mapped := False;
    T0 := GetTickCount64;
    while (not Mapped) and (GetTickCount64 - T0 < 3000) do
      if XPending(D) > 0 then
      begin
        XNextEvent(D, @Ev);
        if Ev._type = MapNotify then
          Mapped := True;
      end
      else
        Sleep(5);
    if not Mapped then
    begin
      WriteLn('window not mapped');
      Exit;
    end;
    XSetInputFocus(D, W, RevertToParent, CurrentTime);
    XSync(D, False);
    Sleep(200);
    if XGrabKeyboard(D, W, 0, GrabModeAsync, GrabModeAsync, CurrentTime) = GrabSuccess then
      XUngrabKeyboard(D, CurrentTime)
    else
    begin
      WriteLn('ABORTED: another client holds an active keyboard grab');
      XDestroyWindow(D, W);
      XSetInputFocus(D, OldFocus, RevertToParent, CurrentTime);
      Exit;
    end;
    XGetInputFocus(D, @Focus, @Revert);
    if Focus <> W then
      WriteLn('WARNING: the test window did not get the focus');
    { 1) text (spare-keycode path for €, 😀; layout path for a, Z, è, ñ) }
    KIUTF8Decode(RawByteString(Sample), CPs);
    B.Text(CPs);
    { Spare keycodes bound by the text path (diagnostic). }
    XSync(D, False);
    for I := 200 to 255 do
    begin
      Syms := XGetKeyboardMapping(D, I, 1, @PerKC);
      if (Syms <> nil) and (Syms[0] <> 0) and (KIKeysymToUnicode(Syms[0]) >= $80) and
        ((Syms[0] and $01000000) <> 0) then
        WriteLn(Format('keycode %d bound to keysym %x (U+%.4X)', [I, Syms[0], KIKeysymToUnicode(Syms[0])]));
      if Syms <> nil then
        XFree(Syms);
    end;
    { 2) physical key KeyA -> whatever the layout gives (a on QWERTY/AZERTY: q) }
    B.Key(KIK_A, True);
    B.Key(KIK_A, False);
    { 3) logical 'x' }
    B.LogicalKey(Ord('x'), True, Used);
    B.LogicalKey(Ord('x'), False, Used);
    B.Flush;
    Got := '';
    T0 := GetTickCount64;
    while GetTickCount64 - T0 < 1000 do
      if XPending(D) > 0 then
      begin
        XNextEvent(D, @Ev);
        case Ev._type of
          MappingNotify:
            XRefreshKeyboardMapping(@Ev.xmapping);
          KeyPress:
            begin
              Ks := 0;
              XLookupString(@Ev.xkey, @Buf[0], SizeOf(Buf), @Ks, nil);
              if KIKeysymToUnicode(Ks) >= 32 then
                Got := Got + KICodePointToUTF8(KIKeysymToUnicode(Ks));
            end;
        end;
      end
      else
        Sleep(2);
    XSetInputFocus(D, OldFocus, RevertToParent, CurrentTime);
    XDestroyWindow(D, W);
    XSync(D, False);
    { Physical KeyA: the character of the local layout at level 1. }
    Expected := Sample + KICodePointToUTF8(KIKeysymToUnicode(
      KorgInputX11Api.XkbKeycodeToKeysym(D, KIKeyToEvdev(KIK_A) + 8, 0, 0))) + 'x';
    WriteLn('expected: ', Expected);
    WriteLn('received: ', Got);
    Result := Got = Expected;
  finally
    B.Free;
    XCloseDisplay(D);
  end;
end;
{$ELSE}
function RunX11LiveText: Boolean;
begin
  WriteLn('X11 only');
  Result := False;
end;
{$ENDIF}

end.
