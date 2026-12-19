{ InputSenderDemo - controlling side.

  The grey area is the "remote desktop viewer": it draws the monitor
  layout of the controlled computer with its real geometry (negative
  positions, portrait monitors, different resolutions) scaled to fit.
  Mouse and keyboard input on the viewer is converted by
  TKorgInputLCLAdapter + TKorgInputSender into protocol messages.

  Transport (simulated, no network):
  * Loopback: an in-process TKorgInputReceiver on the 'recording'
    backend; the right panel shows what would be injected remotely.
  * File channel: packets are appended to <temp>/korginput-demo/
    to-receiver.bin; InputReceiverDemo reads them and answers with its
    MonitorConfig in to-sender.bin (two processes, same machine). }
unit SenderMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Dialogs, LCLType,
  KorgInputTypes, KorgInputKeyboard, KorgInputEvents, KorgInputProtocol, KorgInputSerializer,
  KorgInputCoordinates, KorgInputManager, KorgInputPlatform, KorgInputSender,
  KorgInputReceiver, KorgInputStatistics, KorgInputLCL, KIDemoCommon;

type
  TSenderForm = class(TForm)
  private
    FTop: TPanel;
    FLayoutBox, FModeBox, FTransportBox: TComboBox;
    FCaptureCheck: TCheckBox;
    FReleaseBtn, FEndBtn: TButton;
    FViewer: TPaintBox;
    FRight: TPanel;
    FLog, FRemoteLog: TMemo;
    FStatus: TLabel;
    FTimer: TTimer;
    FSender: TKorgInputSender;
    FAdapter: TKorgInputLCLAdapter;
    FLoopRecv: TKorgInputReceiver;
    FLoopBackend: TKIRecordingInjectBackend;
    FToReceiver, FToSender: TKIFileChannel;
    FViewerActive: Boolean;
    FLastActions: Integer;
    FCursorX, FCursorY: Integer;
    FTicks: Integer;
    procedure BuildUI;
    procedure SetupTransport;
    procedure ApplyLayout;
    procedure LayoutChanged(Sender: TObject);
    procedure ModeChanged(Sender: TObject);
    procedure TransportChanged(Sender: TObject);
    procedure CaptureCheckChanged(Sender: TObject);
    procedure ReleaseClick(Sender: TObject);
    procedure EndClick(Sender: TObject);
    procedure OnPacket(Sender: TObject; const Data: TBytes);
    procedure OnLoopBack(Sender: TObject; const Data: TBytes);
    procedure ViewerPaint(Sender: TObject);
    procedure ViewerResize(Sender: TObject);
    procedure ViewerMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure ViewerMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure ViewerMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure ViewerWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer;
      MousePos: TPoint; var Handled: Boolean);
    procedure ViewerWheelH(Sender: TObject; Shift: TShiftState; WheelDelta: Integer;
      MousePos: TPoint; var Handled: Boolean);
    procedure ViewerEnter(Sender: TObject);
    procedure ViewerLeave(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormKeyUp(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormUTF8KeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
    procedure FormDeactivate(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure Log(const S: string);
  public
    constructor Create(TheOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  SenderForm: TSenderForm;

implementation

constructor TSenderForm.Create(TheOwner: TComponent);
begin
  inherited CreateNew(TheOwner);
  Caption := 'KorgInput - Sender demo (controlling computer)';
  Width := 1200;
  Height := 760;
  Position := poScreenCenter;
  KeyPreview := True;
  FSender := TKorgInputSender.Create;
  FSender.OnPacket := @OnPacket;
  BuildUI;
  FAdapter := TKorgInputLCLAdapter.Create(FSender, FViewer);
  SetupTransport;
  ApplyLayout;
  OnKeyDown := @FormKeyDown;
  OnKeyUp := @FormKeyUp;
  OnUTF8KeyPress := @FormUTF8KeyPress;
  OnDeactivate := @FormDeactivate;
  Log('Backends: ' + StringReplace(KIDescribeBackends, LineEnding, ' | ', [rfReplaceAll]));
  Log('Move the mouse over the grey viewer, click, type. Session ' +
    IntToHex(FSender.SessionID, 16));
end;

destructor TSenderForm.Destroy;
begin
  FTimer.Enabled := False;
  FSender.StopCapture;
  FSender.EndSession;
  FSender.OnPacket := nil;
  FAdapter.Free;
  FSender.Free;
  FLoopRecv.Free;
  FToReceiver.Free;
  FToSender.Free;
  inherited Destroy;
end;

procedure TSenderForm.BuildUI;
var
  L: TLabel;
  I: Integer;
begin
  FTop := TPanel.Create(Self);
  FTop.Parent := Self;
  FTop.Align := alTop;
  FTop.Height := 40;
  FTop.BevelOuter := bvNone;

  L := TLabel.Create(Self); L.Parent := FTop; L.Left := 8; L.Top := 12; L.Caption := 'Remote layout:';
  FLayoutBox := TComboBox.Create(Self);
  FLayoutBox.Parent := FTop;
  FLayoutBox.Left := 100; FLayoutBox.Top := 8; FLayoutBox.Width := 260;
  FLayoutBox.Style := csDropDownList;
  for I := 0 to KI_DEMO_LAYOUTS - 1 do
    FLayoutBox.Items.Add(KIDemoLayoutName(I));
  FLayoutBox.Items.Add('from the receiver (MonitorConfig)');
  FLayoutBox.ItemIndex := 1;
  FLayoutBox.OnChange := @LayoutChanged;

  L := TLabel.Create(Self); L.Parent := FTop; L.Left := 372; L.Top := 12; L.Caption := 'Keyboard:';
  FModeBox := TComboBox.Create(Self);
  FModeBox.Parent := FTop;
  FModeBox.Left := 436; FModeBox.Top := 8; FModeBox.Width := 150;
  FModeBox.Style := csDropDownList;
  FModeBox.Items.Add('physical keys');
  FModeBox.Items.Add('text (Unicode)');
  FModeBox.ItemIndex := 1;
  FModeBox.OnChange := @ModeChanged;

  L := TLabel.Create(Self); L.Parent := FTop; L.Left := 598; L.Top := 12; L.Caption := 'Transport:';
  FTransportBox := TComboBox.Create(Self);
  FTransportBox.Parent := FTop;
  FTransportBox.Left := 664; FTransportBox.Top := 8; FTransportBox.Width := 190;
  FTransportBox.Style := csDropDownList;
  FTransportBox.Items.Add('loopback (in-process)');
  FTransportBox.Items.Add('file channel (ReceiverDemo)');
  FTransportBox.ItemIndex := 0;
  FTransportBox.OnChange := @TransportChanged;

  FCaptureCheck := TCheckBox.Create(Self);
  FCaptureCheck.Parent := FTop;
  FCaptureCheck.Left := 864; FCaptureCheck.Top := 10;
  FCaptureCheck.Caption := 'global capture';
  FCaptureCheck.OnChange := @CaptureCheckChanged;

  FReleaseBtn := TButton.Create(Self);
  FReleaseBtn.Parent := FTop;
  FReleaseBtn.Left := 990; FReleaseBtn.Top := 6; FReleaseBtn.Width := 90;
  FReleaseBtn.Caption := 'Release all';
  FReleaseBtn.OnClick := @ReleaseClick;
  FEndBtn := TButton.Create(Self);
  FEndBtn.Parent := FTop;
  FEndBtn.Left := 1086; FEndBtn.Top := 6; FEndBtn.Width := 100;
  FEndBtn.Caption := 'New session';
  FEndBtn.OnClick := @EndClick;

  FStatus := TLabel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.Caption := '';

  FRight := TPanel.Create(Self);
  FRight.Parent := Self;
  FRight.Align := alRight;
  FRight.Width := 440;
  FRight.BevelOuter := bvNone;
  FRemoteLog := TMemo.Create(Self);
  FRemoteLog.Parent := FRight;
  FRemoteLog.Align := alBottom;
  FRemoteLog.Height := 260;
  FRemoteLog.ScrollBars := ssVertical;
  FRemoteLog.ReadOnly := True;
  FRemoteLog.TabStop := False;
  FLog := TMemo.Create(Self);
  FLog.Parent := FRight;
  FLog.Align := alClient;
  FLog.ScrollBars := ssVertical;
  FLog.ReadOnly := True;
  FLog.TabStop := False;

  FViewer := TPaintBox.Create(Self);
  FViewer.Parent := Self;
  FViewer.Align := alClient;
  FViewer.OnPaint := @ViewerPaint;
  FViewer.OnResize := @ViewerResize;
  FViewer.OnMouseMove := @ViewerMouseMove;
  FViewer.OnMouseDown := @ViewerMouseDown;
  FViewer.OnMouseUp := @ViewerMouseUp;
  FViewer.OnMouseWheel := @ViewerWheel;
  FViewer.OnMouseWheelHorz := @ViewerWheelH;
  FViewer.OnMouseEnter := @ViewerEnter;
  FViewer.OnMouseLeave := @ViewerLeave;

  FTimer := TTimer.Create(Self);
  FTimer.Interval := 8;
  FTimer.OnTimer := @TimerTick;
end;

procedure TSenderForm.SetupTransport;
begin
  FreeAndNil(FLoopRecv);
  FreeAndNil(FToReceiver);
  FreeAndNil(FToSender);
  if FTransportBox.ItemIndex = 0 then
  begin
    FLoopBackend := TKIRecordingInjectBackend.Create;
    FLoopRecv := TKorgInputReceiver.Create(FLoopBackend, True);
    FLoopRecv.OnPacket := @OnLoopBack;
    FLoopRecv.AutoOpenSession := True;
    FLastActions := 0;
    Log('Transport: loopback receiver on the recording backend');
  end
  else
  begin
    FToReceiver := TKIFileChannel.Create(KIDefaultChannelDir + 'to-receiver.bin', True);
    FToSender := TKIFileChannel.Create(KIDefaultChannelDir + 'to-sender.bin', False);
    Log('Transport: file channel ' + FToReceiver.FileName);
    FSender.RequestMonitorConfig;
  end;
end;

procedure TSenderForm.ApplyLayout;
var
  M: TKIMonitorInfoArray;
begin
  if FLayoutBox.ItemIndex < KI_DEMO_LAYOUTS then
  begin
    M := KIDemoLayout(FLayoutBox.ItemIndex);
    if FLoopRecv <> nil then
    begin
      FLoopBackend.SetMonitors(M);
      if not FLoopBackend.Opened then
        FLoopRecv.Initialize
      else
        FLoopRecv.SetMonitors(M);
      FSender.ApplyMonitorConfig(FLoopRecv.BuildMonitorConfigMessage);
    end
    else
      FSender.SetRemoteMonitors(M, FSender.Coordinates.ConfigID + 1);
  end
  else
    FSender.RequestMonitorConfig;
  FAdapter.SetSource(TKIRect.Make(0, 0, 0, 0));
  Log(FSender.Coordinates.ToString);
  FViewer.Invalidate;
end;

procedure TSenderForm.LayoutChanged(Sender: TObject);
begin
  ApplyLayout;
end;

procedure TSenderForm.ModeChanged(Sender: TObject);
begin
  FSender.KeyboardMode := TKIKeyboardMode(FModeBox.ItemIndex);
  Log('Keyboard mode: ' + FModeBox.Text);
end;

procedure TSenderForm.TransportChanged(Sender: TObject);
begin
  SetupTransport;
  ApplyLayout;
end;

procedure TSenderForm.CaptureCheckChanged(Sender: TObject);
begin
  try
    if FCaptureCheck.Checked then
    begin
      FSender.StartCapture;
      Log('Global capture started: every local key / mouse event is forwarded');
    end
    else
    begin
      FSender.StopCapture;
      Log('Global capture stopped');
    end;
  except
    on E: Exception do
    begin
      FCaptureCheck.Checked := False;
      Log('Capture error: ' + E.Message);
    end;
  end;
end;

procedure TSenderForm.ReleaseClick(Sender: TObject);
begin
  FSender.ReleaseAll;
end;

procedure TSenderForm.EndClick(Sender: TObject);
begin
  FSender.EndSession;
  FSender.NewSession;
  Log('New session ' + IntToHex(FSender.SessionID, 16));
end;

procedure TSenderForm.OnPacket(Sender: TObject; const Data: TBytes);
var
  Msg: TKIMessage;
  Err: string;
  I: Integer;
begin
  if KITryDecodeMessage(@Data[0], Length(Data), TKIDecodeLimits.Default, Msg, Err) then
    case Msg.MsgType of
      kmtEvents:
        for I := 0 to High(Msg.Events.Events) do
        begin
          Log('> ' + KIEventToString(Msg.Events.Events[I]));
          if (Msg.Events.Events[I].Kind = kekMouse) and
            (Msg.Events.Events[I].Mouse.EventType = kmeMove) then
          begin
            FCursorX := Msg.Events.Events[I].Mouse.X;
            FCursorY := Msg.Events.Events[I].Mouse.Y;
            FViewer.Invalidate;
          end;
        end;
      kmtStateSync: ;
      kmtControl: Log('> control ' + KIControlCommandToStr(Msg.Control.Command));
    end;
  if FLoopRecv <> nil then
    FLoopRecv.ProcessMessage(Data)
  else if FToReceiver <> nil then
    FToReceiver.Write(Data);
end;

procedure TSenderForm.OnLoopBack(Sender: TObject; const Data: TBytes);
begin
  FSender.ProcessMessage(Data);
end;

procedure TSenderForm.ViewerPaint(Sender: TObject);
var
  C: TCanvas;
  V: TKISurfaceView;
  I: Integer;
  M: TKIMonitorInfo;
  X1, Y1, X2, Y2: Double;
  S: string;
begin
  C := FViewer.Canvas;
  C.Brush.Color := $303030;
  C.FillRect(0, 0, FViewer.Width, FViewer.Height);
  V := FSender.View;
  for I := 0 to FSender.Coordinates.Count - 1 do
  begin
    M := FSender.Coordinates[I];
    FSender.Coordinates.VirtualToSurface(V, M.PositionX, M.PositionY, X1, Y1);
    FSender.Coordinates.VirtualToSurface(V, M.PositionX + M.Width - 1, M.PositionY + M.Height - 1, X2, Y2);
    if M.Primary then
      C.Brush.Color := $805020
    else
      C.Brush.Color := $604830;
    C.Pen.Color := clWhite;
    C.Rectangle(Round(X1), Round(Y1), Round(X2), Round(Y2));
    C.Font.Color := clWhite;
    S := Format('#%u %s', [QWord(M.MonitorID), M.Name]);
    C.TextOut(Round(X1) + 6, Round(Y1) + 6, S);
    C.TextOut(Round(X1) + 6, Round(Y1) + 10 + C.TextHeight('Wg'), Format('%dx%d at %d,%d  %s  x%.2f',
      [M.Width, M.Height, M.PositionX, M.PositionY, KIOrientationToStr(M.Orientation), M.Scale]));
  end;
  { remote cursor as last sent }
  if FSender.Coordinates.VirtualToSurface(V, FCursorX, FCursorY, X1, Y1) then
  begin
    C.Pen.Color := clYellow;
    C.Line(Round(X1) - 8, Round(Y1), Round(X1) + 9, Round(Y1));
    C.Line(Round(X1), Round(Y1) - 8, Round(X1), Round(Y1) + 9);
    C.Brush.Style := bsClear;
    C.Font.Color := clYellow;
    C.TextOut(Round(X1) + 10, Round(Y1) + 4, Format('%d,%d', [FCursorX, FCursorY]));
    C.Brush.Style := bsSolid;
  end;
end;

procedure TSenderForm.ViewerResize(Sender: TObject);
begin
  if FAdapter <> nil then
    FAdapter.UpdateView;
end;

procedure TSenderForm.ViewerMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
begin
  FAdapter.MouseMove(Shift, X, Y);
end;

procedure TSenderForm.ViewerMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  FViewerActive := True;
  FAdapter.MouseDown(Button, Shift, X, Y);
end;

procedure TSenderForm.ViewerMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  FAdapter.MouseUp(Button, Shift, X, Y);
end;

procedure TSenderForm.ViewerWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint; var Handled: Boolean);
begin
  FAdapter.MouseWheel(Shift, WheelDelta);
  Handled := True;
end;

procedure TSenderForm.ViewerWheelH(Sender: TObject; Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint; var Handled: Boolean);
begin
  FAdapter.MouseWheel(Shift, WheelDelta, True);
  Handled := True;
end;

procedure TSenderForm.ViewerEnter(Sender: TObject);
begin
  FViewerActive := True;
end;

procedure TSenderForm.ViewerLeave(Sender: TObject);
begin
  { keyboard stays routed to the viewer until another control is used }
end;

procedure TSenderForm.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if FViewerActive and not (ActiveControl is TCustomComboBox) then
    FAdapter.KeyDown(Key, Shift);
end;

procedure TSenderForm.FormKeyUp(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if FViewerActive and not (ActiveControl is TCustomComboBox) then
    FAdapter.KeyUp(Key, Shift);
end;

procedure TSenderForm.FormUTF8KeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
begin
  if FViewerActive and not (ActiveControl is TCustomComboBox) then
    FAdapter.UTF8KeyPress(UTF8Key);
end;

procedure TSenderForm.FormDeactivate(Sender: TObject);
begin
  FAdapter.FocusLost;
end;

procedure TSenderForm.TimerTick(Sender: TObject);
var
  P: TKIPacketArray;
  I: Integer;
  A: TKIInjectedActionArray;
  St: TKIStatsSnapshot;
begin
  FSender.Tick;
  if FToSender <> nil then
  begin
    P := FToSender.Poll;
    for I := 0 to High(P) do
      if FSender.ProcessMessage(P[I]) and (FLayoutBox.ItemIndex = KI_DEMO_LAYOUTS) then
      begin
        FAdapter.SetSource(TKIRect.Make(0, 0, 0, 0));
        Log('MonitorConfig from the receiver:' + LineEnding + FSender.Coordinates.ToString);
        FViewer.Invalidate;
      end;
  end;
  if FLoopRecv <> nil then
  begin
    FLoopRecv.Tick;
    A := FLoopBackend.Actions;
    if Length(A) > 300 then
    begin
      FLoopBackend.ClearActions;
      FLastActions := 0;
    end;
    for I := FLastActions to High(A) do
      FRemoteLog.Lines.Add('remote: ' + A[I].ToString);
    if Length(A) > FLastActions then
      FRemoteLog.SelStart := Length(FRemoteLog.Text);
    FLastActions := Length(A);
  end;
  Inc(FTicks);
  if FTicks mod 25 = 0 then
  begin
    St := FSender.Statistics.Snapshot;
    FStatus.Caption := Format(' session %s | mode %s | packets %u (%u bytes) | events %u ' +
      '(coalesced %u) | remote config %u',
      [IntToHex(FSender.SessionID, 16), FModeBox.Text, St.MessagesOut, St.BytesOut,
       St.EventsSent, St.EventsCoalesced, FSender.Coordinates.ConfigID]);
  end;
end;

procedure TSenderForm.Log(const S: string);
begin
  if FLog.Lines.Count > 500 then
    FLog.Lines.Clear;
  FLog.Lines.Add(S);
  FLog.SelStart := Length(FLog.Text);
end;

end.
