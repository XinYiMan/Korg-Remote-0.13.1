{ KorgRemoteManager - worker thread with a bounded message queue and a
  periodic tick (docs/ARCHITECTURE.md §14).

  The network reader threads never process application data: they only
  push it here. A worker processes its items in order on its own thread
  and calls OnTick every TickMs. The queue is bounded in items and bytes:
  Push returns False when it is full, and the owner decides (for reliable
  channels a full queue means the peer floods us: the session is closed). }
unit KRWorker;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, Generics.Collections;

type
  TKRWorkItem = record
    Channel: Word;
    Data: TBytes;
  end;

  TKRWorkHandler = procedure(const AItem: TKRWorkItem) of object;
  TKRTickHandler = procedure of object;
  TKRErrorHandler = procedure(const AMessage: string) of object;

  TKRWorker = class(TThread)
  private
    FName: string;
    FLock: TCriticalSection;
    FQueue: specialize TQueue<TKRWorkItem>;
    FQueuedBytes: Int64;
    FMaxItems: Integer;
    FMaxBytes: Int64;
    FWake: TEvent;
    FTickMs: Cardinal;
    FOnItem: TKRWorkHandler;
    FOnTick: TKRTickHandler;
    FOnError: TKRErrorHandler;
    FProcessed: QWord;
  protected
    procedure Execute; override;
  public
    constructor Create(const AName: string; AOnItem: TKRWorkHandler; AOnTick: TKRTickHandler;
      ATickMs: Cardinal; AMaxItems: Integer; AMaxBytes: Int64; AOnError: TKRErrorHandler);
    destructor Destroy; override;
    { Thread-safe. False when the queue is full or the worker is stopping. }
    function Push(AChannel: Word; const AData: TBytes): Boolean;
    { Ignores the limits: for the few internal commands (close, approval)
      that must never be lost. False only while stopping. }
    function PushForce(AChannel: Word; const AData: TBytes): Boolean;
    { Wakes the worker (runs OnTick soon). }
    procedure Wake;
    { Terminates and waits; never call from the worker's own thread. }
    procedure StopAndWait;
    function QueuedItems: Integer;
    property Name: string read FName;
    property Processed: QWord read FProcessed;
  end;

implementation

constructor TKRWorker.Create(const AName: string; AOnItem: TKRWorkHandler; AOnTick: TKRTickHandler;
  ATickMs: Cardinal; AMaxItems: Integer; AMaxBytes: Int64; AOnError: TKRErrorHandler);
begin
  FName := AName;
  FLock := TCriticalSection.Create;
  FQueue := specialize TQueue<TKRWorkItem>.Create;
  FWake := TEvent.Create(nil, False, False, '');
  FOnItem := AOnItem;
  FOnTick := AOnTick;
  FOnError := AOnError;
  if ATickMs = 0 then ATickMs := 100;
  FTickMs := ATickMs;
  FMaxItems := AMaxItems;
  FMaxBytes := AMaxBytes;
  inherited Create(False);
end;

destructor TKRWorker.Destroy;
begin
  if not Finished then
  begin
    Terminate;
    FWake.SetEvent;
    WaitFor;
  end;
  FQueue.Free;
  FWake.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKRWorker.Push(AChannel: Word; const AData: TBytes): Boolean;
var
  It: TKRWorkItem;
begin
  Result := False;
  if Terminated then Exit;
  FLock.Enter;
  try
    if (FQueue.Count >= FMaxItems) or (FQueuedBytes + Length(AData) > FMaxBytes) then Exit;
    It.Channel := AChannel;
    It.Data := AData;
    FQueue.Enqueue(It);
    Inc(FQueuedBytes, Length(AData));
    Result := True;
  finally
    FLock.Leave;
  end;
  FWake.SetEvent;
end;

function TKRWorker.PushForce(AChannel: Word; const AData: TBytes): Boolean;
var
  It: TKRWorkItem;
begin
  Result := False;
  if Terminated then Exit;
  FLock.Enter;
  try
    It.Channel := AChannel;
    It.Data := AData;
    FQueue.Enqueue(It);
    Inc(FQueuedBytes, Length(AData));
    Result := True;
  finally
    FLock.Leave;
  end;
  FWake.SetEvent;
end;

procedure TKRWorker.Wake;
begin
  FWake.SetEvent;
end;

procedure TKRWorker.StopAndWait;
begin
  Terminate;
  FWake.SetEvent;
  WaitFor;
end;

function TKRWorker.QueuedItems: Integer;
begin
  FLock.Enter;
  try
    Result := FQueue.Count;
  finally
    FLock.Leave;
  end;
end;

procedure TKRWorker.Execute;
var
  It: TKRWorkItem;
  Have: Boolean;
  LastTick, Now64: QWord;
begin
  LastTick := GetTickCount64;
  while not Terminated do
  begin
    FLock.Enter;
    try
      Have := FQueue.Count > 0;
      if Have then
      begin
        It := FQueue.Dequeue;
        Dec(FQueuedBytes, Length(It.Data));
      end;
    finally
      FLock.Leave;
    end;
    if Have then
    begin
      try
        FOnItem(It);
      except
        on E: Exception do
          if Assigned(FOnError) then
            FOnError(FName + ': ' + E.ClassName + ': ' + E.Message);
      end;
      Inc(FProcessed);
    end;
    Now64 := GetTickCount64;
    if Now64 - LastTick >= FTickMs then
    begin
      LastTick := Now64;
      if Assigned(FOnTick) then
        try
          FOnTick();
        except
          on E: Exception do
            if Assigned(FOnError) then
              FOnError(FName + ' tick: ' + E.ClassName + ': ' + E.Message);
        end;
    end;
    if not Have then
      FWake.WaitFor(FTickMs);
  end;
end;

end.
