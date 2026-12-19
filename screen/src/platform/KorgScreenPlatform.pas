{ KorgScreenLibrary - platform backend selection.

  Using this unit links (and registers) every capture backend that is
  actually implemented for the target operating system:

    Linux / FreeBSD (X11)  : x11 (priority 100)
    Windows                : gdi (priority 50)
    all                    : image, push (priority 0, never automatic)

  macOS and Android have no native Pascal backend in this version: use
  the push backend fed by a native bridge (see docs/PLATFORMS.md).
  KSPlatformDescription reports what is available at runtime. }
unit KorgScreenPlatform;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenCapture
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(ANDROID)}
  , KorgScreenX11Api, KorgScreenCaptureX11
  {$ENDIF}
  {$IFDEF WINDOWS}
  , KorgScreenCaptureGDI
  {$ENDIF}
  ;

{ Human readable list of registered backends and their runtime support. }
function KSPlatformDescription: string;

implementation

function KSPlatformDescription: string;
var
  Names: TStringArray;
  I: Integer;
  C: TKSCaptureBackendClass;
begin
  Result := {$I %FPCTARGETOS%} + '-' + {$I %FPCTARGETCPU%} + ':';
  Names := KSBackendNames;
  for I := 0 to High(Names) do
  begin
    C := KSFindBackend(Names[I]);
    Result := Result + ' ' + Names[I];
    if C.IsSupported then
      Result := Result + '(ok)'
    else
      Result := Result + '(unavailable)';
  end;
end;

end.
