{ KorgInputLibrary - LCL adapter for the viewer of the controlling side.

  Connects the mouse / keyboard events of the LCL control that displays
  the remote desktop to a TKorgInputSender:

    procedure TForm1.ViewMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    begin
      Adapter.MouseMove(Shift, X, Y);
    end;
    (same for MouseDown/MouseUp/MouseWheel/KeyDown/KeyUp/UTF8KeyPress)

  The adapter keeps Sender.View in sync with the control size
  (UpdateView) so that a click lands on the exact remote pixel.

  Keyboard:
  * text mode (recommended with LCL): character keys without shortcut
    modifiers are NOT sent on KeyDown; the composed character arrives in
    UTF8KeyPress (dead keys / IME already resolved by the toolkit) and is
    sent as text. Everything else is sent as key events.
  * physical mode: every KeyDown / KeyUp is sent. LCL reports virtual
    keys, not scancodes, so the physical key of character keys is the US
    position of the VK (KIKeyFromVirtualKeyUS). For an exact physical
    identity use a global capture backend while the viewer is focused.
  ConsumeKeys (default True) sets Key := 0 / UTF8Key := '' so that the
  form does not also act on the keys (Tab focus change, Alt menus...). }
unit KorgInputLCL;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Controls, LCLType, KorgInputTypes, KorgInputKeyboard,
  KorgInputCoordinates, KorgInputSender;

type
  TKorgInputLCLAdapter = class
  private
    FSender: TKorgInputSender;
    FControl: TControl;
    FConsumeKeys: Boolean;
    FFit: TKISurfaceFit;
    FPendingText: array of Word;   // VKs whose KeyUp must be suppressed (text mode)
    FSource: TKIRect;
    FSentMods: set of (smShift, smCtrl, smAlt, smMeta);
    function IsCharacterVK(VK: Word): Boolean;
    function IsModifierVK(VK: Word): Boolean;
    procedure SyncModifiers(Shift: TShiftState);
    function HasShortcut(Shift: TShiftState): Boolean;
    function RemovePending(VK: Word): Boolean;
  public
    constructor Create(ASender: TKorgInputSender; AControl: TControl);
    { Recomputes Sender.View from the control size; Source = the remote
      region drawn (default: whole remote virtual desktop). }
    procedure UpdateView;
    procedure SetSource(const R: TKIRect);
    procedure MouseMove(Shift: TShiftState; X, Y: Integer);
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure MouseWheel(Shift: TShiftState; WheelDelta: Integer; Horizontal: Boolean = False);
    procedure KeyDown(var Key: Word; Shift: TShiftState);
    procedure KeyUp(var Key: Word; Shift: TShiftState);
    procedure UTF8KeyPress(var UTF8Key: TUTF8Char);
    { Focus lost: release everything held. }
    procedure FocusLost;
    property ConsumeKeys: Boolean read FConsumeKeys write FConsumeKeys;
    property Fit: TKISurfaceFit read FFit write FFit;
  end;

function KILCLButton(B: TMouseButton): TKIMouseButton;

implementation

function KILCLButton(B: TMouseButton): TKIMouseButton;
begin
  case B of
    mbLeft: Result := kmbLeft;
    mbRight: Result := kmbRight;
    mbMiddle: Result := kmbMiddle;
    mbExtra1: Result := kmbX1;
    mbExtra2: Result := kmbX2;
  else
    Result := kmbNone;
  end;
end;

constructor TKorgInputLCLAdapter.Create(ASender: TKorgInputSender; AControl: TControl);
begin
  inherited Create;
  FSender := ASender;
  FControl := AControl;
  FConsumeKeys := True;
  FFit := ksfFit;
  FSource := TKIRect.Make(0, 0, 0, 0);
end;

procedure TKorgInputLCLAdapter.SetSource(const R: TKIRect);
begin
  FSource := R;
  UpdateView;
end;

procedure TKorgInputLCLAdapter.UpdateView;
var
  Src: TKIRect;
begin
  Src := FSource;
  if Src.IsEmpty then
    Src := FSender.Coordinates.VirtualBounds;
  FSender.View := TKISurfaceView.Make(Src, FControl.ClientWidth, FControl.ClientHeight, FFit);
end;

procedure TKorgInputLCLAdapter.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  FSender.MouseMoveSurface(X, Y);
end;

procedure TKorgInputLCLAdapter.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if FSender.KeyboardMode = kkmText then
    SyncModifiers(Shift);    // Shift+click, Ctrl+click
  FSender.MouseButtonSurface(X, Y, KILCLButton(Button), True);
end;

procedure TKorgInputLCLAdapter.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FSender.MouseButtonSurface(X, Y, KILCLButton(Button), False);
end;

procedure TKorgInputLCLAdapter.MouseWheel(Shift: TShiftState; WheelDelta: Integer;
  Horizontal: Boolean);
begin
  FSender.MouseWheel(WheelDelta, Horizontal);
end;

function TKorgInputLCLAdapter.IsCharacterVK(VK: Word): Boolean;
begin
  case VK of
    VK_SPACE, VK_0..VK_9, VK_A..VK_Z, VK_NUMPAD0..VK_DIVIDE, $BA..$C0, $DB..$DF, $E2:
      Result := True;
  else
    Result := False;
  end;
end;

function TKorgInputLCLAdapter.IsModifierVK(VK: Word): Boolean;
begin
  case VK of
    VK_SHIFT, VK_CONTROL, VK_MENU, VK_LSHIFT, VK_RSHIFT, VK_LCONTROL, VK_RCONTROL,
    VK_LMENU, VK_RMENU, VK_LWIN, VK_RWIN:
      Result := True;
  else
    Result := False;
  end;
end;

procedure TKorgInputLCLAdapter.SyncModifiers(Shift: TShiftState);
var
  WShift, WCtrl, WAlt, WMeta: Boolean;
begin
  WShift := ssShift in Shift;
  WCtrl := (ssCtrl in Shift) and not (ssAltGr in Shift);
  WAlt := (ssAlt in Shift) and not (ssAltGr in Shift);
  WMeta := Shift * [ssMeta, ssSuper] <> [];
  if WShift <> (smShift in FSentMods) then
  begin
    if WShift then FSender.KeyDown(KIK_SHIFTLEFT) else FSender.KeyUp(KIK_SHIFTLEFT);
    if WShift then Include(FSentMods, smShift) else Exclude(FSentMods, smShift);
  end;
  if WCtrl <> (smCtrl in FSentMods) then
  begin
    if WCtrl then FSender.KeyDown(KIK_CONTROLLEFT) else FSender.KeyUp(KIK_CONTROLLEFT);
    if WCtrl then Include(FSentMods, smCtrl) else Exclude(FSentMods, smCtrl);
  end;
  if WAlt <> (smAlt in FSentMods) then
  begin
    if WAlt then FSender.KeyDown(KIK_ALTLEFT) else FSender.KeyUp(KIK_ALTLEFT);
    if WAlt then Include(FSentMods, smAlt) else Exclude(FSentMods, smAlt);
  end;
  if WMeta <> (smMeta in FSentMods) then
  begin
    if WMeta then FSender.KeyDown(KIK_METALEFT) else FSender.KeyUp(KIK_METALEFT);
    if WMeta then Include(FSentMods, smMeta) else Exclude(FSentMods, smMeta);
  end;
end;

function TKorgInputLCLAdapter.HasShortcut(Shift: TShiftState): Boolean;
begin
  { AltGr is reported as ssAltGr (or Ctrl+Alt on Windows): not a shortcut. }
  if ssAltGr in Shift then
    Exit(False);
  if (ssCtrl in Shift) and (ssAlt in Shift) then
    Exit(False);
  Result := Shift * [ssCtrl, ssAlt, ssMeta, ssSuper] <> [];
end;

function TKorgInputLCLAdapter.RemovePending(VK: Word): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(FPendingText) do
    if FPendingText[I] = VK then
    begin
      FPendingText[I] := FPendingText[High(FPendingText)];
      SetLength(FPendingText, Length(FPendingText) - 1);
      Exit(True);
    end;
  Result := False;
end;

procedure TKorgInputLCLAdapter.KeyDown(var Key: Word; Shift: TShiftState);
var
  Code, Logical: LongWord;
  I: Integer;
  Found: Boolean;
begin
  if FSender.KeyboardMode = kkmText then
  begin
    { Modifiers are sent lazily: only when a non-character key, a
      shortcut or a click needs them. AltGr therefore never reaches the
      remote computer while composing characters. }
    if IsModifierVK(Key) then
    begin
      if FConsumeKeys then
        Key := 0;
      Exit;
    end;
    if IsCharacterVK(Key) and not HasShortcut(Shift) then
    begin
      Found := False;
      for I := 0 to High(FPendingText) do
        if FPendingText[I] = Key then
          Found := True;
      if not Found then
      begin
        SetLength(FPendingText, Length(FPendingText) + 1);
        FPendingText[High(FPendingText)] := Key;
      end;
      Exit;     // the character arrives with UTF8KeyPress
    end;
    SyncModifiers(Shift);
  end;
  Code := KIKeyFromVirtualKeyUS(Key);
  if Code = 0 then
    Exit;
  Logical := KIDefaultLogicalKey(Code);
  FSender.KeyDown(Code, 0, Logical);
  if FConsumeKeys then
    Key := 0;
end;

procedure TKorgInputLCLAdapter.KeyUp(var Key: Word; Shift: TShiftState);
var
  Code: LongWord;
begin
  if RemovePending(Key) then
  begin
    if FConsumeKeys then
      Key := 0;
    Exit;
  end;
  if (FSender.KeyboardMode = kkmText) and IsModifierVK(Key) then
  begin
    { The Shift state of a modifier release may still contain it. }
    case Key of
      VK_SHIFT, VK_LSHIFT, VK_RSHIFT: Exclude(Shift, ssShift);
      VK_CONTROL, VK_LCONTROL, VK_RCONTROL: Exclude(Shift, ssCtrl);
      VK_MENU, VK_LMENU, VK_RMENU: Shift := Shift - [ssAlt, ssAltGr];
      VK_LWIN, VK_RWIN: Shift := Shift - [ssMeta, ssSuper];
    end;
    SyncModifiers(Shift);    // releases what is no longer held
    if FConsumeKeys then
      Key := 0;
    Exit;
  end;
  Code := KIKeyFromVirtualKeyUS(Key);
  if Code = 0 then
    Exit;
  FSender.KeyUp(Code);
  if FConsumeKeys then
    Key := 0;
end;

procedure TKorgInputLCLAdapter.UTF8KeyPress(var UTF8Key: TUTF8Char);
var
  S: string;
begin
  if FSender.KeyboardMode <> kkmText then
  begin
    if FConsumeKeys then
      UTF8Key := '';
    Exit;
  end;
  S := UTF8Key;
  { Control characters travel as keys (Enter, Tab, Backspace, Esc). }
  if (S <> '') and (Byte(S[1]) >= 32) and (S <> #127) then
    FSender.SendText(UTF8String(S));
  if FConsumeKeys then
    UTF8Key := '';
end;

procedure TKorgInputLCLAdapter.FocusLost;
begin
  FPendingText := nil;
  FSentMods := [];
  FSender.ReleaseAll;
end;

end.
