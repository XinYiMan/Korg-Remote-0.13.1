{ KorgScreenLibrary - synchronous source pipeline.

  TKSFrameProcessor = diff engine + region builder + frame encoder + frame
  numbering. It has no threads and no capture code: it is driven with
  TKSCapturedFrame objects (from a backend, files or synthetic content)
  and emits messages through a sink. TKorgScreenManager runs it in a
  worker thread; tests and simple applications can call it directly.

  Frame numbering: FrameID increases by one for every emitted frame
  (starting at 1). A frame with no modifications emits nothing and does
  not consume a FrameID, so BaseFrameID always names the previous emitted
  frame. Key frames have BaseFrameID = 0. }
unit KorgScreenProcessor;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenMonitor, KorgScreenTiles,
  KorgScreenDiff, KorgScreenRegions, KorgScreenEncoder, KorgScreenProtocol,
  KorgScreenParallel;

type
  TKSCapturedMonitor = record
    MonitorID: TKSMonitorID;
    Image: TKSImage;
    Hints: TKSRectArray;
    HintsValid: Boolean;
  end;

  { One capture of the selected monitors. Images are owned and reused. }
  TKSCapturedFrame = class
  private
    FEntries: array of TKSCapturedMonitor;
    function GetEntry(Index: Integer): TKSCapturedMonitor;
    function GetCount: Integer;
  public
    TimestampMicro: QWord;
    destructor Destroy; override;
    { Sets the monitor list, reusing existing images. }
    procedure SetMonitorIDs(const IDs: array of TKSMonitorID);
    function IndexOf(AID: TKSMonitorID): Integer;
    function ImageOf(AID: TKSMonitorID): TKSImage;
    function ImageAt(Index: Integer): TKSImage;
    procedure SetHints(Index: Integer; const AHints: TKSRectArray; AValid: Boolean);
    procedure ClearHints;
    { Merges the hints of a frame that is being replaced before it was
      processed, so that no change is lost. }
    procedure MergeHintsFrom(Older: TKSCapturedFrame);
    property Count: Integer read GetCount;
    property Entries[Index: Integer]: TKSCapturedMonitor read GetEntry;
  end;

  TKSProcessorOptions = record
    TileWidth, TileHeight: Integer;
    DiffMode: TKSDiffMode;
    Regions: TKSRegionOptions;
    Policy: TKSCodecPolicy;
    MaxMessageSize: Integer;
    IncludeCRC: Boolean;
    IncludePixelCRC: Boolean;
    { Every N processed frames backend hints are ignored and every tile
      is hashed (0 = never). }
    FullScanInterval: Integer;
    class function Default: TKSProcessorOptions; static;
  end;

  TKSProcessResult = record
    Emitted: Boolean;
    FrameID: TKSFrameID;
    Kind: TKSFrameKind;
    TotalTiles: Integer;
    DirtyTiles: Integer;
    Collisions: Integer;
    Rects: Integer;
    RegionPixels: Int64;
    Encode: TKSEncodeStats;
    DiffMicro: QWord;
  end;

  TKSFrameProcessor = class
  private
    FOptions: TKSProcessorOptions;
    FPool: TKSWorkerPool;
    FOwnsPool: Boolean;
    FDiff: TKSDiffEngine;
    FEncoder: TKSFrameEncoder;
    FLayout: TKSMonitorLayout;
    FStreamID: LongWord;
    FConfigID: LongWord;
    FLastFrameID: TKSFrameID;
    FKeyRequested: Boolean;
    FKeyIsSync: Boolean;
    FProcessed: QWord;
    FCurrentFrame: TKSCapturedFrame;
    function LookupImage(AMonitorID: TKSMonitorID): TKSImage;
    procedure ApplyOptions;
  public
    constructor Create(const AOptions: TKSProcessorOptions; APool: TKSWorkerPool = nil);
    destructor Destroy; override;
    { Sets the monitors to transmit (new ConfigID), emits the
      configuration message and schedules a key frame. }
    procedure SetLayout(const AMonitors: TKSMonitorInfoArray; Sink: TKSMessageSink);
    { Re-emits the current configuration (e.g. receiver reconnected). }
    procedure EmitConfig(Sink: TKSMessageSink);
    { Next ProcessFrame produces a key frame (kfkSync if ASync). }
    procedure RequestKeyFrame(ASync: Boolean = True);
    function ProcessFrame(Frame: TKSCapturedFrame; Sink: TKSMessageSink): TKSProcessResult;
    procedure SetOptions(const AOptions: TKSProcessorOptions);
    property Options: TKSProcessorOptions read FOptions;
    property Layout: TKSMonitorLayout read FLayout;
    property StreamID: LongWord read FStreamID;
    property ConfigID: LongWord read FConfigID;
    property LastFrameID: TKSFrameID read FLastFrameID;
    property KeyFrameRequested: Boolean read FKeyRequested;
    property Encoder: TKSFrameEncoder read FEncoder;
  end;

function KSNewStreamID: LongWord;

implementation

uses
  KorgScreenStatistics;

{$PUSH}{$Q-}{$R-}
function KSNewStreamID: LongWord;
begin
  repeat
    Result := LongWord(Random($7FFFFFFF)) xor LongWord(KSNowMicro and $FFFFFFFF);
  until Result <> 0;
end;
{$POP}

{ TKSCapturedFrame }

destructor TKSCapturedFrame.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FEntries) do
    FEntries[I].Image.Free;
  inherited Destroy;
end;

function TKSCapturedFrame.GetCount: Integer;
begin
  Result := Length(FEntries);
end;

function TKSCapturedFrame.GetEntry(Index: Integer): TKSCapturedMonitor;
begin
  Result := FEntries[Index];
end;

procedure TKSCapturedFrame.SetMonitorIDs(const IDs: array of TKSMonitorID);
var
  Old: array of TKSCapturedMonitor;
  I, J: Integer;
begin
  Old := FEntries;
  FEntries := nil;
  SetLength(FEntries, Length(IDs));
  for I := 0 to High(IDs) do
  begin
    FEntries[I].MonitorID := IDs[I];
    FEntries[I].Image := nil;
    FEntries[I].HintsValid := False;
    for J := 0 to High(Old) do
      if (Old[J].Image <> nil) and (Old[J].MonitorID = IDs[I]) then
      begin
        FEntries[I].Image := Old[J].Image;
        Old[J].Image := nil;
        Break;
      end;
    if FEntries[I].Image = nil then
      FEntries[I].Image := TKSImage.Create;
  end;
  for J := 0 to High(Old) do
    Old[J].Image.Free;
end;

function TKSCapturedFrame.IndexOf(AID: TKSMonitorID): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FEntries) do
    if FEntries[I].MonitorID = AID then
      Exit(I);
  Result := -1;
end;

function TKSCapturedFrame.ImageOf(AID: TKSMonitorID): TKSImage;
var
  I: Integer;
begin
  I := IndexOf(AID);
  if I < 0 then
    Result := nil
  else
    Result := FEntries[I].Image;
end;

function TKSCapturedFrame.ImageAt(Index: Integer): TKSImage;
begin
  Result := FEntries[Index].Image;
end;

procedure TKSCapturedFrame.SetHints(Index: Integer; const AHints: TKSRectArray;
  AValid: Boolean);
begin
  FEntries[Index].Hints := AHints;
  FEntries[Index].HintsValid := AValid;
end;

procedure TKSCapturedFrame.ClearHints;
var
  I: Integer;
begin
  for I := 0 to High(FEntries) do
  begin
    FEntries[I].Hints := nil;
    FEntries[I].HintsValid := False;
  end;
end;

procedure TKSCapturedFrame.MergeHintsFrom(Older: TKSCapturedFrame);
var
  I, J, N: Integer;
begin
  for I := 0 to High(FEntries) do
  begin
    J := Older.IndexOf(FEntries[I].MonitorID);
    if (J < 0) or not Older.FEntries[J].HintsValid then
    begin
      FEntries[I].HintsValid := False;
      FEntries[I].Hints := nil;
      Continue;
    end;
    if not FEntries[I].HintsValid then
      Continue;
    N := Length(FEntries[I].Hints);
    SetLength(FEntries[I].Hints, N + Length(Older.FEntries[J].Hints));
    if Length(Older.FEntries[J].Hints) > 0 then
      Move(Older.FEntries[J].Hints[0], FEntries[I].Hints[N],
        Length(Older.FEntries[J].Hints) * SizeOf(TKSRect));
    if Length(FEntries[I].Hints) > 4096 then
    begin
      FEntries[I].HintsValid := False;   // too many: full scan is cheaper
      FEntries[I].Hints := nil;
    end;
  end;
end;

{ TKSProcessorOptions }

class function TKSProcessorOptions.Default: TKSProcessorOptions;
begin
  Result.TileWidth := KS_DEFAULT_TILE_SIZE;
  Result.TileHeight := KS_DEFAULT_TILE_SIZE;
  Result.DiffMode := kdmHashVerify;
  Result.Regions := TKSRegionOptions.Default;
  Result.Policy := TKSCodecPolicy.Default;
  Result.MaxMessageSize := 1024 * 1024;
  Result.IncludeCRC := True;
  Result.IncludePixelCRC := False;
  Result.FullScanInterval := 60;
end;

{ TKSFrameProcessor }

constructor TKSFrameProcessor.Create(const AOptions: TKSProcessorOptions;
  APool: TKSWorkerPool);
begin
  inherited Create;
  FPool := APool;
  if FPool = nil then
  begin
    FPool := TKSWorkerPool.Create(0);
    FOwnsPool := True;
  end;
  FOptions := AOptions;
  FDiff := TKSDiffEngine.Create(AOptions.DiffMode, AOptions.TileWidth,
    AOptions.TileHeight, FPool);
  FEncoder := TKSFrameEncoder.Create(FPool);
  FLayout := TKSMonitorLayout.Create;
  FStreamID := KSNewStreamID;
  FKeyRequested := True;
  FKeyIsSync := False;
  ApplyOptions;
end;

destructor TKSFrameProcessor.Destroy;
begin
  FLayout.Free;
  FEncoder.Free;
  FDiff.Free;
  if FOwnsPool then
    FPool.Free;
  inherited Destroy;
end;

procedure TKSFrameProcessor.ApplyOptions;
var
  MaxPix: Integer;
begin
  KSValidateTileSize(FOptions.TileWidth, FOptions.TileHeight);
  if FOptions.MaxMessageSize < 4096 then
    FOptions.MaxMessageSize := 4096;
  { A raw BGR24 block of MaxRectPixels must fit in one message. }
  MaxPix := (FOptions.MaxMessageSize - 512) div 4;
  if (FOptions.Regions.MaxRectPixels <= 0) or (FOptions.Regions.MaxRectPixels > MaxPix) then
    FOptions.Regions.MaxRectPixels := MaxPix;
  FEncoder.Policy := FOptions.Policy;
  FEncoder.MaxMessageSize := FOptions.MaxMessageSize;
  FEncoder.IncludeCRC := FOptions.IncludeCRC;
  FEncoder.IncludePixelCRC := FOptions.IncludePixelCRC;
end;

procedure TKSFrameProcessor.SetOptions(const AOptions: TKSProcessorOptions);
begin
  if (AOptions.TileWidth <> FOptions.TileWidth) or (AOptions.TileHeight <> FOptions.TileHeight) then
    FDiff.SetTileSize(AOptions.TileWidth, AOptions.TileHeight);
  if AOptions.DiffMode <> FOptions.DiffMode then
    FDiff.SetMode(AOptions.DiffMode);
  FOptions := AOptions;
  ApplyOptions;
end;

procedure TKSFrameProcessor.SetLayout(const AMonitors: TKSMonitorInfoArray;
  Sink: TKSMessageSink);
var
  I: Integer;
begin
  KSValidateMonitors(AMonitors);
  { Forget the previous monitors: everything is re-sent. }
  for I := FLayout.Count - 1 downto 0 do
    FDiff.RemoveMonitor(FLayout[I].MonitorID);
  FLayout.SetMonitors(AMonitors);
  Inc(FConfigID);
  FLayout.ConfigID := FConfigID;
  FDiff.Reset;
  FKeyRequested := True;
  FKeyIsSync := False;
  if Assigned(Sink) then
    EmitConfig(Sink);
end;

procedure TKSFrameProcessor.EmitConfig(Sink: TKSMessageSink);
var
  Msg: TKSMonitorConfigMsg;
begin
  Msg.StreamID := FStreamID;
  Msg.ConfigID := FConfigID;
  Msg.Monitors := FLayout.ToArray;
  FEncoder.EncodeMonitorConfig(Msg, Sink);
end;

procedure TKSFrameProcessor.RequestKeyFrame(ASync: Boolean);
begin
  FKeyRequested := True;
  FKeyIsSync := ASync;
end;

function TKSFrameProcessor.LookupImage(AMonitorID: TKSMonitorID): TKSImage;
begin
  Result := FCurrentFrame.ImageOf(AMonitorID);
end;

function TKSFrameProcessor.ProcessFrame(Frame: TKSCapturedFrame;
  Sink: TKSMessageSink): TKSProcessResult;
var
  I, J, N: Integer;
  M: TKSMonitorInfo;
  Img: TKSImage;
  Key, UseHints: Boolean;
  E: TKSCapturedMonitor;
  DR: TKSDiffResult;
  Rects: TKSRectArray;
  Regions: TKSEncodeRegionArray;
  Info: TKSFrameEncodeInfo;
  T0: QWord;
  Grid: TKSTileGrid;
begin
  Result := Default(TKSProcessResult);
  if FLayout.Count = 0 then
    raise EKorgScreen.Create('ProcessFrame: no layout set');
  for I := 0 to FLayout.Count - 1 do
  begin
    M := FLayout[I];
    Img := Frame.ImageOf(M.MonitorID);
    if (Img = nil) or (Img.Width <> M.Width) or (Img.Height <> M.Height) then
      raise EKorgScreen.CreateFmt('Captured frame does not match monitor %u layout',
        [QWord(M.MonitorID)]);
  end;
  T0 := KSNowMicro;
  Key := FKeyRequested;
  Inc(FProcessed);
  UseHints := not ((FOptions.FullScanInterval > 0) and
    (FProcessed mod QWord(FOptions.FullScanInterval) = 0));
  if Key then
    FDiff.Reset;

  Regions := nil;
  N := 0;
  for I := 0 to FLayout.Count - 1 do
  begin
    M := FLayout[I];
    J := Frame.IndexOf(M.MonitorID);
    E := Frame.Entries[J];
    DR := FDiff.Analyze(M.MonitorID, E.Image, E.Hints, E.HintsValid and UseHints);
    Inc(Result.TotalTiles, DR.TotalTiles);
    Inc(Result.DirtyTiles, DR.DirtyTiles);
    Inc(Result.Collisions, DR.Collisions);
    if Key then
    begin
      SetLength(Rects, 1);
      Rects[0] := TKSRect.Make(0, 0, M.Width, M.Height);
    end
    else
    begin
      Grid := FDiff.State(M.MonitorID).Grid;
      if DR.DirtyTiles = 0 then
        Rects := nil
      else
        Rects := KSBuildRegions(Grid, FDiff.State(M.MonitorID).Dirty, FOptions.Regions);
    end;
    Inc(Result.Rects, Length(Rects));
    Inc(Result.RegionPixels, KSRectsArea(Rects));
    Rects := KSSplitLargeRects(Rects, FOptions.Regions.MaxRectPixels);
    SetLength(Regions, N + Length(Rects));
    for J := 0 to High(Rects) do
    begin
      Regions[N + J].MonitorID := M.MonitorID;
      Regions[N + J].Rect := Rects[J];
    end;
    Inc(N, Length(Rects));
  end;
  Result.DiffMicro := KSNowMicro - T0;

  if N = 0 then
  begin
    { Nothing changed: no message, but keep the analysis as reference
      (identical content, refreshed hashes). }
    for I := 0 to FLayout.Count - 1 do
      FDiff.Commit(FLayout[I].MonitorID, Frame.ImageOf(FLayout[I].MonitorID));
    Exit;
  end;

  Info.StreamID := FStreamID;
  Info.ConfigID := FConfigID;
  Info.FrameID := FLastFrameID + 1;
  if Key then
  begin
    Info.BaseFrameID := 0;
    if FKeyIsSync then
      Info.Kind := kfkSync
    else
      Info.Kind := kfkFull;
  end
  else
  begin
    Info.BaseFrameID := FLastFrameID;
    Info.Kind := kfkIncremental;
  end;
  Info.TimestampMicro := Frame.TimestampMicro;
  FCurrentFrame := Frame;
  try
    Result.Encode := FEncoder.EncodeFrame(Info, Regions, @LookupImage, Sink);
  finally
    FCurrentFrame := nil;
  end;
  { The frame has been handed to the sink: it is the new reference. }
  for I := 0 to FLayout.Count - 1 do
    FDiff.Commit(FLayout[I].MonitorID, Frame.ImageOf(FLayout[I].MonitorID));
  FLastFrameID := Info.FrameID;
  FKeyRequested := False;
  FKeyIsSync := False;
  Result.Emitted := True;
  Result.FrameID := Info.FrameID;
  Result.Kind := Info.Kind;
end;

initialization
  Randomize;

end.
