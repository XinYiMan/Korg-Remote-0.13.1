{ KorgScreenLibrary - from modified tiles to rectangles.

  Strategies (TKSRegionStrategy):
   A krsTiles        one rectangle per modified tile.
   B krsTileRuns     horizontal runs of modified tiles in a row; runs with
                     identical horizontal span in consecutive rows are
                     merged vertically.
   C krsMergedRects  starts from B and greedily merges two rectangles when
                     the cost of the union is not higher than the cost of
                     sending them separately (plus a tolerance):
                       cost(r) = RectOverheadBytes + area(r) * BytesPerPixel
                     so close regions are merged and distant ones are not.

  Safety valve: when a monitor yields more than MaxRectsPerMonitor
  rectangles, they are replaced by their bounding box.

  KSSplitLargeRects then cuts rectangles larger than MaxRectPixels into
  horizontal bands, which bounds the size of one update block and allows
  parallel encoding. }
unit KorgScreenRegions;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenTiles, KorgScreenDiff;

type
  TKSRegionOptions = record
    Strategy: TKSRegionStrategy;
    RectOverheadBytes: Integer;   // serialized block header + codec overhead
    BytesPerPixel: Integer;       // estimated encoded bytes per pixel
    MergeTolerancePercent: Integer; // accept unions up to this % more expensive
    MaxRectsPerMonitor: Integer;
    MaxRectPixels: Integer;       // 0 = no splitting
    class function Default: TKSRegionOptions; static;
  end;

{ Builds rectangles (monitor coordinates) from a dirty map. }
function KSBuildRegions(const Grid: TKSTileGrid; const Dirty: TKSDirtyMap;
  const Options: TKSRegionOptions): TKSRectArray;

function KSSplitLargeRects(const Rects: TKSRectArray; MaxPixels: Integer): TKSRectArray;

function KSRectsArea(const Rects: TKSRectArray): Int64;

implementation

class function TKSRegionOptions.Default: TKSRegionOptions;
begin
  Result.Strategy := krsMergedRects;
  { Overhead: block header (38 B) + codec stream framing + loss of
    compression efficiency on tiny blocks + per-rectangle work on the
    receiver. Pixels: ~1 byte/pixel after lossless compression of
    typical desktop content. }
  Result.RectOverheadBytes := 128;
  Result.BytesPerPixel := 1;
  Result.MergeTolerancePercent := 25;
  Result.MaxRectsPerMonitor := 512;
  Result.MaxRectPixels := 256 * 1024;
end;

function KSRectsArea(const Rects: TKSRectArray): Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Rects) do
    Inc(Result, Rects[I].Area);
end;

procedure AddRect(var A: TKSRectArray; var N: Integer; const R: TKSRect);
begin
  if N >= Length(A) then
    SetLength(A, N * 2 + 16);
  A[N] := R;
  Inc(N);
end;

function BuildTiles(const Grid: TKSTileGrid; const Dirty: TKSDirtyMap): TKSRectArray;
var
  N, I: Integer;
begin
  Result := nil;
  N := 0;
  for I := 0 to Grid.TileCount - 1 do
    if Dirty[I] <> 0 then
      AddRect(Result, N, Grid.TileRectByIndex(I));
  SetLength(Result, N);
end;

function BuildRuns(const Grid: TKSTileGrid; const Dirty: TKSDirtyMap): TKSRectArray;
type
  TRun = record
    TX0, TX1, TY0, TY1: Integer;
  end;
var
  Open, Next, Done: array of TRun;
  NOpen, NNext, NDone, TX, TY, Start, I: Integer;
  Merged: Boolean;
  N: Integer;
begin
  Open := nil; Next := nil; Done := nil;
  NOpen := 0; NDone := 0;
  SetLength(Done, 16);
  for TY := 0 to Grid.Rows - 1 do
  begin
    NNext := 0;
    SetLength(Next, Grid.Cols);
    TX := 0;
    while TX < Grid.Cols do
    begin
      if Dirty[Grid.TileIndex(TX, TY)] = 0 then
      begin
        Inc(TX);
        Continue;
      end;
      Start := TX;
      while (TX < Grid.Cols) and (Dirty[Grid.TileIndex(TX, TY)] <> 0) do
        Inc(TX);
      { Try to extend an open run from the previous row with the same span. }
      Merged := False;
      for I := 0 to NOpen - 1 do
        if (Open[I].TY1 = TY - 1) and (Open[I].TX0 = Start) and (Open[I].TX1 = TX - 1) then
        begin
          Next[NNext] := Open[I];
          Next[NNext].TY1 := TY;
          Open[I].TY1 := -2;  // consumed
          Merged := True;
          Break;
        end;
      if not Merged then
      begin
        Next[NNext].TX0 := Start;
        Next[NNext].TX1 := TX - 1;
        Next[NNext].TY0 := TY;
        Next[NNext].TY1 := TY;
      end;
      Inc(NNext);
    end;
    { Runs of the previous row that were not continued are finished. }
    for I := 0 to NOpen - 1 do
      if Open[I].TY1 <> -2 then
      begin
        if NDone >= Length(Done) then
          SetLength(Done, NDone * 2);
        Done[NDone] := Open[I];
        Inc(NDone);
      end;
    Open := Copy(Next, 0, NNext);
    NOpen := NNext;
  end;
  for I := 0 to NOpen - 1 do
  begin
    if NDone >= Length(Done) then
      SetLength(Done, NDone * 2);
    Done[NDone] := Open[I];
    Inc(NDone);
  end;
  SetLength(Result, NDone);
  N := 0;
  for I := 0 to NDone - 1 do
  begin
    Result[N] := Grid.SpanRect(Done[I].TX0, Done[I].TY0, Done[I].TX1, Done[I].TY1);
    Inc(N);
  end;
end;

function RectCost(const R: TKSRect; const O: TKSRegionOptions): Int64; inline;
begin
  Result := O.RectOverheadBytes + R.Area * O.BytesPerPixel;
end;

{ Greedy merge. O(n^2) per pass; n is bounded by MaxRectsPerMonitor
  (larger inputs fall back to the bounding box before reaching here). }
procedure MergeRects(var Rects: TKSRectArray; const O: TKSRegionOptions);
var
  I, J, N: Integer;
  U: TKSRect;
  Changed: Boolean;
  CostSep, CostUnion: Int64;
begin
  N := Length(Rects);
  repeat
    Changed := False;
    I := 0;
    while I < N do
    begin
      J := I + 1;
      while J < N do
      begin
        U := Rects[I].Union(Rects[J]);
        CostSep := RectCost(Rects[I], O) + RectCost(Rects[J], O);
        CostUnion := RectCost(U, O);
        if CostUnion * 100 <= CostSep * (100 + O.MergeTolerancePercent) then
        begin
          Rects[I] := U;
          Rects[J] := Rects[N - 1];
          Dec(N);
          Changed := True;
          { restart comparisons for the grown rectangle }
          J := I + 1;
          Continue;
        end;
        Inc(J);
      end;
      Inc(I);
    end;
  until not Changed;
  SetLength(Rects, N);
  { Merged rectangles may overlap only if a union covered another rect
    entirely; remove contained ones. }
  I := 0;
  while I < Length(Rects) do
  begin
    J := 0;
    Changed := False;
    while J < Length(Rects) do
    begin
      if (J <> I) and Rects[J].ContainsRect(Rects[I]) then
      begin
        Delete(Rects, I, 1);
        Changed := True;
        Break;
      end;
      Inc(J);
    end;
    if not Changed then
      Inc(I);
  end;
end;

function BoundingBox(const Rects: TKSRectArray): TKSRect;
var
  I: Integer;
begin
  Result := TKSRect.Make(0, 0, 0, 0);
  for I := 0 to High(Rects) do
    Result := Result.Union(Rects[I]);
end;

function KSBuildRegions(const Grid: TKSTileGrid; const Dirty: TKSDirtyMap;
  const Options: TKSRegionOptions): TKSRectArray;
begin
  if Length(Dirty) < Grid.TileCount then
    raise EKorgScreen.Create('Dirty map smaller than tile grid');
  case Options.Strategy of
    krsTiles:
      Result := BuildTiles(Grid, Dirty);
    krsTileRuns:
      Result := BuildRuns(Grid, Dirty);
  else
    begin
      Result := BuildRuns(Grid, Dirty);
      if Length(Result) <= Options.MaxRectsPerMonitor then
        MergeRects(Result, Options);
    end;
  end;
  if (Options.MaxRectsPerMonitor > 0) and (Length(Result) > Options.MaxRectsPerMonitor) then
  begin
    SetLength(Result, 1);
    Result[0] := BoundingBox(BuildTiles(Grid, Dirty));
  end;
end;

function KSSplitLargeRects(const Rects: TKSRectArray; MaxPixels: Integer): TKSRectArray;
var
  I, N, BandH, Y: Integer;
  R: TKSRect;
begin
  if MaxPixels <= 0 then
    Exit(Copy(Rects));
  Result := nil;
  N := 0;
  for I := 0 to High(Rects) do
  begin
    R := Rects[I];
    if R.Area <= MaxPixels then
    begin
      AddRect(Result, N, R);
      Continue;
    end;
    BandH := MaxPixels div R.Width;
    if BandH < 1 then
      BandH := 1;
    Y := R.Y;
    while Y < R.Bottom do
    begin
      if Y + BandH > R.Bottom then
        BandH := R.Bottom - Y;
      AddRect(Result, N, TKSRect.Make(R.X, Y, R.Width, BandH));
      Inc(Y, BandH);
    end;
  end;
  SetLength(Result, N);
end;

end.
