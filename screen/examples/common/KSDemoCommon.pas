{ Shared code for the KorgScreenLibrary demos (no LCL):
  * TKSSyntheticDesktop - animated fake desktop on a TKSImageCaptureBackend
    (moving window, typing text, progress bar, photo area), used when no
    native backend exists and for exact verification of reconstruction.
  * TKSStreamFileWriter/Reader - "transport" through a binary file:
      header  "KSRS" u8 version(1) u8[3] reserved
      records u32 length (LE) + message bytes
    Simulates the external communication library without any network. }
unit KSDemoCommon;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, KorgScreenTypes, KorgScreenBuffer, KorgScreenCapture;

type
  TKSSyntheticDesktop = class
  private
    FBackend: TKSImageCaptureBackend;
    FFrame: Integer;
    FSeed: QWord;
    function Rnd(N: Integer): Integer;
    procedure Change(AID: TKSMonitorID; const R: TKSRect; Color: LongWord);
  public
    { Creates the backend (owned by the caller / manager afterwards). }
    constructor Create(const AMonitors: TKSMonitorInfoArray);
    procedure Step;
    property Backend: TKSImageCaptureBackend read FBackend;
    property FrameNumber: Integer read FFrame;
  end;

  TKSStreamFileWriter = class
  private
    FStream: TFileStream;
    FCount: Integer;
  public
    constructor Create(const AFileName: string);
    destructor Destroy; override;
    procedure Write(Data: PByte; Size: Integer);
    property Count: Integer read FCount;
  end;

  TKSStreamFileReader = class
  private
    FStream: TFileStream;
  public
    constructor Create(const AFileName: string);
    destructor Destroy; override;
    { False at end of file. Raises on a malformed record. }
    function Next(out Msg: TBytes): Boolean;
    procedure Rewind;
  end;

function KSDemoSingleLayout: TKSMonitorInfoArray;
{ Three monitors, one left of and one above the primary (negative
  coordinates), different resolutions, one in portrait orientation. }
function KSDemoMultiLayout: TKSMonitorInfoArray;

implementation

const
  FileMagic: array[0..3] of Byte = (Ord('K'), Ord('S'), Ord('R'), Ord('S'));

function KSDemoSingleLayout: TKSMonitorInfoArray;
begin
  SetLength(Result, 1);
  Result[0] := KSMonitor(1, 0, 0, 1280, 720, True, 'synthetic');
end;

function KSDemoMultiLayout: TKSMonitorInfoArray;
begin
  SetLength(Result, 3);
  Result[0] := KSMonitor(1, 0, 0, 1280, 720, True, 'center');
  Result[1] := KSMonitor(2, -1024, 120, 1024, 768, False, 'left');
  Result[2] := KSMonitor(3, 1280, -300, 600, 1024, False, 'portrait');
  Result[2].Orientation := koPortrait;
end;

{ TKSSyntheticDesktop }

constructor TKSSyntheticDesktop.Create(const AMonitors: TKSMonitorInfoArray);
var
  I, X, Y: Integer;
  Img: TKSImage;
begin
  inherited Create;
  FSeed := 88172645463325252;
  FBackend := TKSImageCaptureBackend.Create;
  FBackend.SetMonitors(AMonitors);
  for I := 0 to High(AMonitors) do
  begin
    Img := FBackend.MonitorImage(AMonitors[I].MonitorID);
    for Y := 0 to Img.Height - 1 do
      for X := 0 to Img.Width - 1 do
        Img.SetPixel(X, Y, KSRGB(30 + (Y * 60) div Img.Height, 60 + (X * 40) div Img.Width,
          110 + I * 40));
    Img.FillRect(TKSRect.Make(0, Img.Height - 32, Img.Width, 32), KSRGB(40, 40, 48)); // task bar
    Img.FillRect(TKSRect.Make(60, 60, Img.Width div 2, Img.Height div 2), KSRGB(236, 236, 236));
    Img.FillRect(TKSRect.Make(60, 60, Img.Width div 2, 24), KSRGB(50, 90, 170));
    FBackend.MarkAllChanged(AMonitors[I].MonitorID);
  end;
end;

function TKSSyntheticDesktop.Rnd(N: Integer): Integer;
begin
  FSeed := FSeed xor (FSeed shl 13);
  FSeed := FSeed xor (FSeed shr 7);
  FSeed := FSeed xor (FSeed shl 17);
  Result := Integer(FSeed mod QWord(N));
end;

procedure TKSSyntheticDesktop.Change(AID: TKSMonitorID; const R: TKSRect; Color: LongWord);
var
  Img: TKSImage;
begin
  Img := FBackend.MonitorImage(AID);
  Img.FillRect(R, Color);
  FBackend.MarkChanged(AID, R);
end;

procedure TKSSyntheticDesktop.Step;
var
  M: TKSMonitorInfoArray;
  Img: TKSImage;
  ID: TKSMonitorID;
  X, Y, I, W: Integer;
  R: TKSRect;
begin
  Inc(FFrame);
  M := FBackend.GetMonitors;
  ID := M[0].MonitorID;
  Img := FBackend.MonitorImage(ID);
  { typing: one "character" per frame inside the window }
  W := Img.Width div 2 - 40;
  X := 80 + ((FFrame * 9) mod W);
  Y := 100 + ((FFrame * 9) div W mod 12) * 18;
  Change(ID, TKSRect.Make(X, Y, 7, 12), KSRGB(Rnd(80), Rnd(80), Rnd(80)));
  { progress bar }
  Change(ID, TKSRect.Make(80, Img.Height div 2 + 30, (FFrame * 3) mod (Img.Width div 2 - 40), 10),
    KSRGB(60, 170, 80));
  { clock in the task bar }
  Change(ID, TKSRect.Make(Img.Width - 70, Img.Height - 24, 60, 16),
    KSRGB(40 + FFrame mod 50, 40, 48));
  { a small "video" area updated every frame on the last monitor }
  ID := M[High(M)].MonitorID;
  Img := FBackend.MonitorImage(ID);
  R := TKSRect.Make(Img.Width div 4, Img.Height div 4, 160, 120).Intersect(Img.BoundsRect);
  for Y := R.Y to R.Bottom - 1 do
    for X := R.X to R.Right - 1 do
      Img.SetPixel(X, Y, KSRGB((X + FFrame * 4) and $FF, (Y + FFrame * 2) and $FF,
        ((X xor Y) + FFrame) and $FF));
  FBackend.MarkChanged(ID, R);
  { occasionally a moving window on a random monitor }
  if FFrame mod 15 = 0 then
  begin
    I := Rnd(Length(M));
    Img := FBackend.MonitorImage(M[I].MonitorID);
    R := TKSRect.Make(Rnd(Img.Width - 100), Rnd(Img.Height - 100), 60 + Rnd(200), 40 + Rnd(150));
    Change(M[I].MonitorID, R, KSRGB(Rnd(256), Rnd(256), Rnd(256)));
  end;
end;

{ TKSStreamFileWriter }

constructor TKSStreamFileWriter.Create(const AFileName: string);
var
  Hdr: array[0..7] of Byte;
begin
  inherited Create;
  FStream := TFileStream.Create(AFileName, fmCreate);
  FillChar(Hdr, SizeOf(Hdr), 0);
  Move(FileMagic[0], Hdr[0], 4);
  Hdr[4] := 1;
  FStream.WriteBuffer(Hdr, SizeOf(Hdr));
end;

destructor TKSStreamFileWriter.Destroy;
begin
  FStream.Free;
  inherited Destroy;
end;

procedure TKSStreamFileWriter.Write(Data: PByte; Size: Integer);
var
  L: array[0..3] of Byte;
begin
  L[0] := Size and $FF;
  L[1] := (Size shr 8) and $FF;
  L[2] := (Size shr 16) and $FF;
  L[3] := (Size shr 24) and $FF;
  FStream.WriteBuffer(L, 4);
  FStream.WriteBuffer(Data^, Size);
  Inc(FCount);
end;

{ TKSStreamFileReader }

constructor TKSStreamFileReader.Create(const AFileName: string);
var
  Hdr: array[0..7] of Byte;
begin
  inherited Create;
  FStream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  if (FStream.Read(Hdr, 8) <> 8) or (CompareByte(Hdr[0], FileMagic[0], 4) <> 0) or (Hdr[4] <> 1) then
    raise EKorgScreen.Create('Not a KorgScreen stream file');
end;

destructor TKSStreamFileReader.Destroy;
begin
  FStream.Free;
  inherited Destroy;
end;

function TKSStreamFileReader.Next(out Msg: TBytes): Boolean;
var
  L: array[0..3] of Byte;
  Size: LongWord;
begin
  Msg := nil;
  if FStream.Read(L, 4) <> 4 then
    Exit(False);
  Size := L[0] or (LongWord(L[1]) shl 8) or (LongWord(L[2]) shl 16) or (LongWord(L[3]) shl 24);
  if Size > 256 * 1024 * 1024 then
    raise EKorgScreen.Create('Corrupted stream file');
  SetLength(Msg, Size);
  if (Size > 0) and (FStream.Read(Msg[0], Size) <> Integer(Size)) then
    raise EKorgScreen.Create('Truncated stream file');
  Result := True;
end;

procedure TKSStreamFileReader.Rewind;
begin
  FStream.Position := 8;
end;

end.
