{ KorgScreenLibrary - headless benchmark / smoke test.

  Captures the real desktop with the best native backend (or a synthetic
  desktop with --synthetic), runs the full pipeline source -> bytes ->
  receiver for N frames and prints timing and size statistics per codec.

  Usage: ConsoleBench [--synthetic] [--frames=N] [--codec=raw|zlib|zstd|png]
                      [--tile=N] [--threads=N] }
program ConsoleBench;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenCapture, KorgScreenManager,
  KorgScreenReceiver, KorgScreenReconstructor, KorgScreenStatistics, KorgScreenCodec,
  KorgScreenProcessor, KorgScreenPlatform, KorgScreenCodecZstd;

function Opt(const Name, Def: string): string;
var
  I: Integer;
begin
  Result := Def;
  for I := 1 to ParamCount do
    if Pos('--' + Name + '=', ParamStr(I)) = 1 then
      Result := Copy(ParamStr(I), Length(Name) + 4, MaxInt)
    else if ParamStr(I) = '--' + Name then
      Result := '1';
end;

function CodecFromName(const S: string): TKSCodecID;
var
  C: TKSCodecClassArray;
  I: Integer;
begin
  C := KSRegisteredCodecs;
  for I := 0 to High(C) do
    if SameText(C[I].CodecName, S) then
      Exit(C[I].CodecID);
  raise Exception.Create('unknown codec ' + S);
end;

var
  Mgr: TKorgScreenManager;
  Recv: TKorgScreenReceiver;
  Backend: TKSCaptureBackend;
  Img: TKSImageCaptureBackend;
  P: TKSPacket;
  I, Frames, X: Integer;
  S: TKSSourceStatistics;
  RS: TKSReceiverStatistics;
  R: TKSProcessResult;
  M: TKSMonitorInfoArray;
  T0: QWord;
  Bytes: Int64;
begin
  WriteLn('KorgScreenLibrary ', KS_LIBRARY_VERSION, ' - ', KSPlatformDescription);
  WriteLn('zstd: ', KSZstdLibraryName, ' ', KSZstdVersion);
  Frames := StrToInt(Opt('frames', '30'));
  Mgr := TKorgScreenManager.Create;
  Recv := TKorgScreenReceiver.Create;
  try
    Mgr.EncoderThreads := StrToInt(Opt('threads', '-1'));
    if Opt('synthetic', '') <> '' then
    begin
      Img := TKSImageCaptureBackend.Create;
      SetLength(M, 2);
      M[0] := KSMonitor(1, 0, 0, 1920, 1080, True, 'synthetic-1');
      M[1] := KSMonitor(2, -1280, 0, 1280, 1024, False, 'synthetic-2');
      Img.SetMonitors(M);
      Backend := Img;
    end
    else
    begin
      Img := nil;
      Backend := KSCreateBestBackend;
      if Backend = nil then
      begin
        WriteLn('No native capture backend available; use --synthetic');
        Halt(1);
      end;
    end;
    if not Mgr.Initialize(Backend, True) then
    begin
      WriteLn('Initialize failed: ', Mgr.LastError);
      Halt(1);
    end;
    if Opt('codec', '') <> '' then
      Mgr.SetCompression(CodecFromName(Opt('codec', '')));
    if Opt('tile', '') <> '' then
      Mgr.SetTileSize(StrToInt(Opt('tile', '64')));
    WriteLn('backend: ', Mgr.BackendName, '  codec: ',
      KSCodecName(Mgr.GetOptions.Policy.DefaultCodec), '  tile: ', Mgr.GetOptions.TileWidth);
    M := Mgr.GetMonitors;
    for I := 0 to High(M) do
      WriteLn('  ', M[I].ToString);
    Recv.Initialize;
    Bytes := 0;
    T0 := KSNowMicro;
    for I := 1 to Frames do
    begin
      if Img <> nil then
      begin
        { simulate typing / scrolling on the synthetic desktop }
        for X := 0 to 20 do
          Img.MonitorImage(1).FillRect(TKSRect.Make(100 + ((I * 21 + X) mod 1700), 200 + (I mod 40) * 20, 8, 14),
            KSRGB(I * 7, X * 11, 99));
        Img.MarkAllChanged(1);
      end;
      R := Mgr.CaptureOnce;
      while Mgr.GetNextUpdate(P) do
      begin
        Inc(Bytes, P.Size);
        Recv.ApplyUpdate(P.Memory, P.Size);
        Mgr.ReleasePacket(P);
      end;
      if (I = 1) or (I mod 10 = 0) then
        WriteLn(Format('frame %3d: %s tiles %d/%d rects %d encoded %d bytes',
          [I, BoolToStr(R.Emitted, KSFrameKindToStr(R.Kind), 'none'), R.DirtyTiles, R.TotalTiles, R.Encode.Regions,
           R.Encode.EncodedBytes]));
    end;
    S := Mgr.GetStatistics;
    RS := Recv.GetStatistics;
    WriteLn;
    WriteLn(Format('frames: %d in %.2f s  (%.1f fps pipeline, single thread driver)',
      [Frames, (KSNowMicro - T0) / 1e6, Frames / ((KSNowMicro - T0) / 1e6)]));
    WriteLn(Format('capture  %.2f ms   diff %.2f ms   encode %.2f ms   decode %.2f ms   apply %.2f ms',
      [S.CaptureTimeMs.Value, S.DiffTimeMs.Value, S.EncodeTimeMs.Value, RS.DecodeTimeMs.Value,
       RS.ApplyTimeMs.Value]));
    WriteLn(Format('key frame: %d bytes (raw %d)  compression ratio %.1f:1  total sent %d bytes',
      [S.LastKeyFrameEncodedBytes, S.FullFrameRawBytes, S.CompressionRatio, Bytes]));
    WriteLn('receiver state: ', KSSyncStateToStr(Recv.State), '  frames completed: ', RS.FramesCompleted);
  finally
    Recv.Free;
    Mgr.Free;
  end;
end.
