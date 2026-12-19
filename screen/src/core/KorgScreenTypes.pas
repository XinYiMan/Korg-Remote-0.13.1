{ KorgScreenLibrary - basic types shared by every module.

  This unit has no dependencies on other library units. It defines
  geometry, monitor description, enumerations used on the wire (with
  explicit numeric values), exceptions and decoding limits. }
unit KorgScreenTypes;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils;

const
  KS_LIBRARY_VERSION = '1.0.0';

  { Tile size presets (pixels). Any size between KS_MIN_TILE_SIZE and
    KS_MAX_TILE_SIZE is accepted as a custom size. }
  KS_TILE_16  = 16;
  KS_TILE_32  = 32;
  KS_TILE_64  = 64;
  KS_TILE_128 = 128;
  KS_DEFAULT_TILE_SIZE = KS_TILE_64;
  KS_MIN_TILE_SIZE = 8;
  KS_MAX_TILE_SIZE = 1024;

  { Codec identifiers (one byte on the wire). Values are part of the
    protocol and must never be reassigned. }
  KS_CODEC_RAW  = 0;
  KS_CODEC_ZLIB = 1;
  KS_CODEC_ZSTD = 2;
  KS_CODEC_PNG  = 3;
  KS_CODEC_JPEG = 4;
  KS_CODEC_WEBP = 5;   // reserved
  KS_CODEC_AVIF = 6;   // reserved
  KS_CODEC_H264 = 16;  // reserved (stateful)
  KS_CODEC_H265 = 17;  // reserved (stateful)
  KS_CODEC_AV1  = 18;  // reserved (stateful)
  KS_CODEC_USER_FIRST = 128; // 128..254 free for application codecs
  KS_CODEC_NONE = 255;       // "no choice" marker, never on the wire

type
  EKorgScreen = class(Exception);
  { Raised by decoders on malformed / untrusted input. }
  EKSInvalidData = class(EKorgScreen);
  { Raised when input exceeds a configured limit. }
  EKSLimitExceeded = class(EKSInvalidData);
  EKSCaptureError = class(EKorgScreen);
  EKSBackendUnavailable = class(EKSCaptureError);

  TKSMonitorID = LongWord;
  TKSFrameID = QWord;
  TKSCodecID = Byte;

  { Rectangle with origin and size. Coordinates may be negative when
    expressed in virtual desktop space. }
  TKSRect = record
    X, Y, Width, Height: Integer;
    class function Make(AX, AY, AW, AH: Integer): TKSRect; static; inline;
    function Right: Integer; inline;   // exclusive
    function Bottom: Integer; inline;  // exclusive
    function IsEmpty: Boolean; inline;
    function Area: Int64; inline;
    function Intersect(const B: TKSRect): TKSRect;
    function Union(const B: TKSRect): TKSRect;
    function Intersects(const B: TKSRect): Boolean;
    function ContainsRect(const B: TKSRect): Boolean;
    function Offset(DX, DY: Integer): TKSRect;
    function ToString: string;
  end;
  TKSRectArray = array of TKSRect;

  { Rotation of the monitor content (wire values). }
  TKSOrientation = (
    koLandscape = 0,          // 0 degrees
    koPortrait = 1,           // 90 degrees
    koLandscapeFlipped = 2,   // 180 degrees
    koPortraitFlipped = 3     // 270 degrees
  );

  { Description of one monitor. Position is relative to the virtual
    desktop origin (the primary monitor's top-left on most systems) and
    may be negative. Width/Height are the physical pixel size of the
    captured image (after rotation). }
  TKSMonitorInfo = record
    MonitorID: TKSMonitorID;
    Name: string;           // UTF-8, informative (e.g. "HDMI-1", "\\.\DISPLAY1")
    Width, Height: Integer;
    PositionX, PositionY: Integer;
    BitsPerPixel: Integer;
    Primary: Boolean;
    Orientation: TKSOrientation;
    ScaleFactor: Double;    // 1.0 when unknown
    function Bounds: TKSRect; inline;
    function SameGeometry(const B: TKSMonitorInfo): Boolean;
    function ToString: string;
  end;
  TKSMonitorInfoArray = array of TKSMonitorInfo;

  { Pixel formats (wire values). Internal surfaces are always kpfBGRA32. }
  TKSPixelFormat = (
    kpfBGRA32 = 1,
    kpfRGBA32 = 2,
    kpfBGR24 = 3,
    kpfRGB24 = 4
  );

  TKSMessageType = (
    kmtMonitorConfig = 1,
    kmtFrame = 2
  );

  { Frame kinds (wire values). }
  TKSFrameKind = (
    kfkFull = 1,         // key frame: covers every monitor completely
    kfkIncremental = 2,  // only modified regions, applies on BaseFrameID
    kfkSync = 3          // key frame generated on explicit request
  );

  { How modified tiles are turned into rectangles. }
  TKSRegionStrategy = (
    krsTiles,        // A: one rectangle per modified tile
    krsTileRuns,     // B: horizontal runs, merged vertically when aligned
    krsMergedRects   // C: cost-driven greedy merge of nearby regions
  );

  TKSDiffMode = (
    kdmHashOnly,      // hash comparison only (no reference copy)
    kdmHashVerify,    // hash, equal hashes verified against reference pixels
    kdmDirectCompare  // pixel comparison only
  );

  { Limits applied when decoding untrusted data. }
  TKSDecodeLimits = record
    MaxMessageSize: LongWord;     // bytes, whole message
    MaxMonitors: Integer;
    MaxMonitorWidth: Integer;
    MaxMonitorHeight: Integer;
    MaxTotalPixels: Int64;        // sum of all monitor surfaces
    MaxUpdatesPerMessage: Integer;
    MaxNameLength: Integer;       // bytes of UTF-8 monitor name
    MaxFrameParts: Integer;
    class function Default: TKSDecodeLimits; static;
  end;

function KSBytesPerPixel(F: TKSPixelFormat): Integer; inline;
function KSPixelFormatFromByte(B: Byte; out F: TKSPixelFormat): Boolean;
function KSFrameKindFromByte(B: Byte; out K: TKSFrameKind): Boolean;
function KSOrientationFromByte(B: Byte; out O: TKSOrientation): Boolean;
function KSOrientationToStr(O: TKSOrientation): string;
function KSFrameKindToStr(K: TKSFrameKind): string;
function KSIsKeyFrame(K: TKSFrameKind): Boolean; inline;

{ Returns W*H*BPP as Int64 or raises EKSLimitExceeded if any value is
  negative or the product exceeds Max. }
function KSCheckedArea(W, H, BPP: Int64; Max: Int64): Int64;

{ Stable 32-bit identifier from a string (FNV-1a). Never returns 0. }
function KSStableID(const S: string): TKSMonitorID;

function KSMonitor(AID: TKSMonitorID; AX, AY, AW, AH: Integer;
  APrimary: Boolean = False; const AName: string = ''): TKSMonitorInfo;

implementation

{ TKSRect }

class function TKSRect.Make(AX, AY, AW, AH: Integer): TKSRect;
begin
  Result.X := AX;
  Result.Y := AY;
  Result.Width := AW;
  Result.Height := AH;
end;

function TKSRect.Right: Integer;
begin
  Result := X + Width;
end;

function TKSRect.Bottom: Integer;
begin
  Result := Y + Height;
end;

function TKSRect.IsEmpty: Boolean;
begin
  Result := (Width <= 0) or (Height <= 0);
end;

function TKSRect.Area: Int64;
begin
  if IsEmpty then
    Result := 0
  else
    Result := Int64(Width) * Int64(Height);
end;

function TKSRect.Intersect(const B: TKSRect): TKSRect;
var
  L, T, R, Bt: Integer;
begin
  L := X; if B.X > L then L := B.X;
  T := Y; if B.Y > T then T := B.Y;
  R := Right; if B.Right < R then R := B.Right;
  Bt := Bottom; if B.Bottom < Bt then Bt := B.Bottom;
  if (R <= L) or (Bt <= T) then
    Result := TKSRect.Make(0, 0, 0, 0)
  else
    Result := TKSRect.Make(L, T, R - L, Bt - T);
end;

function TKSRect.Union(const B: TKSRect): TKSRect;
var
  L, T, R, Bt: Integer;
begin
  if IsEmpty then Exit(B);
  if B.IsEmpty then Exit(Self);
  L := X; if B.X < L then L := B.X;
  T := Y; if B.Y < T then T := B.Y;
  R := Right; if B.Right > R then R := B.Right;
  Bt := Bottom; if B.Bottom > Bt then Bt := B.Bottom;
  Result := TKSRect.Make(L, T, R - L, Bt - T);
end;

function TKSRect.Intersects(const B: TKSRect): Boolean;
begin
  Result := not Intersect(B).IsEmpty;
end;

function TKSRect.ContainsRect(const B: TKSRect): Boolean;
begin
  Result := (B.X >= X) and (B.Y >= Y) and (B.Right <= Right) and
    (B.Bottom <= Bottom);
end;

function TKSRect.Offset(DX, DY: Integer): TKSRect;
begin
  Result := TKSRect.Make(X + DX, Y + DY, Width, Height);
end;

function TKSRect.ToString: string;
begin
  Result := Format('(%d,%d %dx%d)', [X, Y, Width, Height]);
end;

{ TKSMonitorInfo }

function TKSMonitorInfo.Bounds: TKSRect;
begin
  Result := TKSRect.Make(PositionX, PositionY, Width, Height);
end;

function TKSMonitorInfo.SameGeometry(const B: TKSMonitorInfo): Boolean;
begin
  Result := (MonitorID = B.MonitorID) and (Width = B.Width) and
    (Height = B.Height) and (PositionX = B.PositionX) and
    (PositionY = B.PositionY) and (Orientation = B.Orientation) and
    (Primary = B.Primary) and (BitsPerPixel = B.BitsPerPixel) and
    (Abs(ScaleFactor - B.ScaleFactor) < 0.001);
end;

function TKSMonitorInfo.ToString: string;
begin
  Result := Format('#%u "%s" %dx%d @(%d,%d) %dbpp %s scale=%.2f%s',
    [QWord(MonitorID), Name, Width, Height, PositionX, PositionY, BitsPerPixel,
     KSOrientationToStr(Orientation), ScaleFactor,
     BoolToStr(Primary, ' primary', '')]);
end;

{ TKSDecodeLimits }

class function TKSDecodeLimits.Default: TKSDecodeLimits;
begin
  Result.MaxMessageSize := 64 * 1024 * 1024;
  Result.MaxMonitors := 16;
  Result.MaxMonitorWidth := 16384;
  Result.MaxMonitorHeight := 16384;
  Result.MaxTotalPixels := Int64(16384) * 16384;  // 1 GiB of BGRA at most
  Result.MaxUpdatesPerMessage := 65536;
  Result.MaxNameLength := 255;
  Result.MaxFrameParts := 65535;
end;

function KSBytesPerPixel(F: TKSPixelFormat): Integer;
begin
  case F of
    kpfBGRA32, kpfRGBA32: Result := 4;
    kpfBGR24, kpfRGB24: Result := 3;
  else
    Result := 0;
  end;
end;

function KSPixelFormatFromByte(B: Byte; out F: TKSPixelFormat): Boolean;
begin
  Result := (B >= Ord(Low(TKSPixelFormat))) and (B <= Ord(High(TKSPixelFormat)));
  if Result then
    F := TKSPixelFormat(B)
  else
    F := kpfBGRA32;
end;

function KSFrameKindFromByte(B: Byte; out K: TKSFrameKind): Boolean;
begin
  Result := (B >= Ord(Low(TKSFrameKind))) and (B <= Ord(High(TKSFrameKind)));
  if Result then
    K := TKSFrameKind(B)
  else
    K := kfkFull;
end;

function KSOrientationFromByte(B: Byte; out O: TKSOrientation): Boolean;
begin
  Result := B <= Ord(High(TKSOrientation));
  if Result then
    O := TKSOrientation(B)
  else
    O := koLandscape;
end;

function KSOrientationToStr(O: TKSOrientation): string;
begin
  case O of
    koLandscape: Result := 'landscape';
    koPortrait: Result := 'portrait';
    koLandscapeFlipped: Result := 'landscape-flipped';
    koPortraitFlipped: Result := 'portrait-flipped';
  else
    Result := '?';
  end;
end;

function KSFrameKindToStr(K: TKSFrameKind): string;
begin
  case K of
    kfkFull: Result := 'full';
    kfkIncremental: Result := 'incremental';
    kfkSync: Result := 'sync';
  else
    Result := '?';
  end;
end;

function KSIsKeyFrame(K: TKSFrameKind): Boolean;
begin
  Result := K in [kfkFull, kfkSync];
end;

function KSCheckedArea(W, H, BPP: Int64; Max: Int64): Int64;
begin
  if (W < 0) or (H < 0) or (BPP < 0) then
    raise EKSInvalidData.Create('Negative dimension');
  { Each factor is at most 2^31, so W*H fits in Int64; check before
    multiplying by BPP. }
  Result := W * H;
  if (BPP <> 0) and (Result > Max div BPP) then
    raise EKSLimitExceeded.CreateFmt('Size %dx%dx%d exceeds limit %d',
      [W, H, BPP, Max]);
  Result := Result * BPP;
  if Result > Max then
    raise EKSLimitExceeded.CreateFmt('Size %d exceeds limit %d', [Result, Max]);
end;

{$PUSH}{$Q-}{$R-}  // FNV-1a uses wrapping multiplication
function KSStableID(const S: string): TKSMonitorID;
var
  I: Integer;
  H: LongWord;
begin
  H := 2166136261;
  for I := 1 to Length(S) do
  begin
    H := H xor Ord(S[I]);
    H := H * 16777619;
  end;
  if H = 0 then
    H := 1;
  Result := H;
end;
{$POP}

function KSMonitor(AID: TKSMonitorID; AX, AY, AW, AH: Integer;
  APrimary: Boolean; const AName: string): TKSMonitorInfo;
begin
  Result := Default(TKSMonitorInfo);
  Result.MonitorID := AID;
  Result.Name := AName;
  Result.PositionX := AX;
  Result.PositionY := AY;
  Result.Width := AW;
  Result.Height := AH;
  Result.BitsPerPixel := 32;
  Result.Primary := APrimary;
  Result.Orientation := koLandscape;
  Result.ScaleFactor := 1.0;
end;

end.
