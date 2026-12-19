{ KorgScreenLibrary - Raw codec (KS_CODEC_RAW).

  Uncompressed pixels, rows packed without padding. The encoder emits
  BGR24 (alpha carries no information for desktop content); the decoder
  accepts any TKSPixelFormat. Always available; used as fallback. }
unit KorgScreenCodecRaw;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes, KorgScreenBuffer, KorgScreenMemory, KorgScreenCodec;

type
  TKSRawCodec = class(TKSCodec)
  public
    class function CodecID: TKSCodecID; override;
    class function CodecName: string; override;
    function Encode(Src: TKSImage; const R: TKSRect; Output: TKSByteBuffer;
      out Format: TKSPixelFormat): Boolean; override;
    procedure Decode(Data: PByte; DataSize: PtrInt; Format: TKSPixelFormat;
      Dst: TKSImage); override;
  end;

implementation

class function TKSRawCodec.CodecID: TKSCodecID;
begin
  Result := KS_CODEC_RAW;
end;

class function TKSRawCodec.CodecName: string;
begin
  Result := 'raw';
end;

function TKSRawCodec.Encode(Src: TKSImage; const R: TKSRect;
  Output: TKSByteBuffer; out Format: TKSPixelFormat): Boolean;
begin
  Format := kpfBGR24;
  KSPackRect(Src, R, Format, Output.Reserve(KSPackedSize(R, Format)));
  Result := True;
end;

procedure TKSRawCodec.Decode(Data: PByte; DataSize: PtrInt;
  Format: TKSPixelFormat; Dst: TKSImage);
begin
  if DataSize <> PtrInt(Dst.Width) * Dst.Height * KSBytesPerPixel(Format) then
    raise EKSInvalidData.CreateFmt('Raw data size %d does not match %dx%d',
      [DataSize, Dst.Width, Dst.Height]);
  KSUnpackRect(Data, Format, Dst);
end;

initialization
  KSRegisterCodec(TKSRawCodec);

end.
