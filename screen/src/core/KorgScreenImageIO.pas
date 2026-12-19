{ KorgScreenLibrary - image files (fcl-image, no LCL).

  Loads PNG/BMP/JPEG/PPM/TGA files into TKSImage and saves TKSImage as
  PNG or BMP. Used to feed the engine with images from disk (Phase 2
  requirement) and by tests/examples to dump reconstructed frames. }
unit KorgScreenImageIO;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, Classes, KorgScreenTypes, KorgScreenBuffer;

{ Loads a file; format detected by fcl-image from the content/extension. }
function KSLoadImageFile(const AFileName: string): TKSImage;
procedure KSLoadImageFileInto(const AFileName: string; Dst: TKSImage);
{ Saves as PNG (default) or BMP (".bmp" extension). }
procedure KSSaveImageFile(Img: TKSImage; const AFileName: string);

implementation

uses
  FPImage, FPReadPNG, FPReadBMP, FPReadJPEG, FPReadPNM, FPReadTGA,
  FPWritePNG, FPWriteBMP, KorgScreenCodecImage;

procedure KSLoadImageFileInto(const AFileName: string; Dst: TKSImage);
var
  Src: TFPMemoryImage;
  X, Y: Integer;
  C: TFPColor;
  P: PByte;
begin
  Src := TFPMemoryImage.Create(0, 0);
  try
    Src.LoadFromFile(AFileName);
    Dst.SetSize(Src.Width, Src.Height);
    for Y := 0 to Src.Height - 1 do
    begin
      P := Dst.ScanLine(Y);
      for X := 0 to Src.Width - 1 do
      begin
        C := Src.Colors[X, Y];
        P[0] := C.Blue shr 8;
        P[1] := C.Green shr 8;
        P[2] := C.Red shr 8;
        P[3] := 255;
        Inc(P, 4);
      end;
    end;
  finally
    Src.Free;
  end;
end;

function KSLoadImageFile(const AFileName: string): TKSImage;
begin
  Result := TKSImage.Create;
  try
    KSLoadImageFileInto(AFileName, Result);
  except
    Result.Free;
    raise;
  end;
end;

procedure KSSaveImageFile(Img: TKSImage; const AFileName: string);
var
  A: TKSFPImageAdapter;
  W: TFPCustomImageWriter;
begin
  A := TKSFPImageAdapter.CreateView(Img, Img.BoundsRect);
  try
    if SameText(ExtractFileExt(AFileName), '.bmp') then
    begin
      W := TFPWriterBMP.Create;
      TFPWriterBMP(W).BitsPerPixel := 24;
    end
    else
    begin
      W := TFPWriterPNG.Create;
      TFPWriterPNG(W).UseAlpha := False;
      TFPWriterPNG(W).WordSized := False;
      TFPWriterPNG(W).Indexed := False;
    end;
    try
      A.SaveToFile(AFileName, W);
    finally
      W.Free;
    end;
  finally
    A.Free;
  end;
end;

end.
