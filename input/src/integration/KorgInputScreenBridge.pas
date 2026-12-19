{ KorgInputLibrary - integration with KorgScreenLibrary.

  The two libraries share the same monitor model (IDs, physical virtual
  desktop coordinates, orientation and scale wire values, ConfigID
  generation). This unit converts between TKSMonitorInfo / TKSMonitorLayout
  and TKIMonitorInfo / TKorgInputCoordinates, so a controlling application
  that already receives KorgScreen MonitorConfig messages can drive
  TKorgInputSender with the same layout, and the controlled side can feed
  TKorgInputReceiver with the layout KorgScreen captures.

  It is NOT part of KorgInputLibrary.lpk (no dependency on KorgScreen):
  add it to the application together with both packages. }
unit KorgInputScreenBridge;

{$mode objfpc}{$H+}

interface

uses
  KorgScreenTypes, KorgScreenMonitor, KorgInputTypes, KorgInputCoordinates;

function KIFromKSMonitor(const M: TKSMonitorInfo): TKIMonitorInfo;
function KIToKSMonitor(const M: TKIMonitorInfo): TKSMonitorInfo;
function KIFromKSMonitors(const M: TKSMonitorInfoArray): TKIMonitorInfoArray;
function KIToKSMonitors(const M: TKIMonitorInfoArray): TKSMonitorInfoArray;
function KIFromKSRect(const R: TKSRect): TKIRect;
{ Copies a KorgScreen layout (monitors + ConfigID) into Coordinates. }
procedure KIAssignLayout(Coords: TKorgInputCoordinates; Layout: TKSMonitorLayout);

implementation

function KIFromKSMonitor(const M: TKSMonitorInfo): TKIMonitorInfo;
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

function KIToKSMonitor(const M: TKIMonitorInfo): TKSMonitorInfo;
begin
  Result := Default(TKSMonitorInfo);
  Result.MonitorID := M.MonitorID;
  Result.Name := M.Name;
  Result.Width := M.Width;
  Result.Height := M.Height;
  Result.PositionX := M.PositionX;
  Result.PositionY := M.PositionY;
  Result.BitsPerPixel := M.BitsPerPixel;
  Result.Primary := M.Primary;
  Result.Orientation := TKSOrientation(Ord(M.Orientation));
  Result.ScaleFactor := M.ScaleFactor;
end;

function KIFromKSMonitors(const M: TKSMonitorInfoArray): TKIMonitorInfoArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(M));
  for I := 0 to High(M) do
    Result[I] := KIFromKSMonitor(M[I]);
end;

function KIToKSMonitors(const M: TKIMonitorInfoArray): TKSMonitorInfoArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(M));
  for I := 0 to High(M) do
    Result[I] := KIToKSMonitor(M[I]);
end;

function KIFromKSRect(const R: TKSRect): TKIRect;
begin
  Result := TKIRect.Make(R.X, R.Y, R.Width, R.Height);
end;

procedure KIAssignLayout(Coords: TKorgInputCoordinates; Layout: TKSMonitorLayout);
begin
  Coords.SetMonitors(KIFromKSMonitors(Layout.ToArray), Layout.ConfigID);
end;

{ Wire values of the orientation enumerations must stay identical. }
{$IF (Ord(koLandscape) <> Ord(kioLandscape)) or (Ord(koPortrait) <> Ord(kioPortrait)) or
     (Ord(koLandscapeFlipped) <> Ord(kioLandscapeFlipped)) or
     (Ord(koPortraitFlipped) <> Ord(kioPortraitFlipped))}
  {$ERROR Orientation values of KorgScreen and KorgInput differ}
{$ENDIF}

end.
