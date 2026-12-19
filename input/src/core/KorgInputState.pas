{ KorgInputLibrary - keyboard / mouse state tracking.

  Used on both sides:
  * receiver: remembers what the REMOTE user holds down, so that every
    key and button can be released when the session ends, the transport
    drops, or a state sync says they are no longer pressed (no stuck
    keys on the controlled computer);
  * sender: produces the periodic TKIStateSyncMsg. }
unit KorgInputState;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, KorgInputTypes;

type
  TKIKeyCodeArray = array of LongWord;

  TKIInputState = class
  private
    FKeys: TKIKeyCodeArray;     // pressed physical keys, sorted
    FKeyCount: Integer;
    FButtons: TKIMouseButtons;
    FLocks: TKIModifiers;       // lock states (Caps/Num/Scroll) as last reported
    FCursor: TKIPoint;
    FCursorValid: Boolean;
    function Find(Code: LongWord; out Index: Integer): Boolean;
  public
    procedure Clear;
    { Return True when the state changed (False = repeat / already up). }
    function KeyDown(Code: LongWord): Boolean;
    function KeyUp(Code: LongWord): Boolean;
    function IsKeyPressed(Code: LongWord): Boolean;
    function ButtonDown(B: TKIMouseButton): Boolean;
    function ButtonUp(B: TKIMouseButton): Boolean;
    procedure SetCursor(X, Y: Integer);
    procedure SetLocks(M: TKIModifiers);
    { Updates the state from an event (keys, buttons, cursor). }
    procedure Apply(const E: TKIInputEvent);
    function PressedKeys: TKIKeyCodeArray;
    { Modifiers derived from the pressed modifier keys + lock states. }
    function Modifiers: TKIModifiers;
    { Keys pressed here but absent from Reference (to be released). }
    function KeysNotIn(const Reference: array of LongWord): TKIKeyCodeArray;
    property KeyCount: Integer read FKeyCount;
    property Buttons: TKIMouseButtons read FButtons;
    property Locks: TKIModifiers read FLocks;
    property Cursor: TKIPoint read FCursor;
    property CursorValid: Boolean read FCursorValid;
  end;

const
  KI_LOCK_MODIFIERS = [kmCapsLock, kmNumLock, kmScrollLock];

implementation

uses
  KorgInputKeyboard;

function TKIInputState.Find(Code: LongWord; out Index: Integer): Boolean;
var
  Lo, Hi, Mid: Integer;
begin
  Lo := 0;
  Hi := FKeyCount - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if FKeys[Mid] = Code then
    begin
      Index := Mid;
      Exit(True);
    end;
    if FKeys[Mid] < Code then
      Lo := Mid + 1
    else
      Hi := Mid - 1;
  end;
  Index := Lo;
  Result := False;
end;

procedure TKIInputState.Clear;
begin
  FKeyCount := 0;
  FButtons := [];
end;

function TKIInputState.KeyDown(Code: LongWord): Boolean;
var
  I: Integer;
begin
  if Find(Code, I) then
    Exit(False);
  if FKeyCount = Length(FKeys) then
    SetLength(FKeys, FKeyCount + 16);
  if I < FKeyCount then
    Move(FKeys[I], FKeys[I + 1], (FKeyCount - I) * SizeOf(LongWord));
  FKeys[I] := Code;
  Inc(FKeyCount);
  Result := True;
end;

function TKIInputState.KeyUp(Code: LongWord): Boolean;
var
  I: Integer;
begin
  if not Find(Code, I) then
    Exit(False);
  if I < FKeyCount - 1 then
    Move(FKeys[I + 1], FKeys[I], (FKeyCount - I - 1) * SizeOf(LongWord));
  Dec(FKeyCount);
  Result := True;
end;

function TKIInputState.IsKeyPressed(Code: LongWord): Boolean;
var
  I: Integer;
begin
  Result := Find(Code, I);
end;

function TKIInputState.ButtonDown(B: TKIMouseButton): Boolean;
begin
  Result := (B <> kmbNone) and not (B in FButtons);
  if Result then
    Include(FButtons, B);
end;

function TKIInputState.ButtonUp(B: TKIMouseButton): Boolean;
begin
  Result := B in FButtons;
  if Result then
    Exclude(FButtons, B);
end;

procedure TKIInputState.SetCursor(X, Y: Integer);
begin
  FCursor := TKIPoint.Make(X, Y);
  FCursorValid := True;
end;

procedure TKIInputState.SetLocks(M: TKIModifiers);
begin
  FLocks := M * KI_LOCK_MODIFIERS;
end;

procedure TKIInputState.Apply(const E: TKIInputEvent);
begin
  case E.Kind of
    kekMouse:
      case E.Mouse.EventType of
        kmeMove:
          SetCursor(E.Mouse.X, E.Mouse.Y);
        kmeButtonDown:
          ButtonDown(E.Mouse.Button);
        kmeButtonUp:
          ButtonUp(E.Mouse.Button);
      end;
    kekKeyboard:
      if E.Keyboard.KeyCode <> 0 then
        if E.Keyboard.EventType = kkeKeyDown then
          KeyDown(E.Keyboard.KeyCode)
        else
          KeyUp(E.Keyboard.KeyCode);
  end;
end;

function TKIInputState.PressedKeys: TKIKeyCodeArray;
begin
  Result := Copy(FKeys, 0, FKeyCount);
end;

function TKIInputState.Modifiers: TKIModifiers;
var
  I: Integer;
  M: TKIModifier;
begin
  Result := FLocks;
  for I := 0 to FKeyCount - 1 do
    if KIIsModifierKey(FKeys[I]) and KIModifierOfKey(FKeys[I], M) then
      Include(Result, M);
end;

function TKIInputState.KeysNotIn(const Reference: array of LongWord): TKIKeyCodeArray;
var
  I, J, N: Integer;
  Found: Boolean;
begin
  Result := nil;
  SetLength(Result, FKeyCount);
  N := 0;
  for I := 0 to FKeyCount - 1 do
  begin
    Found := False;
    for J := 0 to High(Reference) do
      if Reference[J] = FKeys[I] then
      begin
        Found := True;
        Break;
      end;
    if not Found then
    begin
      Result[N] := FKeys[I];
      Inc(N);
    end;
  end;
  SetLength(Result, N);
end;

end.
