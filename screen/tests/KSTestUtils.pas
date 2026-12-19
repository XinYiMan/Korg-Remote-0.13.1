{ Shared helpers for the KorgScreenLibrary tests: deterministic random
  numbers, synthetic desktop-like images, a loopback "transport" that
  connects a TKSFrameProcessor to a TKorgScreenReceiver through plain
  byte buffers. }
unit KSTestUtils;

{$mode objfpc}{$H+}{$modeswitch advancedrecords}

interface

uses
  SysUtils, Classes, KorgScreenTypes, KorgScreenBuffer, KorgScreenEncoder,
  KorgScreenProcessor, KorgScreenReceiver, KorgScreenReconstructor;

type
  TKSRng = record
    State: QWord;
    procedure Seed(S: QWord);
    function Next: QWord;
    function Range(N: Integer): Integer;  // 0..N-1
  end;

  { Collects messages emitted by a processor. }
  TKSMessageCollector = class
  public
    Messages: array of TBytes;
    Infos: array of TKSMessageInfo;
    procedure Sink(Data: PByte; Size: PtrInt; const Info: TKSMessageInfo);
    procedure Clear;
    function Count: Integer;
    function TotalBytes: Int64;
  end;

{ Desktop-like content: background gradient, flat "windows", text-like
  noise and a photographic area. }
procedure KSFillPattern(Img: TKSImage; Seed: QWord);
{ Random modifications: Count rectangles (flat, noise or gradient). }
procedure KSRandomModify(Img: TKSImage; var Rng: TKSRng; Count: Integer; MaxSize: Integer = 120);
procedure KSDrawRect(Img: TKSImage; const R: TKSRect; Color: LongWord);

{ Applies all collected messages to the receiver; returns last result. }
function KSDeliver(C: TKSMessageCollector; R: TKorgScreenReceiver; ClearAfter: Boolean = True): TKSApplyResult;

function KSImagesEqual(A, B: TKSImage; out Msg: string): Boolean;

implementation

{$Q-}{$R-}  // the RNG and pattern generators use wrapping arithmetic

procedure TKSRng.Seed(S: QWord);
begin
  State := S xor QWord($9E3779B97F4A7C15);
  if State = 0 then
    State := 1;
end;

function TKSRng.Next: QWord;
begin
  State := State xor (State shl 13);
  State := State xor (State shr 7);
  State := State xor (State shl 17);
  Result := State;
end;

function TKSRng.Range(N: Integer): Integer;
begin
  if N <= 0 then
    Exit(0);
  Result := Integer(Next mod QWord(N));
end;

procedure TKSMessageCollector.Sink(Data: PByte; Size: PtrInt; const Info: TKSMessageInfo);
var
  N: Integer;
begin
  N := Length(Messages);
  SetLength(Messages, N + 1);
  SetLength(Infos, N + 1);
  SetLength(Messages[N], Size);
  Move(Data^, Messages[N][0], Size);
  Infos[N] := Info;
end;

procedure TKSMessageCollector.Clear;
begin
  Messages := nil;
  Infos := nil;
end;

function TKSMessageCollector.Count: Integer;
begin
  Result := Length(Messages);
end;

function TKSMessageCollector.TotalBytes: Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Messages) do
    Inc(Result, Length(Messages[I]));
end;

procedure KSDrawRect(Img: TKSImage; const R: TKSRect; Color: LongWord);
begin
  Img.FillRect(R, Color);
end;

procedure KSFillPattern(Img: TKSImage; Seed: QWord);
var
  X, Y, I: Integer;
  Rng: TKSRng;
  R: TKSRect;
begin
  Rng.Seed(Seed);
  for Y := 0 to Img.Height - 1 do
    for X := 0 to Img.Width - 1 do
      Img.SetPixel(X, Y, KSRGB((X * 255) div (Img.Width + 1), (Y * 255) div (Img.Height + 1),
        (Seed * 37) and $FF));
  for I := 1 to 6 do
  begin
    R := TKSRect.Make(Rng.Range(Img.Width), Rng.Range(Img.Height),
      20 + Rng.Range(Img.Width div 2), 20 + Rng.Range(Img.Height div 2));
    Img.FillRect(R, KSRGB(Rng.Range(256), Rng.Range(256), Rng.Range(256)));
  end;
  { text-like noise }
  for I := 1 to (Img.Width * Img.Height) div 50 do
    Img.SetPixel(Rng.Range(Img.Width), Rng.Range(Img.Height), KS_COLOR_BLACK);
end;

procedure KSRandomModify(Img: TKSImage; var Rng: TKSRng; Count: Integer; MaxSize: Integer);
var
  I, X, Y, Kind: Integer;
  R: TKSRect;
begin
  for I := 1 to Count do
  begin
    R := TKSRect.Make(Rng.Range(Img.Width), Rng.Range(Img.Height),
      1 + Rng.Range(MaxSize), 1 + Rng.Range(MaxSize));
    R := R.Intersect(Img.BoundsRect);
    if R.IsEmpty then
      Continue;
    Kind := Rng.Range(3);
    case Kind of
      0: Img.FillRect(R, KSRGB(Rng.Range(256), Rng.Range(256), Rng.Range(256)));
      1:
        for Y := R.Y to R.Bottom - 1 do
          for X := R.X to R.Right - 1 do
            Img.SetPixel(X, Y, KSRGB(Rng.Range(256), Rng.Range(256), Rng.Range(256)));
    else
      for Y := R.Y to R.Bottom - 1 do
        for X := R.X to R.Right - 1 do
          Img.SetPixel(X, Y, KSRGB(X and $FF, Y and $FF, (X + Y) and $FF));
    end;
  end;
end;

function KSDeliver(C: TKSMessageCollector; R: TKorgScreenReceiver; ClearAfter: Boolean): TKSApplyResult;
var
  I: Integer;
begin
  Result := karIgnored;
  for I := 0 to High(C.Messages) do
    Result := R.ApplyUpdate(C.Messages[I]);
  if ClearAfter then
    C.Clear;
end;

function KSImagesEqual(A, B: TKSImage; out Msg: string): Boolean;
var
  DX, DY: Integer;
begin
  Msg := '';
  if (A.Width <> B.Width) or (A.Height <> B.Height) then
  begin
    Msg := Format('size %dx%d <> %dx%d', [A.Width, A.Height, B.Width, B.Height]);
    Exit(False);
  end;
  Result := not A.FirstDifference(B, DX, DY);
  if not Result then
    Msg := Format('first difference at (%d,%d): %.8x <> %.8x',
      [DX, DY, A.GetPixel(DX, DY), B.GetPixel(DX, DY)]);
end;

end.
