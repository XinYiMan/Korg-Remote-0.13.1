{ KorgInputLibrary - mouse helpers.

  * click / double click as sequences of standard events: a double click
    is NOT a special event; the controlled OS recognises it from two
    down/up pairs within its own double-click time and distance.
  * wheel accumulator: converts high-resolution wheel deltas into whole
    notches for APIs that only accept notches (X11 buttons 4-7). }
unit KorgInputMouse;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, KorgInputTypes, KorgInputEvents;

type
  { Accumulates fractional wheel movement. }
  TKIWheelAccumulator = record
    Rest: Integer;
    procedure Reset; inline;
    { Adds Delta (KI_WHEEL_DELTA units) and returns the whole notches to
      emit (signed); the remainder is kept for the next call. }
    function Add(Delta: Integer): Integer;
  end;

{ Down + Up of Button at (X, Y), Count times (2 = double click).
  A move to (X, Y) is emitted first when WithMove is True. }
function KIClickSequence(Button: TKIMouseButton; X, Y: Integer; Count: Integer = 1;
  WithMove: Boolean = True; MonitorID: TKIMonitorID = 0;
  Space: TKICoordSpace = kcsVirtual): TKIInputEventArray;

{ Wheel event of Notches detents (positive = up / right). }
function KIWheelEvent(Notches: Double; Horizontal: Boolean = False): TKIInputEvent;

{ X11 core button numbers. }
function KIButtonToX11(B: TKIMouseButton): Integer;
function KIButtonFromX11(N: Integer; out B: TKIMouseButton): Boolean;

implementation

procedure TKIWheelAccumulator.Reset;
begin
  Rest := 0;
end;

function TKIWheelAccumulator.Add(Delta: Integer): Integer;
var
  T: Int64;
begin
  { A change of direction discards the remainder of the other direction. }
  if ((Delta > 0) and (Rest < 0)) or ((Delta < 0) and (Rest > 0)) then
    Rest := 0;
  T := Int64(Rest) + Delta;
  Result := T div KI_WHEEL_DELTA;    // truncates towards zero
  Rest := T - Int64(Result) * KI_WHEEL_DELTA;
end;

function KIClickSequence(Button: TKIMouseButton; X, Y: Integer; Count: Integer;
  WithMove: Boolean; MonitorID: TKIMonitorID; Space: TKICoordSpace): TKIInputEventArray;
var
  I, N: Integer;

  procedure Put(T: TKIMouseEventType);
  var
    M: TKIMouseEvent;
  begin
    M := KIMouseEvent(T, X, Y, Button);
    if T = kmeMove then
      M.Button := kmbNone;
    M.MonitorID := MonitorID;
    M.CoordSpace := Space;
    Result[N] := KIMouseInputEvent(M);
    Inc(N);
  end;

begin
  Result := nil;
  if Count < 1 then
    Count := 1;
  SetLength(Result, Count * 2 + Ord(WithMove));
  N := 0;
  if WithMove then
    Put(kmeMove);
  for I := 1 to Count do
  begin
    Put(kmeButtonDown);
    Put(kmeButtonUp);
  end;
end;

function KIWheelEvent(Notches: Double; Horizontal: Boolean): TKIInputEvent;
var
  M: TKIMouseEvent;
begin
  if Horizontal then
    M := KIMouseEvent(kmeHWheel, 0, 0)
  else
    M := KIMouseEvent(kmeWheel, 0, 0);
  M.WheelDelta := Round(Notches * KI_WHEEL_DELTA);
  Result := KIMouseInputEvent(M);
end;

function KIButtonToX11(B: TKIMouseButton): Integer;
begin
  case B of
    kmbLeft: Result := 1;
    kmbMiddle: Result := 2;
    kmbRight: Result := 3;
    kmbX1: Result := 8;
    kmbX2: Result := 9;
  else
    Result := 0;
  end;
end;

function KIButtonFromX11(N: Integer; out B: TKIMouseButton): Boolean;
begin
  Result := True;
  case N of
    1: B := kmbLeft;
    2: B := kmbMiddle;
    3: B := kmbRight;
    8: B := kmbX1;
    9: B := kmbX2;
  else
    B := kmbNone;
    Result := False;
  end;
end;

end.
