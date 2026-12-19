{ KorgInputLibrary - platform backend selection.

  Using this unit links (and registers) every backend available for the
  target OS. Backends whose native libraries are missing at runtime
  report IsSupported = False; KICreateInjectBackend / KICreateCaptureBackend
  pick the best supported one. }
unit KorgInputPlatform;

{$I ../KorgInput.inc}

interface

uses
  KorgInputTypes, KorgInputManager
  {$IFDEF MSWINDOWS}, KorgInputWindows{$ENDIF}
  {$IFDEF DARWIN}, KorgInputMacOS{$ENDIF}
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(ANDROID)}, KorgInputX11{$ENDIF}
  , KorgInputExternal;

{ Human readable list of registered backends and their availability. }
function KIDescribeBackends: string;
{ Platform of the running process (best guess). }
function KICurrentPlatform: TKIPlatform;

implementation

uses
  SysUtils;

function KIDescribeBackends: string;
var
  E: TKIBackendEntryArray;
  I: Integer;
begin
  Result := 'inject:';
  E := TKorgInputManager.InjectBackends;
  for I := 0 to High(E) do
    Result := Result + Format(' %s(%d,%s)', [E[I].Name, E[I].Priority,
      BoolToStr(E[I].Supported, 'ok', 'unavailable')]);
  Result := Result + LineEnding + 'capture:';
  E := TKorgInputManager.CaptureBackends;
  for I := 0 to High(E) do
    Result := Result + Format(' %s(%d,%s)', [E[I].Name, E[I].Priority,
      BoolToStr(E[I].Supported, 'ok', 'unavailable')]);
end;

function KICurrentPlatform: TKIPlatform;
begin
  {$IF DEFINED(MSWINDOWS)}
  Result := kipWindows;
  {$ELSEIF DEFINED(ANDROID)}
  Result := kipAndroid;
  {$ELSEIF DEFINED(DARWIN)}
  Result := kipMacOS;
  {$ELSEIF DEFINED(UNIX)}
  if (GetEnvironmentVariable('XDG_SESSION_TYPE') = 'wayland') or
    (GetEnvironmentVariable('WAYLAND_DISPLAY') <> '') then
    Result := kipLinuxWayland
  else
    Result := kipLinuxX11;
  {$ELSE}
  Result := kipUnknown;
  {$ENDIF}
end;

end.
