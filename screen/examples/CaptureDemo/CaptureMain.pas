{ CaptureDemo - main form (built in code, no .lfm).

  Captures the local desktop with TKorgScreenManager (best native
  backend, synthetic desktop as fallback), shows the monitors, lets the
  user pick a monitor, tile size, frame rate, codec and region strategy,
  and displays the image as reconstructed by a loopback
  TKorgScreenReceiver with the modified regions highlighted. }
unit CaptureMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Spin,
  KorgScreenTypes, KorgScreenBuffer, KorgScreenCapture, KorgScreenManager,
  KorgScreenReceiver, KorgScreenReconstructor, KorgScreenStatistics, KorgScreenCodec,
  KorgScreenTiles, KorgScreenPlatform, KorgScreenLCL, KSDemoCommon;

type
  TOverlayRect = record
    MonitorID: TKSMonitorID;
    R: TKSRect;
    Stamp: QWord;
  end;

  TCaptureForm = class(TForm)
  private
    FMgr: TKorgScreenManager;
    FRecv: TKorgScreenReceiver;
    FSynthetic: TKSSyntheticDesktop;
    FImg: TKSImage;
    FBmp: TBitmap;
    FOverlay: array of TOverlayRect;
    FLastStats: QWord;
    FBytes: QWord;
    { controls }
    LeftPanel: TPanel;
    MonitorList: TListBox;
    TileCombo, CodecCombo, StrategyCombo: TComboBox;
    FpsEdit: TSpinEdit;
    ShowTilesBox, ShowGridBox: TCheckBox;
    StartButton: TButton;
    StatsMemo: TMemo;
    View: TPaintBox;
    Timer: TTimer;
    function AddLabel(const ACaption: string): TLabel;
    procedure BuildUI;
    procedure FillMonitors;
    function SelectedMonitor: TKSMonitorID;
    procedure ApplySettings;
    procedure StartClick(Sender: TObject);
    procedure SettingChange(Sender: TObject);
    procedure MonitorChange(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure ViewPaint(Sender: TObject);
    procedure FrameCompleted(Sender: TObject; AFrameID: TKSFrameID; AKind: TKSFrameKind);
    procedure SyncLost(Sender: TObject);
    procedure UpdateStats;
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  CaptureForm: TCaptureForm;

implementation

const
  TileSizes: array[0..4] of Integer = (16, 32, 64, 128, 48);

constructor TCaptureForm.Create(AOwner: TComponent);
var
  Backend: TKSCaptureBackend;
begin
  inherited CreateNew(AOwner);
  Caption := 'KorgScreen CaptureDemo';
  Width := 1200;
  Height := 760;
  Position := poScreenCenter;
  OnClose := @FormClose;
  FImg := TKSImage.Create;
  FBmp := TBitmap.Create;
  FMgr := TKorgScreenManager.Create;
  FMgr.EventMode := kemMainThread;
  FRecv := TKorgScreenReceiver.Create;
  FRecv.Initialize;
  FRecv.OnFrameCompleted := @FrameCompleted;
  FRecv.OnSyncLost := @SyncLost;
  Backend := KSCreateBestBackend;
  if Backend = nil then
  begin
    FSynthetic := TKSSyntheticDesktop.Create(KSDemoMultiLayout);
    Backend := FSynthetic.Backend;
  end;
  if not FMgr.Initialize(Backend, True) then
    raise Exception.Create('Cannot initialize capture: ' + FMgr.LastError);
  BuildUI;
  FillMonitors;
  if Application.HasOption('autostart') then
    StartClick(nil);
end;

destructor TCaptureForm.Destroy;
begin
  Timer.Enabled := False;
  FMgr.Free;
  FRecv.Free;
  FSynthetic.Free;   // backend is owned by the manager
  FBmp.Free;
  FImg.Free;
  inherited Destroy;
end;

procedure TCaptureForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  Timer.Enabled := False;
  FMgr.StopCapture;
end;

function TCaptureForm.AddLabel(const ACaption: string): TLabel;
begin
  Result := TLabel.Create(Self);
  Result.Parent := LeftPanel;
  Result.Caption := ACaption;
  Result.Align := alTop;
  Result.BorderSpacing.Top := 6;
end;

procedure TCaptureForm.BuildUI;
var
  I: Integer;
  C: TKSCodecClassArray;
begin
  LeftPanel := TPanel.Create(Self);
  LeftPanel.Parent := Self;
  LeftPanel.Align := alLeft;
  LeftPanel.Width := 300;
  LeftPanel.BevelOuter := bvNone;
  LeftPanel.BorderSpacing.Around := 6;

  StatsMemo := TMemo.Create(Self);
  StatsMemo.Parent := LeftPanel;
  StatsMemo.Align := alBottom;
  StatsMemo.Height := 300;
  StatsMemo.ReadOnly := True;
  StatsMemo.ScrollBars := ssAutoVertical;
  StatsMemo.Font.Name := 'Monospace';
  StatsMemo.Font.Size := 8;

  AddLabel('Backend: ' + FMgr.BackendName + BoolToStr(FSynthetic <> nil,
    ' (synthetic: no native backend)', ''));
  AddLabel('Monitors:');
  MonitorList := TListBox.Create(Self);
  MonitorList.Parent := LeftPanel;
  MonitorList.Align := alTop;
  MonitorList.Height := 110;
  MonitorList.OnClick := @MonitorChange;

  AddLabel('Tile size:');
  TileCombo := TComboBox.Create(Self);
  TileCombo.Parent := LeftPanel;
  TileCombo.Align := alTop;
  TileCombo.Style := csDropDownList;
  for I := 0 to High(TileSizes) do
    TileCombo.Items.Add(Format('%dx%d%s', [TileSizes[I], TileSizes[I],
      BoolToStr(I = 4, ' (custom)', '')]));
  TileCombo.ItemIndex := 2;
  TileCombo.OnChange := @SettingChange;

  AddLabel('Frames per second:');
  FpsEdit := TSpinEdit.Create(Self);
  FpsEdit.Parent := LeftPanel;
  FpsEdit.Align := alTop;
  FpsEdit.MinValue := 1;
  FpsEdit.MaxValue := 60;
  FpsEdit.Value := 30;
  FpsEdit.OnChange := @SettingChange;

  AddLabel('Codec:');
  CodecCombo := TComboBox.Create(Self);
  CodecCombo.Parent := LeftPanel;
  CodecCombo.Align := alTop;
  CodecCombo.Style := csDropDownList;
  C := KSRegisteredCodecs;
  for I := 0 to High(C) do
    if C[I].IsAvailable then
    begin
      CodecCombo.Items.AddObject(C[I].CodecName, TObject(PtrInt(C[I].CodecID)));
      if C[I].CodecID = FMgr.GetOptions.Policy.DefaultCodec then
        CodecCombo.ItemIndex := CodecCombo.Items.Count - 1;
    end;
  CodecCombo.OnChange := @SettingChange;

  AddLabel('Region strategy:');
  StrategyCombo := TComboBox.Create(Self);
  StrategyCombo.Parent := LeftPanel;
  StrategyCombo.Align := alTop;
  StrategyCombo.Style := csDropDownList;
  StrategyCombo.Items.Add('A - single tiles');
  StrategyCombo.Items.Add('B - tile runs');
  StrategyCombo.Items.Add('C - merged rectangles');
  StrategyCombo.ItemIndex := 2;
  StrategyCombo.OnChange := @SettingChange;

  ShowTilesBox := TCheckBox.Create(Self);
  ShowTilesBox.Parent := LeftPanel;
  ShowTilesBox.Align := alTop;
  ShowTilesBox.Caption := 'Highlight modified regions';
  ShowTilesBox.Checked := True;

  ShowGridBox := TCheckBox.Create(Self);
  ShowGridBox.Parent := LeftPanel;
  ShowGridBox.Align := alTop;
  ShowGridBox.Caption := 'Show tile grid';

  StartButton := TButton.Create(Self);
  StartButton.Parent := LeftPanel;
  StartButton.Align := alTop;
  StartButton.BorderSpacing.Top := 8;
  StartButton.Caption := 'Start capture';
  StartButton.OnClick := @StartClick;

  View := TPaintBox.Create(Self);
  View.Parent := Self;
  View.Align := alClient;
  View.OnPaint := @ViewPaint;

  Timer := TTimer.Create(Self);
  Timer.Interval := 15;
  Timer.OnTimer := @TimerTick;
  Timer.Enabled := True;
end;

procedure TCaptureForm.FillMonitors;
var
  M: TKSMonitorInfoArray;
  I: Integer;
begin
  M := FMgr.GetMonitors;
  MonitorList.Items.Clear;
  MonitorList.Items.AddObject('All monitors (virtual desktop)', nil);
  for I := 0 to High(M) do
    MonitorList.Items.AddObject(Format('%s %dx%d @%d,%d%s', [M[I].Name, M[I].Width, M[I].Height,
      M[I].PositionX, M[I].PositionY, BoolToStr(M[I].Primary, ' *', '')]),
      TObject(PtrUInt(M[I].MonitorID)));
  MonitorList.ItemIndex := 0;
end;

function TCaptureForm.SelectedMonitor: TKSMonitorID;
begin
  if MonitorList.ItemIndex <= 0 then
    Result := 0
  else
    Result := TKSMonitorID(PtrUInt(MonitorList.Items.Objects[MonitorList.ItemIndex]));
end;

procedure TCaptureForm.ApplySettings;
begin
  FMgr.SetTileSize(TileSizes[TileCombo.ItemIndex]);
  FMgr.SetFrameRate(FpsEdit.Value);
  if CodecCombo.ItemIndex >= 0 then
    FMgr.SetCompression(TKSCodecID(PtrInt(CodecCombo.Items.Objects[CodecCombo.ItemIndex])));
  FMgr.SetRegionStrategy(TKSRegionStrategy(StrategyCombo.ItemIndex));
end;

procedure TCaptureForm.SettingChange(Sender: TObject);
begin
  ApplySettings;
  View.Invalidate;
end;

procedure TCaptureForm.MonitorChange(Sender: TObject);
begin
  FMgr.SetMonitor(SelectedMonitor);
  FOverlay := nil;
end;

procedure TCaptureForm.StartClick(Sender: TObject);
begin
  if FMgr.State = kmsRunning then
  begin
    FMgr.StopCapture;
    StartButton.Caption := 'Start capture';
  end
  else
  begin
    ApplySettings;
    FMgr.SetMonitor(SelectedMonitor);
    FMgr.StartCapture;
    StartButton.Caption := 'Stop capture';
  end;
end;

procedure TCaptureForm.FrameCompleted(Sender: TObject; AFrameID: TKSFrameID; AKind: TKSFrameKind);
var
  M: TKSMonitorInfoArray;
  I, J, N: Integer;
  Rects: TKSRectArray;
  Now: QWord;
begin
  if not ShowTilesBox.Checked then
    Exit;
  Now := KSNowMicro;
  M := FRecv.GetMonitors;
  for I := 0 to High(M) do
  begin
    Rects := FRecv.LastFrameRects(M[I].MonitorID);
    for J := 0 to High(Rects) do
    begin
      N := Length(FOverlay);
      if N > 4000 then
        Break;
      SetLength(FOverlay, N + 1);
      FOverlay[N].MonitorID := M[I].MonitorID;
      FOverlay[N].R := Rects[J];
      FOverlay[N].Stamp := Now;
    end;
  end;
end;

procedure TCaptureForm.SyncLost(Sender: TObject);
begin
  { In a real deployment this request travels back over the transport. }
  FMgr.ForceFullFrame;
end;

procedure TCaptureForm.TimerTick(Sender: TObject);
var
  P: TKSPacket;
  Got: Boolean;
  I, N: Integer;
  Now: QWord;
begin
  if FSynthetic <> nil then
    FSynthetic.Step;
  Got := False;
  while FMgr.GetNextUpdate(P) do
  begin
    Inc(FBytes, P.Size);
    FRecv.ApplyUpdate(P.Memory, P.Size);
    FMgr.ReleasePacket(P);
    Got := True;
  end;
  { expire overlay rectangles after 400 ms }
  Now := KSNowMicro;
  N := 0;
  for I := 0 to High(FOverlay) do
    if Now - FOverlay[I].Stamp < 400000 then
    begin
      FOverlay[N] := FOverlay[I];
      Inc(N);
    end;
  if N <> Length(FOverlay) then
  begin
    SetLength(FOverlay, N);
    Got := True;
  end;
  if Got then
    View.Invalidate;
  if Now - FLastStats > 500000 then
  begin
    FLastStats := Now;
    UpdateStats;
  end;
end;

procedure TCaptureForm.ViewPaint(Sender: TObject);
var
  OX, OY, I, X, Y: Integer;
  Scale: Double;
  Dest: TRect;
  Mon: TKSMonitorID;
  Info: TKSMonitorInfo;
  M: TKSMonitorInfoArray;
  BaseX, BaseY: Integer;
  T: Integer;

  function MapX(V: Integer): Integer; inline;
  begin
    Result := Dest.Left + Round(V * Scale);
  end;

  function MapY(V: Integer): Integer; inline;
  begin
    Result := Dest.Top + Round(V * Scale);
  end;

begin
  View.Canvas.Brush.Color := clBlack;
  View.Canvas.FillRect(0, 0, View.Width, View.Height);
  Mon := SelectedMonitor;
  OX := 0; OY := 0;
  if Mon = 0 then
  begin
    if not FRecv.GetVirtualDesktopImage(FImg, OX, OY) then
      Exit;
  end
  else if not FRecv.GetMonitorImage(Mon, FImg) then
    Exit;
  if FImg.IsEmpty then
    Exit;
  Scale := View.Width / FImg.Width;
  if FImg.Height * Scale > View.Height then
    Scale := View.Height / FImg.Height;
  Dest := Rect(0, 0, Round(FImg.Width * Scale), Round(FImg.Height * Scale));
  KSDrawImage(View.Canvas, Dest, FImg, FBmp);

  M := FRecv.GetMonitors;
  T := TileSizes[TileCombo.ItemIndex];
  if ShowGridBox.Checked then
  begin
    View.Canvas.Pen.Color := TColor($606060);
    for I := 0 to High(M) do
    begin
      if (Mon <> 0) and (M[I].MonitorID <> Mon) then
        Continue;
      if Mon = 0 then
      begin
        BaseX := M[I].PositionX - OX;
        BaseY := M[I].PositionY - OY;
      end
      else
      begin
        BaseX := 0;
        BaseY := 0;
      end;
      X := 0;
      while X < M[I].Width do
      begin
        View.Canvas.Line(MapX(BaseX + X), MapY(BaseY), MapX(BaseX + X), MapY(BaseY + M[I].Height));
        Inc(X, T);
      end;
      Y := 0;
      while Y < M[I].Height do
      begin
        View.Canvas.Line(MapX(BaseX), MapY(BaseY + Y), MapX(BaseX + M[I].Width), MapY(BaseY + Y));
        Inc(Y, T);
      end;
    end;
  end;

  if ShowTilesBox.Checked then
  begin
    View.Canvas.Brush.Style := bsClear;
    View.Canvas.Pen.Color := clRed;
    View.Canvas.Pen.Width := 2;
    for I := 0 to High(FOverlay) do
    begin
      if (Mon <> 0) and (FOverlay[I].MonitorID <> Mon) then
        Continue;
      BaseX := 0; BaseY := 0;
      if Mon = 0 then
        for X := 0 to High(M) do
          if M[X].MonitorID = FOverlay[I].MonitorID then
          begin
            Info := M[X];
            BaseX := Info.PositionX - OX;
            BaseY := Info.PositionY - OY;
          end;
      with FOverlay[I].R do
        View.Canvas.Rectangle(MapX(BaseX + X), MapY(BaseY + Y), MapX(BaseX + X + Width),
          MapY(BaseY + Y + Height));
    end;
    View.Canvas.Pen.Width := 1;
    View.Canvas.Brush.Style := bsSolid;
  end;
end;

procedure TCaptureForm.UpdateStats;
var
  S: TKSSourceStatistics;
  R: TKSReceiverStatistics;
begin
  S := FMgr.GetStatistics;
  R := FRecv.GetStatistics;
  StatsMemo.Lines.BeginUpdate;
  try
    StatsMemo.Lines.Clear;
    StatsMemo.Lines.Add(Format('State        : %s', [BoolToStr(FMgr.State = kmsRunning, 'running', 'stopped')]));
    StatsMemo.Lines.Add(Format('Capture FPS  : %.1f', [S.CaptureFPS]));
    StatsMemo.Lines.Add(Format('Processed FPS: %.1f  emitted %.1f', [S.ProcessedFPS, S.EmittedFPS]));
    StatsMemo.Lines.Add(Format('Tiles        : %d total', [S.TotalTiles]));
    StatsMemo.Lines.Add(Format('  modified   : %d (%.1f%%)', [S.ModifiedTiles, S.ModifiedPercent]));
    StatsMemo.Lines.Add(Format('  unchanged  : %d', [S.UnchangedTiles]));
    StatsMemo.Lines.Add(Format('Rects/frame  : %d', [S.RectsLastFrame]));
    StatsMemo.Lines.Add(Format('Full frame   : %d KB raw', [S.FullFrameRawBytes div 1024]));
    StatsMemo.Lines.Add(Format('Key frame    : %d KB encoded', [S.LastKeyFrameEncodedBytes div 1024]));
    StatsMemo.Lines.Add(Format('Last update  : %d B (raw %d B)', [S.LastFrameEncodedBytes, S.LastFrameRawBytes]));
    StatsMemo.Lines.Add(Format('Compression  : %.1f : 1', [S.CompressionRatio]));
    StatsMemo.Lines.Add(Format('Capture time : %.2f ms', [S.CaptureTimeMs.Value]));
    StatsMemo.Lines.Add(Format('Diff time    : %.2f ms', [S.DiffTimeMs.Value]));
    StatsMemo.Lines.Add(Format('Encode time  : %.2f ms', [S.EncodeTimeMs.Value]));
    StatsMemo.Lines.Add(Format('Decode time  : %.2f ms', [R.DecodeTimeMs.Value]));
    StatsMemo.Lines.Add(Format('Dropped/coal.: %d', [S.FramesDropped]));
    StatsMemo.Lines.Add(Format('Sent total   : %.2f MB', [FBytes / 1048576]));
    StatsMemo.Lines.Add(Format('Receiver     : %s, %d frames', [KSSyncStateToStr(FRecv.State),
      R.FramesCompleted]));
  finally
    StatsMemo.Lines.EndUpdate;
  end;
end;

end.
