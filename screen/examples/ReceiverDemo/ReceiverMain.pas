{ ReceiverDemo - main form (built in code, no .lfm).

  Demonstrates TKorgScreenReceiver fed through a simulated transport:
   * Synthetic source: an animated fake desktop is captured synchronously
     (CaptureOnce), the produced buffers go through an in-memory "link"
     that can drop a configurable percentage of messages. After every
     frame the reconstructed monitors are compared pixel by pixel with the
     source: the demo counts verified frames and mismatches.
     When synchronization is lost the receiver's OnSyncLost requests a key
     frame (in a real system that request travels back over the transport).
   * Live desktop: same, with the native capture backend (no exact
     verification because the desktop keeps changing during capture).
   * Stream file: plays a file recorded with "Record" (.ksrs), i.e. the
     buffers exactly as a transport would have delivered them. }
unit ReceiverMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, ComCtrls, Dialogs,
  KorgScreenTypes, KorgScreenBuffer, KorgScreenCapture, KorgScreenManager,
  KorgScreenReceiver, KorgScreenReconstructor, KorgScreenStatistics, KorgScreenProtocol,
  KorgScreenPlatform, KorgScreenLCL, KSDemoCommon;

type
  TSourceKind = (skSynthetic, skLive, skFile);

  TReceiverForm = class(TForm)
  private
    FMgr: TKorgScreenManager;
    FRecv: TKorgScreenReceiver;
    FSynthetic: TKSSyntheticDesktop;
    FImageBackend: TKSImageCaptureBackend;
    FRecorder: TKSStreamFileWriter;
    FPlayer: TKSStreamFileReader;
    FSource: TSourceKind;
    FImg, FRef: TKSImage;
    FBmp: TBitmap;
    FVerified, FMismatches, FDropped, FKeyRequests: Integer;
    FSeed: QWord;
    FTicks: Integer;
    FSelfTest: Boolean;
    { controls }
    TopPanel: TPanel;
    SourceBox: TRadioGroup;
    LossBar: TTrackBar;
    LossLabel, StatusLabel, VerifyLabel: TLabel;
    StartButton, RecordButton, OpenButton: TButton;
    LogMemo: TMemo;
    View: TPaintBox;
    Timer: TTimer;
    procedure BuildUI;
    procedure StopSource;
    procedure StartSource;
    procedure StartClick(Sender: TObject);
    procedure RecordClick(Sender: TObject);
    procedure OpenClick(Sender: TObject);
    procedure LossChange(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure ViewPaint(Sender: TObject);
    procedure Deliver(P: TKSPacket);
    procedure VerifySynthetic;
    procedure OnSyncLost(Sender: TObject);
    procedure OnDecodeError(Sender: TObject; const AMessage: string);
    procedure OnConfig(Sender: TObject);
    function Chance(Percent: Integer): Boolean;
    procedure Log(const S: string);
    procedure UpdateStatus;
    procedure AppException(Sender: TObject; E: Exception);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  ReceiverForm: TReceiverForm;

implementation

constructor TReceiverForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  if Application.HasOption('selftest') then
    Application.OnException := @AppException;
  Caption := 'KorgScreen ReceiverDemo';
  Width := 1200;
  Height := 800;
  Position := poScreenCenter;
  FImg := TKSImage.Create;
  FRef := TKSImage.Create;
  FBmp := TBitmap.Create;
  FSeed := 12345;
  FRecv := TKorgScreenReceiver.Create;
  FRecv.Initialize;
  FRecv.OnSyncLost := @OnSyncLost;
  FRecv.OnDecodeError := @OnDecodeError;
  FRecv.OnMonitorConfigChanged := @OnConfig;
  BuildUI;
  { --selftest: synthetic source, 10% loss, 150 frames, result on stdout }
  FSelfTest := Application.HasOption('selftest');
  if FSelfTest then
    LossBar.Position := 10;
  if Application.HasOption('autostart') or FSelfTest then
    StartClick(nil);
end;

destructor TReceiverForm.Destroy;
begin
  Timer.Enabled := False;
  StopSource;
  FRecv.Free;
  FBmp.Free;
  FRef.Free;
  FImg.Free;
  inherited Destroy;
end;

procedure TReceiverForm.BuildUI;
begin
  TopPanel := TPanel.Create(Self);
  TopPanel.Parent := Self;
  TopPanel.Align := alTop;
  TopPanel.Height := 120;
  TopPanel.BevelOuter := bvNone;

  SourceBox := TRadioGroup.Create(Self);
  SourceBox.Parent := TopPanel;
  SourceBox.SetBounds(6, 4, 230, 110);
  SourceBox.Caption := 'Source';
  SourceBox.Items.Add('Synthetic desktop (verifiable)');
  SourceBox.Items.Add('Live desktop');
  SourceBox.Items.Add('Stream file');
  SourceBox.ItemIndex := 0;

  StartButton := TButton.Create(Self);
  StartButton.Parent := TopPanel;
  StartButton.SetBounds(246, 10, 110, 30);
  StartButton.Caption := 'Start';
  StartButton.OnClick := @StartClick;

  RecordButton := TButton.Create(Self);
  RecordButton.Parent := TopPanel;
  RecordButton.SetBounds(246, 46, 110, 30);
  RecordButton.Caption := 'Record...';
  RecordButton.OnClick := @RecordClick;

  OpenButton := TButton.Create(Self);
  OpenButton.Parent := TopPanel;
  OpenButton.SetBounds(246, 82, 110, 30);
  OpenButton.Caption := 'Open file...';
  OpenButton.OnClick := @OpenClick;

  LossLabel := TLabel.Create(Self);
  LossLabel.Parent := TopPanel;
  LossLabel.SetBounds(372, 10, 220, 20);
  LossLabel.Caption := 'Simulated message loss: 0%';

  LossBar := TTrackBar.Create(Self);
  LossBar.Parent := TopPanel;
  LossBar.SetBounds(368, 30, 220, 30);
  LossBar.Min := 0;
  LossBar.Max := 30;
  LossBar.Position := 0;
  LossBar.OnChange := @LossChange;

  StatusLabel := TLabel.Create(Self);
  StatusLabel.Parent := TopPanel;
  StatusLabel.SetBounds(372, 66, 420, 20);

  VerifyLabel := TLabel.Create(Self);
  VerifyLabel.Parent := TopPanel;
  VerifyLabel.SetBounds(372, 90, 420, 20);
  VerifyLabel.Font.Style := [fsBold];

  LogMemo := TMemo.Create(Self);
  LogMemo.Parent := TopPanel;
  LogMemo.SetBounds(800, 4, 390, 112);
  LogMemo.Anchors := [akTop, akLeft, akRight];
  LogMemo.ReadOnly := True;
  LogMemo.ScrollBars := ssAutoVertical;

  View := TPaintBox.Create(Self);
  View.Parent := Self;
  View.Align := alClient;
  View.OnPaint := @ViewPaint;

  Timer := TTimer.Create(Self);
  Timer.Interval := 40;
  Timer.Enabled := False;
  Timer.OnTimer := @TimerTick;
end;

procedure TReceiverForm.AppException(Sender: TObject; E: Exception);
begin
  WriteLn('selftest: exception ', E.ClassName, ': ', E.Message);
  DumpExceptionBackTrace(Output);
  Flush(Output);
  Halt(2);
end;

procedure TReceiverForm.Log(const S: string);
begin
  { Do not cache LogMemo.Lines: the LCL replaces that object when the
    widget handle is created. }
  LogMemo.Lines.Add(FormatDateTime('hh:nn:ss ', SysUtils.Now) + S);
  while LogMemo.Lines.Count > 200 do
    LogMemo.Lines.Delete(0);
  LogMemo.SelStart := Length(LogMemo.Text);
end;

function TReceiverForm.Chance(Percent: Integer): Boolean;
begin
  FSeed := FSeed xor (FSeed shl 13);
  FSeed := FSeed xor (FSeed shr 7);
  FSeed := FSeed xor (FSeed shl 17);
  Result := Integer(FSeed mod 100) < Percent;
end;

procedure TReceiverForm.LossChange(Sender: TObject);
begin
  LossLabel.Caption := Format('Simulated message loss: %d%%', [LossBar.Position]);
end;

procedure TReceiverForm.OnSyncLost(Sender: TObject);
begin
  Inc(FKeyRequests);
  Log('Synchronization lost -> key frame requested from the source');
  { back channel of the (simulated) transport }
  if FMgr <> nil then
    FMgr.ForceFullFrame;
end;

procedure TReceiverForm.OnDecodeError(Sender: TObject; const AMessage: string);
begin
  Log('Rejected message: ' + AMessage);
end;

procedure TReceiverForm.OnConfig(Sender: TObject);
var
  M: TKSMonitorInfoArray;
  I: Integer;
begin
  M := FRecv.GetMonitors;
  Log(Format('Monitor configuration: %d monitor(s)', [Length(M)]));
  for I := 0 to High(M) do
    Log('  ' + M[I].ToString);
end;

procedure TReceiverForm.StopSource;
begin
  Timer.Enabled := False;
  FreeAndNil(FMgr);          // frees the backend it owns
  FreeAndNil(FSynthetic);
  FImageBackend := nil;
  FreeAndNil(FRecorder);
  FreeAndNil(FPlayer);
  StartButton.Caption := 'Start';
end;

procedure TReceiverForm.StartSource;
var
  Backend: TKSCaptureBackend;
begin
  FSource := TSourceKind(SourceBox.ItemIndex);
  FVerified := 0;
  FMismatches := 0;
  FDropped := 0;
  FKeyRequests := 0;
  FRecv.Reset;
  case FSource of
    skSynthetic, skLive:
      begin
        FMgr := TKorgScreenManager.Create;
        if FSource = skSynthetic then
        begin
          FSynthetic := TKSSyntheticDesktop.Create(KSDemoMultiLayout);
          FImageBackend := FSynthetic.Backend;
          Backend := FImageBackend;
        end
        else
        begin
          Backend := KSCreateBestBackend;
          if Backend = nil then
          begin
            ShowMessage('No native capture backend on this system: ' + KSPlatformDescription);
            FreeAndNil(FMgr);
            Exit;
          end;
        end;
        if not FMgr.Initialize(Backend, True) then
        begin
          ShowMessage('Initialize failed: ' + FMgr.LastError);
          FreeAndNil(FMgr);
          Exit;
        end;
        if FSource = skLive then
        begin
          FMgr.SetFrameRate(25);
          FMgr.StartCapture;
        end;
        Log('Source started: ' + FMgr.BackendName);
      end;
    skFile:
      if FPlayer = nil then
      begin
        ShowMessage('Open a stream file first');
        Exit;
      end;
  end;
  StartButton.Caption := 'Stop';
  Timer.Enabled := True;
end;

procedure TReceiverForm.StartClick(Sender: TObject);
begin
  if Timer.Enabled then
    StopSource
  else
    StartSource;
end;

procedure TReceiverForm.RecordClick(Sender: TObject);
var
  D: TSaveDialog;
begin
  if FRecorder <> nil then
  begin
    Log(Format('Recording stopped: %d messages', [FRecorder.Count]));
    FreeAndNil(FRecorder);
    RecordButton.Caption := 'Record...';
    Exit;
  end;
  if FMgr = nil then
  begin
    ShowMessage('Start a synthetic or live source first');
    Exit;
  end;
  D := TSaveDialog.Create(Self);
  try
    D.Filter := 'KorgScreen stream (*.ksrs)|*.ksrs';
    D.DefaultExt := 'ksrs';
    if not D.Execute then
      Exit;
    FRecorder := TKSStreamFileWriter.Create(D.FileName);
    { a recording must be decodable on its own: start with config + key }
    FMgr.ResendConfiguration;
    RecordButton.Caption := 'Stop recording';
    Log('Recording to ' + D.FileName);
  finally
    D.Free;
  end;
end;

procedure TReceiverForm.OpenClick(Sender: TObject);
var
  D: TOpenDialog;
begin
  D := TOpenDialog.Create(Self);
  try
    D.Filter := 'KorgScreen stream (*.ksrs)|*.ksrs|All files|*';
    if not D.Execute then
      Exit;
    StopSource;
    FPlayer := TKSStreamFileReader.Create(D.FileName);
    SourceBox.ItemIndex := Ord(skFile);
    Log('Playing ' + D.FileName);
    StartSource;
  finally
    D.Free;
  end;
end;

procedure TReceiverForm.Deliver(P: TKSPacket);
begin
  if FRecorder <> nil then
    FRecorder.Write(P.Memory, P.Size);
  { the configuration message is never dropped in this simulation, so
    the demo always has monitors to show }
  if (P.Info.MessageType = kmtFrame) and Chance(LossBar.Position) then
  begin
    Inc(FDropped);
    Exit;
  end;
  FRecv.ApplyUpdate(P.Memory, P.Size);
end;

procedure TReceiverForm.VerifySynthetic;
var
  M: TKSMonitorInfoArray;
  I, DX, DY: Integer;
  Ok: Boolean;
begin
  { Only meaningful when the receiver holds the source's latest frame: if
    the last frame was lost the receiver cannot know it yet (it will
    detect the gap with the next frame and request a key frame). }
  if (FRecv.State <> kssSynchronized) or
    (FRecv.GetStatistics.LastFrameID <> FMgr.LastFrameID) then
    Exit;
  M := FRecv.GetMonitors;
  Ok := Length(M) > 0;
  for I := 0 to High(M) do
  begin
    FRecv.GetMonitorImage(M[I].MonitorID, FImg);
    if FImg.FirstDifference(FImageBackend.MonitorImage(M[I].MonitorID), DX, DY) then
    begin
      Ok := False;
      Log(Format('MISMATCH monitor %s at %d,%d', [M[I].Name, DX, DY]));
    end;
  end;
  if Ok then
    Inc(FVerified)
  else
    Inc(FMismatches);
end;

procedure TReceiverForm.TimerTick(Sender: TObject);
var
  P: TKSPacket;
  Msg: TBytes;
  Res: TKSApplyResult;
begin
  case FSource of
    skSynthetic:
      begin
        FSynthetic.Step;
        FMgr.CaptureOnce;      // synchronous: source state is stable now
        while FMgr.GetNextUpdate(P) do
        begin
          Deliver(P);
          FMgr.ReleasePacket(P);
        end;
        VerifySynthetic;
      end;
    skLive:
      while FMgr.GetNextUpdate(P) do
      begin
        Deliver(P);
        FMgr.ReleasePacket(P);
      end;
    skFile:
      { one frame per tick }
      repeat
        if not FPlayer.Next(Msg) then
        begin
          Log('End of file, rewinding');
          FPlayer.Rewind;
          FRecv.Reset;
          Break;
        end;
        Res := FRecv.ApplyUpdate(Msg);
      until Res in [karFrameCompleted, karNeedKeyFrame, karInvalid];
  end;
  UpdateStatus;
  View.Invalidate;
  Inc(FTicks);
  if FSelfTest and (FTicks = 150) then
  begin
    { make sure the last state is synchronized, then report }
    FMgr.ForceFullFrame;
    LossBar.Position := 0;
  end;
  if FSelfTest and (FTicks = 153) then
  begin
    WriteLn(Format('selftest: verified=%d mismatches=%d dropped=%d keyrequests=%d state=%s',
      [FVerified, FMismatches, FDropped, FKeyRequests, KSSyncStateToStr(FRecv.State)]));
    if FMismatches = 0 then
      ExitCode := 0
    else
      ExitCode := 1;
    Application.Terminate;
  end;
end;

procedure TReceiverForm.UpdateStatus;
var
  S: TKSReceiverStatistics;
begin
  S := FRecv.GetStatistics;
  StatusLabel.Caption := Format('State: %s | frames %d (key %d) | %.1f fps | %.2f MB | dropped %d | key requests %d',
    [KSSyncStateToStr(FRecv.State), S.FramesCompleted, S.KeyFramesCompleted, S.FPS,
     S.BytesReceived / 1048576, FDropped, FKeyRequests]);
  if FSource = skSynthetic then
  begin
    VerifyLabel.Caption := Format('Pixel-exact verification: %d frames identical, %d mismatches',
      [FVerified, FMismatches]);
    if FMismatches = 0 then
      VerifyLabel.Font.Color := clGreen
    else
      VerifyLabel.Font.Color := clRed;
  end
  else
  begin
    VerifyLabel.Caption := 'Verification available with the synthetic source';
    VerifyLabel.Font.Color := clGray;
  end;
end;

procedure TReceiverForm.ViewPaint(Sender: TObject);
var
  OX, OY: Integer;
  Scale: Double;
  Dest: TRect;
begin
  View.Canvas.Brush.Color := TColor($202020);
  View.Canvas.FillRect(0, 0, View.Width, View.Height);
  if not FRecv.GetVirtualDesktopImage(FImg, OX, OY) or FImg.IsEmpty then
    Exit;
  Scale := View.Width / FImg.Width;
  if FImg.Height * Scale > View.Height then
    Scale := View.Height / FImg.Height;
  Dest := Rect(0, 0, Round(FImg.Width * Scale), Round(FImg.Height * Scale));
  KSDrawImage(View.Canvas, Dest, FImg, FBmp);
  if FRecv.State <> kssSynchronized then
  begin
    View.Canvas.Font.Color := clYellow;
    View.Canvas.Brush.Style := bsClear;
    View.Canvas.TextOut(10, 10, 'Waiting for key frame (' + KSSyncStateToStr(FRecv.State) + ')');
    View.Canvas.Brush.Style := bsSolid;
  end;
end;

end.
