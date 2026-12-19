{ KorgRemote - network operations of the automatic configuration run in a
  worker thread, so that the window never freezes. The owner creates a job,
  checks Finished from a timer, reads the results and frees it. }
unit uJobs;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, KRLang, KRCrypto, KRProvisioning, KRProvisionClient;

type
  TKRJobKind = (jkDiscover, jkConfigure, jkEnrollDevice, jkEnrollOperator, jkPollOperator);

  TKRJob = class(TThread)
  protected
    procedure Execute; override;
  public
    Kind: TKRJobKind;
    { parameters }
    DataDir: string;
    Host: string;
    Port: Word;
    ExtraHosts: array of string;
    PinFingerprint: string;
    ComputerName: string;
    Password: string;
    OperatorId, OperatorName: string;
    { results }
    Ok: Boolean;
    Error: string;
    Servers: TKRServerInfos;
    Applied: TKRAppliedConfig;
    Answer: TKREnrollAnswer;
    constructor Create(AKind: TKRJobKind);
    { Starts the thread (parameters set). }
    procedure Run;
  end;

{ Waits for a job (up to ATimeoutMs) and frees it; AJob becomes nil. }
procedure KRFreeJob(var AJob: TKRJob; ATimeoutMs: Integer = 15000);

implementation

constructor TKRJob.Create(AKind: TKRJobKind);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  Kind := AKind;
end;

procedure TKRJob.Run;
begin
  Start;
end;

procedure TKRJob.Execute;
var
  Txt: string;
begin
  try
    case Kind of
      jkDiscover:
        begin
          Servers := KRDiscoverServers(KR_DISCOVERY_DEFAULT_PORT, 1500, ExtraHosts);
          Ok := True;
        end;
      jkConfigure:
        begin
          Ok := KRFetchServerConfig(Host, Port, Txt, Error) and
            KRApplyServerConfig(Txt, DataDir, Host, Port, PinFingerprint, Applied, Error);
        end;
      jkEnrollDevice:
        begin
          Answer := KREnrollDevice(DataDir, Host, Port, ComputerName);
          Ok := Answer.Status <> kesInvalid;
          Error := _(Answer.Message);
        end;
      jkEnrollOperator:
        begin
          Answer := KREnrollOperator(DataDir, Host, Port, Password, OperatorId, OperatorName, ComputerName);
          Ok := Answer.Status <> kesInvalid;
          Error := _(Answer.Message);
        end;
      jkPollOperator:
        begin
          Answer := KRPollOperator(DataDir, Host, Port);
          Ok := Answer.Status <> kesInvalid;
          Error := _(Answer.Message);
        end;
    end;
  except
    on E: Exception do
    begin
      Ok := False;
      Error := _(E.Message);
      Answer.Status := kesInvalid;
      Answer.Message := E.Message;
    end;
  end;
  Password := StringOfChar(' ', Length(Password));
end;

procedure KRFreeJob(var AJob: TKRJob; ATimeoutMs: Integer);
var
  T0: QWord;
begin
  if not Assigned(AJob) then Exit;
  T0 := GetTickCount64;
  while not AJob.Finished and (GetTickCount64 - T0 < QWord(ATimeoutMs)) do
  begin
    CheckSynchronize(20);
    Sleep(10);
  end;
  if AJob.Finished then
    AJob.Free   // waits for the thread
  else
    AJob.FreeOnTerminate := True;  // still blocked on the network: let it go
  AJob := nil;
end;

end.
