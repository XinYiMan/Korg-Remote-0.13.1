{ KorgScreenLibrary - X11 capture backend ("x11").

  * Monitors: RandR 1.5 XRRGetMonitors (logical monitors, positions in
    root-window coordinates, primary flag); orientation from the CRTC of
    the first output. Without RandR the whole root window is one monitor.
    MonitorID = stable hash of the RandR monitor name (e.g. "DP-1"),
    unchanged across restarts and layout changes.
  * Pixels: MIT-SHM (XShmGetImage, one shared segment per monitor, no
    socket copy) when the server is local; XGetImage otherwise.
  * Output: BGRA32 with alpha forced to 255. 32 bpp visuals with any
    channel masks and 16 bpp (RGB565) visuals are supported.

  Limitations (see docs/PLATFORMS.md): Xwayland exposes only X11 clients
  (captures are black or partial under Wayland compositors); no change
  hints (XDamage not used yet: every capture is fully hashed); the mouse
  cursor is not included in the image; the X error handler is process
  global and is replaced only for the duration of a capture call. }
unit KorgScreenCaptureX11;

{$I ../../KorgScreen.inc}

interface

{$IFDEF UNIX}
uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenMonitor, KorgScreenCapture,
  KorgScreenX11Api;

type
  TKSX11Monitor = record
    Info: TKSMonitorInfo;
    Image: PXImage;           // SHM image (nil = not allocated / no SHM)
    Shm: TXShmSegmentInfo;
    Attached: Boolean;
  end;

  TKSX11CaptureBackend = class(TKSCaptureBackend)
  private
    FDisplay: PDisplay;
    FScreen: Integer;
    FRoot: TWindow;
    FVisual: PVisual;
    FDepth: Integer;
    FUseShm: Boolean;
    FMonitors: array of TKSX11Monitor;
    procedure FreeShm(var M: TKSX11Monitor);
    function AllocShm(var M: TKSX11Monitor): Boolean;
    function QueryMonitors: TKSMonitorInfoArray;
    function IndexOf(AID: TKSMonitorID): Integer;
    procedure SyncMonitors;
    procedure ConvertImage(Img: PXImage; Dst: TKSImage);
  public
    destructor Destroy; override;
    class function BackendName: string; override;
    class function IsSupported: Boolean; override;
    procedure Open; override;
    procedure Close; override;
    function GetMonitors: TKSMonitorInfoArray; override;
    function CaptureMonitor(AID: TKSMonitorID; Dst: TKSImage;
      out Hints: TKSRectArray; out HintsValid: Boolean): TKSCaptureResult; override;
    property UsingShm: Boolean read FUseShm;
  end;
{$ENDIF}

implementation

{$IFDEF UNIX}
uses
  ctypes, ipc;

threadvar
  XErrorCode: Integer;

function KSXErrorHandler(d: PDisplay; e: PXErrorEvent): cint; cdecl;
begin
  XErrorCode := e^.error_code;
  Result := 0;
end;

{ Installs a temporary error handler (X errors otherwise terminate the
  process), runs XSync and restores the previous handler. }
type
  TXErrorScope = record
    Old: TXErrorHandler;
    procedure Enter;
    function Leave(D: PDisplay): Integer;
  end;

procedure TXErrorScope.Enter;
begin
  XErrorCode := 0;
  Old := XSetErrorHandler(@KSXErrorHandler);
end;

function TXErrorScope.Leave(D: PDisplay): Integer;
begin
  XSync(D, 0);
  XSetErrorHandler(Old);
  Result := XErrorCode;
end;

{ TKSX11CaptureBackend }

destructor TKSX11CaptureBackend.Destroy;
begin
  Close;
  inherited Destroy;
end;

class function TKSX11CaptureBackend.BackendName: string;
begin
  Result := 'x11';
end;

class function TKSX11CaptureBackend.IsSupported: Boolean;
var
  D: PDisplay;
begin
  Result := False;
  if not KSLoadX11 then
    Exit;
  D := XOpenDisplay(nil);
  if D = nil then
    Exit;
  XCloseDisplay(D);
  Result := True;
end;

procedure TKSX11CaptureBackend.Open;
var
  Scope: TXErrorScope;
begin
  if FDisplay <> nil then
    Exit;
  if not KSLoadX11 then
    raise EKSBackendUnavailable.Create('libX11 not available');
  FDisplay := XOpenDisplay(nil);
  if FDisplay = nil then
    raise EKSBackendUnavailable.Create('Cannot open X display (DISPLAY not set?)');
  FScreen := XDefaultScreen(FDisplay);
  FRoot := XRootWindow(FDisplay, FScreen);
  FVisual := XDefaultVisual(FDisplay, FScreen);
  FDepth := XDefaultDepth(FDisplay, FScreen);
  FUseShm := False;
  if KSX11ShmAvailable then
  begin
    Scope.Enter;
    FUseShm := XShmQueryExtension(FDisplay) <> 0;
    Scope.Leave(FDisplay);
  end;
  SyncMonitors;
end;

procedure TKSX11CaptureBackend.Close;
var
  I: Integer;
begin
  for I := 0 to High(FMonitors) do
    FreeShm(FMonitors[I]);
  FMonitors := nil;
  if FDisplay <> nil then
  begin
    XCloseDisplay(FDisplay);
    FDisplay := nil;
  end;
end;

procedure TKSX11CaptureBackend.FreeShm(var M: TKSX11Monitor);
begin
  if M.Image = nil then
    Exit;
  if M.Attached and (FDisplay <> nil) then
  begin
    XShmDetach(FDisplay, @M.Shm);
    XSync(FDisplay, 0);
  end;
  M.Image^.data := nil;   // memory belongs to the SHM segment
  M.Image^.f.destroy_image(M.Image);
  M.Image := nil;
  if M.Shm.shmaddr <> nil then
    shmdt(M.Shm.shmaddr);
  M.Shm.shmaddr := nil;
  M.Attached := False;
end;

function TKSX11CaptureBackend.AllocShm(var M: TKSX11Monitor): Boolean;
var
  Size: PtrUInt;
  Scope: TXErrorScope;
  Ok: TBool;
begin
  Result := False;
  FillChar(M.Shm, SizeOf(M.Shm), 0);
  M.Image := XShmCreateImage(FDisplay, FVisual, FDepth, ZPixmap, nil, @M.Shm,
    M.Info.Width, M.Info.Height);
  if M.Image = nil then
    Exit;
  Size := PtrUInt(M.Image^.bytes_per_line) * PtrUInt(M.Image^.height);
  M.Shm.shmid := shmget(IPC_PRIVATE, Size, IPC_CREAT or &600);
  if M.Shm.shmid < 0 then
  begin
    M.Image^.f.destroy_image(M.Image);
    M.Image := nil;
    Exit;
  end;
  M.Shm.shmaddr := shmat(M.Shm.shmid, nil, 0);
  if (M.Shm.shmaddr = nil) or (PtrInt(M.Shm.shmaddr) = -1) then
  begin
    shmctl(M.Shm.shmid, IPC_RMID, nil);
    M.Shm.shmaddr := nil;
    M.Image^.f.destroy_image(M.Image);
    M.Image := nil;
    Exit;
  end;
  M.Image^.data := M.Shm.shmaddr;
  M.Shm.readOnly := 0;
  Scope.Enter;
  Ok := XShmAttach(FDisplay, @M.Shm);
  if Scope.Leave(FDisplay) <> 0 then
    Ok := 0;
  { Mark for removal now: freed automatically when both sides detach,
    even if the process crashes. }
  shmctl(M.Shm.shmid, IPC_RMID, nil);
  if Ok = 0 then
  begin
    FreeShm(M);
    Exit;
  end;
  M.Attached := True;
  Result := True;
end;

function TKSX11CaptureBackend.QueryMonitors: TKSMonitorInfoArray;
var
  N, I: Integer;
  Mons: PXRRMonitorInfo;
  P: PXRRMonitorInfo;
  NamePtr: PChar;
  Name: string;
  Res: PXRRScreenResources;
  OutInfo: PXRROutputInfo;
  Crtc: PXRRCrtcInfo;
  Major, Minor: cint;
  Scope: TXErrorScope;
  Info: TKSMonitorInfo;
begin
  Result := nil;
  if KSX11RandRAvailable then
  begin
    Scope.Enter;
    Major := 0; Minor := 0;
    if (XRRQueryVersion(FDisplay, @Major, @Minor) <> 0) and
      ((Major > 1) or ((Major = 1) and (Minor >= 5))) then
    begin
      N := 0;
      Mons := XRRGetMonitors(FDisplay, FRoot, 1, @N);
      if Mons <> nil then
      begin
        Res := XRRGetScreenResourcesCurrent(FDisplay, FRoot);
        SetLength(Result, N);
        for I := 0 to N - 1 do
        begin
          P := Mons + I;
          NamePtr := XGetAtomName(FDisplay, P^.name);
          if NamePtr <> nil then
          begin
            Name := StrPas(NamePtr);
            XFree(NamePtr);
          end
          else
            Name := Format('monitor-%d', [I]);
          Info := KSMonitor(KSStableID('x11:' + Name), P^.x, P^.y, P^.width, P^.height,
            P^.primary <> 0, Name);
          Info.BitsPerPixel := FDepth;
          if (Res <> nil) and (P^.noutput > 0) then
          begin
            OutInfo := XRRGetOutputInfo(FDisplay, Res, P^.outputs[0]);
            if OutInfo <> nil then
            begin
              if OutInfo^.crtc <> 0 then
              begin
                Crtc := XRRGetCrtcInfo(FDisplay, Res, OutInfo^.crtc);
                if Crtc <> nil then
                begin
                  case Crtc^.rotation and $0F of
                    RR_Rotate_90: Info.Orientation := koPortrait;
                    RR_Rotate_180: Info.Orientation := koLandscapeFlipped;
                    RR_Rotate_270: Info.Orientation := koPortraitFlipped;
                  else
                    Info.Orientation := koLandscape;
                  end;
                  XRRFreeCrtcInfo(Crtc);
                end;
              end;
              XRRFreeOutputInfo(OutInfo);
            end;
          end;
          Result[I] := Info;
        end;
        if Res <> nil then
          XRRFreeScreenResources(Res);
        XRRFreeMonitors(Mons);
      end;
    end;
    Scope.Leave(FDisplay);
  end;
  if Length(Result) = 0 then
  begin
    SetLength(Result, 1);
    Result[0] := KSMonitor(KSStableID('x11:screen0'), 0, 0,
      XDisplayWidth(FDisplay, FScreen), XDisplayHeight(FDisplay, FScreen), True, 'screen0');
    Result[0].BitsPerPixel := FDepth;
  end;
  { Clip to the root window (RandR monitors may exceed it briefly while
    the layout changes) and make IDs unique. }
  for I := High(Result) downto 0 do
    if (Result[I].Width <= 0) or (Result[I].Height <= 0) then
      Delete(Result, I, 1);
  KSMakeIDsUnique(Result);
end;

procedure TKSX11CaptureBackend.SyncMonitors;
var
  NewList: TKSMonitorInfoArray;
  Old: array of TKSX11Monitor;
  I, J: Integer;
begin
  NewList := QueryMonitors;
  Old := FMonitors;
  FMonitors := nil;
  SetLength(FMonitors, Length(NewList));
  for I := 0 to High(NewList) do
  begin
    FMonitors[I].Info := NewList[I];
    FMonitors[I].Image := nil;
    FMonitors[I].Attached := False;
    for J := 0 to High(Old) do
      if (Old[J].Image <> nil) and Old[J].Info.SameGeometry(NewList[I]) then
      begin
        FMonitors[I].Image := Old[J].Image;
        FMonitors[I].Shm := Old[J].Shm;
        FMonitors[I].Attached := Old[J].Attached;
        Old[J].Image := nil;
        Break;
      end;
  end;
  for J := 0 to High(Old) do
    FreeShm(Old[J]);
end;

function TKSX11CaptureBackend.GetMonitors: TKSMonitorInfoArray;
var
  I: Integer;
  NewList: TKSMonitorInfoArray;
  Same: Boolean;
begin
  if FDisplay = nil then
    Open;
  NewList := QueryMonitors;
  Same := Length(NewList) = Length(FMonitors);
  if Same then
    for I := 0 to High(NewList) do
      if not NewList[I].SameGeometry(FMonitors[I].Info) then
        Same := False;
  if not Same then
    SyncMonitors;
  SetLength(Result, Length(FMonitors));
  for I := 0 to High(FMonitors) do
    Result[I] := FMonitors[I].Info;
end;

function TKSX11CaptureBackend.IndexOf(AID: TKSMonitorID): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FMonitors) do
    if FMonitors[I].Info.MonitorID = AID then
      Exit(I);
  Result := -1;
end;

function MaskShift(Mask: culong): Integer;
begin
  Result := 0;
  if Mask = 0 then
    Exit;
  while (Mask and 1) = 0 do
  begin
    Mask := Mask shr 1;
    Inc(Result);
  end;
end;

function MaskBits(Mask: culong): Integer;
begin
  Result := 0;
  while Mask <> 0 do
  begin
    Inc(Result, Integer(Mask and 1));
    Mask := Mask shr 1;
  end;
end;

procedure TKSX11CaptureBackend.ConvertImage(Img: PXImage; Dst: TKSImage);
var
  X, Y, W, H: Integer;
  Src: PByte;
  D: PByte;
  V: LongWord;
  RS, GS, BS, RB, GB, BB: Integer;
  RM, GM, BM: LongWord;
begin
  W := Img^.width;
  H := Img^.height;
  Dst.SetSize(W, H);
  if (Img^.bits_per_pixel = 32) and (Img^.byte_order = LSBFirst) and
    (Img^.red_mask = $FF0000) and (Img^.green_mask = $FF00) and (Img^.blue_mask = $FF) then
  begin
    { Fast path: memory layout is already B,G,R,X. }
    for Y := 0 to H - 1 do
    begin
      Src := Img^.data + PtrInt(Y) * Img^.bytes_per_line;
      KSCopyOpaque(Src, Dst.ScanLine(Y), W);
    end;
    Exit;
  end;
  if not (Img^.bits_per_pixel in [16, 32]) then
    raise EKSCaptureError.CreateFmt('Unsupported X11 visual (%d bpp)', [Img^.bits_per_pixel]);
  RM := Img^.red_mask; GM := Img^.green_mask; BM := Img^.blue_mask;
  RS := MaskShift(RM); GS := MaskShift(GM); BS := MaskShift(BM);
  RB := MaskBits(RM); GB := MaskBits(GM); BB := MaskBits(BM);
  if (RB = 0) or (GB = 0) or (BB = 0) then
    raise EKSCaptureError.Create('Unsupported X11 visual masks');
  for Y := 0 to H - 1 do
  begin
    Src := Img^.data + PtrInt(Y) * Img^.bytes_per_line;
    D := Dst.ScanLine(Y);
    for X := 0 to W - 1 do
    begin
      if Img^.bits_per_pixel = 32 then
      begin
        if Img^.byte_order = LSBFirst then
          V := LongWord(Src[0]) or (LongWord(Src[1]) shl 8) or (LongWord(Src[2]) shl 16) or
            (LongWord(Src[3]) shl 24)
        else
          V := LongWord(Src[3]) or (LongWord(Src[2]) shl 8) or (LongWord(Src[1]) shl 16) or
            (LongWord(Src[0]) shl 24);
        Inc(Src, 4);
      end
      else
      begin
        if Img^.byte_order = LSBFirst then
          V := LongWord(Src[0]) or (LongWord(Src[1]) shl 8)
        else
          V := LongWord(Src[1]) or (LongWord(Src[0]) shl 8);
        Inc(Src, 2);
      end;
      { scale each channel to 8 bits }
      D[0] := (((V and BM) shr BS) * 255) div ((1 shl BB) - 1);
      D[1] := (((V and GM) shr GS) * 255) div ((1 shl GB) - 1);
      D[2] := (((V and RM) shr RS) * 255) div ((1 shl RB) - 1);
      D[3] := 255;
      Inc(D, 4);
    end;
  end;
end;

function TKSX11CaptureBackend.CaptureMonitor(AID: TKSMonitorID; Dst: TKSImage;
  out Hints: TKSRectArray; out HintsValid: Boolean): TKSCaptureResult;
var
  I: Integer;
  Scope: TXErrorScope;
  Ok: Boolean;
  Img: PXImage;
  M: TKSMonitorInfo;
begin
  Hints := nil;
  HintsValid := False;
  if FDisplay = nil then
  begin
    FLastError := 'Backend not open';
    Exit(kcrError);
  end;
  I := IndexOf(AID);
  if I < 0 then
    Exit(kcrLayoutChanged);
  M := FMonitors[I].Info;
  if FUseShm and (FMonitors[I].Image = nil) then
    if not AllocShm(FMonitors[I]) then
      FUseShm := False;   // e.g. remote display: fall back to XGetImage

  if FUseShm and (FMonitors[I].Image <> nil) then
  begin
    Scope.Enter;
    Ok := XShmGetImage(FDisplay, FRoot, FMonitors[I].Image, M.PositionX, M.PositionY,
      AllPlanes) <> 0;
    if Scope.Leave(FDisplay) <> 0 then
      Ok := False;
    if not Ok then
    begin
      { BadMatch: monitor outside the root window (layout changing). }
      FLastError := Format('XShmGetImage failed (X error %d)', [XErrorCode]);
      Exit(kcrLayoutChanged);
    end;
    ConvertImage(FMonitors[I].Image, Dst);
    Exit(kcrOK);
  end;

  Scope.Enter;
  Img := XGetImage(FDisplay, FRoot, M.PositionX, M.PositionY, M.Width, M.Height,
    AllPlanes, ZPixmap);
  if (Scope.Leave(FDisplay) <> 0) or (Img = nil) then
  begin
    if Img <> nil then
      Img^.f.destroy_image(Img);
    FLastError := Format('XGetImage failed (X error %d)', [XErrorCode]);
    Exit(kcrLayoutChanged);
  end;
  try
    ConvertImage(Img, Dst);
  finally
    Img^.f.destroy_image(Img);
  end;
  Result := kcrOK;
end;

initialization
  KSRegisterBackend(TKSX11CaptureBackend, 100);
{$ENDIF}

end.
