{ KorgScreenLibrary - minimal worker pool.

  FPC 3.2.2 has no parallel-for primitive, so this unit provides one:
  ParallelFor(Count, Proc) runs Proc(Index, Worker) for every Index in
  [0..Count-1] using the pool threads plus the calling thread. Worker is
  in [0..WorkerCount-1] and identifies the executing thread, so callers
  can keep per-worker scratch state (e.g. codec instances) without locks.

  Exceptions raised inside jobs are captured and re-raised in the caller
  (as EKorgScreen with the original message) after all jobs finished. }
unit KorgScreenParallel;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, Classes, SyncObjs, KorgScreenTypes;

type
  TKSParallelProc = procedure(Index, Worker: Integer) of object;

  TKSWorkerPool = class;

  TKSWorkerThread = class(TThread)
  private
    FPool: TKSWorkerPool;
    FIndex: Integer;
    FStart: PRTLEvent;
  protected
    procedure Execute; override;
  public
    constructor Create(APool: TKSWorkerPool; AIndex: Integer);
    destructor Destroy; override;
  end;

  TKSWorkerPool = class
  private
    FThreads: array of TKSWorkerThread;
    FDone: PRTLEvent;
    FProc: TKSParallelProc;
    FCount: Integer;
    FNext: LongInt;
    FPending: LongInt;
    FErrorLock: TCriticalSection;
    FError: string;
    FBusy: Boolean;
    procedure RunJobs(Worker: Integer);
    function GetWorkerCount: Integer;
  public
    { AThreads = number of extra threads (0 = run everything in the
      calling thread). }
    constructor Create(AThreads: Integer);
    destructor Destroy; override;
    procedure ParallelFor(ACount: Integer; AProc: TKSParallelProc);
    property WorkerCount: Integer read GetWorkerCount;
  end;

{ Reasonable default number of extra encoder threads for this machine. }
function KSDefaultWorkerThreads: Integer;

implementation

function KSDefaultWorkerThreads: Integer;
begin
  Result := TThread.ProcessorCount - 1;
  if Result > 4 then
    Result := 4;
  if Result < 0 then
    Result := 0;
end;

{ TKSWorkerThread }

constructor TKSWorkerThread.Create(APool: TKSWorkerPool; AIndex: Integer);
begin
  FPool := APool;
  FIndex := AIndex;
  FStart := RTLEventCreate;
  inherited Create(False);
end;

destructor TKSWorkerThread.Destroy;
begin
  RTLEventDestroy(FStart);
  inherited Destroy;
end;

procedure TKSWorkerThread.Execute;
begin
  while True do
  begin
    RTLEventWaitFor(FStart);
    if Terminated then
      Break;
    FPool.RunJobs(FIndex);
    if InterLockedDecrement(FPool.FPending) = 0 then
      RTLEventSetEvent(FPool.FDone);
  end;
end;

{ TKSWorkerPool }

constructor TKSWorkerPool.Create(AThreads: Integer);
var
  I: Integer;
begin
  inherited Create;
  FErrorLock := TCriticalSection.Create;
  FDone := RTLEventCreate;
  if AThreads < 0 then
    AThreads := 0;
  SetLength(FThreads, AThreads);
  for I := 0 to AThreads - 1 do
    FThreads[I] := TKSWorkerThread.Create(Self, I + 1);
end;

destructor TKSWorkerPool.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FThreads) do
  begin
    FThreads[I].Terminate;
    RTLEventSetEvent(FThreads[I].FStart);
  end;
  for I := 0 to High(FThreads) do
  begin
    FThreads[I].WaitFor;
    FThreads[I].Free;
  end;
  RTLEventDestroy(FDone);
  FErrorLock.Free;
  inherited Destroy;
end;

function TKSWorkerPool.GetWorkerCount: Integer;
begin
  Result := Length(FThreads) + 1;
end;

procedure TKSWorkerPool.RunJobs(Worker: Integer);
var
  I: Integer;
begin
  while True do
  begin
    I := InterLockedIncrement(FNext) - 1;
    if I >= FCount then
      Break;
    try
      FProc(I, Worker);
    except
      on E: Exception do
      begin
        FErrorLock.Acquire;
        try
          if FError = '' then
            FError := E.ClassName + ': ' + E.Message;
        finally
          FErrorLock.Release;
        end;
      end;
    end;
  end;
end;

procedure TKSWorkerPool.ParallelFor(ACount: Integer; AProc: TKSParallelProc);
var
  I, Used: Integer;
  Err: string;
begin
  if ACount <= 0 then
    Exit;
  if FBusy then
    raise EKorgScreen.Create('TKSWorkerPool.ParallelFor is not reentrant');
  if (Length(FThreads) = 0) or (ACount = 1) then
  begin
    for I := 0 to ACount - 1 do
      AProc(I, 0);
    Exit;
  end;
  FBusy := True;
  try
    FProc := AProc;
    FCount := ACount;
    FNext := 0;
    FError := '';
    Used := Length(FThreads);
    if Used > ACount - 1 then
      Used := ACount - 1;
    FPending := Used;
    for I := 0 to Used - 1 do
      RTLEventSetEvent(FThreads[I].FStart);
    RunJobs(0);
    RTLEventWaitFor(FDone);
    Err := FError;
  finally
    FBusy := False;
  end;
  if Err <> '' then
    raise EKorgScreen.Create('Parallel job failed: ' + Err);
end;

end.
