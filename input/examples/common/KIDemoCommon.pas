{ Shared helpers of the KorgInputLibrary demos.

  TKIFileChannel is a deliberately trivial "transport": packets are
  appended to a file as [u32 little-endian length][bytes] and the other
  process polls the file. It shows that the library is transport
  independent and lets the two demos talk on the same machine (or through
  a shared folder) without any network code. The real application uses
  the Korg communication library instead. }
unit KIDemoCommon;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, KorgInputTypes;

type
  TKIPacketArray = array of TBytes;

  TKIFileChannel = class
  private
    FFileName: string;
    FReadPos: Int64;
  public
    constructor Create(const AFileName: string; ResetFile: Boolean);
    procedure Write(const Data: TBytes);
    { New complete packets since the last call. }
    function Poll: TKIPacketArray;
    property FileName: string read FFileName;
  end;

{ Synthetic remote layouts for the sender demo. }
function KIDemoLayout(Index: Integer): TKIMonitorInfoArray;
function KIDemoLayoutName(Index: Integer): string;
const
  KI_DEMO_LAYOUTS = 4;

function KIHex(const Data: TBytes; Max: Integer = 48): string;
function KIDefaultChannelDir: string;

implementation

constructor TKIFileChannel.Create(const AFileName: string; ResetFile: Boolean);
var
  F: TFileStream;
begin
  inherited Create;
  FFileName := AFileName;
  if ResetFile or not FileExists(AFileName) then
  begin
    F := TFileStream.Create(AFileName, fmCreate);
    F.Free;
  end;
  FReadPos := 0;
end;

procedure TKIFileChannel.Write(const Data: TBytes);
var
  F: TFileStream;
  L: LongWord;
  Hdr: array[0..3] of Byte;
begin
  L := Length(Data);
  Hdr[0] := L and $FF;
  Hdr[1] := (L shr 8) and $FF;
  Hdr[2] := (L shr 16) and $FF;
  Hdr[3] := L shr 24;
  F := TFileStream.Create(FFileName, fmOpenReadWrite or fmShareDenyNone);
  try
    F.Seek(0, soEnd);
    F.WriteBuffer(Hdr, 4);
    if L > 0 then
      F.WriteBuffer(Data[0], L);
  finally
    F.Free;
  end;
end;

function TKIFileChannel.Poll: TKIPacketArray;
var
  F: TFileStream;
  Hdr: array[0..3] of Byte;
  L: LongWord;
  B: TBytes;
begin
  Result := nil;
  if not FileExists(FFileName) then
    Exit;
  F := TFileStream.Create(FFileName, fmOpenRead or fmShareDenyNone);
  try
    if F.Size < FReadPos then
      FReadPos := 0;     // file truncated by the other side
    F.Position := FReadPos;
    while F.Size - F.Position >= 4 do
    begin
      F.ReadBuffer(Hdr, 4);
      L := Hdr[0] or (Hdr[1] shl 8) or (Hdr[2] shl 16) or (LongWord(Hdr[3]) shl 24);
      if (L > 1024 * 1024) or (F.Size - F.Position < L) then
        Break;       // incomplete packet: retry later
      SetLength(B, L);
      if L > 0 then
        F.ReadBuffer(B[0], L);
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := B;
      FReadPos := F.Position;
    end;
  finally
    F.Free;
  end;
end;

function KIDemoLayout(Index: Integer): TKIMonitorInfoArray;
begin
  Result := nil;
  case Index of
    0:
      begin
        SetLength(Result, 1);
        Result[0] := KIMonitor(1, 0, 0, 1920, 1080, True, 'single FullHD');
      end;
    1:
      begin
        { primary on the right, secondary on the LEFT (negative x), different heights }
        SetLength(Result, 2);
        Result[0] := KIMonitor(1, 0, 0, 2560, 1440, True, 'primary 1440p', 1.25);
        Result[1] := KIMonitor(2, -1920, 200, 1920, 1080, False, 'left 1080p');
      end;
    2:
      begin
        { three monitors: one ABOVE (negative y) and one portrait }
        SetLength(Result, 3);
        Result[0] := KIMonitor(1, 0, 0, 1920, 1080, True, 'primary');
        Result[1] := KIMonitor(2, 320, -1440, 2560, 1440, False, 'above 1440p', 1.5);
        Result[2] := KIMonitor(3, 1920, -400, 1080, 1920, False, 'portrait');
        Result[2].Orientation := kioPortrait;
      end;
  else
    { 4K at 200 % + small laptop panel below-left }
    SetLength(Result, 2);
    Result[0] := KIMonitor(1, 0, 0, 3840, 2160, True, '4K 200%', 2.0);
    Result[1] := KIMonitor(2, -1366, 2160, 1366, 768, False, 'laptop');
  end;
end;

function KIDemoLayoutName(Index: Integer): string;
begin
  case Index of
    0: Result := '1 monitor 1920x1080';
    1: Result := '2 monitors, secondary at negative X';
    2: Result := '3 monitors, above + portrait';
  else
    Result := '4K 200% + laptop below-left';
  end;
end;

function KIHex(const Data: TBytes; Max: Integer): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Data) do
  begin
    if I >= Max then
    begin
      Result := Result + Format('... (%d bytes)', [Length(Data)]);
      Exit;
    end;
    Result := Result + IntToHex(Data[I], 2) + ' ';
  end;
end;

function KIDefaultChannelDir: string;
begin
  Result := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'korginput-demo';
  ForceDirectories(Result);
  Result := IncludeTrailingPathDelimiter(Result);
end;

end.
