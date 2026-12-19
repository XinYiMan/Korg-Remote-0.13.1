unit KITestHelpers;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, KorgInputTypes, KorgInputManager, KorgInputSender, KorgInputReceiver,
  KorgInputStatistics;

type
  { Sender -> bytes -> receiver, synchronously, plus the reverse channel. }
  TKILoop = class
  public
    Sender: TKorgInputSender;
    Receiver: TKorgInputReceiver;
    Backend: TKIRecordingInjectBackend;
    Forward: Boolean;            // deliver sender packets to the receiver
    Drop: Boolean;               // drop sender packets (simulated loss)
    Packets: array of TBytes;    // every packet sent by the sender
    Back: array of TBytes;       // packets sent by the receiver
    LastResult: TKIProcessResult;
    constructor Create(AutoSession: Boolean = True);
    destructor Destroy; override;
    procedure OnSenderPacket(S: TObject; const Data: TBytes);
    procedure OnReceiverPacket(S: TObject; const Data: TBytes);
    function Actions: string;
    procedure SetLayout2;
  end;

implementation

constructor TKILoop.Create(AutoSession: Boolean);
begin
  Backend := TKIRecordingInjectBackend.Create;
  Receiver := TKorgInputReceiver.Create(Backend, True);
  Receiver.OnPacket := @OnReceiverPacket;
  SetLayout2;
  Receiver.Initialize;
  Sender := TKorgInputSender.Create;
  Sender.MoveCoalesceUs := 0;
  Sender.OnPacket := @OnSenderPacket;
  Forward := True;
  if AutoSession then
    Receiver.OpenSession(Sender.SessionID);
  Sender.ApplyMonitorConfig(Receiver.BuildMonitorConfigMessage);
end;

destructor TKILoop.Destroy;
begin
  Sender.OnPacket := nil;
  Sender.Free;
  Receiver.Free;
  inherited Destroy;
end;

procedure TKILoop.SetLayout2;
var
  M: TKIMonitorInfoArray;
begin
  SetLength(M, 2);
  M[0] := KIMonitor(100, 0, 0, 1920, 1080, True, 'main');
  M[1] := KIMonitor(200, -1280, -1024, 1280, 1024, False, 'left-up');
  Backend.SetMonitors(M);
end;

procedure TKILoop.OnSenderPacket(S: TObject; const Data: TBytes);
begin
  SetLength(Packets, Length(Packets) + 1);
  Packets[High(Packets)] := Data;
  if Forward and not Drop then
    LastResult := Receiver.ProcessMessage(Data);
end;

procedure TKILoop.OnReceiverPacket(S: TObject; const Data: TBytes);
begin
  SetLength(Back, Length(Back) + 1);
  Back[High(Back)] := Data;
end;

function TKILoop.Actions: string;
begin
  Result := Backend.ActionsAsText;
end;

end.
