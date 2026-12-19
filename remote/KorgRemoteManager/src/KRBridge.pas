{ KorgRemoteManager - conversions between the monitor models of
  KorgScreenLibrary (TKSMonitorInfo), KorgInputLibrary (TKIMonitorInfo)
  and KorgRemoteCommon (TKRMonitorInfo), plus the network/common enum
  mappings.

  The same conversion exists in input/src/integration/KorgInputScreenBridge
  (kept there as an example of the library); the Manager has its own copy
  because KorgInputLibrary must not depend on KorgScreenLibrary
  (docs/ARCHITECTURE.md §3). The compile-time checks below guarantee that
  the wire values the conversions rely on stay identical. }
unit KRBridge;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, KorgScreenTypes, KorgInputTypes, Korg.Network.Types, KRTypes, KRGeometry;

function KRFromKSMonitor(const M: TKSMonitorInfo): TKRMonitorInfo;
function KRFromKSMonitors(const M: TKSMonitorInfoArray): TKRMonitorArray;
function KIFromKSMonitorKR(const M: TKSMonitorInfo): TKIMonitorInfo;
function KIFromKSMonitorsKR(const M: TKSMonitorInfoArray): TKIMonitorInfoArray;
function KRTransportFromNetwork(AMethod: TKorgConnectionMethod): TKRTransportKind;

implementation

function ScaleToX1000(S: Double): LongWord;
begin
  if (S <= 0) or (S > 100) then
    Result := 0
  else
    Result := Round(S * 1000);
end;

function KRFromKSMonitor(const M: TKSMonitorInfo): TKRMonitorInfo;
begin
  Result := Default(TKRMonitorInfo);
  Result.MonitorID := M.MonitorID;
  Result.Name := M.Name;
  Result.X := M.PositionX;
  Result.Y := M.PositionY;
  if M.Width > 0 then Result.Width := M.Width;
  if M.Height > 0 then Result.Height := M.Height;
  Result.Primary := M.Primary;
  Result.Orientation := Ord(M.Orientation);
  Result.ScaleX1000 := ScaleToX1000(M.ScaleFactor);
end;

function KRFromKSMonitors(const M: TKSMonitorInfoArray): TKRMonitorArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(M));
  for I := 0 to High(M) do
    Result[I] := KRFromKSMonitor(M[I]);
end;

function KIFromKSMonitorKR(const M: TKSMonitorInfo): TKIMonitorInfo;
begin
  Result := Default(TKIMonitorInfo);
  Result.MonitorID := M.MonitorID;
  Result.Name := M.Name;
  Result.Width := M.Width;
  Result.Height := M.Height;
  Result.PositionX := M.PositionX;
  Result.PositionY := M.PositionY;
  Result.BitsPerPixel := M.BitsPerPixel;
  Result.Primary := M.Primary;
  Result.Orientation := TKIOrientation(Ord(M.Orientation));   // same wire values
  Result.ScaleFactor := M.ScaleFactor;
end;

function KIFromKSMonitorsKR(const M: TKSMonitorInfoArray): TKIMonitorInfoArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(M));
  for I := 0 to High(M) do
    Result[I] := KIFromKSMonitorKR(M[I]);
end;

function KRTransportFromNetwork(AMethod: TKorgConnectionMethod): TKRTransportKind;
begin
  case AMethod of
    kcmUdpDirect: Result := ktkUdpDirect;
    kcmTcpDirect: Result := ktkTcpDirect;
    kcmRelay:     Result := ktkRelay;
  else
    Result := ktkUnknown;
  end;
end;

{ Wire values the conversions rely on. }
{$IF (Ord(koLandscape) <> Ord(kioLandscape)) or (Ord(koPortrait) <> Ord(kioPortrait)) or
     (Ord(koLandscapeFlipped) <> Ord(kioLandscapeFlipped)) or
     (Ord(koPortraitFlipped) <> Ord(kioPortraitFlipped))}
  {$ERROR Orientation values of KorgScreen and KorgInput differ}
{$ENDIF}
{ Channel numbers of KorgRemoteCommon and KorgNetworkLibrary. }
{$IF (KR_CHANNEL_CONTROL <> korgChannelControl) or (KR_CHANNEL_INPUT <> korgChannelInput) or
     (KR_CHANNEL_SCREEN <> korgChannelScreen) or (KR_CHANNEL_TELEMETRY <> korgChannelTelemetry) or
     (KR_CHANNEL_FILE <> korgChannelFile)}
  {$ERROR Channel numbers of KorgRemoteCommon and KorgNetworkLibrary differ}
{$ENDIF}

end.
