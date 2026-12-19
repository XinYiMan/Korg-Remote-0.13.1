{ KorgScreenLibrary - shared library with a C ABI (libkorgscreen.so /
  korgscreen.dll / libkorgscreen.dylib). Header: lib/include/korgscreen.h

  Purpose:
   * use the engine from non-Pascal applications;
   * let native bridges feed the engine where capture cannot be done in
     Pascal: Android MediaProjection (Java/Kotlin -> JNI -> ks_source_push_frame),
     macOS ScreenCaptureKit (Swift/ObjC -> ks_source_push_frame),
     Wayland xdg-desktop-portal + PipeWire.

  Rules: opaque handles; every function catches all exceptions (they never
  cross the ABI) and returns KS_OK (0) or a negative KS_E_* code; the
  message of the last error of the calling thread is returned by
  ks_last_error(). Calling conventions: cdecl. }
library korgscreen;

{$mode objfpc}{$H+}
{$PACKRECORDS C}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, ctypes, KorgScreenTypes, KorgScreenBuffer, KorgScreenCapture,
  KorgScreenManager, KorgScreenReceiver, KorgScreenReconstructor, KorgScreenStatistics,
  KorgScreenMonitor, KorgScreenPlatform, KorgScreenCodec;

const
  KS_OK = 0;
  KS_E_FAILED = -1;
  KS_E_INVALID_ARG = -2;
  KS_E_NOT_AVAILABLE = -3;
  KS_E_BUFFER_TOO_SMALL = -4;
  KS_E_TIMEOUT = -5;

type
  { Must match ks_monitor_info in korgscreen.h }
  TKSCMonitorInfo = record
    monitor_id: cuint32;
    x, y, width, height: cint32;
    bits_per_pixel: cint32;
    primary: cint32;
    orientation: cint32;
    scale_factor: cdouble;
    name: array[0..63] of AnsiChar;
  end;
  PKSCMonitorInfo = ^TKSCMonitorInfo;

  TKSCSourceStats = record
    capture_fps, processed_fps: cdouble;
    frames_captured, frames_processed, frames_dropped, key_frames: cuint64;
    total_tiles, modified_tiles: cint32;
    modified_percent, compression_ratio: cdouble;
    last_frame_encoded_bytes: cint64;
    total_encoded_bytes: cuint64;
    capture_ms, diff_ms, encode_ms: cdouble;
    queued_packets: cint32;
  end;
  PKSCSourceStats = ^TKSCSourceStats;

  TKSCSource = class
    Manager: TKorgScreenManager;
    Push: TKSPushCaptureBackend;   // nil unless backend = "push"
    destructor Destroy; override;
  end;

  TKSCReceiver = class
    Receiver: TKorgScreenReceiver;
    Img: TKSImage;
    destructor Destroy; override;
  end;

threadvar
  LastError: string;
  LastErrorZ: AnsiString;

destructor TKSCSource.Destroy;
begin
  Manager.Free;   // owns the backend
  inherited Destroy;
end;

destructor TKSCReceiver.Destroy;
begin
  Receiver.Free;
  Img.Free;
  inherited Destroy;
end;

function Fail(E: Exception; Code: cint = KS_E_FAILED): cint;
begin
  LastError := E.ClassName + ': ' + E.Message;
  Result := Code;
end;

procedure ToC(const M: TKSMonitorInfo; Out_: PKSCMonitorInfo);
var
  N: AnsiString;
begin
  FillChar(Out_^, SizeOf(Out_^), 0);
  Out_^.monitor_id := M.MonitorID;
  Out_^.x := M.PositionX;
  Out_^.y := M.PositionY;
  Out_^.width := M.Width;
  Out_^.height := M.Height;
  Out_^.bits_per_pixel := M.BitsPerPixel;
  Out_^.primary := Ord(M.Primary);
  Out_^.orientation := Ord(M.Orientation);
  Out_^.scale_factor := M.ScaleFactor;
  N := Copy(AnsiString(M.Name), 1, 63);
  if N <> '' then
    Move(N[1], Out_^.name[0], Length(N));
end;

function FromC(P: PKSCMonitorInfo): TKSMonitorInfo;
var
  O: TKSOrientation;
begin
  Result := KSMonitor(P^.monitor_id, P^.x, P^.y, P^.width, P^.height, P^.primary <> 0,
    string(PAnsiChar(@P^.name[0])));
  if P^.bits_per_pixel > 0 then
    Result.BitsPerPixel := P^.bits_per_pixel;
  if KSOrientationFromByte(Byte(P^.orientation), O) then
    Result.Orientation := O;
  if P^.scale_factor > 0 then
    Result.ScaleFactor := P^.scale_factor;
end;

{ ---- general ---- }

function ks_version: PAnsiChar; cdecl;
begin
  Result := KS_LIBRARY_VERSION;
end;

function ks_last_error: PAnsiChar; cdecl;
begin
  LastErrorZ := AnsiString(LastError);
  Result := PAnsiChar(LastErrorZ);
end;

function ks_platform_description(buf: PAnsiChar; size: cint32): cint; cdecl;
var
  S: AnsiString;
begin
  try
    S := AnsiString(KSPlatformDescription);
    if (buf = nil) or (size <= Length(S)) then
      Exit(KS_E_BUFFER_TOO_SMALL);
    Move(PAnsiChar(S)^, buf^, Length(S) + 1);
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

{ ---- source ---- }

{ backend: NULL/"" = best native backend, "push" = frames supplied with
  ks_source_push_frame, or a backend name ("x11", "gdi"). For "push",
  monitors/count describe the monitors (required). }
function ks_source_create(backend: PAnsiChar; monitors: PKSCMonitorInfo; count: cint32;
  out_source: PPointer): cint; cdecl;
var
  S: TKSCSource;
  Name: string;
  M: TKSMonitorInfoArray;
  I: Integer;
  B: TKSCaptureBackend;
begin
  if out_source = nil then
    Exit(KS_E_INVALID_ARG);
  out_source^ := nil;
  S := TKSCSource.Create;
  try
    S.Manager := TKorgScreenManager.Create;
    Name := '';
    if backend <> nil then
      Name := string(backend);
    if SameText(Name, 'push') then
    begin
      if (monitors = nil) or (count <= 0) then
        raise EKorgScreen.Create('push backend requires monitors');
      SetLength(M, count);
      for I := 0 to count - 1 do
        M[I] := FromC(monitors + I);
      S.Push := TKSPushCaptureBackend.Create;
      S.Push.SetMonitors(M);
      B := S.Push;
    end
    else if Name = '' then
    begin
      B := KSCreateBestBackend;
      if B = nil then
        raise EKSBackendUnavailable.Create('no native backend: ' + KSPlatformDescription);
    end
    else
      B := KSCreateBackend(Name);
    if not S.Manager.Initialize(B, True) then
      raise EKorgScreen.Create(S.Manager.LastError);
    out_source^ := S;
    Result := KS_OK;
  except
    on E: Exception do
    begin
      S.Free;
      Result := Fail(E, KS_E_NOT_AVAILABLE);
    end;
  end;
end;

procedure ks_source_destroy(source: Pointer); cdecl;
begin
  try
    TKSCSource(source).Free;
  except
  end;
end;

function SrcOf(source: Pointer): TKSCSource; inline;
begin
  if source = nil then
    raise EKorgScreen.Create('nil source');
  Result := TKSCSource(source);
end;

function ks_source_push_frame(source: Pointer; monitor_id: cuint32; data: Pointer;
  width, height, stride, pixel_format: cint32): cint; cdecl;
var
  F: TKSPixelFormat;
begin
  try
    if SrcOf(source).Push = nil then
      Exit(KS_E_NOT_AVAILABLE);
    if not KSPixelFormatFromByte(Byte(pixel_format), F) then
      Exit(KS_E_INVALID_ARG);
    SrcOf(source).Push.PushFrame(monitor_id, data, width, height, stride, F);
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E, KS_E_INVALID_ARG);
  end;
end;

function ks_source_start(source: Pointer): cint; cdecl;
begin
  try
    SrcOf(source).Manager.StartCapture;
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_source_stop(source: Pointer): cint; cdecl;
begin
  try
    SrcOf(source).Manager.StopCapture;
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_source_pause(source: Pointer; paused: cint32): cint; cdecl;
begin
  try
    if paused <> 0 then
      SrcOf(source).Manager.PauseCapture
    else
      SrcOf(source).Manager.ResumeCapture;
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

{ Synchronous capture + processing (only while not started).
  Returns 1 if a frame was emitted, 0 if nothing changed, <0 on error. }
function ks_source_capture_once(source: Pointer): cint; cdecl;
begin
  try
    Result := Ord(SrcOf(source).Manager.CaptureOnce.Emitted);
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_source_set_frame_rate(source: Pointer; fps: cdouble): cint; cdecl;
begin
  try
    SrcOf(source).Manager.SetFrameRate(fps);
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E, KS_E_INVALID_ARG);
  end;
end;

function ks_source_set_tile_size(source: Pointer; width, height: cint32): cint; cdecl;
begin
  try
    SrcOf(source).Manager.SetTileSize(width, height);
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E, KS_E_INVALID_ARG);
  end;
end;

function ks_source_set_quality(source: Pointer; quality: cint32): cint; cdecl;
begin
  try
    SrcOf(source).Manager.SetCaptureQuality(quality);
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E, KS_E_INVALID_ARG);
  end;
end;

function ks_source_set_codec(source: Pointer; codec, level: cint32): cint; cdecl;
begin
  try
    if (codec < 0) or (codec > 254) or not KSCodecAvailable(codec) then
      Exit(KS_E_NOT_AVAILABLE);
    SrcOf(source).Manager.SetCompression(codec, level);
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E, KS_E_INVALID_ARG);
  end;
end;

{ 0 = all monitors }
function ks_source_select_monitor(source: Pointer; monitor_id: cuint32): cint; cdecl;
begin
  try
    SrcOf(source).Manager.SetMonitor(monitor_id);
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E, KS_E_INVALID_ARG);
  end;
end;

function ks_source_force_full_frame(source: Pointer): cint; cdecl;
begin
  try
    SrcOf(source).Manager.ForceFullFrame;
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_source_resend_configuration(source: Pointer): cint; cdecl;
begin
  try
    SrcOf(source).Manager.ResendConfiguration;
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_source_monitor_count(source: Pointer): cint; cdecl;
begin
  try
    Result := Length(SrcOf(source).Manager.GetMonitors);
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_source_get_monitor(source: Pointer; index: cint32; out_info: PKSCMonitorInfo): cint; cdecl;
var
  M: TKSMonitorInfoArray;
begin
  try
    M := SrcOf(source).Manager.GetMonitors;
    if (out_info = nil) or (index < 0) or (index > High(M)) then
      Exit(KS_E_INVALID_ARG);
    ToC(M[index], out_info);
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

{ Next message for the transport. On KS_OK, *data/*size describe the
  buffer, valid until ks_packet_release(source, *packet). }
function ks_source_next_update(source: Pointer; timeout_ms: cuint32; out_packet: PPointer;
  out_data: PPointer; out_size: pcint32): cint; cdecl;
var
  P: TKSPacket;
begin
  try
    if (out_packet = nil) or (out_data = nil) or (out_size = nil) then
      Exit(KS_E_INVALID_ARG);
    out_packet^ := nil;
    if not SrcOf(source).Manager.GetNextUpdate(P, timeout_ms) then
      Exit(KS_E_TIMEOUT);
    out_packet^ := P;
    out_data^ := P.Memory;
    out_size^ := P.Size;
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

procedure ks_packet_release(source: Pointer; packet: Pointer); cdecl;
begin
  try
    SrcOf(source).Manager.ReleasePacket(TKSPacket(packet));
  except
  end;
end;

function ks_source_get_stats(source: Pointer; out_stats: PKSCSourceStats): cint; cdecl;
var
  S: TKSSourceStatistics;
begin
  try
    if out_stats = nil then
      Exit(KS_E_INVALID_ARG);
    S := SrcOf(source).Manager.GetStatistics;
    FillChar(out_stats^, SizeOf(out_stats^), 0);
    out_stats^.capture_fps := S.CaptureFPS;
    out_stats^.processed_fps := S.ProcessedFPS;
    out_stats^.frames_captured := S.FramesCaptured;
    out_stats^.frames_processed := S.FramesProcessed;
    out_stats^.frames_dropped := S.FramesDropped;
    out_stats^.key_frames := S.KeyFrames;
    out_stats^.total_tiles := S.TotalTiles;
    out_stats^.modified_tiles := S.ModifiedTiles;
    out_stats^.modified_percent := S.ModifiedPercent;
    out_stats^.compression_ratio := S.CompressionRatio;
    out_stats^.last_frame_encoded_bytes := S.LastFrameEncodedBytes;
    out_stats^.total_encoded_bytes := S.TotalEncodedBytes;
    out_stats^.capture_ms := S.CaptureTimeMs.Value;
    out_stats^.diff_ms := S.DiffTimeMs.Value;
    out_stats^.encode_ms := S.EncodeTimeMs.Value;
    out_stats^.queued_packets := S.QueuedPackets;
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

{ ---- receiver ---- }

function ks_receiver_create(decoder_threads: cint32; out_receiver: PPointer): cint; cdecl;
var
  R: TKSCReceiver;
begin
  if out_receiver = nil then
    Exit(KS_E_INVALID_ARG);
  out_receiver^ := nil;
  R := TKSCReceiver.Create;
  try
    R.Receiver := TKorgScreenReceiver.Create;
    R.Receiver.Initialize(decoder_threads);
    R.Img := TKSImage.Create;
    out_receiver^ := R;
    Result := KS_OK;
  except
    on E: Exception do
    begin
      R.Free;
      Result := Fail(E);
    end;
  end;
end;

procedure ks_receiver_destroy(receiver: Pointer); cdecl;
begin
  try
    TKSCReceiver(receiver).Free;
  except
  end;
end;

function RcvOf(receiver: Pointer): TKSCReceiver; inline;
begin
  if receiver = nil then
    raise EKorgScreen.Create('nil receiver');
  Result := TKSCReceiver(receiver);
end;

{ Returns the TKSApplyResult value (0..6, see KS_APPLY_* in the header). }
function ks_receiver_apply(receiver: Pointer; data: Pointer; size: cint32): cint; cdecl;
begin
  try
    if size < 0 then
      Exit(KS_E_INVALID_ARG);
    Result := Ord(RcvOf(receiver).Receiver.ApplyUpdate(data, size));
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_receiver_state(receiver: Pointer): cint; cdecl;
begin
  try
    Result := Ord(RcvOf(receiver).Receiver.State);
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_receiver_need_key_frame(receiver: Pointer): cint; cdecl;
begin
  try
    Result := Ord(RcvOf(receiver).Receiver.NeedKeyFrame);
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_receiver_reset(receiver: Pointer): cint; cdecl;
begin
  try
    RcvOf(receiver).Receiver.Reset;
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_receiver_monitor_count(receiver: Pointer): cint; cdecl;
begin
  try
    Result := Length(RcvOf(receiver).Receiver.GetMonitors);
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_receiver_get_monitor(receiver: Pointer; index: cint32; out_info: PKSCMonitorInfo): cint; cdecl;
var
  M: TKSMonitorInfoArray;
begin
  try
    M := RcvOf(receiver).Receiver.GetMonitors;
    if (out_info = nil) or (index < 0) or (index > High(M)) then
      Exit(KS_E_INVALID_ARG);
    ToC(M[index], out_info);
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function CopyOut(Img: TKSImage; dst: PByte; dst_stride: cint32; dst_size: cint64): cint;
var
  Y: Integer;
begin
  if (dst = nil) or (dst_stride < Img.Width * 4) or
    (dst_size < Int64(dst_stride) * (Img.Height - 1) + Img.Width * 4) then
    Exit(KS_E_BUFFER_TOO_SMALL);
  for Y := 0 to Img.Height - 1 do
    Move(Img.ScanLine(Y)^, (dst + PtrInt(Y) * dst_stride)^, PtrInt(Img.Width) * 4);
  Result := KS_OK;
end;

{ Copies a monitor as BGRA32 rows of dst_stride bytes. }
function ks_receiver_get_monitor_image(receiver: Pointer; monitor_id: cuint32; dst: Pointer;
  dst_stride: cint32; dst_size: cint64): cint; cdecl;
var
  R: TKSCReceiver;
begin
  try
    R := RcvOf(receiver);
    if not R.Receiver.GetMonitorImage(monitor_id, R.Img) then
      Exit(KS_E_INVALID_ARG);
    Result := CopyOut(R.Img, dst, dst_stride, dst_size);
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_receiver_get_virtual_bounds(receiver: Pointer; x, y, width, height: pcint32): cint; cdecl;
var
  L: TKSMonitorLayout;
  B: TKSRect;
  M: TKSMonitorInfoArray;
begin
  try
    M := RcvOf(receiver).Receiver.GetMonitors;
    L := TKSMonitorLayout.Create;
    try
      if Length(M) > 0 then
        L.SetMonitors(M);
      B := L.VirtualBounds;
    finally
      L.Free;
    end;
    if x <> nil then x^ := B.X;
    if y <> nil then y^ := B.Y;
    if width <> nil then width^ := B.Width;
    if height <> nil then height^ := B.Height;
    Result := KS_OK;
  except
    on E: Exception do Result := Fail(E);
  end;
end;

function ks_receiver_get_virtual_image(receiver: Pointer; dst: Pointer; dst_stride: cint32;
  dst_size: cint64): cint; cdecl;
var
  R: TKSCReceiver;
begin
  try
    R := RcvOf(receiver);
    if not R.Receiver.GetVirtualDesktopImage(R.Img) then
      Exit(KS_E_NOT_AVAILABLE);
    Result := CopyOut(R.Img, dst, dst_stride, dst_size);
  except
    on E: Exception do Result := Fail(E);
  end;
end;

exports
  ks_version, ks_last_error, ks_platform_description,
  ks_source_create, ks_source_destroy, ks_source_push_frame, ks_source_start,
  ks_source_stop, ks_source_pause, ks_source_capture_once, ks_source_set_frame_rate,
  ks_source_set_tile_size, ks_source_set_quality, ks_source_set_codec,
  ks_source_select_monitor, ks_source_force_full_frame, ks_source_resend_configuration,
  ks_source_monitor_count, ks_source_get_monitor, ks_source_next_update, ks_packet_release,
  ks_source_get_stats,
  ks_receiver_create, ks_receiver_destroy, ks_receiver_apply, ks_receiver_state,
  ks_receiver_need_key_frame, ks_receiver_reset, ks_receiver_monitor_count,
  ks_receiver_get_monitor, ks_receiver_get_monitor_image, ks_receiver_get_virtual_bounds,
  ks_receiver_get_virtual_image;

end.
