{ KorgScreenLibrary - tile grid.

  Each monitor is divided into Cols x Rows tiles of TileWidth x
  TileHeight pixels. When the monitor size is not a multiple of the tile
  size, the last column/row holds smaller tiles (e.g. 1920x1080 with 64x64
  tiles: 30x17 grid, last row 1080 - 16*64 = 56 pixels high).

  A tile is identified by (MonitorID, TileX, TileY); tiles of different
  monitors live in different grids and are never mixed. }
unit KorgScreenTiles;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes;

type
  TKSTileID = record
    MonitorID: TKSMonitorID;
    TileX, TileY: Integer;
    Width, Height: Integer;   // effective size (smaller on borders)
    function Equals(const B: TKSTileID): Boolean;
    function ToString: string;
  end;

  TKSTileGrid = record
  private
    FMonitorID: TKSMonitorID;
    FMonitorWidth, FMonitorHeight: Integer;
    FTileWidth, FTileHeight: Integer;
    FCols, FRows: Integer;
  public
    procedure Init(AMonitorID: TKSMonitorID; AMonitorWidth, AMonitorHeight,
      ATileWidth, ATileHeight: Integer);
    function TileCount: Integer; inline;
    function TileIndex(TX, TY: Integer): Integer; inline;
    { Tile rectangle in monitor coordinates, clipped at the borders. }
    function TileRect(TX, TY: Integer): TKSRect;
    function TileRectByIndex(Index: Integer): TKSRect; inline;
    function TileID(TX, TY: Integer): TKSTileID;
    { Range of tiles touched by R (monitor coordinates, clipped).
      Returns False if R does not intersect the monitor. TX1/TY1 inclusive. }
    function TilesInRect(const R: TKSRect; out TX0, TY0, TX1, TY1: Integer): Boolean;
    { Rectangle covering tiles [TX0..TX1] x [TY0..TY1], clipped. }
    function SpanRect(TX0, TY0, TX1, TY1: Integer): TKSRect;
    property MonitorID: TKSMonitorID read FMonitorID;
    property MonitorWidth: Integer read FMonitorWidth;
    property MonitorHeight: Integer read FMonitorHeight;
    property TileWidth: Integer read FTileWidth;
    property TileHeight: Integer read FTileHeight;
    property Cols: Integer read FCols;
    property Rows: Integer read FRows;
  end;

procedure KSValidateTileSize(W, H: Integer);

implementation

procedure KSValidateTileSize(W, H: Integer);
begin
  if (W < KS_MIN_TILE_SIZE) or (H < KS_MIN_TILE_SIZE) or
    (W > KS_MAX_TILE_SIZE) or (H > KS_MAX_TILE_SIZE) then
    raise EKorgScreen.CreateFmt('Tile size %dx%d outside [%d..%d]',
      [W, H, KS_MIN_TILE_SIZE, KS_MAX_TILE_SIZE]);
end;

{ TKSTileID }

function TKSTileID.Equals(const B: TKSTileID): Boolean;
begin
  Result := (MonitorID = B.MonitorID) and (TileX = B.TileX) and
    (TileY = B.TileY) and (Width = B.Width) and (Height = B.Height);
end;

function TKSTileID.ToString: string;
begin
  Result := Format('M%u[%d,%d] %dx%d', [QWord(MonitorID), TileX, TileY, Width, Height]);
end;

{ TKSTileGrid }

procedure TKSTileGrid.Init(AMonitorID: TKSMonitorID; AMonitorWidth,
  AMonitorHeight, ATileWidth, ATileHeight: Integer);
begin
  KSValidateTileSize(ATileWidth, ATileHeight);
  if (AMonitorWidth < 0) or (AMonitorHeight < 0) then
    raise EKorgScreen.Create('Invalid monitor size');
  FMonitorID := AMonitorID;
  FMonitorWidth := AMonitorWidth;
  FMonitorHeight := AMonitorHeight;
  FTileWidth := ATileWidth;
  FTileHeight := ATileHeight;
  FCols := (AMonitorWidth + ATileWidth - 1) div ATileWidth;
  FRows := (AMonitorHeight + ATileHeight - 1) div ATileHeight;
end;

function TKSTileGrid.TileCount: Integer;
begin
  Result := FCols * FRows;
end;

function TKSTileGrid.TileIndex(TX, TY: Integer): Integer;
begin
  Result := TY * FCols + TX;
end;

function TKSTileGrid.TileRect(TX, TY: Integer): TKSRect;
var
  X, Y: Integer;
begin
  X := TX * FTileWidth;
  Y := TY * FTileHeight;
  Result.X := X;
  Result.Y := Y;
  Result.Width := FTileWidth;
  Result.Height := FTileHeight;
  if X + Result.Width > FMonitorWidth then
    Result.Width := FMonitorWidth - X;
  if Y + Result.Height > FMonitorHeight then
    Result.Height := FMonitorHeight - Y;
end;

function TKSTileGrid.TileRectByIndex(Index: Integer): TKSRect;
begin
  Result := TileRect(Index mod FCols, Index div FCols);
end;

function TKSTileGrid.TileID(TX, TY: Integer): TKSTileID;
var
  R: TKSRect;
begin
  R := TileRect(TX, TY);
  Result.MonitorID := FMonitorID;
  Result.TileX := TX;
  Result.TileY := TY;
  Result.Width := R.Width;
  Result.Height := R.Height;
end;

function TKSTileGrid.TilesInRect(const R: TKSRect; out TX0, TY0, TX1,
  TY1: Integer): Boolean;
var
  C: TKSRect;
begin
  C := R.Intersect(TKSRect.Make(0, 0, FMonitorWidth, FMonitorHeight));
  Result := not C.IsEmpty;
  if not Result then
  begin
    TX0 := 0; TY0 := 0; TX1 := -1; TY1 := -1;
    Exit;
  end;
  TX0 := C.X div FTileWidth;
  TY0 := C.Y div FTileHeight;
  TX1 := (C.Right - 1) div FTileWidth;
  TY1 := (C.Bottom - 1) div FTileHeight;
end;

function TKSTileGrid.SpanRect(TX0, TY0, TX1, TY1: Integer): TKSRect;
var
  A, B: TKSRect;
begin
  A := TileRect(TX0, TY0);
  B := TileRect(TX1, TY1);
  Result := TKSRect.Make(A.X, A.Y, B.Right - A.X, B.Bottom - A.Y);
end;

end.
