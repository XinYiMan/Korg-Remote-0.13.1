{ KorgRemote - viewer of a remote desktop.

  * Image: TKorgScreenReceiver.GetVirtualDesktopImage (the monitors the
    host transmits) copied into a TBitmap only when a new frame completed.
  * Geometry: the SAME TKISurfaceView (fit with letterbox) is used to draw
    the image and, through TKorgInputLCLAdapter, to convert clicks, so a
    click lands on the exact remote pixel.
  * Cursor: position and shape from the host (CursorUpdate); a default
    arrow when the shape is unknown.
  * Local shortcut (not sent to the remote computer): Ctrl+Alt+Enter =
    full screen on / off.
  * 0.12.0 - readability:
    - when the image is drawn smaller than it is (fit to the window) it is
      reduced here with area averaging (KorgScreenScale): before, the
      canvas stretch dropped whole rows and columns of pixels (on Windows
      StretchBlt in COLORONCOLOR mode) and small text was hard to read.
      Only the blocks that changed since the previous image are reduced
      again;
    - ZoomActual: the image at its real size (1 pixel = 1 pixel), with
      scroll bars given by the parent (TScrollBox): the viewer takes the
      size of the image;
    - the host may transmit a reduced image (KR_MSG_SCREEN_SCALE, set by
      the company server): positions sent to the remote computer and the
      cursor are converted back to its real coordinates. }
unit uViewer;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, LCLType, Types,
  KorgScreenTypes, KorgScreenBuffer, KorgScreenLCL, KorgScreenScale,
  KorgInputTypes, KorgInputCoordinates, KorgInputLCL,
  KRTypes, KRProtocol, KRSession;

type
  TKRViewer = class(TCustomControl)
  private
    FSession: TKRClientSession;
    FAdapter: TKorgInputLCLAdapter;
    FImage: TKSImage;
    FPrev: TKSImage;          // previous image: what changed is reduced again
    FBitmap: TBitmap;
    FBitmapDirty: Boolean;    // FBitmap not yet converted from FImage
    FScaler: TKSImageScaler;
    FReduced: TKSImage;       // FImage reduced to the drawn size
    FReducedBmp: TBitmap;
    FReducedValid: Boolean;   // FReduced matches FImage and the drawn size
    FScalePercent: Integer;   // reduction applied by the host (100 = none)
    FZoomActual: Boolean;
    FCursorBmp: TBitmap;
    FCursorShapeId: LongWord;
    FHasImage: Boolean;
    FOriginX, FOriginY: Integer;
    FLastFrames: QWord;
    FRemoteCursor: TKRCursorUpdate;
    FOnToggleFullScreen: TNotifyEvent;
    FMessage: string;
    function Source: TKIRect;
    function RemoteLength(V: Integer): Integer;
    procedure EnsureAdapter;
    procedure DrawCursor(const DX, DY, DW, DH: Double);
    procedure UpdateReduced(AW, AH: Integer; AChangedOnly: Boolean);
    procedure SetZoomActual(AValue: Boolean);
    procedure FitToImage;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    function DoMouseWheelHorz(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure KeyUp(var Key: Word; Shift: TShiftState); override;
    procedure UTF8KeyPress(var UTF8Key: TUTF8Char); override;
    procedure DoExit; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Main thread. nil = detach (the last image stays visible). }
    procedure SetSession(ASession: TKRClientSession);
    { Main thread, called by a timer: copies a new frame if there is one. }
    procedure UpdateFromSession;
    { Saves the image currently shown (PNG). False if none. }
    function SaveImage(const AFileName: string): Boolean;
    function ImageSize: TPoint;
    property Message: string read FMessage write FMessage;
    { True = real size of the image with scroll bars (the parent must be a
      scrolling control); False = fit to the window. }
    property ZoomActual: Boolean read FZoomActual write SetZoomActual;
    { reduction applied by the host, in % (100 = full resolution) }
    property ScalePercent: Integer read FScalePercent;
    property OnToggleFullScreen: TNotifyEvent read FOnToggleFullScreen write FOnToggleFullScreen;
  end;

implementation

uses
  KorgScreenImageIO;

constructor TKRViewer.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FImage := TKSImage.Create;
  FPrev := TKSImage.Create;
  FBitmap := TBitmap.Create;
  FScaler := TKSImageScaler.Create;
  FReduced := TKSImage.Create;
  FReducedBmp := TBitmap.Create;
  FScalePercent := 100;
  FCursorBmp := TBitmap.Create;
  TabStop := True;
  Color := clBlack;
  ControlStyle := ControlStyle + [csOpaque, csCaptureMouse];
end;

destructor TKRViewer.Destroy;
begin
  FreeAndNil(FAdapter);
  FCursorBmp.Free;
  FReducedBmp.Free;
  FReduced.Free;
  FScaler.Free;
  FBitmap.Free;
  FPrev.Free;
  FImage.Free;
  inherited Destroy;
end;

procedure TKRViewer.SetSession(ASession: TKRClientSession);
begin
  if ASession = FSession then Exit;
  if Assigned(FAdapter) then
  begin
    FAdapter.FocusLost; // releases what is held on the remote side
    FreeAndNil(FAdapter);
  end;
  FSession := ASession;
  FLastFrames := 0;
  Invalidate;
end;

procedure TKRViewer.EnsureAdapter;
begin
  if Assigned(FAdapter) or not Assigned(FSession) or not Assigned(FSession.InputSender) then Exit;
  FAdapter := TKorgInputLCLAdapter.Create(FSession.InputSender, Self);
  FAdapter.Fit := ksfFit;
  FSession.InputSender.KeyboardMode := kkmText;
  if FHasImage then FAdapter.SetSource(Source);
  FAdapter.UpdateView;
end;

{ received length -> real length on the remote computer }
function TKRViewer.RemoteLength(V: Integer): Integer;
begin
  if FScalePercent >= 100 then Exit(V);
  if V >= 0 then Result := (Int64(V) * 100 + FScalePercent div 2) div FScalePercent
  else Result := -((Int64(-V) * 100 + FScalePercent div 2) div FScalePercent);
end;

{ the remote area drawn, in REAL coordinates of the remote computer }
function TKRViewer.Source: TKIRect;
begin
  Result := TKIRect.Make(RemoteLength(FOriginX), RemoteLength(FOriginY),
    RemoteLength(FImage.Width), RemoteLength(FImage.Height));
end;

procedure TKRViewer.SetZoomActual(AValue: Boolean);
begin
  if AValue = FZoomActual then Exit;
  FZoomActual := AValue;
  if FZoomActual then
  begin
    Align := alNone;
    FitToImage;
  end
  else
  begin
    Align := alClient;
  end;
  FReducedValid := False;
  if Assigned(FAdapter) then FAdapter.UpdateView;
  Invalidate;
end;

procedure TKRViewer.FitToImage;
begin
  if not FZoomActual or not FHasImage then Exit;
  if (Width <> FImage.Width) or (Height <> FImage.Height) then
    SetBounds(Left, Top, FImage.Width, FImage.Height);
end;

{ FReduced = FImage reduced to AW x AH. AChangedOnly: FPrev holds the
  previous image (same size) and FReduced its reduction: only the blocks
  that differ are computed again. }
procedure TKRViewer.UpdateReduced(AW, AH: Integer; AChangedOnly: Boolean);
const
  BLOCK = 64;
var
  BX, BY, X0, Y0, BW, BH, Y, RunStart: Integer;
  BlockChanged: Boolean;
begin
  if not AChangedOnly or not FReducedValid or (FReduced.Width <> AW) or (FReduced.Height <> AH) or
     (FPrev.Width <> FImage.Width) or (FPrev.Height <> FImage.Height) then
  begin
    FScaler.Scale(FImage, FReduced, AW, AH);
  end
  else
  begin
    BY := 0;
    while BY < FImage.Height do
    begin
      BH := FImage.Height - BY;
      if BH > BLOCK then BH := BLOCK;
      RunStart := -1;
      BX := 0;
      while BX <= FImage.Width do
      begin
        BlockChanged := False;
        if BX < FImage.Width then
        begin
          BW := FImage.Width - BX;
          if BW > BLOCK then BW := BLOCK;
          for Y := BY to BY + BH - 1 do
            if CompareByte(FImage.PixelPtr(BX, Y)^, FPrev.PixelPtr(BX, Y)^, BW * 4) <> 0 then
            begin
              BlockChanged := True;
              Break;
            end;
        end;
        if BlockChanged and (RunStart < 0) then RunStart := BX;
        if not BlockChanged and (RunStart >= 0) then
        begin
          // a run of changed blocks on this row of blocks
          X0 := RunStart;
          Y0 := BY;
          FScaler.ScaleRect(FImage, FReduced, AW, AH, TKSRect.Make(X0, Y0, BX - X0, BH));
          RunStart := -1;
        end;
        Inc(BX, BLOCK);
        if (BX > FImage.Width) and (BX - BLOCK < FImage.Width) then BX := FImage.Width;
      end;
      Inc(BY, BLOCK);
    end;
  end;
  KSImageToBitmap(FReduced, FReducedBmp);
  FReducedValid := True;
end;

procedure TKRViewer.UpdateFromSession;
var
  Frames: QWord;
  C: TKRCursorUpdate;
  OX, OY: Integer;
  HasNews: Boolean;
begin
  if not Assigned(FSession) then Exit;
  EnsureAdapter;
  HasNews := False;
  if FSession.ScreenScale <> FScalePercent then
  begin
    FScalePercent := FSession.ScreenScale;
    if FHasImage and Assigned(FAdapter) then
    begin
      FAdapter.SetSource(Source);
      FAdapter.UpdateView;
    end;
  end;
  Frames := FSession.GetStats.FramesCompleted;
  if (Frames <> FLastFrames) and Assigned(FSession.ScreenReceiver) then
  begin
    // the previous image is kept: only what changed is reduced again
    FPrev.Assign(FImage);
    if FSession.ScreenReceiver.GetVirtualDesktopImage(FImage, OX, OY) and not FImage.IsEmpty then
    begin
      FLastFrames := Frames;
      FOriginX := OX;
      FOriginY := OY;
      FBitmapDirty := True;     // converted in Paint, only if drawn at full size
      FHasImage := True;
      FitToImage;
      if FReducedValid then
        UpdateReduced(FReduced.Width, FReduced.Height, True);
      if Assigned(FAdapter) then
      begin
        FAdapter.SetSource(Source);
        FAdapter.UpdateView;
      end;
      HasNews := True;
    end;
  end;
  C := FSession.Cursor;
  if (C.X <> FRemoteCursor.X) or (C.Y <> FRemoteCursor.Y) or (C.ShapeId <> FRemoteCursor.ShapeId) or
     (C.Visible <> FRemoteCursor.Visible) then
  begin
    FRemoteCursor := C;
    HasNews := True;
  end;
  if HasNews then Invalidate;
end;

function TKRViewer.SaveImage(const AFileName: string): Boolean;
begin
  Result := FHasImage;
  if Result then
    KSSaveImageFile(FImage, AFileName);
end;

function TKRViewer.ImageSize: TPoint;
begin
  if FHasImage then Result := Point(FImage.Width, FImage.Height) else Result := Point(0, 0);
end;

procedure TKRViewer.DrawCursor(const DX, DY, DW, DH: Double);
var
  SX, SY: Double;
  X, Y: Integer;
  Img: TKSImage;
  Arrow: array[0..6] of TPoint;
begin
  if not FRemoteCursor.Visible or (FImage.Width = 0) then Exit;
  // cursor position and shape are in real remote pixels
  SX := DW / RemoteLength(FImage.Width);
  SY := DH / RemoteLength(FImage.Height);
  X := Round(DX + (FRemoteCursor.X - RemoteLength(FOriginX)) * SX);
  Y := Round(DY + (FRemoteCursor.Y - RemoteLength(FOriginY)) * SY);
  if (X < DX) or (Y < DY) or (X > DX + DW) or (Y > DY + DH) then Exit;
  if FRemoteCursor.HasShape and (FRemoteCursor.Width > 0) and (Length(FRemoteCursor.Pixels) = FRemoteCursor.Width * FRemoteCursor.Height * 4) then
  begin
    if FCursorShapeId <> FRemoteCursor.ShapeId then
    begin
      Img := TKSImage.Create(FRemoteCursor.Width, FRemoteCursor.Height);
      try
        for Y := 0 to FRemoteCursor.Height - 1 do
          Move(FRemoteCursor.Pixels[Y * FRemoteCursor.Width * 4], Img.ScanLine(Y)^, FRemoteCursor.Width * 4);
        KSImageToBitmap(Img, FCursorBmp);
      finally
        Img.Free;
      end;
      FCursorShapeId := FRemoteCursor.ShapeId;
      Y := Round(DY + (FRemoteCursor.Y - RemoteLength(FOriginY)) * SY);
    end;
    Canvas.StretchDraw(Rect(X - Round(FRemoteCursor.HotX * SX), Y - Round(FRemoteCursor.HotY * SY),
      X - Round(FRemoteCursor.HotX * SX) + Round(FRemoteCursor.Width * SX),
      Y - Round(FRemoteCursor.HotY * SY) + Round(FRemoteCursor.Height * SY)), FCursorBmp);
    Exit;
  end;
  // default arrow
  Arrow[0] := Point(X, Y);
  Arrow[1] := Point(X, Y + 16);
  Arrow[2] := Point(X + 4, Y + 12);
  Arrow[3] := Point(X + 7, Y + 18);
  Arrow[4] := Point(X + 9, Y + 17);
  Arrow[5] := Point(X + 6, Y + 11);
  Arrow[6] := Point(X + 11, Y + 11);
  Canvas.Pen.Color := clBlack;
  Canvas.Brush.Color := clWhite;
  Canvas.Polygon(Arrow);
end;

procedure TKRViewer.Paint;
var
  V: TKISurfaceView;
  DX, DY, DW, DH: Double;
  R: TRect;
begin
  Canvas.Brush.Color := clBlack;
  Canvas.FillRect(ClientRect);
  if FHasImage then
  begin
    V := TKISurfaceView.Make(Source, ClientWidth, ClientHeight, ksfFit);
    if V.DestRect(DX, DY, DW, DH) then
    begin
      R := Rect(Round(DX), Round(DY), Round(DX + DW), Round(DY + DH));
      if FBitmapDirty and ((R.Right - R.Left >= FImage.Width) or (R.Right <= R.Left)) then
      begin
        KSImageToBitmap(FImage, FBitmap);
        FBitmapDirty := False;
      end;
      if (R.Right - R.Left = FImage.Width) and (R.Bottom - R.Top = FImage.Height) then
        Canvas.Draw(R.Left, R.Top, FBitmap)                   // 1:1
      else if (R.Right - R.Left < FImage.Width) and (R.Right > R.Left) and (R.Bottom > R.Top) then
      begin
        // smaller: area averaging (readable text)
        if not FReducedValid or (FReduced.Width <> R.Right - R.Left) or
           (FReduced.Height <> R.Bottom - R.Top) then
          UpdateReduced(R.Right - R.Left, R.Bottom - R.Top, False);
        Canvas.Draw(R.Left, R.Top, FReducedBmp);
      end
      else
        Canvas.StretchDraw(R, FBitmap);                        // larger
      DrawCursor(DX, DY, DW, DH);
    end;
  end;
  if FMessage <> '' then
  begin
    Canvas.Font.Color := clWhite;
    Canvas.Font.Size := 12;
    Canvas.Brush.Style := bsClear;
    Canvas.TextOut(16, 16, FMessage);
    Canvas.Brush.Style := bsSolid;
  end;
end;

procedure TKRViewer.Resize;
begin
  inherited Resize;
  if Assigned(FAdapter) then FAdapter.UpdateView;
end;

procedure TKRViewer.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  if Assigned(FAdapter) then FAdapter.MouseMove(Shift, X, Y);
end;

procedure TKRViewer.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if CanFocus and not Focused then SetFocus;
  inherited MouseDown(Button, Shift, X, Y);
  if Assigned(FAdapter) then FAdapter.MouseDown(Button, Shift, X, Y);
end;

procedure TKRViewer.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Assigned(FAdapter) then FAdapter.MouseUp(Button, Shift, X, Y);
end;

function TKRViewer.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  if Assigned(FAdapter) then FAdapter.MouseWheel(Shift, WheelDelta);
  Result := True;
end;

function TKRViewer.DoMouseWheelHorz(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  if Assigned(FAdapter) then FAdapter.MouseWheel(Shift, WheelDelta, True);
  Result := True;
end;

procedure TKRViewer.KeyDown(var Key: Word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (ssCtrl in Shift) and (ssAlt in Shift) then
  begin
    if Assigned(FAdapter) then FAdapter.FocusLost;
    if Assigned(FOnToggleFullScreen) then FOnToggleFullScreen(Self);
    Key := 0;
    Exit;
  end;
  if Assigned(FAdapter) then FAdapter.KeyDown(Key, Shift);
  inherited KeyDown(Key, Shift);
end;

procedure TKRViewer.KeyUp(var Key: Word; Shift: TShiftState);
begin
  if Assigned(FAdapter) then FAdapter.KeyUp(Key, Shift);
  inherited KeyUp(Key, Shift);
end;

procedure TKRViewer.UTF8KeyPress(var UTF8Key: TUTF8Char);
begin
  if Assigned(FAdapter) then FAdapter.UTF8KeyPress(UTF8Key);
  inherited UTF8KeyPress(UTF8Key);
end;

procedure TKRViewer.DoExit;
begin
  if Assigned(FAdapter) then FAdapter.FocusLost; // nothing stays pressed remotely
  inherited DoExit;
end;

end.
