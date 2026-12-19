{ MultiMonitorDemo - main form (built in code, no .lfm).

  Shows every monitor of the source (native backend, or a synthetic
  three-monitor layout with negative coordinates and a portrait monitor):
   * a geometry diagram of the virtual desktop with sizes, positions,
     orientation and primary flag,
   * the reconstructed virtual surface (TKorgScreenReceiver.GetVirtualDesktopImage)
     with each monitor at its original position,
   * monitors modified by the last frames highlighted (fading border). }
unit MultiMonitorMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls,
  KorgScreenTypes, KorgScreenBuffer, KorgScreenCapture, KorgScreenManager,
  KorgScreenReceiver, KorgScreenReconstructor, KorgScreenStatistics, KorgScreenMonitor,
  KorgScreenPlatform, KorgScreenLCL, KSDemoCommon;

type
  TMultiMonitorForm = class(TForm)
  private
    FMgr: TKorgScreenManager;
    FRecv: TKorgScreenReceiver;
    FSynthetic: TKSSyntheticDesktop;
    FImg: TKSImage;
    FBmp: TBitmap;
    FHighlight: array of record
      ID: TKSMonitorID;
      Stamp: QWord;
      Count: QWord;
    end;
    TopPanel: TPanel;
    SyntheticBox: TCheckBox;
    InfoMemo: TMemo;
    Layout, Surface: TPaintBox;
    Splitter: TSplitter;
    Timer: TTimer;
    procedure BuildUI;
    procedure Restart;
    procedure SyntheticClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure LayoutPaint(Sender: TObject);
    procedure SurfacePaint(Sender: TObject);
    procedure ConfigChanged(Sender: TObject);
    procedure FrameCompleted(Sender: TObject; AFrameID: TKSFrameID; AKind: TKSFrameKind);
    procedure SyncLost(Sender: TObject);
    function HighlightLevel(AID: TKSMonitorID): Integer;
    procedure ShowInfo;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  MultiMonitorForm: TMultiMonitorForm;

implementation

const
  Colors: array[0..5] of TColor = (clRed, clLime, clAqua, clYellow, clFuchsia, $00FF8000);

constructor TMultiMonitorForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := 'KorgScreen MultiMonitorDemo';
  Width := 1200;
  Height := 820;
  Position := poScreenCenter;
  FImg := TKSImage.Create;
  FBmp := TBitmap.Create;
  FRecv := TKorgScreenReceiver.Create;
  FRecv.Initialize;
  FRecv.OnMonitorConfigChanged := @ConfigChanged;
  FRecv.OnFrameCompleted := @FrameCompleted;
  FRecv.OnSyncLost := @SyncLost;
  BuildUI;
  SyntheticBox.Checked := (KSCreateBestBackend = nil) or Application.HasOption('synthetic');
  Restart;
end;

destructor TMultiMonitorForm.Destroy;
begin
  Timer.Enabled := False;
  FMgr.Free;
  FSynthetic.Free;
  FRecv.Free;
  FBmp.Free;
  FImg.Free;
  inherited Destroy;
end;

procedure TMultiMonitorForm.BuildUI;
begin
  TopPanel := TPanel.Create(Self);
  TopPanel.Parent := Self;
  TopPanel.Align := alTop;
  TopPanel.Height := 150;
  TopPanel.BevelOuter := bvNone;

  SyntheticBox := TCheckBox.Create(Self);
  SyntheticBox.Parent := TopPanel;
  SyntheticBox.SetBounds(8, 8, 300, 22);
  SyntheticBox.Caption := 'Synthetic 3-monitor layout';
  SyntheticBox.OnClick := @SyntheticClick;

  InfoMemo := TMemo.Create(Self);
  InfoMemo.Parent := TopPanel;
  InfoMemo.SetBounds(8, 34, 560, 110);
  InfoMemo.ReadOnly := True;
  InfoMemo.Font.Name := 'Monospace';
  InfoMemo.Font.Size := 8;
  InfoMemo.ScrollBars := ssAutoVertical;

  Layout := TPaintBox.Create(Self);
  Layout.Parent := TopPanel;
  Layout.SetBounds(580, 4, 610, 142);
  Layout.Anchors := [akTop, akLeft, akRight];
  Layout.OnPaint := @LayoutPaint;

  Surface := TPaintBox.Create(Self);
  Surface.Parent := Self;
  Surface.Align := alClient;
  Surface.OnPaint := @SurfacePaint;

  Timer := TTimer.Create(Self);
  Timer.Interval := 20;
  Timer.OnTimer := @TimerTick;
end;

procedure TMultiMonitorForm.SyntheticClick(Sender: TObject);
begin
  Restart;
end;

procedure TMultiMonitorForm.Restart;
var
  Backend: TKSCaptureBackend;
begin
  Timer.Enabled := False;
  FreeAndNil(FMgr);
  FreeAndNil(FSynthetic);
  FHighlight := nil;
  FMgr := TKorgScreenManager.Create;
  FMgr.EventMode := kemMainThread;
  if SyntheticBox.Checked then
  begin
    FSynthetic := TKSSyntheticDesktop.Create(KSDemoMultiLayout);
    Backend := FSynthetic.Backend;
  end
  else
    Backend := KSCreateBestBackend;
  if (Backend = nil) or not FMgr.Initialize(Backend, True) then
  begin
    InfoMemo.Lines.Text := 'Capture not available: ' + FMgr.LastError;
    Exit;
  end;
  FMgr.SetFrameRate(20);
  FMgr.StartCapture;
  Timer.Enabled := True;
end;

procedure TMultiMonitorForm.ConfigChanged(Sender: TObject);
begin
  ShowInfo;
  Layout.Invalidate;
end;

procedure TMultiMonitorForm.SyncLost(Sender: TObject);
begin
  if FMgr <> nil then
    FMgr.ForceFullFrame;
end;

procedure TMultiMonitorForm.FrameCompleted(Sender: TObject; AFrameID: TKSFrameID;
  AKind: TKSFrameKind);
var
  M: TKSMonitorInfoArray;
  I, J: Integer;
begin
  M := FRecv.GetMonitors;
  for I := 0 to High(M) do
    if FRecv.MonitorChanged(M[I].MonitorID) then
    begin
      J := 0;
      while (J < Length(FHighlight)) and (FHighlight[J].ID <> M[I].MonitorID) do
        Inc(J);
      if J = Length(FHighlight) then
      begin
        SetLength(FHighlight, J + 1);
        FHighlight[J].ID := M[I].MonitorID;
        FHighlight[J].Count := 0;
      end;
      FHighlight[J].Stamp := KSNowMicro;
      Inc(FHighlight[J].Count);
    end;
end;

function TMultiMonitorForm.HighlightLevel(AID: TKSMonitorID): Integer;
var
  I: Integer;
  Age: QWord;
begin
  Result := 0;
  for I := 0 to High(FHighlight) do
    if FHighlight[I].ID = AID then
    begin
      Age := KSNowMicro - FHighlight[I].Stamp;
      if Age < 600000 then
        Result := 255 - Integer(Age * 255 div 600000);
    end;
end;

procedure TMultiMonitorForm.ShowInfo;
var
  M: TKSMonitorInfoArray;
  I: Integer;
  VB: TKSRect;
  L: TKSMonitorLayout;
begin
  M := FRecv.GetMonitors;
  L := TKSMonitorLayout.Create;
  try
    if Length(M) > 0 then
      L.SetMonitors(M);
    VB := L.VirtualBounds;
  finally
    L.Free;
  end;
  InfoMemo.Lines.BeginUpdate;
  try
    InfoMemo.Lines.Clear;
    InfoMemo.Lines.Add(Format('Backend %s - %d monitor(s), virtual desktop %s',
      [FMgr.BackendName, Length(M), VB.ToString]));
    for I := 0 to High(M) do
      InfoMemo.Lines.Add(Format('%-10s %5dx%-5d at (%6d,%6d) %s%s  scale %.2f  id %u',
        [M[I].Name, M[I].Width, M[I].Height, M[I].PositionX, M[I].PositionY,
         KSOrientationToStr(M[I].Orientation), BoolToStr(M[I].Primary, ' PRIMARY', ''),
         M[I].ScaleFactor, QWord(M[I].MonitorID)]));
  finally
    InfoMemo.Lines.EndUpdate;
  end;
end;

procedure TMultiMonitorForm.TimerTick(Sender: TObject);
var
  P: TKSPacket;
begin
  if FSynthetic <> nil then
    FSynthetic.Step;
  while FMgr.GetNextUpdate(P) do
  begin
    FRecv.ApplyUpdate(P.Memory, P.Size);
    FMgr.ReleasePacket(P);
  end;
  Layout.Invalidate;
  Surface.Invalidate;
end;

procedure TMultiMonitorForm.LayoutPaint(Sender: TObject);
var
  M: TKSMonitorInfoArray;
  L: TKSMonitorLayout;
  VB: TKSRect;
  Scale: Double;
  I, H, X0, Y0: Integer;
  R: TRect;
  C: TColor;
begin
  Layout.Canvas.Brush.Color := TColor($303030);
  Layout.Canvas.FillRect(0, 0, Layout.Width, Layout.Height);
  M := FRecv.GetMonitors;
  if Length(M) = 0 then
    Exit;
  L := TKSMonitorLayout.Create;
  try
    L.SetMonitors(M);
    VB := L.VirtualBounds;
  finally
    L.Free;
  end;
  Scale := (Layout.Width - 20) / VB.Width;
  if VB.Height * Scale > Layout.Height - 20 then
    Scale := (Layout.Height - 20) / VB.Height;
  X0 := 10; Y0 := 10;
  Layout.Canvas.Font.Size := 7;
  for I := 0 to High(M) do
  begin
    R := Rect(X0 + Round((M[I].PositionX - VB.X) * Scale), Y0 + Round((M[I].PositionY - VB.Y) * Scale),
      X0 + Round((M[I].PositionX - VB.X + M[I].Width) * Scale),
      Y0 + Round((M[I].PositionY - VB.Y + M[I].Height) * Scale));
    H := HighlightLevel(M[I].MonitorID);
    Layout.Canvas.Brush.Color := RGBToColor(40 + H div 3, 60 + H div 4, 90);
    C := Colors[I mod Length(Colors)];
    Layout.Canvas.Pen.Color := C;
    Layout.Canvas.Pen.Width := 1 + Ord(M[I].Primary) * 2;
    Layout.Canvas.Rectangle(R);
    Layout.Canvas.Font.Color := clWhite;
    Layout.Canvas.Brush.Style := bsClear;
    Layout.Canvas.TextOut(R.Left + 4, R.Top + 3, M[I].Name + BoolToStr(M[I].Primary, ' *', ''));
    Layout.Canvas.TextOut(R.Left + 4, R.Top + 15, Format('%dx%d', [M[I].Width, M[I].Height]));
    Layout.Canvas.TextOut(R.Left + 4, R.Top + 27, Format('(%d,%d)', [M[I].PositionX, M[I].PositionY]));
    Layout.Canvas.Brush.Style := bsSolid;
  end;
  { origin marker (0,0) }
  Layout.Canvas.Pen.Color := clWhite;
  Layout.Canvas.Pen.Width := 1;
  I := X0 + Round(-VB.X * Scale);
  H := Y0 + Round(-VB.Y * Scale);
  Layout.Canvas.Line(I - 5, H, I + 6, H);
  Layout.Canvas.Line(I, H - 5, I, H + 6);
end;

procedure TMultiMonitorForm.SurfacePaint(Sender: TObject);
var
  OX, OY, I, Lvl: Integer;
  Scale: Double;
  Dest, R: TRect;
  M: TKSMonitorInfoArray;
begin
  Surface.Canvas.Brush.Color := clBlack;
  Surface.Canvas.FillRect(0, 0, Surface.Width, Surface.Height);
  if not FRecv.GetVirtualDesktopImage(FImg, OX, OY) or FImg.IsEmpty then
    Exit;
  Scale := Surface.Width / FImg.Width;
  if FImg.Height * Scale > Surface.Height then
    Scale := Surface.Height / FImg.Height;
  Dest := Rect(0, 0, Round(FImg.Width * Scale), Round(FImg.Height * Scale));
  KSDrawImage(Surface.Canvas, Dest, FImg, FBmp);
  M := FRecv.GetMonitors;
  Surface.Canvas.Brush.Style := bsClear;
  for I := 0 to High(M) do
  begin
    Lvl := HighlightLevel(M[I].MonitorID);
    if Lvl = 0 then
      Continue;
    R := Rect(Round((M[I].PositionX - OX) * Scale), Round((M[I].PositionY - OY) * Scale),
      Round((M[I].PositionX - OX + M[I].Width) * Scale), Round((M[I].PositionY - OY + M[I].Height) * Scale));
    Surface.Canvas.Pen.Color := RGBToColor(Lvl, Lvl div 2, 0);
    Surface.Canvas.Pen.Width := 4;
    Surface.Canvas.Rectangle(R);
  end;
  Surface.Canvas.Pen.Width := 1;
  Surface.Canvas.Brush.Style := bsSolid;
end;

end.
