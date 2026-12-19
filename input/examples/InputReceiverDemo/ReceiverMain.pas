{ InputReceiverDemo - controlled side.

  Reads the packets written by InputSenderDemo (file channel in
  <temp>/korginput-demo/to-receiver.bin), applies them through
  TKorgInputReceiver and answers with its MonitorConfig
  (to-sender.bin).

  Backend:
  * 'recording (dry run)' - default, nothing is injected, the actions
    that WOULD be performed are listed;
  * native - REAL injection into this desktop (x11 / sendinput / quartz).
    Requires the confirmation check box.

  The security policy can be changed live; "Pause" simulates the local
  user taking back control (everything held is released). }
unit ReceiverMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Dialogs,
  KorgInputTypes, KorgInputKeyboard, KorgInputEvents, KorgInputProtocol,
  KorgInputCoordinates, KorgInputManager, KorgInputPlatform, KorgInputReceiver,
  KorgInputSecurity, KorgInputStatistics, KIDemoCommon;

type
  TReceiverForm = class(TForm)
  private
    FTop, FPolicyPanel: TPanel;
    FBackendBox: TComboBox;
    FConfirm: TCheckBox;
    FStartBtn, FPauseBtn: TButton;
    FPerm: array[TKIPermission] of TCheckBox;
    FBlockCheck, FAutoSession: TCheckBox;
    FLog, FActions: TMemo;
    FStatus: TLabel;
    FTimer: TTimer;
    FRecv: TKorgInputReceiver;
    FRecBackend: TKIRecordingInjectBackend;
    FIn, FOut: TKIFileChannel;
    FLastActions, FTicks: Integer;
    procedure BuildUI;
    procedure StartClick(Sender: TObject);
    procedure PauseClick(Sender: TObject);
    procedure PolicyChanged(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure OnPacket(Sender: TObject; const Data: TBytes);
    procedure OnApplied(Sender: TObject; const E: TKIInputEvent);
    procedure OnRejected(Sender: TObject; const E: TKIInputEvent; Reason: TKIRejectReason;
      const Detail: string);
    procedure OnMsgRejected(Sender: TObject; Reason: TKIRejectReason; const Detail: string);
    procedure OnSession(Sender: TObject);
    procedure StopReceiver;
    procedure Log(const S: string);
  public
    constructor Create(TheOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  ReceiverForm: TReceiverForm;

implementation

const
  PermNames: array[TKIPermission] of string = ('mouse move', 'buttons', 'wheel',
    'keys', 'text', 'system keys');

constructor TReceiverForm.Create(TheOwner: TComponent);
begin
  inherited CreateNew(TheOwner);
  Caption := 'KorgInput - Receiver demo (controlled computer)';
  Width := 1000;
  Height := 700;
  Position := poScreenCenter;
  BuildUI;
  Log('Backends: ' + StringReplace(KIDescribeBackends, LineEnding, ' | ', [rfReplaceAll]));
  Log('Channel: ' + KIDefaultChannelDir + 'to-receiver.bin');
end;

destructor TReceiverForm.Destroy;
begin
  FTimer.Enabled := False;
  StopReceiver;
  inherited Destroy;
end;

procedure TReceiverForm.BuildUI;
var
  P: TKIPermission;
  X: Integer;
begin
  FTop := TPanel.Create(Self);
  FTop.Parent := Self;
  FTop.Align := alTop;
  FTop.Height := 40;
  FTop.BevelOuter := bvNone;
  FBackendBox := TComboBox.Create(Self);
  FBackendBox.Parent := FTop;
  FBackendBox.Left := 8; FBackendBox.Top := 8; FBackendBox.Width := 260;
  FBackendBox.Style := csDropDownList;
  FBackendBox.Items.Add('recording (dry run, nothing injected)');
  FBackendBox.Items.Add('native - REAL input on this desktop');
  FBackendBox.ItemIndex := 0;
  FConfirm := TCheckBox.Create(Self);
  FConfirm.Parent := FTop;
  FConfirm.Left := 280; FConfirm.Top := 10;
  FConfirm.Caption := 'I allow real input injection';
  FStartBtn := TButton.Create(Self);
  FStartBtn.Parent := FTop;
  FStartBtn.Left := 500; FStartBtn.Top := 6; FStartBtn.Width := 90;
  FStartBtn.Caption := 'Start';
  FStartBtn.OnClick := @StartClick;
  FPauseBtn := TButton.Create(Self);
  FPauseBtn.Parent := FTop;
  FPauseBtn.Left := 600; FPauseBtn.Top := 6; FPauseBtn.Width := 140;
  FPauseBtn.Caption := 'Pause (take over)';
  FPauseBtn.OnClick := @PauseClick;
  FPauseBtn.Enabled := False;

  FPolicyPanel := TPanel.Create(Self);
  FPolicyPanel.Parent := Self;
  FPolicyPanel.Align := alTop;
  FPolicyPanel.Height := 34;
  FPolicyPanel.BevelOuter := bvNone;
  X := 8;
  for P := Low(TKIPermission) to High(TKIPermission) do
  begin
    FPerm[P] := TCheckBox.Create(Self);
    FPerm[P].Parent := FPolicyPanel;
    FPerm[P].Left := X;
    FPerm[P].Top := 8;
    FPerm[P].Caption := PermNames[P];
    FPerm[P].Checked := True;
    FPerm[P].OnChange := @PolicyChanged;
    Inc(X, 110);
  end;
  FBlockCheck := TCheckBox.Create(Self);
  FBlockCheck.Parent := FPolicyPanel;
  FBlockCheck.Left := X; FBlockCheck.Top := 8;
  FBlockCheck.Caption := 'block Ctrl+Alt+Fn/Bksp';
  FBlockCheck.Checked := True;
  FBlockCheck.OnChange := @PolicyChanged;
  FAutoSession := TCheckBox.Create(Self);
  FAutoSession.Parent := FPolicyPanel;
  FAutoSession.Left := X + 190; FAutoSession.Top := 8;
  FAutoSession.Caption := 'accept new sessions';
  FAutoSession.Checked := True;
  FAutoSession.OnChange := @PolicyChanged;

  FStatus := TLabel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.Caption := ' stopped';
  FActions := TMemo.Create(Self);
  FActions.Parent := Self;
  FActions.Align := alRight;
  FActions.Width := 380;
  FActions.ScrollBars := ssVertical;
  FActions.ReadOnly := True;
  FLog := TMemo.Create(Self);
  FLog.Parent := Self;
  FLog.Align := alClient;
  FLog.ScrollBars := ssVertical;
  FLog.ReadOnly := True;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 5;
  FTimer.Enabled := False;
  FTimer.OnTimer := @TimerTick;
end;

procedure TReceiverForm.StopReceiver;
begin
  FTimer.Enabled := False;
  FreeAndNil(FRecv);     // releases everything still held
  FRecBackend := nil;
  FreeAndNil(FIn);
  FreeAndNil(FOut);
end;

procedure TReceiverForm.StartClick(Sender: TObject);
begin
  if FRecv <> nil then
  begin
    StopReceiver;
    FStartBtn.Caption := 'Start';
    FPauseBtn.Enabled := False;
    FBackendBox.Enabled := True;
    FStatus.Caption := ' stopped';
    Log('Stopped');
    Exit;
  end;
  if (FBackendBox.ItemIndex = 1) and not FConfirm.Checked then
  begin
    ShowMessage('Tick "I allow real input injection" to use the native backend.');
    Exit;
  end;
  try
    if FBackendBox.ItemIndex = 0 then
    begin
      FRecBackend := TKIRecordingInjectBackend.Create;
      FRecv := TKorgInputReceiver.Create(FRecBackend, True);
    end
    else
      FRecv := TKorgInputReceiver.Create(nil);
    FRecv.OnPacket := @OnPacket;
    FRecv.OnEventApplied := @OnApplied;
    FRecv.OnEventRejected := @OnRejected;
    FRecv.OnMessageRejected := @OnMsgRejected;
    FRecv.OnSessionChanged := @OnSession;
    FRecv.Initialize;
    PolicyChanged(nil);
    FOut := TKIFileChannel.Create(KIDefaultChannelDir + 'to-sender.bin', True);
    FIn := TKIFileChannel.Create(KIDefaultChannelDir + 'to-receiver.bin', False);
    FOut.Write(FRecv.BuildMonitorConfigMessage);
    Log('Started, backend ' + FRecv.Backend.BackendName + LineEnding + FRecv.Coordinates.ToString);
    FLastActions := 0;
    FStartBtn.Caption := 'Stop';
    FPauseBtn.Enabled := True;
    FBackendBox.Enabled := False;
    FTimer.Enabled := True;
  except
    on E: Exception do
    begin
      Log('Cannot start: ' + E.Message);
      StopReceiver;
    end;
  end;
end;

procedure TReceiverForm.PauseClick(Sender: TObject);
begin
  if FRecv = nil then
    Exit;
  if FRecv.Paused then
  begin
    FRecv.Resume;
    FPauseBtn.Caption := 'Pause (take over)';
    Log('Remote control resumed');
  end
  else
  begin
    FRecv.Pause;
    FPauseBtn.Caption := 'Resume remote';
    Log('Remote control paused: keys and buttons released');
  end;
end;

procedure TReceiverForm.PolicyChanged(Sender: TObject);
var
  P: TKIPermission;
  S: TKIPermissions;
begin
  if FRecv = nil then
    Exit;
  S := [];
  for P := Low(TKIPermission) to High(TKIPermission) do
    if FPerm[P].Checked then
      Include(S, P);
  FRecv.Policy.Permissions := S;
  FRecv.Policy.ClearBlockedShortcuts;
  if FBlockCheck.Checked then
    FRecv.Policy.AddDefaultBlockedShortcuts;
  FRecv.AutoOpenSession := FAutoSession.Checked;
end;

procedure TReceiverForm.TimerTick(Sender: TObject);
var
  P: TKIPacketArray;
  I: Integer;
  A: TKIInjectedActionArray;
  S: TKIStatsSnapshot;
begin
  if FRecv = nil then
    Exit;
  P := FIn.Poll;
  for I := 0 to High(P) do
    FRecv.ProcessMessage(P[I]);
  FRecv.Tick;
  Inc(FTicks);
  if FTicks mod 400 = 0 then
    if FRecv.RefreshMonitors then
      Log('Monitor layout changed:' + LineEnding + FRecv.Coordinates.ToString);
  if FRecBackend <> nil then
  begin
    A := FRecBackend.Actions;
    if Length(A) > 300 then
    begin
      FRecBackend.ClearActions;
      FLastActions := 0;
    end;
    for I := FLastActions to High(A) do
      FActions.Lines.Add(A[I].ToString);
    if Length(A) > FLastActions then
      FActions.SelStart := Length(FActions.Text);
    FLastActions := Length(A);
  end;
  if FTicks mod 50 = 0 then
  begin
    S := FRecv.Statistics.Snapshot;
    FStatus.Caption := ' ' + Format('session %s %s | ', [IntToHex(FRecv.CurrentSession, 16),
      BoolToStr(FRecv.SessionOpen, 'open', 'closed')]) + S.ToString;
  end;
end;

procedure TReceiverForm.OnPacket(Sender: TObject; const Data: TBytes);
begin
  if FOut <> nil then
    FOut.Write(Data);
end;

procedure TReceiverForm.OnApplied(Sender: TObject; const E: TKIInputEvent);
begin
  Log('applied ' + KIEventToString(E));
end;

procedure TReceiverForm.OnRejected(Sender: TObject; const E: TKIInputEvent;
  Reason: TKIRejectReason; const Detail: string);
begin
  Log(Format('REJECTED (%s %s) %s', [KIRejectReasonToStr(Reason), Detail, KIEventToString(E)]));
end;

procedure TReceiverForm.OnMsgRejected(Sender: TObject; Reason: TKIRejectReason;
  const Detail: string);
begin
  Log(Format('message rejected: %s %s', [KIRejectReasonToStr(Reason), Detail]));
end;

procedure TReceiverForm.OnSession(Sender: TObject);
begin
  Log(Format('session %s %s', [IntToHex(FRecv.CurrentSession, 16),
    BoolToStr(FRecv.SessionOpen, 'opened', 'closed')]));
end;

procedure TReceiverForm.Log(const S: string);
begin
  if FLog.Lines.Count > 1000 then
    FLog.Lines.Clear;
  FLog.Lines.Add(S);
  FLog.SelStart := Length(FLog.Text);
end;

end.
