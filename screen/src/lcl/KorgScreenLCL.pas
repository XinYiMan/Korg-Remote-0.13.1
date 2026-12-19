{ KorgScreenLibrary - LCL helpers (separate package KorgScreenLibraryLCL).

  The core library never uses the LCL. This unit converts TKSImage
  surfaces to/from LCL TBitmap for Lazarus applications, using
  TLazIntfImage with an explicit B8G8R8A8 top-to-bottom description, so
  it works with every widgetset (gtk2, qt5, win32, cocoa). }
unit KorgScreenLCL;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Graphics, IntfGraphics, GraphType, FPImage, KorgScreenTypes, KorgScreenBuffer;

{ Copies Src into Dst (resized). }
procedure KSImageToBitmap(Src: TKSImage; Dst: TBitmap);
{ Copies the rectangle R of Src into Dst (resized to R). }
procedure KSImageRectToBitmap(Src: TKSImage; const R: TKSRect; Dst: TBitmap);
{ Copies an LCL bitmap into Dst (alpha forced to 255). }
procedure KSBitmapToImage(Src: TBitmap; Dst: TKSImage);
{ Draws Img scaled into Canvas.DestRect (creates a temporary bitmap). }
procedure KSDrawImage(Canvas: TCanvas; const DestRect: TRect; Img: TKSImage; Cache: TBitmap);

implementation

procedure KSImageRectToBitmap(Src: TKSImage; const R: TKSRect; Dst: TBitmap);
var
  Intf: TLazIntfImage;
  Desc: TRawImageDescription;
  Y: Integer;
  C: TKSRect;
begin
  C := R.Intersect(Src.BoundsRect);
  Intf := TLazIntfImage.Create(0, 0);
  try
    Desc.Init_BPP32_B8G8R8A8_BIO_TTB(C.Width, C.Height);
    Intf.DataDescription := Desc;
    for Y := 0 to C.Height - 1 do
      Move(Src.PixelPtr(C.X, C.Y + Y)^, Intf.GetDataLineStart(Y)^, PtrInt(C.Width) * 4);
    Dst.LoadFromIntfImage(Intf);
  finally
    Intf.Free;
  end;
end;

procedure KSImageToBitmap(Src: TKSImage; Dst: TBitmap);
begin
  KSImageRectToBitmap(Src, Src.BoundsRect, Dst);
end;

procedure KSBitmapToImage(Src: TBitmap; Dst: TKSImage);
var
  Intf: TLazIntfImage;
  X, Y: Integer;
  C: TFPColor;
  P: PByte;
begin
  Intf := Src.CreateIntfImage;
  try
    Dst.SetSize(Intf.Width, Intf.Height);
    for Y := 0 to Intf.Height - 1 do
    begin
      P := Dst.ScanLine(Y);
      for X := 0 to Intf.Width - 1 do
      begin
        C := Intf.Colors[X, Y];
        P[0] := C.Blue shr 8;
        P[1] := C.Green shr 8;
        P[2] := C.Red shr 8;
        P[3] := 255;
        Inc(P, 4);
      end;
    end;
  finally
    Intf.Free;
  end;
end;

procedure KSDrawImage(Canvas: TCanvas; const DestRect: TRect; Img: TKSImage; Cache: TBitmap);
begin
  if (Img = nil) or Img.IsEmpty then
    Exit;
  KSImageToBitmap(Img, Cache);
  Canvas.StretchDraw(DestRect, Cache);
end;

end.
