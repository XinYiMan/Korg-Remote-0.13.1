{ Tests: end-to-end reconstruction (the fundamental test), multi-monitor,
  negative coordinates, resolution / layout changes, synchronization. }
unit TestReconstruction;

{$mode objfpc}{$H+}{$modeswitch advancedrecords}

interface

uses
  SysUtils, fpcunit, testregistry, KorgScreenTypes, KorgScreenBuffer, KorgScreenMonitor,
  KorgScreenProtocol, KorgScreenEncoder, KorgScreenDecoder, KorgScreenProcessor,
  KorgScreenReceiver, KorgScreenReconstructor, KorgScreenRegions, KorgScreenCodec,
  KorgScreenCodecRaw, KorgScreenCodecZlib, KorgScreenCodecZstd, KorgScreenCodecImage,
  KorgScreenParallel, KSTestUtils;

type
  { Source + receiver connected by an in-memory "transport". }
  TPipeline = class
  public
    Proc: TKSFrameProcessor;
    Recv: TKorgScreenReceiver;
    Col: TKSMessageCollector;
    Frame: TKSCapturedFrame;
    Layout: TKSMonitorInfoArray;
    SyncLostCount: Integer;
    constructor Create(const AOptions: TKSProcessorOptions; const AMonitors: TKSMonitorInfoArray;
      ADecoderThreads: Integer = 0);
    destructor Destroy; override;
    procedure SetLayout(const AMonitors: TKSMonitorInfoArray);
    function Step: TKSProcessResult;   // process current Frame, deliver
    procedure OnSyncLost(Sender: TObject);
    { Every monitor of the receiver equals the source frame. }
    function Verify(out Msg: string): Boolean;
  end;

  TTestReconstruction = class(TTestCase)
  private
    procedure RunScenario(const O: TKSProcessorOptions; W, H, Iterations: Integer; Seed: QWord);
  published
    procedure TestFundamental;
    procedure TestFirstFrameIsFull;
    procedure TestIncrementalOnlySendsChanges;
    procedure TestNoChangeNoMessage;
    procedure TestAllStrategiesAndTileSizes;
    procedure TestAllLosslessCodecs;
    procedure TestPixelCRCEndToEnd;
    procedure TestSmallMessagesManyParts;
    procedure TestParallelEncodeDecode;
    procedure TestMultiMonitorNegativeCoordinates;
    procedure TestVirtualDesktopComposition;
    procedure TestResolutionChange;
    procedure TestMonitorAddRemove;
    procedure TestLossyJPEGPolicy;
  end;

  TTestSynchronization = class(TTestCase)
  published
    procedure TestDuplicatesIgnored;
    procedure TestLostFrameDetected;
    procedure TestOutOfOrder;
    procedure TestKeyFrameRecovers;
    procedure TestMissingPartDetected;
    procedure TestNewStreamResets;
    procedure TestIncrementalWithoutConfig;
    procedure TestReceiverReconnect;
    procedure TestLocalConfigurationAdoptsStream;
  end;

implementation

{ TPipeline }

constructor TPipeline.Create(const AOptions: TKSProcessorOptions;
  const AMonitors: TKSMonitorInfoArray; ADecoderThreads: Integer);
begin
  inherited Create;
  Proc := TKSFrameProcessor.Create(AOptions);
  Recv := TKorgScreenReceiver.Create;
  Recv.Initialize(ADecoderThreads);
  Recv.OnSyncLost := @OnSyncLost;
  Col := TKSMessageCollector.Create;
  Frame := TKSCapturedFrame.Create;
  SetLayout(AMonitors);
end;

destructor TPipeline.Destroy;
begin
  Frame.Free;
  Col.Free;
  Recv.Free;
  Proc.Free;
  inherited Destroy;
end;

procedure TPipeline.OnSyncLost(Sender: TObject);
begin
  Inc(SyncLostCount);
end;

procedure TPipeline.SetLayout(const AMonitors: TKSMonitorInfoArray);
var
  IDs: array of TKSMonitorID;
  I: Integer;
begin
  Layout := Copy(AMonitors);
  SetLength(IDs, Length(AMonitors));
  for I := 0 to High(AMonitors) do
    IDs[I] := AMonitors[I].MonitorID;
  Frame.SetMonitorIDs(IDs);
  for I := 0 to High(AMonitors) do
  begin
    Frame.ImageOf(IDs[I]).SetSize(AMonitors[I].Width, AMonitors[I].Height);
    KSFillPattern(Frame.ImageOf(IDs[I]), IDs[I] * 13);
  end;
  Proc.SetLayout(AMonitors, @Col.Sink);
end;

function TPipeline.Step: TKSProcessResult;
begin
  Result := Proc.ProcessFrame(Frame, @Col.Sink);
  KSDeliver(Col, Recv);
end;

function TPipeline.Verify(out Msg: string): Boolean;
var
  I: Integer;
  Img: TKSImage;
begin
  Result := True;
  Msg := '';
  Img := TKSImage.Create;
  try
    for I := 0 to High(Layout) do
    begin
      if not Recv.GetMonitorImage(Layout[I].MonitorID, Img) then
      begin
        Msg := Format('monitor %u missing', [Layout[I].MonitorID]);
        Exit(False);
      end;
      if not KSImagesEqual(Frame.ImageOf(Layout[I].MonitorID), Img, Msg) then
      begin
        Msg := Format('monitor %u: %s', [Layout[I].MonitorID, Msg]);
        Exit(False);
      end;
    end;
  finally
    Img.Free;
  end;
end;

function OneMonitor(W, H: Integer): TKSMonitorInfoArray;
begin
  SetLength(Result, 1);
  Result[0] := KSMonitor(1, 0, 0, W, H, True, 'test');
end;

{ TTestReconstruction }

procedure TTestReconstruction.RunScenario(const O: TKSProcessorOptions; W, H,
  Iterations: Integer; Seed: QWord);
var
  P: TPipeline;
  Rng: TKSRng;
  I: Integer;
  Msg: string;
  Img: TKSImage;
begin
  P := TPipeline.Create(O, OneMonitor(W, H));
  try
    Rng.Seed(Seed);
    P.Step;
    AssertTrue('key frame: ' + Msg, P.Verify(Msg));
    for I := 1 to Iterations do
    begin
      Img := P.Frame.ImageOf(1);
      KSRandomModify(Img, Rng, 1 + Rng.Range(6), 1 + Rng.Range(150));
      P.Step;
      AssertTrue(Format('iteration %d: %s', [I, Msg]), P.Verify(Msg));
      AssertTrue(P.Recv.State = kssSynchronized);
    end;
    AssertEquals('no sync loss', 0, P.SyncLostCount);
  finally
    P.Free;
  end;
end;

{ THE fundamental test of the engine: initial image, some regions modified,
  second frame processed; the receiver, applying ONLY the produced
  updates, must hold an image identical pixel by pixel to the modified
  original. }
procedure TTestReconstruction.TestFundamental;
var
  O: TKSProcessorOptions;
  P: TPipeline;
  Original, Rebuilt: TKSImage;
  Msg: string;
  R: TKSProcessResult;
  FirstBytes, SecondBytes: Int64;
begin
  O := TKSProcessorOptions.Default;
  P := TPipeline.Create(O, OneMonitor(1920, 1080));
  Rebuilt := TKSImage.Create;
  try
    Original := P.Frame.ImageOf(1);
    KSFillPattern(Original, 2024);
    { frame 1 }
    R := P.Proc.ProcessFrame(P.Frame, @P.Col.Sink);
    AssertTrue(R.Emitted);
    AssertTrue(KSIsKeyFrame(R.Kind));
    FirstBytes := P.Col.TotalBytes;
    KSDeliver(P.Col, P.Recv);
    { modify some regions }
    Original.FillRect(TKSRect.Make(100, 100, 300, 40), KSRGB(255, 0, 0));
    Original.FillRect(TKSRect.Make(1900, 1060, 20, 20), KSRGB(0, 255, 0));   // border tiles
    Original.SetPixel(1000, 500, KSRGB(1, 2, 3));
    Original.FillRect(TKSRect.Make(640, 0, 64, 1080), KSRGB(9, 9, 200));      // full column
    { frame 2 }
    R := P.Proc.ProcessFrame(P.Frame, @P.Col.Sink);
    AssertTrue(R.Emitted);
    AssertEquals(Ord(kfkIncremental), Ord(R.Kind));
    SecondBytes := P.Col.TotalBytes;
    AssertTrue('incremental smaller than key frame', SecondBytes < FirstBytes);
    KSDeliver(P.Col, P.Recv);
    AssertTrue(P.Recv.GetMonitorImage(1, Rebuilt));
    AssertTrue('pixel-identical reconstruction: ' + Msg, KSImagesEqual(Original, Rebuilt, Msg));
  finally
    Rebuilt.Free;
    P.Free;
  end;
end;

procedure TTestReconstruction.TestFirstFrameIsFull;
var
  P: TPipeline;
  R: TKSProcessResult;
begin
  P := TPipeline.Create(TKSProcessorOptions.Default, OneMonitor(640, 480));
  try
    AssertEquals('config message emitted', 1, P.Col.Count);
    AssertTrue(P.Col.Infos[0].MessageType = kmtMonitorConfig);
    R := P.Proc.ProcessFrame(P.Frame, @P.Col.Sink);
    AssertTrue(R.Kind = kfkFull);
    AssertEquals(R.TotalTiles, R.DirtyTiles);
    AssertEquals(Int64(640) * 480 * 4, R.Encode.RawBytes);
  finally
    P.Free;
  end;
end;

procedure TTestReconstruction.TestIncrementalOnlySendsChanges;
var
  O: TKSProcessorOptions;
  P: TPipeline;
  R: TKSProcessResult;
begin
  O := TKSProcessorOptions.Default;
  O.Regions.Strategy := krsTiles;
  P := TPipeline.Create(O, OneMonitor(1024, 768));
  try
    P.Step;
    P.Frame.ImageOf(1).SetPixel(500, 500, KSRGB(1, 1, 1));
    P.Frame.ImageOf(1).SetPixel(10, 10, KSRGB(1, 1, 1));
    R := P.Proc.ProcessFrame(P.Frame, @P.Col.Sink);
    AssertEquals(2, R.DirtyTiles);
    AssertEquals(2, R.Rects);
    AssertEquals(Int64(2) * 64 * 64 * 4, R.Encode.RawBytes);
    AssertEquals(1, R.Encode.Messages);
  finally
    P.Free;
  end;
end;

procedure TTestReconstruction.TestNoChangeNoMessage;
var
  P: TPipeline;
  R: TKSProcessResult;
  Id: TKSFrameID;
begin
  P := TPipeline.Create(TKSProcessorOptions.Default, OneMonitor(300, 200));
  try
    P.Step;
    Id := P.Proc.LastFrameID;
    R := P.Proc.ProcessFrame(P.Frame, @P.Col.Sink);
    AssertFalse(R.Emitted);
    AssertEquals(0, P.Col.Count);
    AssertEquals('no FrameID consumed', Id, P.Proc.LastFrameID);
  finally
    P.Free;
  end;
end;

procedure TTestReconstruction.TestAllStrategiesAndTileSizes;
const
  Tiles: array[0..4] of Integer = (16, 32, 64, 128, 40);
var
  O: TKSProcessorOptions;
  S: TKSRegionStrategy;
  T: Integer;
begin
  for S := Low(TKSRegionStrategy) to High(TKSRegionStrategy) do
    for T := 0 to High(Tiles) do
    begin
      O := TKSProcessorOptions.Default;
      O.Regions.Strategy := S;
      O.TileWidth := Tiles[T];
      O.TileHeight := Tiles[T];
      RunScenario(O, 517, 389, 8, Ord(S) * 100 + T);
    end;
end;

procedure TTestReconstruction.TestAllLosslessCodecs;
const
  IDs: array[0..3] of TKSCodecID = (KS_CODEC_RAW, KS_CODEC_ZLIB, KS_CODEC_ZSTD, KS_CODEC_PNG);
var
  O: TKSProcessorOptions;
  I: Integer;
  M: TKSDiffMode;
begin
  for I := 0 to High(IDs) do
  begin
    if not KSCodecAvailable(IDs[I]) then
      Continue;
    for M := Low(TKSDiffMode) to High(TKSDiffMode) do
    begin
      O := TKSProcessorOptions.Default;
      O.Policy.DefaultCodec := IDs[I];
      O.DiffMode := M;
      RunScenario(O, 400, 300, 5, I * 10 + Ord(M));
    end;
  end;
end;

procedure TTestReconstruction.TestPixelCRCEndToEnd;
var
  O: TKSProcessorOptions;
begin
  O := TKSProcessorOptions.Default;
  O.IncludePixelCRC := True;
  RunScenario(O, 640, 400, 10, 55);
end;

procedure TTestReconstruction.TestSmallMessagesManyParts;
var
  O: TKSProcessorOptions;
  P: TPipeline;
  R: TKSProcessResult;
  Msg: string;
begin
  O := TKSProcessorOptions.Default;
  O.MaxMessageSize := 8192;
  O.Policy.DefaultCodec := KS_CODEC_RAW;
  P := TPipeline.Create(O, OneMonitor(800, 600));
  try
    R := P.Step;
    AssertTrue('key frame split in many parts', R.Encode.Messages > 50);
    AssertTrue(P.Verify(Msg));
    RunScenario(O, 800, 600, 5, 3);
  finally
    P.Free;
  end;
end;

procedure TTestReconstruction.TestParallelEncodeDecode;
var
  O: TKSProcessorOptions;
  Pool: TKSWorkerPool;
  P: TPipeline;
  Rng: TKSRng;
  I: Integer;
  Msg: string;
begin
  O := TKSProcessorOptions.Default;
  Pool := TKSWorkerPool.Create(3);
  P := TPipeline.Create(O, OneMonitor(1280, 720), 3);   // receiver: 3 decoder threads
  try
    { replace the processor with one using the worker pool }
    P.Proc.Free;
    P.Proc := TKSFrameProcessor.Create(O, Pool);
    P.Proc.SetLayout(P.Layout, @P.Col.Sink);
    Rng.Seed(8);
    P.Step;
    AssertTrue(P.Verify(Msg));
    for I := 1 to 10 do
    begin
      KSRandomModify(P.Frame.ImageOf(1), Rng, 10, 200);
      P.Step;
      AssertTrue(Msg, P.Verify(Msg));
    end;
  finally
    P.Free;
    Pool.Free;
  end;
end;

procedure TTestReconstruction.TestMultiMonitorNegativeCoordinates;
var
  M: TKSMonitorInfoArray;
  P: TPipeline;
  Rng: TKSRng;
  I, K: Integer;
  Msg: string;
begin
  SetLength(M, 4);
  M[0] := KSMonitor(10, 0, 0, 1920, 1080, True, 'main');
  M[1] := KSMonitor(20, -1280, 0, 1280, 1024, False, 'left');
  M[2] := KSMonitor(30, 0, -768, 1366, 768, False, 'top');
  M[3] := KSMonitor(40, 1920, 200, 1080, 1920, False, 'portrait');
  M[3].Orientation := koPortrait;
  P := TPipeline.Create(TKSProcessorOptions.Default, M, 2);
  try
    P.Step;
    AssertTrue(Msg, P.Verify(Msg));
    AssertEquals(4, Length(P.Recv.GetMonitors));
    Rng.Seed(4);
    for I := 1 to 8 do
    begin
      K := Rng.Range(4);
      KSRandomModify(P.Frame.ImageOf(M[K].MonitorID), Rng, 3, 300);
      P.Step;
      AssertTrue(Msg, P.Verify(Msg));
      AssertTrue('changed monitor flagged', P.Recv.MonitorChanged(M[K].MonitorID));
    end;
    { tiles of different monitors are never mixed: change only one }
    P.Frame.ImageOf(20).SetPixel(0, 0, KSRGB(5, 5, 5));
    P.Step;
    AssertTrue(P.Recv.MonitorChanged(20));
    AssertFalse(P.Recv.MonitorChanged(10));
    AssertFalse(P.Recv.MonitorChanged(30));
    AssertTrue(Msg, P.Verify(Msg));
  finally
    P.Free;
  end;
end;

procedure TTestReconstruction.TestVirtualDesktopComposition;
var
  M: TKSMonitorInfoArray;
  P: TPipeline;
  V: TKSImage;
  OX, OY, I, X, Y: Integer;
begin
  SetLength(M, 2);
  M[0] := KSMonitor(1, 0, 0, 200, 100, True);
  M[1] := KSMonitor(2, -150, -50, 150, 80);
  P := TPipeline.Create(TKSProcessorOptions.Default, M);
  V := TKSImage.Create;
  try
    P.Step;
    AssertTrue(P.Recv.GetVirtualDesktopImage(V, OX, OY));
    AssertEquals(-150, OX);
    AssertEquals(-50, OY);
    AssertEquals(350, V.Width);
    AssertEquals(150, V.Height);
    for I := 0 to 1 do
      for Y := 0 to M[I].Height - 1 do
        for X := 0 to M[I].Width - 1 do
          if V.GetPixel(M[I].PositionX - OX + X, M[I].PositionY - OY + Y) <>
            P.Frame.ImageOf(M[I].MonitorID).GetPixel(X, Y) then
            Fail(Format('virtual desktop mismatch monitor %d at %d,%d', [I, X, Y]));
    { area covered by no monitor is background: virtual (199,-50) }
    AssertEquals(KS_COLOR_BLACK, V.GetPixel(349, 0));
  finally
    V.Free;
    P.Free;
  end;
end;

procedure TTestReconstruction.TestResolutionChange;
var
  P: TPipeline;
  Msg: string;
  R: TKSProcessResult;
  Rng: TKSRng;
  I: Integer;
begin
  P := TPipeline.Create(TKSProcessorOptions.Default, OneMonitor(800, 600));
  try
    P.Step;
    AssertTrue(P.Verify(Msg));
    P.SetLayout(OneMonitor(1024, 768));   // resolution changed
    R := P.Step;
    AssertTrue('key frame after resolution change', KSIsKeyFrame(R.Kind));
    AssertTrue(Msg, P.Verify(Msg));
    AssertEquals(1024, P.Recv.GetMonitors[0].Width);
    { incremental frames continue on the new resolution }
    Rng.Seed(31);
    for I := 1 to 3 do
    begin
      KSRandomModify(P.Frame.ImageOf(1), Rng, 3, 100);
      R := P.Step;
      AssertTrue(R.Kind = kfkIncremental);
      AssertTrue(Msg, P.Verify(Msg));
    end;
    { and back to a smaller one }
    P.SetLayout(OneMonitor(640, 480));
    P.Step;
    AssertTrue(Msg, P.Verify(Msg));
    AssertEquals(0, P.SyncLostCount);
  finally
    P.Free;
  end;
end;

procedure TTestReconstruction.TestMonitorAddRemove;
var
  M: TKSMonitorInfoArray;
  P: TPipeline;
  Msg: string;
begin
  SetLength(M, 1);
  M[0] := KSMonitor(1, 0, 0, 640, 480, True);
  P := TPipeline.Create(TKSProcessorOptions.Default, M);
  try
    P.Step;
    SetLength(M, 2);
    M[1] := KSMonitor(2, -800, 0, 800, 600);
    P.SetLayout(M);   // monitor added
    P.Step;
    AssertTrue(Msg, P.Verify(Msg));
    AssertEquals(2, Length(P.Recv.GetMonitors));
    SetLength(M, 1);
    M[0] := KSMonitor(2, -800, 0, 800, 600);
    P.SetLayout(M);   // monitor 1 removed
    P.Step;
    AssertTrue(Msg, P.Verify(Msg));
    AssertEquals(1, Length(P.Recv.GetMonitors));
    AssertEquals(2, P.Recv.GetMonitors[0].MonitorID);
    AssertEquals(0, P.SyncLostCount);
  finally
    P.Free;
  end;
end;

procedure TTestReconstruction.TestLossyJPEGPolicy;
var
  O: TKSProcessorOptions;
  P: TPipeline;
  R: TKSProcessResult;
  Rng: TKSRng;
  X, Y: Integer;
  Img: TKSImage;
begin
  O := TKSProcessorOptions.Default;
  O.Policy.PhotoCodec := KS_CODEC_JPEG;
  O.Policy.PhotoMinPixels := 64 * 64;
  O.Regions.Strategy := krsTiles;
  P := TPipeline.Create(O, OneMonitor(256, 128));
  try
    P.Step;
    Img := P.Frame.ImageOf(1);
    Rng.Seed(1);
    for Y := 0 to 63 do
      for X := 0 to 63 do
        Img.SetPixel(X, Y, KSRGB(Rng.Range(256), Rng.Range(256), Rng.Range(256)));
    Img.FillRect(TKSRect.Make(128, 0, 64, 64), KSRGB(10, 20, 30));
    R := P.Step;
    AssertEquals('photo tile -> jpeg', 1, R.Encode.PerCodec[KS_CODEC_JPEG]);
    AssertEquals('flat tile -> lossless', 1, R.Encode.PerCodec[O.Policy.DefaultCodec]);
    AssertTrue(P.Recv.State = kssSynchronized);
  finally
    P.Free;
  end;
end;

{ TTestSynchronization }

function MakeStream(Frames: Integer; out Col: TKSMessageCollector): TKSFrameProcessor;
var
  F: TKSCapturedFrame;
  Rng: TKSRng;
  I: Integer;
begin
  Col := TKSMessageCollector.Create;
  Result := TKSFrameProcessor.Create(TKSProcessorOptions.Default);
  F := TKSCapturedFrame.Create;
  try
    Result.SetLayout(OneMonitor(320, 240), @Col.Sink);
    F.SetMonitorIDs([1]);
    F.ImageOf(1).SetSize(320, 240);
    KSFillPattern(F.ImageOf(1), 1);
    Rng.Seed(10);
    for I := 1 to Frames do
    begin
      Result.ProcessFrame(F, @Col.Sink);
      KSRandomModify(F.ImageOf(1), Rng, 2, 50);
    end;
  finally
    F.Free;
  end;
end;

procedure TTestSynchronization.TestDuplicatesIgnored;
var
  Col: TKSMessageCollector;
  P: TKSFrameProcessor;
  R: TKorgScreenReceiver;
begin
  P := MakeStream(3, Col);
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    AssertTrue(R.ApplyUpdate(Col.Messages[0]) = karConfigApplied);
    AssertTrue(R.ApplyUpdate(Col.Messages[0]) = karDuplicate);
    AssertTrue(R.ApplyUpdate(Col.Messages[1]) = karFrameCompleted);
    AssertTrue(R.ApplyUpdate(Col.Messages[1]) = karDuplicate);
    AssertTrue(R.ApplyUpdate(Col.Messages[2]) = karFrameCompleted);
    AssertTrue(R.ApplyUpdate(Col.Messages[1]) = karDuplicate);
    AssertTrue(R.ApplyUpdate(Col.Messages[2]) = karDuplicate);
    AssertTrue(R.State = kssSynchronized);
    AssertEquals(4, R.GetStatistics.DuplicatesIgnored);
  finally
    R.Free;
    P.Free;
    Col.Free;
  end;
end;

procedure TTestSynchronization.TestLostFrameDetected;
var
  Col: TKSMessageCollector;
  P: TKSFrameProcessor;
  R: TKorgScreenReceiver;
  Lost: Integer;
begin
  P := MakeStream(4, Col);
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    R.ApplyUpdate(Col.Messages[0]);
    R.ApplyUpdate(Col.Messages[1]);
    { message 2 lost }
    AssertTrue(R.ApplyUpdate(Col.Messages[3]) = karNeedKeyFrame);
    AssertTrue(R.State = kssDesynchronized);
    AssertTrue(R.NeedKeyFrame);
    Lost := R.GetStatistics.SyncLossCount;
    AssertEquals(1, Lost);
    { further incrementals do not raise the event again }
    AssertTrue(R.ApplyUpdate(Col.Messages[4]) = karNeedKeyFrame);
    AssertEquals(1, R.GetStatistics.SyncLossCount);
  finally
    R.Free;
    P.Free;
    Col.Free;
  end;
end;

procedure TTestSynchronization.TestOutOfOrder;
var
  Col: TKSMessageCollector;
  P: TKSFrameProcessor;
  R: TKorgScreenReceiver;
begin
  P := MakeStream(4, Col);
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    R.ApplyUpdate(Col.Messages[0]);
    R.ApplyUpdate(Col.Messages[1]);
    AssertTrue(R.ApplyUpdate(Col.Messages[3]) = karNeedKeyFrame);
    { the late frame cannot repair the state }
    AssertTrue(R.ApplyUpdate(Col.Messages[2]) = karNeedKeyFrame);
    AssertTrue(R.State = kssDesynchronized);
  finally
    R.Free;
    P.Free;
    Col.Free;
  end;
end;

procedure TTestSynchronization.TestKeyFrameRecovers;
var
  Col: TKSMessageCollector;
  P: TKSFrameProcessor;
  R: TKorgScreenReceiver;
  F: TKSCapturedFrame;
  Img: TKSImage;
  Msg: string;
  First: Integer;
begin
  P := MakeStream(3, Col);
  R := TKorgScreenReceiver.Create;
  F := TKSCapturedFrame.Create;
  Img := TKSImage.Create;
  try
    R.Initialize(0);
    R.ApplyUpdate(Col.Messages[0]);
    R.ApplyUpdate(Col.Messages[2]);   // frame 1 missing
    AssertTrue(R.NeedKeyFrame);
    { source answers the request }
    P.RequestKeyFrame(True);
    F.SetMonitorIDs([1]);
    F.ImageOf(1).SetSize(320, 240);
    KSFillPattern(F.ImageOf(1), 77);
    First := Col.Count;
    P.ProcessFrame(F, @Col.Sink);
    AssertTrue(Col.Infos[First].Kind = kfkSync);
    AssertTrue(R.ApplyUpdate(Col.Messages[First]) = karFrameCompleted);
    AssertFalse(R.NeedKeyFrame);
    AssertTrue(R.State = kssSynchronized);
    R.GetMonitorImage(1, Img);
    AssertTrue(Msg, KSImagesEqual(F.ImageOf(1), Img, Msg));
  finally
    Img.Free;
    F.Free;
    R.Free;
    P.Free;
    Col.Free;
  end;
end;

procedure TTestSynchronization.TestMissingPartDetected;
var
  Col: TKSMessageCollector;
  P: TKSFrameProcessor;
  O: TKSProcessorOptions;
  F: TKSCapturedFrame;
  R: TKorgScreenReceiver;
  I: Integer;
  Res: TKSApplyResult;
begin
  Col := TKSMessageCollector.Create;
  O := TKSProcessorOptions.Default;
  O.MaxMessageSize := 8192;
  O.Policy.DefaultCodec := KS_CODEC_RAW;
  P := TKSFrameProcessor.Create(O);
  F := TKSCapturedFrame.Create;
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    P.SetLayout(OneMonitor(200, 200), @Col.Sink);
    F.SetMonitorIDs([1]);
    F.ImageOf(1).SetSize(200, 200);
    KSFillPattern(F.ImageOf(1), 3);
    P.ProcessFrame(F, @Col.Sink);
    AssertTrue(Col.Count > 4);
    R.ApplyUpdate(Col.Messages[0]);
    AssertTrue(R.ApplyUpdate(Col.Messages[1]) = karApplied);
    AssertTrue(R.State = kssReceivingKeyFrame);
    { skip part 1 }
    Res := R.ApplyUpdate(Col.Messages[3]);
    AssertTrue(Res = karNeedKeyFrame);
    AssertTrue(R.State = kssDesynchronized);
    { the rest of the broken key frame is ignored }
    for I := 4 to Col.Count - 1 do
      AssertTrue(R.ApplyUpdate(Col.Messages[I]) in [karIgnored, karNeedKeyFrame]);
    AssertTrue(R.State = kssDesynchronized);
  finally
    R.Free;
    F.Free;
    P.Free;
    Col.Free;
  end;
end;

procedure TTestSynchronization.TestNewStreamResets;
var
  Col1, Col2: TKSMessageCollector;
  P1, P2: TKSFrameProcessor;
  R: TKorgScreenReceiver;
begin
  P1 := MakeStream(3, Col1);
  P2 := MakeStream(2, Col2);   // e.g. the source application restarted
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    KSDeliver(Col1, R, False);
    AssertTrue(R.State = kssSynchronized);
    AssertTrue('frame of another stream', R.ApplyUpdate(Col2.Messages[2]) = karNeedKeyFrame);
    AssertTrue(R.ApplyUpdate(Col2.Messages[0]) = karConfigApplied);
    AssertTrue(R.ApplyUpdate(Col2.Messages[1]) = karFrameCompleted);
    AssertTrue(R.ApplyUpdate(Col2.Messages[2]) = karFrameCompleted);
  finally
    R.Free;
    P1.Free;
    P2.Free;
    Col1.Free;
    Col2.Free;
  end;
end;

procedure TTestSynchronization.TestIncrementalWithoutConfig;
var
  Col: TKSMessageCollector;
  P: TKSFrameProcessor;
  R: TKorgScreenReceiver;
begin
  P := MakeStream(3, Col);
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    { frames reference monitors the receiver does not know }
    AssertTrue(R.ApplyUpdate(Col.Messages[2]) = karInvalid);
    AssertTrue(R.State = kssNoConfig);
    AssertTrue(R.GetStatistics.SyncLossCount >= 0);
  finally
    R.Free;
    P.Free;
    Col.Free;
  end;
end;

{ A new receiver joins an existing stream: the source re-sends the
  configuration and a key frame (ResendConfiguration / ForceFullFrame). }
procedure TTestSynchronization.TestReceiverReconnect;
var
  P: TPipeline;
  Msg: string;
  Fresh: TKorgScreenReceiver;
  Img: TKSImage;
  Rng: TKSRng;
  I: Integer;
begin
  P := TPipeline.Create(TKSProcessorOptions.Default, OneMonitor(400, 300));
  Fresh := TKorgScreenReceiver.Create;
  Img := TKSImage.Create;
  try
    Fresh.Initialize(0);
    Rng.Seed(2);
    P.Step;
    KSRandomModify(P.Frame.ImageOf(1), Rng, 4, 80);
    P.Step;
    { the new receiver gets an incremental frame first: not applicable }
    KSRandomModify(P.Frame.ImageOf(1), Rng, 4, 80);
    P.Proc.ProcessFrame(P.Frame, @P.Col.Sink);
    for I := 0 to P.Col.Count - 1 do
      AssertTrue(Fresh.ApplyUpdate(P.Col.Messages[I]) in [karInvalid, karNeedKeyFrame]);
    KSDeliver(P.Col, P.Recv);
    { reconnect procedure on the source }
    P.Proc.EmitConfig(@P.Col.Sink);
    P.Proc.RequestKeyFrame(True);
    P.Proc.ProcessFrame(P.Frame, @P.Col.Sink);
    for I := 0 to P.Col.Count - 1 do
    begin
      Fresh.ApplyUpdate(P.Col.Messages[I]);
      P.Recv.ApplyUpdate(P.Col.Messages[I]);   // old receiver: config duplicate, key frame applies
    end;
    P.Col.Clear;
    AssertTrue(Fresh.State = kssSynchronized);
    Fresh.GetMonitorImage(1, Img);
    AssertTrue(Msg, KSImagesEqual(P.Frame.ImageOf(1), Img, Msg));
    AssertTrue('old receiver still in sync: ' + Msg, P.Verify(Msg));
  finally
    Img.Free;
    Fresh.Free;
    P.Free;
  end;
end;

procedure TTestSynchronization.TestLocalConfigurationAdoptsStream;
var
  Col: TKSMessageCollector;
  P: TKSFrameProcessor;
  R: TKorgScreenReceiver;
begin
  P := MakeStream(3, Col);
  R := TKorgScreenReceiver.Create;
  try
    R.Initialize(0);
    R.SetMonitorConfiguration(OneMonitor(320, 240));
    AssertTrue(R.ApplyUpdate(Col.Messages[1]) = karFrameCompleted);
    AssertTrue(R.ApplyUpdate(Col.Messages[2]) = karFrameCompleted);
    AssertTrue(R.State = kssSynchronized);
  finally
    R.Free;
    P.Free;
    Col.Free;
  end;
end;

initialization
  RegisterTest(TTestReconstruction);
  RegisterTest(TTestSynchronization);

end.
