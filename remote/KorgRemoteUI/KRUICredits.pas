{ Korg Remote - "Crediti" page shared by the programs with a window
  (KorgRemote, KorgRemoteAdmin, KorgRemoteServerConfig). The text is
  KRCreditsText (common/KorgRemoteCommon/src/KRTypes.pas), the same one the
  console programs print with --credits.
  0.12.1: logo of the program on the left of the text (KRUILogo).
  Depends only on the LCL, KRTypes and KRUILogo. }
unit KRUICredits;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, StdCtrls, ComCtrls, ExtCtrls, Graphics, KRTypes, KRUILogo, KRLang,
  KRUILang;

{ Adds the "Crediti" page at the end of APages. }
function KRUIAddCreditsTab(APages: TPageControl; const AProgram: string): TTabSheet;

implementation

function KRUIAddCreditsTab(APages: TPageControl; const AProgram: string): TTabSheet;
var
  M: TMemo;
  Img: TImage;
  P: TPanel;
begin
  Result := APages.AddTabSheet;
  Result.Caption := _('Crediti');
  P := TPanel.Create(Result);
  P.Parent := Result;
  P.Align := alTop;
  P.Height := 44;
  P.BevelOuter := bvNone;
  KRUIAddLanguageChoice(Result, P, 12, 8);
  Img := KRUILogoImage(Result, Result, 160);
  Img.Align := alLeft;
  Img.Center := False;
  Img.AntialiasingMode := amOn;
  Img.BorderSpacing.Around := 12;
  M := TMemo.Create(Result);
  M.Parent := Result;
  M.Align := alClient;
  M.BorderSpacing.Around := 12;
  M.ReadOnly := True;
  M.ScrollBars := ssAutoVertical;
  M.WordWrap := True;
  M.Color := clForm;
  M.BorderStyle := bsNone;
  M.Lines.Text := KRCreditsText(AProgram);
end;

end.
