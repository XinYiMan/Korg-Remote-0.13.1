{ KorgScreenLibrary - desktop reconstruction (receiver side).

  TKSReconstructor owns one BGRA32 surface per remote monitor and applies
  decoded messages to them, enforcing frame sequencing.

  Synchronization state machine:

     NoConfig --config--> WaitingKeyFrame --key part 0--> ReceivingKeyFrame
                                ^                              | last part
                                |                              v
                    Desynchronized <--gap/invalid-- Synchronized
                         |                               ^  (incremental
                         +-------key part 0--------------+   frames)

  Rules (FrameIDs are strictly increasing within one StreamID):
   * A key frame (Full/Sync) part 0 is accepted in every state with a
     configuration; its remaining parts must follow in order.
   * An incremental frame part 0 requires state Synchronized and
     BaseFrameID = last completed FrameID; further parts must follow in
     order.
   * FrameID <= last completed (or an already applied part) = duplicate,
     ignored without changing state.
   * StreamID/ConfigID different from the configuration, a missing part
     or base frame, or an invalid message -> Desynchronized; the caller
     must ask the source for a key frame (TKSApplyResult = karNeedKeyFrame).
   * A configuration message for the same StreamID/ConfigID and identical
     monitors is a duplicate; otherwise surfaces are rebuilt (content of
     monitors with unchanged ID and size is preserved for display) and a
     key frame is awaited.

  Local configuration (SetConfiguration with StreamID = 0) accepts the
  first key frame of any stream and adopts its StreamID/ConfigID. }
unit KorgScreenReconstructor;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenMonitor, KorgScreenProtocol,
  KorgScreenDecoder;

type
  TKSSyncState = (
    kssNoConfig,
    kssWaitingKeyFrame,
    kssReceivingKeyFrame,
    kssSynchronized,
    kssDesynchronized
  );

  TKSApplyResult = (
    karApplied,          // part applied, frame not complete yet
    karFrameCompleted,   // last part applied: frame complete
    karConfigApplied,    // new monitor configuration
    karDuplicate,        // already applied, ignored
    karIgnored,          // waiting for a key frame, message discarded
    karNeedKeyFrame,     // synchronization lost: request a full frame
    karInvalid           // malformed / untrusted data rejected
  );

  TKSReconstructor = class
  private
    FLayout: TKSMonitorLayout;
    FSurfaces: array of TKSImage;   // parallel to FLayout monitors
    FChanged: array of Boolean;     // monitors touched by the last frame
    FChangeCounter: array of QWord;
    FStreamID, FConfigID: LongWord;
    FAdoptStream: Boolean;
    FState: TKSSyncState;
    FLastCompleted: TKSFrameID;
    FCurFrame: TKSFrameID;
    FCurKind: TKSFrameKind;
    FNextPart: Integer;
    FPartCount: Integer;
    FInProgress: Boolean;
    FLastFrameRects: array of record
      MonitorID: TKSMonitorID;
      Rect: TKSRect;
    end;
    FLastRectCount: Integer;
    FBackground: LongWord;
    procedure Desync;
    procedure ApplyUpdates(Msg: TKSDecodedMessage);
    procedure RebuildSurfaces(const Monitors: TKSMonitorInfoArray);
    function GetMonitors: TKSMonitorInfoArray;
  public
    constructor Create;
    destructor Destroy; override;
    { Applies a decoded message (configuration or frame part). }
    function Apply(Msg: TKSDecodedMessage): TKSApplyResult;
    function ApplyConfig(const Cfg: TKSMonitorConfigMsg): TKSApplyResult;
    function ApplyFramePart(Msg: TKSDecodedMessage): TKSApplyResult;
    { Local configuration; StreamID 0 = adopt from the first key frame. }
    procedure SetConfiguration(const Monitors: TKSMonitorInfoArray;
      AStreamID: LongWord = 0; AConfigID: LongWord = 0);
    { Marks the stream invalid (e.g. after a decode error). }
    procedure MarkDesynchronized;
    { Clears surfaces and waits for a new key frame (keeps configuration). }
    procedure Reset;
    { Forget everything including the configuration. }
    procedure ResetAll;
    function Surface(AMonitorID: TKSMonitorID): TKSImage;
    function MonitorChanged(AMonitorID: TKSMonitorID): Boolean;
    function ChangeCounter(AMonitorID: TKSMonitorID): QWord;
    { Rectangles applied by the last completed frame (monitor coords). }
    function LastFrameRects(AMonitorID: TKSMonitorID): TKSRectArray;
    { Composes all monitors at their virtual-desktop positions. Origin
      receives the virtual coordinates of Dst's (0,0). }
    procedure ComposeVirtualDesktop(Dst: TKSImage; out OriginX, OriginY: Integer);
    property Layout: TKSMonitorLayout read FLayout;
    property Monitors: TKSMonitorInfoArray read GetMonitors;
    property State: TKSSyncState read FState;
    property StreamID: LongWord read FStreamID;
    property ConfigID: LongWord read FConfigID;
    property LastCompletedFrameID: TKSFrameID read FLastCompleted;
    property BackgroundColor: LongWord read FBackground write FBackground;
  end;

function KSSyncStateToStr(S: TKSSyncState): string;
function KSApplyResultToStr(R: TKSApplyResult): string;

implementation

function KSSyncStateToStr(S: TKSSyncState): string;
const
  N: array[TKSSyncState] of string = ('no-config', 'waiting-key-frame',
    'receiving-key-frame', 'synchronized', 'desynchronized');
begin
  Result := N[S];
end;

function KSApplyResultToStr(R: TKSApplyResult): string;
const
  N: array[TKSApplyResult] of string = ('applied', 'frame-completed',
    'config-applied', 'duplicate', 'ignored', 'need-key-frame', 'invalid');
begin
  Result := N[R];
end;

{ TKSReconstructor }

constructor TKSReconstructor.Create;
begin
  inherited Create;
  FLayout := TKSMonitorLayout.Create;
  FBackground := KS_COLOR_BLACK;
  FState := kssNoConfig;
end;

destructor TKSReconstructor.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FSurfaces) do
    FSurfaces[I].Free;
  FLayout.Free;
  inherited Destroy;
end;

function TKSReconstructor.GetMonitors: TKSMonitorInfoArray;
begin
  Result := FLayout.ToArray;
end;

procedure TKSReconstructor.RebuildSurfaces(const Monitors: TKSMonitorInfoArray);
var
  OldLayout: TKSMonitorLayout;
  OldSurfaces: array of TKSImage;
  I, J: Integer;
  Info: TKSMonitorInfo;
begin
  OldLayout := TKSMonitorLayout.Create;
  try
    OldLayout.Assign(FLayout);
    OldSurfaces := FSurfaces;
    FSurfaces := nil;
    FLayout.SetMonitors(Monitors);
    SetLength(FSurfaces, Length(Monitors));
    SetLength(FChanged, Length(Monitors));
    SetLength(FChangeCounter, Length(Monitors));
    for I := 0 to High(Monitors) do
    begin
      FChanged[I] := False;
      FChangeCounter[I] := 0;
      J := OldLayout.IndexOf(Monitors[I].MonitorID);
      if (J >= 0) and OldLayout.Find(Monitors[I].MonitorID, Info) and
        (Info.Width = Monitors[I].Width) and (Info.Height = Monitors[I].Height) and
        (OldSurfaces[J] <> nil) then
      begin
        FSurfaces[I] := OldSurfaces[J];   // keep displayed content
        OldSurfaces[J] := nil;
      end
      else
        FSurfaces[I] := TKSImage.Create(Monitors[I].Width, Monitors[I].Height);
    end;
    for I := 0 to High(OldSurfaces) do
      OldSurfaces[I].Free;
  finally
    OldLayout.Free;
  end;
end;

procedure TKSReconstructor.SetConfiguration(const Monitors: TKSMonitorInfoArray;
  AStreamID: LongWord; AConfigID: LongWord);
begin
  RebuildSurfaces(Monitors);
  FStreamID := AStreamID;
  FConfigID := AConfigID;
  FLayout.ConfigID := AConfigID;
  FAdoptStream := AStreamID = 0;
  FState := kssWaitingKeyFrame;
  FInProgress := False;
  FLastCompleted := 0;
end;

function TKSReconstructor.ApplyConfig(const Cfg: TKSMonitorConfigMsg): TKSApplyResult;
begin
  if (FState <> kssNoConfig) and (not FAdoptStream) and (Cfg.StreamID = FStreamID) and
    (Cfg.ConfigID = FConfigID) and
    (KSCompareLayouts(FLayout.ToArray, Cfg.Monitors) = []) and
    (Length(Cfg.Monitors) = FLayout.Count) then
    Exit(karDuplicate);
  if Cfg.StreamID <> FStreamID then
    FLastCompleted := 0;  // new source instance: FrameIDs restart
  RebuildSurfaces(Cfg.Monitors);
  FStreamID := Cfg.StreamID;
  FConfigID := Cfg.ConfigID;
  FLayout.ConfigID := Cfg.ConfigID;
  FAdoptStream := False;
  FState := kssWaitingKeyFrame;
  FInProgress := False;
  Result := karConfigApplied;
end;

procedure TKSReconstructor.Desync;
begin
  FState := kssDesynchronized;
  FInProgress := False;
end;

procedure TKSReconstructor.MarkDesynchronized;
begin
  if FState <> kssNoConfig then
    Desync;
end;

procedure TKSReconstructor.ApplyUpdates(Msg: TKSDecodedMessage);
var
  I, Idx, N: Integer;
  U: TKSDecodedUpdate;
begin
  for I := 0 to Msg.UpdateCount - 1 do
  begin
    U := Msg.Updates[I];
    Idx := FLayout.IndexOf(U.MonitorID);
    { Defence in depth: the decoder already validated these. }
    if (Idx < 0) or not FSurfaces[Idx].BoundsRect.ContainsRect(U.Rect) or
      (U.Image.Width <> U.Rect.Width) or (U.Image.Height <> U.Rect.Height) then
      raise EKSInvalidData.Create('Update does not fit the surface');
  end;
  for I := 0 to Msg.UpdateCount - 1 do
  begin
    U := Msg.Updates[I];
    Idx := FLayout.IndexOf(U.MonitorID);
    FSurfaces[Idx].CopyRectFrom(U.Image, U.Image.BoundsRect, U.Rect.X, U.Rect.Y);
    FChanged[Idx] := True;
    Inc(FChangeCounter[Idx]);
    N := FLastRectCount;
    if N >= Length(FLastFrameRects) then
      SetLength(FLastFrameRects, N * 2 + 16);
    FLastFrameRects[N].MonitorID := U.MonitorID;
    FLastFrameRects[N].Rect := U.Rect;
    Inc(FLastRectCount);
  end;
end;

function TKSReconstructor.ApplyFramePart(Msg: TKSDecodedMessage): TKSApplyResult;
var
  H: TKSFrameHeader;
  I: Integer;
begin
  H := Msg.Frame;
  if FState = kssNoConfig then
    Exit(karNeedKeyFrame);

  if FAdoptStream and KSIsKeyFrame(H.Kind) and (H.PartIndex = 0) then
  begin
    FStreamID := H.StreamID;
    FConfigID := H.ConfigID;
    FLayout.ConfigID := H.ConfigID;
    FAdoptStream := False;
  end;

  if (H.StreamID <> FStreamID) or (H.ConfigID <> FConfigID) then
  begin
    if FState in [kssWaitingKeyFrame, kssDesynchronized] then
      Exit(karNeedKeyFrame);
    Desync;
    Exit(karNeedKeyFrame);
  end;

  { Duplicates. }
  if (H.FrameID <= FLastCompleted) and not (FInProgress and (H.FrameID = FCurFrame)) then
    Exit(karDuplicate);
  if FInProgress and (H.FrameID = FCurFrame) and (H.PartIndex < FNextPart) then
    Exit(karDuplicate);

  if KSIsKeyFrame(H.Kind) then
  begin
    if H.PartIndex = 0 then
    begin
      FCurFrame := H.FrameID;
      FCurKind := H.Kind;
      FNextPart := 0;
      FPartCount := H.PartCount;
      FInProgress := True;
      FState := kssReceivingKeyFrame;
      FLastRectCount := 0;
      for I := 0 to High(FChanged) do
        FChanged[I] := False;
    end
    else if not (FInProgress and (H.FrameID = FCurFrame) and (H.PartIndex = FNextPart) and
      (H.PartCount = FPartCount)) then
    begin
      if FState in [kssWaitingKeyFrame, kssDesynchronized] then
        Exit(karIgnored);   // middle of a key frame we did not see start
      Desync;
      Exit(karNeedKeyFrame);
    end;
  end
  else
  begin
    { incremental }
    if FState <> kssSynchronized then
    begin
      if FState = kssReceivingKeyFrame then
        Desync;   // key frame interrupted
      Exit(karNeedKeyFrame);
    end;
    if H.PartIndex = 0 then
    begin
      if FInProgress or (H.BaseFrameID <> FLastCompleted) then
      begin
        Desync;
        Exit(karNeedKeyFrame);
      end;
      FCurFrame := H.FrameID;
      FCurKind := H.Kind;
      FNextPart := 0;
      FPartCount := H.PartCount;
      FInProgress := True;
      FLastRectCount := 0;
      for I := 0 to High(FChanged) do
        FChanged[I] := False;
    end
    else if not (FInProgress and (H.FrameID = FCurFrame) and (H.PartIndex = FNextPart) and
      (H.PartCount = FPartCount)) then
    begin
      Desync;
      Exit(karNeedKeyFrame);
    end;
  end;

  try
    ApplyUpdates(Msg);
  except
    Desync;
    raise;
  end;
  Inc(FNextPart);
  if FNextPart >= FPartCount then
  begin
    FInProgress := False;
    FLastCompleted := FCurFrame;
    FState := kssSynchronized;
    Result := karFrameCompleted;
  end
  else
    Result := karApplied;
end;

function TKSReconstructor.Apply(Msg: TKSDecodedMessage): TKSApplyResult;
begin
  case Msg.MessageType of
    kmtMonitorConfig: Result := ApplyConfig(Msg.Config);
    kmtFrame: Result := ApplyFramePart(Msg);
  else
    Result := karInvalid;
  end;
end;

procedure TKSReconstructor.Reset;
var
  I: Integer;
begin
  for I := 0 to High(FSurfaces) do
    FSurfaces[I].Clear(FBackground);
  if FState <> kssNoConfig then
    FState := kssWaitingKeyFrame;
  FInProgress := False;
  FLastRectCount := 0;
end;

procedure TKSReconstructor.ResetAll;
var
  I: Integer;
begin
  for I := 0 to High(FSurfaces) do
    FSurfaces[I].Free;
  FSurfaces := nil;
  FChanged := nil;
  FChangeCounter := nil;
  FLayout.Clear;
  FStreamID := 0;
  FConfigID := 0;
  FState := kssNoConfig;
  FInProgress := False;
  FLastCompleted := 0;
  FLastRectCount := 0;
end;

function TKSReconstructor.Surface(AMonitorID: TKSMonitorID): TKSImage;
var
  I: Integer;
begin
  I := FLayout.IndexOf(AMonitorID);
  if I < 0 then
    Result := nil
  else
    Result := FSurfaces[I];
end;

function TKSReconstructor.MonitorChanged(AMonitorID: TKSMonitorID): Boolean;
var
  I: Integer;
begin
  I := FLayout.IndexOf(AMonitorID);
  Result := (I >= 0) and FChanged[I];
end;

function TKSReconstructor.ChangeCounter(AMonitorID: TKSMonitorID): QWord;
var
  I: Integer;
begin
  I := FLayout.IndexOf(AMonitorID);
  if I < 0 then
    Result := 0
  else
    Result := FChangeCounter[I];
end;

function TKSReconstructor.LastFrameRects(AMonitorID: TKSMonitorID): TKSRectArray;
var
  I, N: Integer;
begin
  Result := nil;
  N := 0;
  for I := 0 to FLastRectCount - 1 do
    if FLastFrameRects[I].MonitorID = AMonitorID then
    begin
      SetLength(Result, N + 1);
      Result[N] := FLastFrameRects[I].Rect;
      Inc(N);
    end;
end;

procedure TKSReconstructor.ComposeVirtualDesktop(Dst: TKSImage; out OriginX,
  OriginY: Integer);
var
  VB: TKSRect;
  I: Integer;
  M: TKSMonitorInfo;
begin
  VB := FLayout.VirtualBounds;
  OriginX := VB.X;
  OriginY := VB.Y;
  Dst.SetSizeAndClear(VB.Width, VB.Height, FBackground);
  for I := 0 to FLayout.Count - 1 do
  begin
    M := FLayout[I];
    Dst.CopyRectFrom(FSurfaces[I], FSurfaces[I].BoundsRect, M.PositionX - VB.X,
      M.PositionY - VB.Y);
  end;
end;

end.
