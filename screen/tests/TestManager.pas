{ Tests: TKorgScreenManager (threads, queue, backpressure, settings) with
  the image backend, and the native backend of this system when present. }
unit TestManager;

{$mode objfpc}{$H+}{$modeswitch advancedrecords}

interface

uses
  SysUtils, Classes, fpcunit, testregistry, KorgScreenTypes, KorgScreenBuffer,
  KorgScreenCapture, KorgScreenManager, KorgScreenReceiver, KorgScreenReconstructor,
  KorgScreenProcessor, KorgScreenStatistics, KorgScreenPlatform, KorgScreenScale, KSTestUtils;

type
  TTestManager = class(TTestCase)
  private
    FBackend: TKSImageCaptureBackend;
    FMgr: TKorgScreenManager;
    FRecv: TKorgScreenReceiver;
    FUpdates: Integer;
    procedure OnUpdate(Sender: TObject);
    function Drain(TimeoutMs: Cardinal = 0): Integer;
    procedure Setup2Monitors;
    procedure CheckEqual(const Where: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestInitializeEmitsConfig;
    procedure TestCaptureOnce;
    procedure TestThreadedCapture;
    procedure TestPauseResume;
    procedure TestBackpressureCoalesce;
    procedure TestBackpressureDropAndResync;
    procedure TestSettingsWhileRunning;
    procedure TestMonitorSelection;
    procedure TestLayoutChangeDetected;
    procedure TestForceFullFrame;
    procedure TestStatistics;
    procedure TestCaptureRegion;
    procedure TestNativeBackend;
    procedure TestScaledTransmission;
    procedure TestScalerIncremental;
  end;

implementation

procedure TTestManager.SetUp;
begin
  FBackend := TKSImageCaptureBackend.Create;
  FMgr := TKorgScreenManager.Create;
  FMgr.EncoderThreads := 2;
  FMgr.OnUpdateAvailable := @OnUpdate;
  FRecv := TKorgScreenReceiver.Create;
  FRecv.Initialize(1);
  FUpdates := 0;
end;

procedure TTestManager.TearDown;
begin
  FMgr.Free;        // owns FBackend once initialized
  FRecv.Free;
end;

procedure TTestManager.OnUpdate(Sender: TObject);
begin
  InterLockedIncrement(FUpdates);
end;

function TTestManager.Drain(TimeoutMs: Cardinal): Integer;
var
  P: TKSPacket;
begin
  Result := 0;
  while FMgr.GetNextUpdate(P, TimeoutMs) do
  begin
    FRecv.ApplyUpdate(P.Memory, P.Size);
    FMgr.ReleasePacket(P);
    Inc(Result);
    TimeoutMs := 0;
  end;
end;

procedure TTestManager.Setup2Monitors;
var
  M: TKSMonitorInfoArray;
begin
  SetLength(M, 2);
  M[0] := KSMonitor(1, 0, 0, 640, 480, True, 'A');
  M[1] := KSMonitor(2, -320, -100, 320, 240, False, 'B');
  FBackend.SetMonitors(M);
  KSFillPattern(FBackend.MonitorImage(1), 1);
  KSFillPattern(FBackend.MonitorImage(2), 2);
  AssertTrue(FMgr.Initialize(FBackend, True));
end;

procedure TTestManager.CheckEqual(const Where: string);
var
  Img: TKSImage;
  Msg: string;
  M: TKSMonitorInfoArray;
  I: Integer;
  Ok: Boolean;
begin
  Img := TKSImage.Create;
  try
    M := FMgr.GetTransmittedMonitors;
    for I := 0 to High(M) do
    begin
      AssertTrue(Where + ': monitor present', FRecv.GetMonitorImage(M[I].MonitorID, Img));
      Ok := KSImagesEqual(FBackend.MonitorImage(M[I].MonitorID), Img, Msg);
      AssertTrue(Format('%s: monitor %u: %s', [Where, M[I].MonitorID, Msg]), Ok);
    end;
  finally
    Img.Free;
  end;
end;

procedure TTestManager.TestInitializeEmitsConfig;
var
  P: TKSPacket;
begin
  Setup2Monitors;
  AssertEquals(2, Length(FMgr.GetMonitors));
  AssertTrue(FMgr.GetNextUpdate(P));
  AssertTrue(P.Info.MessageType = kmtMonitorConfig);
  AssertTrue(FRecv.ApplyUpdate(P.ToBytes) = karConfigApplied);
  FMgr.ReleasePacket(P);
  AssertEquals(2, Length(FRecv.GetMonitors));
end;

procedure TTestManager.TestCaptureOnce;
var
  R: TKSProcessResult;
  Rng: TKSRng;
  I: Integer;
begin
  Setup2Monitors;
  R := FMgr.CaptureOnce;
  AssertTrue(R.Emitted);
  Drain;
  CheckEqual('key');
  Rng.Seed(1);
  for I := 1 to 10 do
  begin
    KSRandomModify(FBackend.MonitorImage(1 + Rng.Range(2)), Rng, 3, 60);
    FBackend.MarkAllChanged(1);
    FBackend.MarkAllChanged(2);
    FMgr.CaptureOnce;
    Drain;
    CheckEqual('step ' + IntToStr(I));
  end;
  AssertTrue(FRecv.State = kssSynchronized);
end;

procedure TTestManager.TestThreadedCapture;
var
  I: Integer;
  Rng: TKSRng;
  R: TKSRect;
  Img: TKSImage;
begin
  Setup2Monitors;
  FMgr.SetFrameRate(60);
  FMgr.StartCapture;
  Rng.Seed(3);
  for I := 1 to 40 do
  begin
    { modify the "desktop" while the manager captures }
    Img := FBackend.MonitorImage(1);
    R := TKSRect.Make(Rng.Range(600), Rng.Range(440), 40, 40);
    Img.FillRect(R, KSRGB(Rng.Range(256), Rng.Range(256), Rng.Range(256)));
    FBackend.MarkChanged(1, R);
    Drain(5);
    Sleep(5);
  end;
  Sleep(150);   // let the last change be captured
  FMgr.StopCapture;
  Drain;
  CheckEqual('after threaded capture');
  AssertTrue('updates notified', FUpdates > 0);
  AssertTrue(FMgr.GetStatistics.FramesCaptured > 5);
end;

procedure TTestManager.TestPauseResume;
var
  N1, N2: QWord;
begin
  Setup2Monitors;
  FMgr.SetFrameRate(100);
  FMgr.StartCapture;
  Sleep(100);
  FMgr.PauseCapture;
  Sleep(50);
  N1 := FMgr.GetStatistics.FramesCaptured;
  Sleep(150);
  N2 := FMgr.GetStatistics.FramesCaptured;
  AssertEquals('no capture while paused', N1, N2);
  FMgr.ResumeCapture;
  Sleep(150);
  AssertTrue('capturing again', FMgr.GetStatistics.FramesCaptured > N2);
  FMgr.StopCapture;
end;

procedure TTestManager.TestBackpressureCoalesce;
var
  I: Integer;
  Img: TKSImage;
  R: TKSRect;
  S: TKSSourceStatistics;
begin
  Setup2Monitors;
  FMgr.MaxQueuedPackets := 2;
  FMgr.Backpressure := kbpCoalesce;
  FMgr.SetFrameRate(100);
  FMgr.StartCapture;
  { the consumer does not read for a while; changes keep happening }
  for I := 0 to 29 do
  begin
    Img := FBackend.MonitorImage(1);
    R := TKSRect.Make(I * 20, I * 15, 20, 15);
    Img.FillRect(R, KSRGB(I * 8, 255 - I * 8, 77));
    FBackend.MarkChanged(1, R);
    Sleep(10);
  end;
  AssertTrue('queue bounded', FMgr.QueuedPackets <= 2 + 4);
  Sleep(100);
  { consumer catches up: coalesced frames carry every change }
  for I := 1 to 20 do
  begin
    Drain(20);
    Sleep(10);
  end;
  FMgr.StopCapture;
  Drain;
  CheckEqual('coalesced');
  S := FMgr.GetStatistics;
  AssertTrue('frames were coalesced', S.FramesDropped > 0);
  AssertEquals('nothing discarded', 0, S.PacketsDiscarded);
  AssertEquals(0, FRecv.GetStatistics.SyncLossCount);
end;

procedure TTestManager.TestBackpressureDropAndResync;
var
  I: Integer;
  Img: TKSImage;
  R: TKSRect;
begin
  Setup2Monitors;
  FMgr.MaxQueuedPackets := 3;
  FMgr.Backpressure := kbpDropAndResync;
  FMgr.SetFrameRate(100);
  FMgr.StartCapture;
  for I := 0 to 29 do
  begin
    Img := FBackend.MonitorImage(1);
    R := TKSRect.Make(I * 20, I * 15, 20, 15);
    Img.FillRect(R, KSRGB(I * 8, 255 - I * 8, 77));
    FBackend.MarkChanged(1, R);
    Sleep(10);
  end;
  FMgr.StopCapture;
  AssertTrue('packets were discarded', FMgr.GetStatistics.PacketsDiscarded > 0);
  { After a drop the queue restarts with config + sync key frame; the
    capture may have stopped before that key frame was produced, the
    next frame is then a key frame. }
  Drain;
  FMgr.CaptureOnce;
  Drain;
  AssertTrue('synchronized after resync', FRecv.State = kssSynchronized);
  CheckEqual('after resync');
end;

procedure TTestManager.TestSettingsWhileRunning;
var
  Img: TKSImage;
  R: TKSRect;
  I: Integer;
begin
  Setup2Monitors;
  FMgr.SetFrameRate(100);
  FMgr.StartCapture;
  for I := 0 to 5 do
  begin
    case I of
      1: FMgr.SetTileSize(32);
      2: FMgr.SetCompression(KS_CODEC_ZLIB, 6);
      3: FMgr.SetRegionStrategy(krsTiles);
      4: FMgr.SetDiffMode(kdmHashOnly);
      5: FMgr.SetCaptureQuality(50);
    end;
    Img := FBackend.MonitorImage(2);
    R := TKSRect.Make(I * 30, I * 20, 25, 25);
    Img.FillRect(R, KSRGB(I * 40, 0, 200));
    FBackend.MarkChanged(2, R);
    Sleep(50);
    Drain(10);
  end;
  Sleep(100);
  FMgr.StopCapture;
  Drain;
  CheckEqual('settings changed while running');
  AssertEquals(32, FMgr.GetOptions.TileWidth);
end;

procedure TTestManager.TestMonitorSelection;
begin
  Setup2Monitors;
  FMgr.SetMonitor(2);
  AssertEquals(1, Length(FMgr.GetTransmittedMonitors));
  AssertEquals(2, FMgr.GetTransmittedMonitors[0].MonitorID);
  FMgr.CaptureOnce;
  Drain;
  AssertEquals(1, Length(FRecv.GetMonitors));
  CheckEqual('single monitor');
  FMgr.SetMonitor(0);
  FMgr.CaptureOnce;
  Drain;
  AssertEquals(2, Length(FRecv.GetMonitors));
  CheckEqual('all monitors');
end;

procedure TTestManager.TestLayoutChangeDetected;
var
  M: TKSMonitorInfoArray;
begin
  Setup2Monitors;
  FMgr.LayoutCheckIntervalMs := 20;
  FMgr.SetFrameRate(100);
  FMgr.StartCapture;
  Sleep(100);
  Drain;
  { resolution of monitor 1 changes, a third monitor appears }
  SetLength(M, 3);
  M[0] := KSMonitor(1, 0, 0, 800, 600, True, 'A');
  M[1] := KSMonitor(2, -320, -100, 320, 240, False, 'B');
  M[2] := KSMonitor(3, 800, 0, 200, 200, False, 'C');
  FBackend.SetMonitors(M);
  KSFillPattern(FBackend.MonitorImage(1), 11);
  KSFillPattern(FBackend.MonitorImage(3), 33);
  FBackend.MarkAllChanged(1);   // content changed after SetMonitors
  FBackend.MarkAllChanged(3);
  Sleep(300);
  FMgr.StopCapture;
  Drain;
  AssertEquals(3, Length(FRecv.GetMonitors));
  CheckEqual('after layout change');
end;

procedure TTestManager.TestForceFullFrame;
var
  P: TKSPacket;
  SawSync: Boolean;
begin
  Setup2Monitors;
  FMgr.CaptureOnce;
  Drain;
  FMgr.ForceFullFrame;
  FMgr.CaptureOnce;
  SawSync := False;
  while FMgr.GetNextUpdate(P) do
  begin
    if (P.Info.MessageType = kmtFrame) and (P.Info.Kind = kfkSync) then
      SawSync := True;
    FRecv.ApplyUpdate(P.Memory, P.Size);
    FMgr.ReleasePacket(P);
  end;
  AssertTrue('sync key frame produced', SawSync);
  CheckEqual('after forced key frame');
  AssertEquals(2, FMgr.GetStatistics.KeyFrames);
end;

procedure TTestManager.TestStatistics;
var
  S: TKSSourceStatistics;
begin
  Setup2Monitors;
  FMgr.CaptureOnce;
  S := FMgr.GetStatistics;
  AssertEquals(10 * 8 + 5 * 4, S.TotalTiles);
  AssertEquals(S.TotalTiles, S.ModifiedTiles);
  AssertEquals(Int64(640 * 480 + 320 * 240) * 4, S.FullFrameRawBytes);
  AssertTrue(S.CompressionRatio > 1);
  FBackend.MonitorImage(1).SetPixel(0, 0, KSRGB(1, 2, 3));
  FBackend.MarkChanged(1, TKSRect.Make(0, 0, 1, 1));
  FMgr.CaptureOnce;
  S := FMgr.GetStatistics;
  AssertEquals(1, S.ModifiedTiles);
  AssertEquals(S.TotalTiles - 1, S.UnchangedTiles);
  AssertTrue(S.LastFrameEncodedBytes < S.LastKeyFrameEncodedBytes);
  Drain;
  AssertEquals(2, FRecv.GetStatistics.FramesCompleted);
end;

procedure TTestManager.TestCaptureRegion;
var
  Img: TKSImage;
begin
  Setup2Monitors;
  Img := TKSImage.Create;
  try
    { spans both monitors and an empty area }
    AssertTrue(FMgr.CaptureRegion(TKSRect.Make(-50, -50, 100, 100), Img));
    AssertEquals(100, Img.Width);
    AssertEquals(FBackend.MonitorImage(1).GetPixel(0, 0), Img.GetPixel(50, 50));
    AssertEquals(FBackend.MonitorImage(2).GetPixel(270, 50), Img.GetPixel(0, 0));
    AssertEquals(KS_COLOR_BLACK, Img.GetPixel(99, 0));   // outside every monitor
  finally
    Img.Free;
  end;
end;

procedure TTestManager.TestNativeBackend;
var
  B: TKSCaptureBackend;
  M: TKorgScreenManager;
  R: TKorgScreenReceiver;
  P: TKSPacket;
  Img, Direct: TKSImage;
  Mons: TKSMonitorInfoArray;
  Hints: TKSRectArray;
  HV: Boolean;
begin
  B := KSCreateBestBackend;
  if B = nil then
  begin
    Ignore('no native capture backend on this system: ' + KSPlatformDescription);
    Exit;
  end;
  FBackend.Free;   // not used in this test
  FBackend := nil;
  M := TKorgScreenManager.Create;
  R := TKorgScreenReceiver.Create;
  Img := TKSImage.Create;
  Direct := TKSImage.Create;
  try
    AssertTrue(M.Initialize(B, True));
    Mons := M.GetMonitors;
    AssertTrue('monitors found', Length(Mons) > 0);
    AssertTrue(B.CaptureMonitor(Mons[0].MonitorID, Direct, Hints, HV) = kcrOK);
    AssertEquals(Mons[0].Width, Direct.Width);
    M.CaptureOnce;
    R.Initialize(1);
    while M.GetNextUpdate(P) do
    begin
      R.ApplyUpdate(P.Memory, P.Size);
      M.ReleasePacket(P);
    end;
    AssertTrue(R.State = kssSynchronized);
    AssertTrue(R.GetMonitorImage(Mons[0].MonitorID, Img));
    AssertEquals(Mons[0].Width, Img.Width);
    AssertEquals(Mons[0].Height, Img.Height);
    AssertEquals('alpha forced opaque', 255, Img.PixelPtr(Img.Width div 2, Img.Height div 2)[3]);
  finally
    Direct.Free;
    Img.Free;
    R.Free;
    M.Free;
  end;
end;

{ 0.12.0: the image transmitted at 50 %: reduced layout, each monitor
  equal to the reduction of the real image, also after incremental
  changes with hints; back to 100 % the copy is exact again. }
procedure TTestManager.TestScaledTransmission;
var
  M: TKSMonitorInfoArray;
  Img, Ref: TKSImage;
  Sc: TKSImageScaler;
  I, K: Integer;
  Rng: TKSRng;
  R: TKSRect;
  Msg: string;

  procedure CheckReduced(const Where: string);
  var
    J: Integer;
  begin
    for J := 0 to High(M) do
    begin
      AssertTrue(Where + ': monitor present', FRecv.GetMonitorImage(M[J].MonitorID, Img));
      Sc.Scale(FBackend.MonitorImage(M[J].MonitorID), Ref, KSScaledLength(FBackend.MonitorImage(M[J].MonitorID).Width, 50),
        KSScaledLength(FBackend.MonitorImage(M[J].MonitorID).Height, 50));
      AssertTrue(Format('%s: monitor %u: %s', [Where, M[J].MonitorID, Msg]), KSImagesEqual(Ref, Img, Msg));
    end;
  end;

begin
  Img := TKSImage.Create;
  Ref := TKSImage.Create;
  Sc := TKSImageScaler.Create;
  try
    Setup2Monitors;
    FMgr.SetScalePercent(50);
    AssertEquals(50, FMgr.GetScalePercent);
    FMgr.CaptureOnce;
    Drain;
    M := FRecv.GetMonitors;
    AssertEquals(2, Length(M));
    AssertEquals('reduced width', 320, M[0].Width);
    AssertEquals('reduced height', 240, M[0].Height);
    AssertEquals('reduced position x', -160, M[1].PositionX);
    AssertEquals('reduced position y', -50, M[1].PositionY);
    CheckReduced('key');
    Rng.Seed(7);
    for I := 1 to 12 do
    begin
      K := 1 + Rng.Range(2);
      R := TKSRect.Make(Rng.Range(200), Rng.Range(150), 1 + Rng.Range(90), 1 + Rng.Range(70));
      FBackend.MonitorImage(K).FillRect(R, KSRGB(Rng.Range(256), Rng.Range(256), Rng.Range(256)));
      FBackend.MarkChanged(K, R);
      FMgr.CaptureOnce;
      Drain;
      CheckReduced('step ' + IntToStr(I));
    end;
    FMgr.SetScalePercent(100);
    FMgr.CaptureOnce;
    Drain;
    AssertEquals('full width again', 640, FRecv.GetMonitors[0].Width);
    CheckEqual('back to 100 %');
  finally
    Sc.Free;
    Ref.Free;
    Img.Free;
  end;
end;

procedure TTestManager.TestScalerIncremental;
var
  Src, A, B: TKSImage;
  S1, S2: TKSImageScaler;
  Rng: TKSRng;
  I: Integer;
  R: TKSRect;
  Msg: string;
begin
  Src := TKSImage.Create(997, 613);
  A := TKSImage.Create;
  B := TKSImage.Create;
  S1 := TKSImageScaler.Create;
  S2 := TKSImageScaler.Create;
  try
    // a flat colour stays exactly flat with any factor
    Src.Clear(KSRGB(51, 102, 153));
    S1.Scale(Src, A, 731, 401);
    B.SetSizeAndClear(731, 401, KSRGB(51, 102, 153));
    AssertTrue('flat: ' + Msg, KSImagesEqual(B, A, Msg));
    // the average of a 2 x 2 block
    KSFillPattern(Src, 5);
    S1.Scale(Src, A, 731, 401);
    Rng.Seed(11);
    for I := 1 to 40 do
    begin
      R := TKSRect.Make(Rng.Range(900), Rng.Range(560), 1 + Rng.Range(97), 1 + Rng.Range(53));
      Src.FillRect(R, KSRGB(Rng.Range(256), Rng.Range(256), Rng.Range(256)));
      S1.ScaleRect(Src, A, 731, 401, R);
    end;
    S2.Scale(Src, B, 731, 401);
    AssertTrue('incremental = full: ' + Msg, KSImagesEqual(B, A, Msg));
  finally
    S2.Free;
    S1.Free;
    B.Free;
    A.Free;
    Src.Free;
  end;
end;

initialization
  RegisterTest(TTestManager);

end.
