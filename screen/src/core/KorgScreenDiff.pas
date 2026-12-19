{ KorgScreenLibrary - change detection.

  TKSDiffEngine keeps, for every monitor, the state of the LAST EMITTED
  frame (tile hashes and, depending on the mode, a reference copy of the
  pixels). Analyze compares a new capture against that reference and
  produces a dirty map (one byte per tile). Commit makes the analyzed
  frame the new reference; it is called only when the frame has really
  been encoded and queued. If a frame is analyzed but not emitted (e.g.
  backpressure), nothing is lost: the next Analyze compares against the
  same reference and reports the union of all changes.

  Algorithm per tile (kdmHashVerify):
    1. hash := KSHashTile(tile pixels)
    2. hash <> stored hash  -> modified (no pixel comparison needed:
       different hashes always mean different content)
    3. hash = stored hash   -> compare pixels with the reference copy;
       a mismatch is a hash collision (counted) and the tile is modified.
  kdmHashOnly skips step 3 and needs no reference copy (8 bytes/tile).
  kdmDirectCompare skips hashing.

  Hints (rectangles reported by the backend as possibly changed) limit the
  work to the tiles they touch. Tiles outside hints are considered
  unchanged, so backends must only report hints when they are complete. }
unit KorgScreenDiff;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenTiles,
  KorgScreenParallel;

type
  TKSDirtyMap = array of Byte;   // 1 = modified, index = TY*Cols+TX

  TKSMonitorDiffState = class
  private
    FGrid: TKSTileGrid;
    FRefHashes: array of QWord;   // hashes of the last emitted frame
    FNewHashes: array of QWord;   // hashes computed by the last Analyze
    FReference: TKSImage;         // pixels of the last emitted frame
    FValid: Boolean;              // reference exists (False = force full)
    FDirty: TKSDirtyMap;
    FDirtyCount: Integer;
    FCollisions: Integer;
    FHasPending: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    property Grid: TKSTileGrid read FGrid;
    property Dirty: TKSDirtyMap read FDirty;
    property DirtyCount: Integer read FDirtyCount;
    property Valid: Boolean read FValid;
  end;

  TKSDiffResult = record
    TotalTiles: Integer;
    DirtyTiles: Integer;
    Collisions: Integer;
    FullRefresh: Boolean;   // every tile reported (no reference / forced)
  end;

  TKSDiffEngine = class
  private
    FMode: TKSDiffMode;
    FTileWidth, FTileHeight: Integer;
    FStates: array of record
      ID: TKSMonitorID;
      State: TKSMonitorDiffState;
    end;
    FPool: TKSWorkerPool;
    { per-Analyze job context }
    FJobState: TKSMonitorDiffState;
    FJobImage: TKSImage;
    FJobMask: TKSDirtyMap;   // tiles to examine (nil = all)
    FJobCollisions: array of Integer;
    procedure AnalyzeRowJob(Index, Worker: Integer);
    function GetOrCreate(AID: TKSMonitorID): TKSMonitorDiffState;
  public
    constructor Create(AMode: TKSDiffMode; ATileWidth, ATileHeight: Integer;
      APool: TKSWorkerPool = nil);
    destructor Destroy; override;
    { Changes the tile size: every monitor is re-sent completely. }
    procedure SetTileSize(ATileWidth, ATileHeight: Integer);
    procedure SetMode(AMode: TKSDiffMode);
    { Forget everything: the next Analyze of every monitor is full. }
    procedure Reset;
    { Forget a single monitor. }
    procedure Invalidate(AID: TKSMonitorID);
    procedure RemoveMonitor(AID: TKSMonitorID);
    { Compares Image with the reference of monitor AID. Hints are in
      monitor coordinates; pass HintsValid=False to scan everything. }
    function Analyze(AID: TKSMonitorID; Image: TKSImage;
      const Hints: TKSRectArray; HintsValid: Boolean): TKSDiffResult;
    { Accepts the last Analyze of AID as the new reference. Image must be
      the same image passed to Analyze (unchanged). }
    procedure Commit(AID: TKSMonitorID; Image: TKSImage);
    function State(AID: TKSMonitorID): TKSMonitorDiffState;
    property Mode: TKSDiffMode read FMode;
    property TileWidth: Integer read FTileWidth;
    property TileHeight: Integer read FTileHeight;
  end;

implementation

uses
  KorgScreenCRC;

{ TKSMonitorDiffState }

constructor TKSMonitorDiffState.Create;
begin
  inherited Create;
  FReference := TKSImage.Create;
end;

destructor TKSMonitorDiffState.Destroy;
begin
  FReference.Free;
  inherited Destroy;
end;

{ TKSDiffEngine }

constructor TKSDiffEngine.Create(AMode: TKSDiffMode; ATileWidth,
  ATileHeight: Integer; APool: TKSWorkerPool);
begin
  inherited Create;
  KSValidateTileSize(ATileWidth, ATileHeight);
  FMode := AMode;
  FTileWidth := ATileWidth;
  FTileHeight := ATileHeight;
  FPool := APool;
end;

destructor TKSDiffEngine.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FStates) do
    FStates[I].State.Free;
  inherited Destroy;
end;

procedure TKSDiffEngine.SetTileSize(ATileWidth, ATileHeight: Integer);
begin
  KSValidateTileSize(ATileWidth, ATileHeight);
  if (ATileWidth = FTileWidth) and (ATileHeight = FTileHeight) then
    Exit;
  FTileWidth := ATileWidth;
  FTileHeight := ATileHeight;
  Reset;
end;

procedure TKSDiffEngine.SetMode(AMode: TKSDiffMode);
begin
  if AMode = FMode then
    Exit;
  FMode := AMode;
  Reset;
end;

procedure TKSDiffEngine.Reset;
var
  I: Integer;
begin
  for I := 0 to High(FStates) do
    FStates[I].State.FValid := False;
end;

procedure TKSDiffEngine.Invalidate(AID: TKSMonitorID);
var
  S: TKSMonitorDiffState;
begin
  S := State(AID);
  if S <> nil then
    S.FValid := False;
end;

procedure TKSDiffEngine.RemoveMonitor(AID: TKSMonitorID);
var
  I: Integer;
begin
  for I := 0 to High(FStates) do
    if FStates[I].ID = AID then
    begin
      FStates[I].State.Free;
      Delete(FStates, I, 1);
      Exit;
    end;
end;

function TKSDiffEngine.State(AID: TKSMonitorID): TKSMonitorDiffState;
var
  I: Integer;
begin
  for I := 0 to High(FStates) do
    if FStates[I].ID = AID then
      Exit(FStates[I].State);
  Result := nil;
end;

function TKSDiffEngine.GetOrCreate(AID: TKSMonitorID): TKSMonitorDiffState;
var
  N: Integer;
begin
  Result := State(AID);
  if Result = nil then
  begin
    Result := TKSMonitorDiffState.Create;
    N := Length(FStates);
    SetLength(FStates, N + 1);
    FStates[N].ID := AID;
    FStates[N].State := Result;
  end;
end;

{ Processes one row of tiles. Rows are independent, so they run in
  parallel; each worker writes only its own row of the dirty map. }
procedure TKSDiffEngine.AnalyzeRowJob(Index, Worker: Integer);
var
  S: TKSMonitorDiffState;
  TX, Idx: Integer;
  R: TKSRect;
  H: QWord;
  Changed: Boolean;
  Img: TKSImage;
begin
  S := FJobState;
  Img := FJobImage;
  for TX := 0 to S.FGrid.Cols - 1 do
  begin
    Idx := S.FGrid.TileIndex(TX, Index);
    if (FJobMask <> nil) and (FJobMask[Idx] = 0) then
    begin
      { Outside the hints: unchanged, keep the reference hash. }
      S.FDirty[Idx] := 0;
      S.FNewHashes[Idx] := S.FRefHashes[Idx];
      Continue;
    end;
    R := S.FGrid.TileRect(TX, Index);
    if not S.FValid then
    begin
      if FMode <> kdmDirectCompare then
        S.FNewHashes[Idx] := KSHashTile(Img.PixelPtr(R.X, R.Y), PtrInt(R.Width) * 4,
          R.Height, Img.Stride);
      S.FDirty[Idx] := 1;
      Continue;
    end;
    case FMode of
      kdmHashOnly:
        begin
          H := KSHashTile(Img.PixelPtr(R.X, R.Y), PtrInt(R.Width) * 4, R.Height, Img.Stride);
          S.FNewHashes[Idx] := H;
          Changed := H <> S.FRefHashes[Idx];
        end;
      kdmHashVerify:
        begin
          H := KSHashTile(Img.PixelPtr(R.X, R.Y), PtrInt(R.Width) * 4, R.Height, Img.Stride);
          S.FNewHashes[Idx] := H;
          if H <> S.FRefHashes[Idx] then
            Changed := True
          else
          begin
            Changed := not Img.RectEquals(S.FReference, R);
            if Changed then
              Inc(FJobCollisions[Worker]);
          end;
        end;
    else { kdmDirectCompare }
      Changed := not Img.RectEquals(S.FReference, R);
    end;
    if Changed then
      S.FDirty[Idx] := 1
    else
      S.FDirty[Idx] := 0;
  end;
end;

function TKSDiffEngine.Analyze(AID: TKSMonitorID; Image: TKSImage;
  const Hints: TKSRectArray; HintsValid: Boolean): TKSDiffResult;
var
  S: TKSMonitorDiffState;
  N, I, TX, TY, TX0, TY0, TX1, TY1, Workers: Integer;
begin
  Result := Default(TKSDiffResult);
  S := GetOrCreate(AID);
  if (S.FGrid.MonitorWidth <> Image.Width) or (S.FGrid.MonitorHeight <> Image.Height) or
    (S.FGrid.TileWidth <> FTileWidth) or (S.FGrid.TileHeight <> FTileHeight) or
    (S.FGrid.MonitorID <> AID) then
  begin
    { Resolution or tile size changed: new grid, full refresh. }
    S.FGrid.Init(AID, Image.Width, Image.Height, FTileWidth, FTileHeight);
    S.FValid := False;
  end;
  N := S.FGrid.TileCount;
  if Length(S.FDirty) <> N then
  begin
    SetLength(S.FDirty, N);
    SetLength(S.FRefHashes, N);
    SetLength(S.FNewHashes, N);
    S.FValid := False;
  end;

  FJobMask := nil;
  if S.FValid and HintsValid then
  begin
    SetLength(FJobMask, N);
    FillChar(FJobMask[0], N, 0);
    for I := 0 to High(Hints) do
      if S.FGrid.TilesInRect(Hints[I], TX0, TY0, TX1, TY1) then
        for TY := TY0 to TY1 do
          for TX := TX0 to TX1 do
            FJobMask[S.FGrid.TileIndex(TX, TY)] := 1;
  end;

  FJobState := S;
  FJobImage := Image;
  if FPool <> nil then
    Workers := FPool.WorkerCount
  else
    Workers := 1;
  SetLength(FJobCollisions, Workers);
  for I := 0 to Workers - 1 do
    FJobCollisions[I] := 0;
  if FPool <> nil then
    FPool.ParallelFor(S.FGrid.Rows, @AnalyzeRowJob)
  else
    for I := 0 to S.FGrid.Rows - 1 do
      AnalyzeRowJob(I, 0);

  Result.FullRefresh := not S.FValid;
  Result.TotalTiles := N;
  S.FDirtyCount := 0;
  for I := 0 to N - 1 do
    Inc(S.FDirtyCount, S.FDirty[I]);
  S.FCollisions := 0;
  for I := 0 to Workers - 1 do
    Inc(S.FCollisions, FJobCollisions[I]);
  Result.DirtyTiles := S.FDirtyCount;
  Result.Collisions := S.FCollisions;
  S.FHasPending := True;
  FJobState := nil;
  FJobImage := nil;
end;

procedure TKSDiffEngine.Commit(AID: TKSMonitorID; Image: TKSImage);
var
  S: TKSMonitorDiffState;
  I: Integer;
  R: TKSRect;
  Tmp: array of QWord;
begin
  S := State(AID);
  if (S = nil) or not S.FHasPending then
    raise EKorgScreen.Create('TKSDiffEngine.Commit without Analyze');
  if FMode <> kdmHashOnly then
  begin
    if (not S.FValid) or (S.FReference.Width <> Image.Width) or
      (S.FReference.Height <> Image.Height) then
      S.FReference.Assign(Image)
    else
      for I := 0 to S.FGrid.TileCount - 1 do
        if S.FDirty[I] <> 0 then
        begin
          R := S.FGrid.TileRectByIndex(I);
          S.FReference.CopyRectFrom(Image, R, R.X, R.Y);
        end;
  end
  else if S.FReference.Width <> 0 then
    S.FReference.SetSize(0, 0);
  { swap hash arrays }
  Tmp := S.FRefHashes;
  S.FRefHashes := S.FNewHashes;
  S.FNewHashes := Tmp;
  S.FValid := True;
  S.FHasPending := False;
end;

end.
