{ KorgInputLibrary - event construction, description and a thread-safe
  FIFO used between capture threads and the application. }
unit KorgInputEvents;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, SyncObjs, KorgInputTypes;

type
  TKIEventCallback = procedure(const E: TKIInputEvent) of object;

  { Bounded FIFO of events. Push drops the oldest MOUSE MOVE when full
    (never a key or button transition); if there is none, the push fails. }
  TKIEventQueue = class
  private
    FLock: TCriticalSection;
    FSignal: TEvent;
    FItems: TKIInputEventArray;
    FHead, FCount, FCapacity: Integer;
    FDropped: QWord;
    function DropOneMove: Boolean;
  public
    constructor Create(ACapacity: Integer = 4096);
    destructor Destroy; override;
    function Push(const E: TKIInputEvent): Boolean;
    function Pop(out E: TKIInputEvent): Boolean;
    { Waits up to TimeoutMs for an event. }
    function WaitPop(out E: TKIInputEvent; TimeoutMs: Cardinal): Boolean;
    function PopAll: TKIInputEventArray;
    procedure Clear;
    function Count: Integer;
    property Dropped: QWord read FDropped;
  end;

function KIMouseInputEvent(const M: TKIMouseEvent): TKIInputEvent;
function KIKeyInputEvent(const K: TKIKeyboardEvent): TKIInputEvent;
function KITextInputEvent(const S: UTF8String): TKIInputEvent;
function KIEventToString(const E: TKIInputEvent): string;
function KIIsMouseMove(const E: TKIInputEvent): Boolean; inline;

implementation

uses
  KorgInputKeyboard;

function KIMouseInputEvent(const M: TKIMouseEvent): TKIInputEvent;
begin
  Result := Default(TKIInputEvent);
  Result.Kind := kekMouse;
  Result.Mouse := M;
end;

function KIKeyInputEvent(const K: TKIKeyboardEvent): TKIInputEvent;
begin
  Result := Default(TKIInputEvent);
  Result.Kind := kekKeyboard;
  Result.Keyboard := K;
end;

function KITextInputEvent(const S: UTF8String): TKIInputEvent;
begin
  Result := Default(TKIInputEvent);
  Result.Kind := kekText;
  Result.Text.Text := S;
end;

function KIIsMouseMove(const E: TKIInputEvent): Boolean;
begin
  Result := (E.Kind = kekMouse) and (E.Mouse.EventType in [kmeMove, kmeMoveRelative]);
end;

function KIEventToString(const E: TKIInputEvent): string;
const
  Spaces: array[TKICoordSpace] of string = ('virt', 'mon', 'norm');
begin
  case E.Kind of
    kekMouse:
      with E.Mouse do
        case EventType of
          kmeMove:
            Result := Format('#%u mouse move %d,%d %s mon=%u', [SequenceID, X, Y,
              Spaces[CoordSpace], QWord(MonitorID)]);
          kmeMoveRelative:
            Result := Format('#%u mouse rel %+d,%+d', [SequenceID, DeltaX, DeltaY]);
          kmeButtonDown, kmeButtonUp:
            Result := Format('#%u mouse %s %s at %d,%d', [SequenceID,
              KIMouseButtonToStr(Button), KIMouseEventTypeToStr(EventType), X, Y]);
        else
          Result := Format('#%u mouse %s %d', [SequenceID,
            KIMouseEventTypeToStr(EventType), WheelDelta]);
        end;
    kekKeyboard:
      with E.Keyboard do
      begin
        if EventType = kkeKeyDown then
          Result := 'down'
        else
          Result := 'up';
        Result := Format('#%u key %s %s scan=%.4x logical=%s', [SequenceID, Result,
          KIKeyName(KeyCode), ScanCode, KILogicalToStr(VirtualKeyCode)]);
        if UnicodeCodePoint <> 0 then
          Result := Result + Format(' U+%.4X', [UnicodeCodePoint]);
        if Modifiers <> [] then
          Result := Result + ' [' + KIModifiersToStr(Modifiers) + ']';
        if IsRepeat then
          Result := Result + ' repeat';
      end;
  else
    Result := Format('#%u text "%s" (%d bytes)', [E.Text.SequenceID,
      string(E.Text.Text), Length(E.Text.Text)]);
  end;
end;

{ TKIEventQueue }

constructor TKIEventQueue.Create(ACapacity: Integer);
begin
  inherited Create;
  if ACapacity < 16 then
    ACapacity := 16;
  FCapacity := ACapacity;
  SetLength(FItems, FCapacity);
  FLock := TCriticalSection.Create;
  FSignal := TEvent.Create(nil, False, False, '');
end;

destructor TKIEventQueue.Destroy;
begin
  FSignal.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKIEventQueue.DropOneMove: Boolean;
var
  I, J, K: Integer;
begin
  for I := 0 to FCount - 1 do
  begin
    J := (FHead + I) mod FCapacity;
    if KIIsMouseMove(FItems[J]) then
    begin
      { Shift the following items back by one. }
      for K := I to FCount - 2 do
        FItems[(FHead + K) mod FCapacity] := FItems[(FHead + K + 1) mod FCapacity];
      Dec(FCount);
      Inc(FDropped);
      Exit(True);
    end;
  end;
  Result := False;
end;

function TKIEventQueue.Push(const E: TKIInputEvent): Boolean;
begin
  FLock.Enter;
  try
    if FCount = FCapacity then
      if KIIsMouseMove(E) then
      begin
        Inc(FDropped);
        Exit(False);
      end
      else if not DropOneMove then
      begin
        Inc(FDropped);
        Exit(False);
      end;
    FItems[(FHead + FCount) mod FCapacity] := E;
    Inc(FCount);
    Result := True;
  finally
    FLock.Leave;
  end;
  FSignal.SetEvent;
end;

function TKIEventQueue.Pop(out E: TKIInputEvent): Boolean;
begin
  FLock.Enter;
  try
    Result := FCount > 0;
    if Result then
    begin
      E := FItems[FHead];
      FItems[FHead] := Default(TKIInputEvent);
      FHead := (FHead + 1) mod FCapacity;
      Dec(FCount);
    end
    else
      E := Default(TKIInputEvent);
  finally
    FLock.Leave;
  end;
end;

function TKIEventQueue.WaitPop(out E: TKIInputEvent; TimeoutMs: Cardinal): Boolean;
begin
  Result := Pop(E);
  if Result or (TimeoutMs = 0) then
    Exit;
  FSignal.WaitFor(TimeoutMs);
  Result := Pop(E);
end;

function TKIEventQueue.PopAll: TKIInputEventArray;
var
  I: Integer;
begin
  Result := nil;
  FLock.Enter;
  try
    SetLength(Result, FCount);
    for I := 0 to FCount - 1 do
    begin
      Result[I] := FItems[(FHead + I) mod FCapacity];
      FItems[(FHead + I) mod FCapacity] := Default(TKIInputEvent);
    end;
    FHead := 0;
    FCount := 0;
  finally
    FLock.Leave;
  end;
end;

procedure TKIEventQueue.Clear;
begin
  PopAll;
end;

function TKIEventQueue.Count: Integer;
begin
  FLock.Enter;
  Result := FCount;
  FLock.Leave;
end;

end.
