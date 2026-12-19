{ Tests: tiles, change detection, region building, hashing. }
unit TestCore;

{$mode objfpc}{$H+}{$modeswitch advancedrecords}

interface

uses
  SysUtils, fpcunit, testregistry, KorgScreenTypes, KorgScreenBuffer, KorgScreenTiles,
  KorgScreenDiff, KorgScreenRegions, KorgScreenMonitor, KorgScreenCRC, KSTestUtils;

type
  TTestTiles = class(TTestCase)
  published
    procedure TestGrid1920x1080;
    procedure TestBordersVariousSizes;
    procedure TestPresetsAndCustom;
    procedure TestTilesInRect;
    procedure TestInvalidTileSize;
    procedure TestTileIDsDistinctPerMonitor;
  end;

  TTestDiff = class(TTestCase)
  private
    procedure CheckMode(Mode: TKSDiffMode);
  published
    procedure TestFirstFrameAllDirty;
    procedure TestIdenticalImages;
    procedure TestSinglePixelChange;
    procedure TestBorderTileChange;
    procedure TestModes;
    procedure TestHintsRestrictAnalysis;
    procedure TestResolutionChangeForcesFull;
    procedure TestUncommittedChangesAccumulate;
    procedure TestHashSensitivity;
  end;

  TTestRegions = class(TTestCase)
  private
    procedure CheckCoverage(const Grid: TKSTileGrid; const Dirty: TKSDirtyMap;
      const Rects: TKSRectArray);
  published
    procedure TestStrategiesCoverDirtyTiles;
    procedure TestTilesStrategyCount;
    procedure TestRunsMergeBlock;
    procedure TestMergedRectsReducesCount;
    procedure TestMaxRectsFallback;
    procedure TestSplitLargeRects;
  end;

  TTestMonitors = class(TTestCase)
  published
    procedure TestVirtualBoundsNegative;
    procedure TestCompareLayouts;
    procedure TestValidation;
    procedure TestUniqueIDs;
  end;

  TTestChecksums = class(TTestCase)
  published
    procedure TestCRC32KnownVectors;
    procedure TestCRC32Incremental;
  end;

implementation

{ TTestTiles }

procedure TTestTiles.TestGrid1920x1080;
var
  G: TKSTileGrid;
  R: TKSRect;
begin
  G.Init(1, 1920, 1080, 64, 64);
  AssertEquals('cols', 30, G.Cols);
  AssertEquals('rows', 17, G.Rows);
  AssertEquals('count', 510, G.TileCount);
  R := G.TileRect(29, 16);
  AssertEquals('last x', 1856, R.X);
  AssertEquals('last y', 1024, R.Y);
  AssertEquals('last w', 64, R.Width);
  AssertEquals('last row h', 56, R.Height);
  R := G.TileRect(0, 15);
  AssertEquals('full h', 64, R.Height);
end;

procedure TTestTiles.TestBordersVariousSizes;
const
  Sizes: array[0..6, 0..1] of Integer = ((1, 1), (63, 65), (64, 64), (65, 129),
    (1366, 768), (2560, 1440), (333, 250));
  Tiles: array[0..4] of Integer = (16, 32, 64, 128, 48);
var
  S, T, TX, TY: Integer;
  G: TKSTileGrid;
  Area: Int64;
  R: TKSRect;
begin
  for S := 0 to High(Sizes) do
    for T := 0 to High(Tiles) do
    begin
      G.Init(7, Sizes[S, 0], Sizes[S, 1], Tiles[T], Tiles[T]);
      Area := 0;
      for TY := 0 to G.Rows - 1 do
        for TX := 0 to G.Cols - 1 do
        begin
          R := G.TileRect(TX, TY);
          AssertTrue('tile inside monitor', TKSRect.Make(0, 0, Sizes[S, 0], Sizes[S, 1]).ContainsRect(R));
          AssertTrue('tile not empty', not R.IsEmpty);
          AssertTrue('tile not larger than tile size', (R.Width <= Tiles[T]) and (R.Height <= Tiles[T]));
          Inc(Area, R.Area);
        end;
      AssertEquals(Format('tiles cover %dx%d/%d exactly', [Sizes[S, 0], Sizes[S, 1], Tiles[T]]),
        Int64(Sizes[S, 0]) * Sizes[S, 1], Area);
    end;
end;

procedure TTestTiles.TestPresetsAndCustom;
var
  G: TKSTileGrid;
begin
  G.Init(1, 800, 600, KS_TILE_16, KS_TILE_16);
  AssertEquals(50 * 38, G.TileCount);
  G.Init(1, 800, 600, KS_TILE_32, KS_TILE_32);
  AssertEquals(25 * 19, G.TileCount);
  G.Init(1, 800, 600, KS_TILE_128, KS_TILE_128);
  AssertEquals(7 * 5, G.TileCount);
  G.Init(1, 800, 600, 100, 40);
  AssertEquals(8, G.Cols);
  AssertEquals(15, G.Rows);
end;

procedure TTestTiles.TestTilesInRect;
var
  G: TKSTileGrid;
  X0, Y0, X1, Y1: Integer;
begin
  G.Init(1, 1000, 500, 64, 64);
  AssertTrue(G.TilesInRect(TKSRect.Make(63, 63, 2, 2), X0, Y0, X1, Y1));
  AssertEquals(0, X0); AssertEquals(0, Y0); AssertEquals(1, X1); AssertEquals(1, Y1);
  AssertTrue(G.TilesInRect(TKSRect.Make(-50, -50, 100, 100), X0, Y0, X1, Y1));
  AssertEquals(0, X0); AssertEquals(0, X1);
  AssertFalse(G.TilesInRect(TKSRect.Make(2000, 0, 10, 10), X0, Y0, X1, Y1));
  AssertTrue(G.TilesInRect(TKSRect.Make(990, 490, 100, 100), X0, Y0, X1, Y1));
  AssertEquals(G.Cols - 1, X1);
  AssertEquals(G.Rows - 1, Y1);
end;

procedure TTestTiles.TestInvalidTileSize;
var
  G: TKSTileGrid;
  Raised: Boolean;
begin
  Raised := False;
  try
    G.Init(1, 100, 100, 0, 64);
  except
    on EKorgScreen do Raised := True;
  end;
  AssertTrue('tile size 0 rejected', Raised);
end;

procedure TTestTiles.TestTileIDsDistinctPerMonitor;
var
  A, B: TKSTileGrid;
begin
  A.Init(1, 640, 480, 64, 64);
  B.Init(2, 640, 480, 64, 64);
  AssertFalse('same tile, different monitors', A.TileID(3, 2).Equals(B.TileID(3, 2)));
  AssertTrue(A.TileID(3, 2).Equals(A.TileID(3, 2)));
end;

{ TTestDiff }

procedure TTestDiff.TestFirstFrameAllDirty;
var
  D: TKSDiffEngine;
  Img: TKSImage;
  R: TKSDiffResult;
begin
  Img := TKSImage.Create(500, 300);
  D := TKSDiffEngine.Create(kdmHashVerify, 64, 64);
  try
    KSFillPattern(Img, 1);
    R := D.Analyze(1, Img, nil, False);
    AssertTrue(R.FullRefresh);
    AssertEquals(R.TotalTiles, R.DirtyTiles);
    AssertEquals(8 * 5, R.TotalTiles);
  finally
    D.Free;
    Img.Free;
  end;
end;

procedure TTestDiff.TestIdenticalImages;
var
  D: TKSDiffEngine;
  A, B: TKSImage;
  R: TKSDiffResult;
begin
  A := TKSImage.Create(777, 333);
  B := TKSImage.Create(777, 333);
  D := TKSDiffEngine.Create(kdmHashVerify, 32, 32);
  try
    KSFillPattern(A, 5);
    B.Assign(A);
    D.Analyze(1, A, nil, False);
    D.Commit(1, A);
    R := D.Analyze(1, B, nil, False);
    AssertEquals('identical image: no dirty tile', 0, R.DirtyTiles);
    AssertFalse(R.FullRefresh);
  finally
    D.Free;
    A.Free;
    B.Free;
  end;
end;

procedure TTestDiff.TestSinglePixelChange;
var
  D: TKSDiffEngine;
  A: TKSImage;
  R: TKSDiffResult;
  S: TKSMonitorDiffState;
begin
  A := TKSImage.Create(640, 480);
  D := TKSDiffEngine.Create(kdmHashVerify, 64, 64);
  try
    KSFillPattern(A, 9);
    D.Analyze(1, A, nil, False);
    D.Commit(1, A);
    A.SetPixel(200, 130, A.GetPixel(200, 130) xor $00010101);
    R := D.Analyze(1, A, nil, False);
    AssertEquals(1, R.DirtyTiles);
    S := D.State(1);
    AssertEquals(1, S.Dirty[S.Grid.TileIndex(200 div 64, 130 div 64)]);
  finally
    D.Free;
    A.Free;
  end;
end;

procedure TTestDiff.TestBorderTileChange;
var
  D: TKSDiffEngine;
  A: TKSImage;
  R: TKSDiffResult;
  S: TKSMonitorDiffState;
begin
  A := TKSImage.Create(1920, 1080);
  D := TKSDiffEngine.Create(kdmHashVerify, 64, 64);
  try
    KSFillPattern(A, 2);
    D.Analyze(1, A, nil, False);
    D.Commit(1, A);
    A.SetPixel(1919, 1079, KSRGB(1, 2, 3));
    R := D.Analyze(1, A, nil, False);
    AssertEquals(1, R.DirtyTiles);
    S := D.State(1);
    AssertEquals(1, S.Dirty[S.Grid.TileIndex(29, 16)]);
  finally
    D.Free;
    A.Free;
  end;
end;

procedure TTestDiff.CheckMode(Mode: TKSDiffMode);
var
  D: TKSDiffEngine;
  A: TKSImage;
  R: TKSDiffResult;
  Rng: TKSRng;
  I: Integer;
begin
  A := TKSImage.Create(300, 200);
  D := TKSDiffEngine.Create(Mode, 16, 16);
  try
    Rng.Seed(Ord(Mode) + 11);
    KSFillPattern(A, 3);
    D.Analyze(1, A, nil, False);
    D.Commit(1, A);
    for I := 1 to 20 do
    begin
      R := D.Analyze(1, A, nil, False);
      AssertEquals('unchanged', 0, R.DirtyTiles);
      D.Commit(1, A);
      A.SetPixel(Rng.Range(300), Rng.Range(200), KSRGB(Rng.Range(256), 7, 9));
      R := D.Analyze(1, A, nil, False);
      AssertTrue('change detected (or identical value)', R.DirtyTiles <= 1);
      D.Commit(1, A);
    end;
  finally
    D.Free;
    A.Free;
  end;
end;

procedure TTestDiff.TestModes;
begin
  CheckMode(kdmHashOnly);
  CheckMode(kdmHashVerify);
  CheckMode(kdmDirectCompare);
end;

procedure TTestDiff.TestHintsRestrictAnalysis;
var
  D: TKSDiffEngine;
  A: TKSImage;
  R: TKSDiffResult;
  Hints: TKSRectArray;
begin
  A := TKSImage.Create(640, 480);
  D := TKSDiffEngine.Create(kdmHashVerify, 64, 64);
  try
    KSFillPattern(A, 4);
    D.Analyze(1, A, nil, False);
    D.Commit(1, A);
    A.FillRect(TKSRect.Make(10, 10, 5, 5), KSRGB(255, 0, 0));      // tile (0,0)
    A.FillRect(TKSRect.Make(300, 300, 5, 5), KSRGB(0, 255, 0));    // tile (4,4)
    SetLength(Hints, 1);
    Hints[0] := TKSRect.Make(0, 0, 20, 20);
    R := D.Analyze(1, A, Hints, True);
    AssertEquals('only hinted tile examined', 1, R.DirtyTiles);
    { without commit, full scan finds both }
    R := D.Analyze(1, A, nil, False);
    AssertEquals(2, R.DirtyTiles);
    { empty valid hint list = nothing changed }
    D.Commit(1, A);
    R := D.Analyze(1, A, nil, True);
    AssertEquals(0, R.DirtyTiles);
  finally
    D.Free;
    A.Free;
  end;
end;

procedure TTestDiff.TestResolutionChangeForcesFull;
var
  D: TKSDiffEngine;
  A: TKSImage;
  R: TKSDiffResult;
begin
  A := TKSImage.Create(640, 480);
  D := TKSDiffEngine.Create(kdmHashVerify, 64, 64);
  try
    KSFillPattern(A, 4);
    D.Analyze(1, A, nil, False);
    D.Commit(1, A);
    A.SetSize(800, 600);
    KSFillPattern(A, 4);
    R := D.Analyze(1, A, nil, True);
    AssertTrue(R.FullRefresh);
    AssertEquals(13 * 10, R.DirtyTiles);
    D.Commit(1, A);
    D.SetTileSize(32, 32);
    R := D.Analyze(1, A, nil, True);
    AssertTrue('tile size change forces full', R.FullRefresh);
  finally
    D.Free;
    A.Free;
  end;
end;

procedure TTestDiff.TestUncommittedChangesAccumulate;
var
  D: TKSDiffEngine;
  A: TKSImage;
  R: TKSDiffResult;
begin
  A := TKSImage.Create(256, 256);
  D := TKSDiffEngine.Create(kdmHashVerify, 64, 64);
  try
    KSFillPattern(A, 4);
    D.Analyze(1, A, nil, False);
    D.Commit(1, A);
    A.SetPixel(1, 1, KSRGB(1, 1, 1));
    D.Analyze(1, A, nil, False);    // not committed (frame not sent)
    A.SetPixel(200, 200, KSRGB(1, 1, 1));
    R := D.Analyze(1, A, nil, False);
    AssertEquals('both changes reported against last sent frame', 2, R.DirtyTiles);
  finally
    D.Free;
    A.Free;
  end;
end;

procedure TTestDiff.TestHashSensitivity;
var
  A: TKSImage;
  H0, H1: QWord;
  X, Y, Bit: Integer;
begin
  A := TKSImage.Create(64, 64);
  try
    KSFillPattern(A, 77);
    H0 := KSHashTile(A.Data, 64 * 4, 64, A.Stride);
    for Y := 0 to 63 do
      for X := 0 to 63 do
        for Bit := 0 to 2 do
        begin
          A.PixelPtr(X, Y)[Bit] := A.PixelPtr(X, Y)[Bit] xor 1;
          H1 := KSHashTile(A.Data, 64 * 4, 64, A.Stride);
          A.PixelPtr(X, Y)[Bit] := A.PixelPtr(X, Y)[Bit] xor 1;
          if H1 = H0 then
            Fail(Format('hash insensitive to bit change at %d,%d', [X, Y]));
        end;
    AssertEquals('restored', H0, KSHashTile(A.Data, 64 * 4, 64, A.Stride));
  finally
    A.Free;
  end;
end;

{ TTestRegions }

procedure TTestRegions.CheckCoverage(const Grid: TKSTileGrid; const Dirty: TKSDirtyMap;
  const Rects: TKSRectArray);
var
  I, J: Integer;
  T: TKSRect;
  Covered: Boolean;
  Mon: TKSRect;
begin
  Mon := TKSRect.Make(0, 0, Grid.MonitorWidth, Grid.MonitorHeight);
  for J := 0 to High(Rects) do
    AssertTrue('rect inside monitor ' + Rects[J].ToString, Mon.ContainsRect(Rects[J]));
  for I := 0 to Grid.TileCount - 1 do
    if Dirty[I] <> 0 then
    begin
      T := Grid.TileRectByIndex(I);
      Covered := False;
      for J := 0 to High(Rects) do
        if Rects[J].ContainsRect(T) then
          Covered := True;
      AssertTrue('dirty tile covered ' + T.ToString, Covered);
    end;
end;

procedure TTestRegions.TestStrategiesCoverDirtyTiles;
var
  G: TKSTileGrid;
  D: TKSDirtyMap;
  O: TKSRegionOptions;
  Rng: TKSRng;
  Iter, I: Integer;
  S: TKSRegionStrategy;
begin
  Rng.Seed(42);
  for Iter := 1 to 50 do
  begin
    G.Init(1, 100 + Rng.Range(2000), 100 + Rng.Range(1200), 16 shl Rng.Range(4), 16 shl Rng.Range(4));
    SetLength(D, G.TileCount);
    for I := 0 to High(D) do
      if Rng.Range(100) < 15 then D[I] := 1 else D[I] := 0;
    for S := Low(TKSRegionStrategy) to High(TKSRegionStrategy) do
    begin
      O := TKSRegionOptions.Default;
      O.Strategy := S;
      CheckCoverage(G, D, KSBuildRegions(G, D, O));
    end;
  end;
end;

procedure TTestRegions.TestTilesStrategyCount;
var
  G: TKSTileGrid;
  D: TKSDirtyMap;
  O: TKSRegionOptions;
  R: TKSRectArray;
begin
  G.Init(1, 640, 480, 64, 64);
  SetLength(D, G.TileCount);
  FillChar(D[0], Length(D), 0);
  D[0] := 1; D[5] := 1; D[G.TileCount - 1] := 1;
  O := TKSRegionOptions.Default;
  O.Strategy := krsTiles;
  R := KSBuildRegions(G, D, O);
  AssertEquals(3, Length(R));
end;

procedure TTestRegions.TestRunsMergeBlock;
var
  G: TKSTileGrid;
  D: TKSDirtyMap;
  O: TKSRegionOptions;
  R: TKSRectArray;
  X, Y: Integer;
begin
  G.Init(1, 640, 480, 64, 64);
  SetLength(D, G.TileCount);
  FillChar(D[0], Length(D), 0);
  for Y := 2 to 4 do
    for X := 3 to 6 do
      D[G.TileIndex(X, Y)] := 1;
  O := TKSRegionOptions.Default;
  O.Strategy := krsTileRuns;
  R := KSBuildRegions(G, D, O);
  AssertEquals('block of tiles = 1 rect', 1, Length(R));
  AssertEquals(3 * 64, R[0].X);
  AssertEquals(2 * 64, R[0].Y);
  AssertEquals(4 * 64, R[0].Width);
  AssertEquals(3 * 64, R[0].Height);
end;

procedure TTestRegions.TestMergedRectsReducesCount;
var
  G: TKSTileGrid;
  D: TKSDirtyMap;
  O: TKSRegionOptions;
  RT, RM: TKSRectArray;
  X, Y: Integer;
begin
  G.Init(1, 1024, 768, 16, 16);
  SetLength(D, G.TileCount);
  FillChar(D[0], Length(D), 0);
  { a line of small changes with one-tile gaps (e.g. a text cursor
    and characters being typed): cheaper as a single rectangle }
  Y := 10;
  X := 10;
  while X <= 22 do
  begin
    D[G.TileIndex(X, Y)] := 1;
    Inc(X, 2);
  end;
  { a distant tile must stay separate }
  D[G.TileIndex(60, 45)] := 1;
  O := TKSRegionOptions.Default;
  O.Strategy := krsTileRuns;
  RT := KSBuildRegions(G, D, O);
  O.Strategy := krsMergedRects;
  RM := KSBuildRegions(G, D, O);
  AssertTrue(Format('merged (%d) < runs (%d)', [Length(RM), Length(RT)]), Length(RM) < Length(RT));
  AssertEquals('cluster + distant tile', 2, Length(RM));
  CheckCoverage(G, D, RM);
end;

procedure TTestRegions.TestMaxRectsFallback;
var
  G: TKSTileGrid;
  D: TKSDirtyMap;
  O: TKSRegionOptions;
  R: TKSRectArray;
  I: Integer;
begin
  G.Init(1, 1024, 1024, 16, 16);
  SetLength(D, G.TileCount);
  for I := 0 to High(D) do
    D[I] := Ord(I mod 3 = 0);
  O := TKSRegionOptions.Default;
  O.Strategy := krsTiles;
  O.MaxRectsPerMonitor := 100;
  R := KSBuildRegions(G, D, O);
  AssertEquals('bounding box fallback', 1, Length(R));
  CheckCoverage(G, D, R);
end;

procedure TTestRegions.TestSplitLargeRects;
var
  Src, R: TKSRectArray;
  Area: Int64;
  I: Integer;
begin
  SetLength(Src, 2);
  Src[0] := TKSRect.Make(0, 0, 1920, 1080);
  Src[1] := TKSRect.Make(5, 5, 10, 10);
  R := KSSplitLargeRects(Src, 100000);
  Area := 0;
  for I := 0 to High(R) do
  begin
    AssertTrue(R[I].Area <= 100000);
    Inc(Area, R[I].Area);
  end;
  AssertEquals(Int64(1920) * 1080 + 100, Area);
end;

{ TTestMonitors }

procedure TTestMonitors.TestVirtualBoundsNegative;
var
  L: TKSMonitorLayout;
  M: TKSMonitorInfoArray;
  B: TKSRect;
begin
  SetLength(M, 3);
  M[0] := KSMonitor(1, 0, 0, 1920, 1080, True);
  M[1] := KSMonitor(2, -1280, 100, 1280, 1024);
  M[2] := KSMonitor(3, 400, -900, 1600, 900);
  L := TKSMonitorLayout.Create(M);
  try
    B := L.VirtualBounds;
    AssertEquals(-1280, B.X);
    AssertEquals(-900, B.Y);
    AssertEquals(2000 + 1280, B.Width);
    AssertEquals(1124 + 900, B.Height);
    AssertEquals(0, L.PrimaryIndex);
  finally
    L.Free;
  end;
end;

procedure TTestMonitors.TestCompareLayouts;
var
  A, B: TKSMonitorInfoArray;
  C: TKSLayoutChanges;
begin
  SetLength(A, 2);
  A[0] := KSMonitor(1, 0, 0, 1920, 1080, True);
  A[1] := KSMonitor(2, 1920, 0, 1280, 1024);
  B := Copy(A);
  AssertTrue(KSCompareLayouts(A, B) = []);
  B[1].Width := 1600;
  C := KSCompareLayouts(A, B);
  AssertTrue(klcResolutionChanged in C);
  B := Copy(A);
  B[1].PositionX := -1280;
  AssertTrue(klcPositionChanged in KSCompareLayouts(A, B));
  SetLength(B, 1);
  AssertTrue(klcMonitorRemoved in KSCompareLayouts(A, B));
  AssertTrue(klcMonitorAdded in KSCompareLayouts(B, A));
  B := Copy(A);
  B[0].Orientation := koPortrait;
  AssertTrue(klcOrientationChanged in KSCompareLayouts(A, B));
end;

procedure TTestMonitors.TestValidation;
var
  M: TKSMonitorInfoArray;
  Raised: Boolean;
begin
  SetLength(M, 2);
  M[0] := KSMonitor(1, 0, 0, 100, 100);
  M[1] := KSMonitor(1, 100, 0, 100, 100);
  Raised := False;
  try
    KSValidateMonitors(M);
  except
    on EKorgScreen do Raised := True;
  end;
  AssertTrue('duplicate IDs rejected', Raised);
end;

procedure TTestMonitors.TestUniqueIDs;
var
  M: TKSMonitorInfoArray;
begin
  SetLength(M, 3);
  M[0] := KSMonitor(5, 0, 0, 10, 10);
  M[1] := KSMonitor(5, 10, 0, 10, 10);
  M[2] := KSMonitor(6, 20, 0, 10, 10);
  KSMakeIDsUnique(M);
  KSValidateMonitors(M);
  AssertEquals(5, M[0].MonitorID);
  AssertEquals(KSStableID('DP-1'), KSStableID('DP-1'));
  AssertTrue(KSStableID('DP-1') <> KSStableID('DP-2'));
end;

{ TTestChecksums }

procedure TTestChecksums.TestCRC32KnownVectors;
var
  S: AnsiString;
begin
  S := '123456789';
  AssertEquals('CRC32("123456789")', LongWord($CBF43926), KSCRC32Of(@S[1], Length(S)));
  S := 'The quick brown fox jumps over the lazy dog';
  AssertEquals(LongWord($414FA339), KSCRC32Of(@S[1], Length(S)));
  AssertEquals(LongWord(0), KSCRC32Of(nil, 0));
end;

procedure TTestChecksums.TestCRC32Incremental;
var
  Buf: array[0..9999] of Byte;
  I: Integer;
  C: LongWord;
begin
  for I := 0 to High(Buf) do
    Buf[I] := (I * 7 + 3) and $FF;
  C := KSCRC32(0, @Buf[0], 3333);
  C := KSCRC32(C, @Buf[3333], 10000 - 3333);
  AssertEquals(KSCRC32Of(@Buf[0], 10000), C);
end;

initialization
  RegisterTest(TTestTiles);
  RegisterTest(TTestDiff);
  RegisterTest(TTestRegions);
  RegisterTest(TTestMonitors);
  RegisterTest(TTestChecksums);

end.
