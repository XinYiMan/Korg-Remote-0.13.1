{ KorgScreenLibrary - image resampling with area averaging.

  Every destination pixel is the average of the source area it covers,
  with exact fractional coverage at the borders (box filter). Reductions
  keep thin lines and text readable, unlike nearest-neighbour sampling
  (StretchBlt COLORONCOLOR, most StretchDraw implementations), which drops
  whole rows and columns of pixels.

  The work is separable: a horizontal pass (source rows -> destination
  columns) into an intermediate buffer, then a vertical pass. Weights are
  integers (sum KS_SCALE_ONE per pixel). The scaler keeps the
  intermediate buffer between calls, so ScaleRect can update only the part
  of the destination that covers a modified source area.

  Not thread-safe: one scaler per thread. }
unit KorgScreenScale;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer;

const
  KS_SCALE_SHIFT = 12;
  KS_SCALE_ONE = 1 shl KS_SCALE_SHIFT;

type
  { contributions of the source pixels to each destination pixel, flat:
    destination pixel i reads Count[i] source pixels from First[i] with
    the weights W[Offset[i] .. Offset[i] + Count[i] - 1] }
  TKSScaleTable = record
    First, Count, Offset: array of Integer;
    W: array of Integer;
  end;

  TKSImageScaler = class
  private
    FSrcW, FSrcH, FDstW, FDstH: Integer;
    FCols: TKSScaleTable;      // per destination column
    FRows: TKSScaleTable;      // per destination row
    FMid: array of Byte;       // FSrcH rows x FDstW pixels x 4 (horizontal pass)
    FAcc: array of Integer;    // one destination row (vertical pass)
    procedure Prepare(ASrcW, ASrcH, ADstW, ADstH: Integer);
    procedure HorizontalRows(Src: TKSImage; ASrcY0, ASrcY1, ADstX0, ADstX1: Integer);
    procedure VerticalRect(Dst: TKSImage; const R: TKSRect);
  public
    { Dst becomes ADstW x ADstH, the whole image is computed. }
    procedure Scale(Src, Dst: TKSImage; ADstW, ADstH: Integer);
    { Recomputes only the destination rectangle covering ASrcRect (a
      modified area of Src, same size as at the last Scale). Returns the
      destination rectangle updated (empty when nothing). Falls back to
      Scale when the sizes changed. }
    function ScaleRect(Src, Dst: TKSImage; ADstW, ADstH: Integer; const ASrcRect: TKSRect): TKSRect;
    { Destination rectangle that depends on the source rectangle R. }
    function MapRect(const R: TKSRect): TKSRect;
  end;

{ Size reduced to APercent % (1..100), at least 1. }
function KSScaledLength(AFull, APercent: Integer): Integer;

implementation

function KSScaledLength(AFull, APercent: Integer): Integer;
begin
  if APercent >= 100 then Exit(AFull);
  if APercent < 1 then APercent := 1;
  Result := (Int64(AFull) * APercent + 50) div 100;
  if Result < 1 then Result := 1;
end;

{ Contributions of the source pixels [0, ASrc) to each destination pixel
  [0, ADst): destination pixel i covers [i * ASrc / ADst, (i+1) * ASrc / ADst). }
function BuildTable(ASrc, ADst: Integer): TKSScaleTable;
var
  I, J, N, Sum, Best, BestK, Total: Integer;
  A, B, Lo, Hi, Ov, Scale: Double;
begin
  Result := Default(TKSScaleTable);
  SetLength(Result.First, ADst);
  SetLength(Result.Count, ADst);
  SetLength(Result.Offset, ADst);
  SetLength(Result.W, ADst * (Trunc(ASrc / ADst) + 3));
  Scale := ASrc / ADst;
  Total := 0;
  for I := 0 to ADst - 1 do
  begin
    A := I * Scale;
    B := (I + 1) * Scale;
    if B > ASrc then B := ASrc;
    J := Trunc(A);
    if J >= ASrc then J := ASrc - 1;
    Result.First[I] := J;
    Result.Offset[I] := Total;
    N := 0;
    Sum := 0;
    Best := -1;
    BestK := Total;
    while (J < ASrc) and (J < B) do
    begin
      Lo := J;
      if Lo < A then Lo := A;
      Hi := J + 1;
      if Hi > B then Hi := B;
      Ov := Hi - Lo;
      if Ov > 0 then
      begin
        if Total + N >= Length(Result.W) then SetLength(Result.W, Length(Result.W) * 2 + 8);
        Result.W[Total + N] := Round(Ov / (B - A) * KS_SCALE_ONE);
        Inc(Sum, Result.W[Total + N]);
        if Result.W[Total + N] > Best then
        begin
          Best := Result.W[Total + N];
          BestK := Total + N;
        end;
        Inc(N);
      end
      else if N = 0 then
        Inc(Result.First[I]);
      Inc(J);
    end;
    if N = 0 then
    begin
      if Total >= Length(Result.W) then SetLength(Result.W, Length(Result.W) * 2 + 8);
      Result.W[Total] := KS_SCALE_ONE;
      N := 1;
      if Result.First[I] >= ASrc then Result.First[I] := ASrc - 1;
    end
    else
      Inc(Result.W[BestK], KS_SCALE_ONE - Sum); // exact sum: flat colours stay flat
    Result.Count[I] := N;
    Inc(Total, N);
  end;
end;

procedure TKSImageScaler.Prepare(ASrcW, ASrcH, ADstW, ADstH: Integer);
begin
  if (ASrcW = FSrcW) and (ASrcH = FSrcH) and (ADstW = FDstW) and (ADstH = FDstH) then Exit;
  FSrcW := ASrcW;
  FSrcH := ASrcH;
  FDstW := ADstW;
  FDstH := ADstH;
  FCols := BuildTable(ASrcW, ADstW);
  FRows := BuildTable(ASrcH, ADstH);
  FMid := nil;
  SetLength(FMid, PtrInt(ASrcH) * ADstW * 4);
  FAcc := nil;
  SetLength(FAcc, ADstW * 4);
end;

procedure TKSImageScaler.HorizontalRows(Src: TKSImage; ASrcY0, ASrcY1, ADstX0, ADstX1: Integer);
var
  Y, X, K, N, Wt: Integer;
  S, P, M: PByte;
  PW: PInteger;
  B, G, R, A: Integer;
  First, Count, Offset: PInteger;
begin
  First := @FCols.First[0];
  Count := @FCols.Count[0];
  Offset := @FCols.Offset[0];
  for Y := ASrcY0 to ASrcY1 - 1 do
  begin
    S := Src.ScanLine(Y);
    M := @FMid[(PtrInt(Y) * FDstW + ADstX0) * 4];
    for X := ADstX0 to ADstX1 - 1 do
    begin
      N := Count[X];
      P := S + First[X] * 4;
      if N = 1 then
        PLongWord(M)^ := PLongWord(P)^
      else
      begin
        PW := @FCols.W[Offset[X]];
        B := KS_SCALE_ONE div 2;
        G := B;
        R := B;
        A := B;
        for K := 0 to N - 1 do
        begin
          Wt := PW[K];
          Inc(B, P[0] * Wt);
          Inc(G, P[1] * Wt);
          Inc(R, P[2] * Wt);
          Inc(A, P[3] * Wt);
          Inc(P, 4);
        end;
        M[0] := B shr KS_SCALE_SHIFT;
        M[1] := G shr KS_SCALE_SHIFT;
        M[2] := R shr KS_SCALE_SHIFT;
        M[3] := A shr KS_SCALE_SHIFT;
      end;
      Inc(M, 4);
    end;
  end;
end;

procedure TKSImageScaler.VerticalRect(Dst: TKSImage; const R: TKSRect);
var
  Y, K, I, N, Wt, Len: Integer;
  D, P: PByte;
  Acc: PInteger;
begin
  Len := R.Width * 4;
  Acc := @FAcc[0];
  for Y := R.Y to R.Y + R.Height - 1 do
  begin
    D := Dst.ScanLine(Y) + R.X * 4;
    N := FRows.Count[Y];
    if N = 1 then
    begin
      Move(FMid[(PtrInt(FRows.First[Y]) * FDstW + R.X) * 4], D^, Len);
      Continue;
    end;
    for I := 0 to Len - 1 do
      Acc[I] := KS_SCALE_ONE div 2;
    for K := 0 to N - 1 do
    begin
      Wt := FRows.W[FRows.Offset[Y] + K];
      P := @FMid[(PtrInt(FRows.First[Y] + K) * FDstW + R.X) * 4];
      for I := 0 to Len - 1 do
        Inc(Acc[I], P[I] * Wt);
    end;
    for I := 0 to Len - 1 do
      D[I] := Acc[I] shr KS_SCALE_SHIFT;
  end;
end;

procedure TKSImageScaler.Scale(Src, Dst: TKSImage; ADstW, ADstH: Integer);
begin
  if (Src = nil) or Src.IsEmpty or (ADstW < 1) or (ADstH < 1) then Exit;
  Prepare(Src.Width, Src.Height, ADstW, ADstH);
  if (Dst.Width <> ADstW) or (Dst.Height <> ADstH) then
    Dst.SetSize(ADstW, ADstH);
  HorizontalRows(Src, 0, FSrcH, 0, FDstW);
  VerticalRect(Dst, TKSRect.Make(0, 0, FDstW, FDstH));
end;

function TKSImageScaler.MapRect(const R: TKSRect): TKSRect;
var
  X0, Y0, X1, Y1: Integer;
begin
  if (FSrcW = 0) or (FSrcH = 0) or (R.Width <= 0) or (R.Height <= 0) then
    Exit(TKSRect.Make(0, 0, 0, 0));
  // every destination pixel whose area touches R (one pixel of margin
  // for the rounding of the borders)
  X0 := (Int64(R.X) * FDstW) div FSrcW - 1;
  Y0 := (Int64(R.Y) * FDstH) div FSrcH - 1;
  X1 := (Int64(R.X + R.Width) * FDstW + FSrcW - 1) div FSrcW + 1;
  Y1 := (Int64(R.Y + R.Height) * FDstH + FSrcH - 1) div FSrcH + 1;
  if X0 < 0 then X0 := 0;
  if Y0 < 0 then Y0 := 0;
  if X1 > FDstW then X1 := FDstW;
  if Y1 > FDstH then Y1 := FDstH;
  if (X1 <= X0) or (Y1 <= Y0) then Exit(TKSRect.Make(0, 0, 0, 0));
  Result := TKSRect.Make(X0, Y0, X1 - X0, Y1 - Y0);
end;

function TKSImageScaler.ScaleRect(Src, Dst: TKSImage; ADstW, ADstH: Integer;
  const ASrcRect: TKSRect): TKSRect;
var
  D: TKSRect;
  SY0, SY1, Last: Integer;
begin
  Result := TKSRect.Make(0, 0, 0, 0);
  if (Src = nil) or Src.IsEmpty or (ADstW < 1) or (ADstH < 1) then Exit;
  if (Src.Width <> FSrcW) or (Src.Height <> FSrcH) or (ADstW <> FDstW) or (ADstH <> FDstH) or
     (Dst.Width <> ADstW) or (Dst.Height <> ADstH) then
  begin
    Scale(Src, Dst, ADstW, ADstH);
    Exit(TKSRect.Make(0, 0, ADstW, ADstH));
  end;
  D := MapRect(ASrcRect);
  if (D.Width <= 0) or (D.Height <= 0) then Exit;
  // source rows read by the destination rows of D
  SY0 := FRows.First[D.Y];
  Last := D.Y + D.Height - 1;
  SY1 := FRows.First[Last] + FRows.Count[Last];
  if SY1 > FSrcH then SY1 := FSrcH;
  HorizontalRows(Src, SY0, SY1, D.X, D.X + D.Width);
  VerticalRect(Dst, D);
  Result := D;
end;

end.
