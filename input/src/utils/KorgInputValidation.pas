{ KorgInputLibrary - semantic validation of decoded events.

  The decoder only guarantees a well-formed structure; this unit checks
  that the values make sense before an event reaches a native API. }
unit KorgInputValidation;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, KorgInputTypes;

type
  TKIValidationLimits = record
    MaxWheelDelta: Integer;        // absolute, KI_WHEEL_DELTA units
    MaxRelativeMove: Integer;      // absolute, pixels per event
    MaxAbsCoordinate: Integer;     // absolute value of virtual coordinates
    MaxTextBytes: Integer;
    { Control characters allowed in text events (others are rejected:
      keys like Escape / Backspace must travel as key events). }
    AllowTab, AllowNewLine: Boolean;
    class function Default: TKIValidationLimits; static;
  end;

function KIValidateMouse(const E: TKIMouseEvent; const L: TKIValidationLimits;
  out Error: string): Boolean;
function KIValidateKey(const E: TKIKeyboardEvent; out Error: string): Boolean;
function KIValidateText(const S: UTF8String; const L: TKIValidationLimits;
  out Error: string): Boolean;
function KIValidateEvent(const E: TKIInputEvent; const L: TKIValidationLimits;
  out Error: string): Boolean;

implementation

uses
  KorgInputUnicode;

class function TKIValidationLimits.Default: TKIValidationLimits;
begin
  Result.MaxWheelDelta := KI_WHEEL_DELTA * 100;
  Result.MaxRelativeMove := 100000;
  Result.MaxAbsCoordinate := 1000000;
  Result.MaxTextBytes := 4096;
  Result.AllowTab := True;
  Result.AllowNewLine := True;
end;

function KIValidateMouse(const E: TKIMouseEvent; const L: TKIValidationLimits;
  out Error: string): Boolean;
begin
  Error := '';
  case E.EventType of
    kmeButtonDown, kmeButtonUp:
      if E.Button = kmbNone then
        Error := 'button event without button';
    kmeWheel, kmeHWheel:
      if (E.WheelDelta = 0) or (Abs(Int64(E.WheelDelta)) > L.MaxWheelDelta) then
        Error := Format('invalid wheel delta %d', [E.WheelDelta]);
    kmeMoveRelative:
      if (Abs(Int64(E.DeltaX)) > L.MaxRelativeMove) or (Abs(Int64(E.DeltaY)) > L.MaxRelativeMove) then
        Error := 'relative move too large';
  end;
  if (Error = '') and (E.EventType in [kmeMove, kmeButtonDown, kmeButtonUp]) then
    case E.CoordSpace of
      kcsVirtual:
        if (Abs(Int64(E.X)) > L.MaxAbsCoordinate) or (Abs(Int64(E.Y)) > L.MaxAbsCoordinate) then
          Error := 'coordinates out of range';
      kcsMonitor:
        if E.MonitorID = 0 then
          Error := 'monitor-local coordinates without MonitorID'
        else if (Abs(Int64(E.X)) > L.MaxAbsCoordinate) or (Abs(Int64(E.Y)) > L.MaxAbsCoordinate) then
          Error := 'coordinates out of range';
      kcsNormalized:
        if (E.X < 0) or (E.Y < 0) or (E.X > KI_NORMALIZED_MAX) or (E.Y > KI_NORMALIZED_MAX) then
          Error := 'normalized coordinates out of range';
    end;
  Result := Error = '';
end;

function KIValidateKey(const E: TKIKeyboardEvent; out Error: string): Boolean;
begin
  Error := '';
  if (E.KeyCode = 0) and (E.VirtualKeyCode = 0) then
    Error := 'key event without physical or logical key'
  else if (E.UnicodeCodePoint <> 0) and not KIIsValidCodePoint(E.UnicodeCodePoint) then
    Error := 'invalid Unicode code point';
  Result := Error = '';
end;

function KIValidateText(const S: UTF8String; const L: TKIValidationLimits;
  out Error: string): Boolean;
var
  CPs: TKICodePoints;
  I: Integer;
begin
  Error := '';
  if S = '' then
    Error := 'empty text'
  else if Length(S) > L.MaxTextBytes then
    Error := 'text too long'
  else if not KIUTF8Decode(RawByteString(S), CPs) then
    Error := 'invalid UTF-8'
  else
    for I := 0 to High(CPs) do
      case CPs[I] of
        9: if not L.AllowTab then Error := 'tab not allowed';
        10, 13: if not L.AllowNewLine then Error := 'new line not allowed';
        0..8, 11, 12, 14..31, 127, $80..$9F:
          Error := Format('control character U+%.4X not allowed', [CPs[I]]);
        $FFFE, $FFFF:
          Error := 'non-character not allowed';
      end;
  Result := Error = '';
end;

function KIValidateEvent(const E: TKIInputEvent; const L: TKIValidationLimits;
  out Error: string): Boolean;
begin
  case E.Kind of
    kekMouse: Result := KIValidateMouse(E.Mouse, L, Error);
    kekKeyboard: Result := KIValidateKey(E.Keyboard, Error);
    kekText: Result := KIValidateText(E.Text.Text, L, Error);
  else
    Error := 'unknown event kind';
    Result := False;
  end;
end;

end.
