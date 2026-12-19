{ KorgScreenLibrary - monitor layout.

  TKSMonitorLayout holds the set of monitors forming the virtual desktop.
  Monitors may have different resolutions and negative positions (left
  of / above the primary monitor). Layout comparison reports what
  changed, which drives key-frame and reconfiguration decisions. }
unit KorgScreenMonitor;

{$I ../KorgScreen.inc}

interface

uses
  SysUtils, KorgScreenTypes;

type
  TKSLayoutChange = (
    klcMonitorAdded,
    klcMonitorRemoved,
    klcResolutionChanged,
    klcPositionChanged,
    klcOrientationChanged,
    klcPrimaryChanged,
    klcOtherChanged       // bpp, scale, name
  );
  TKSLayoutChanges = set of TKSLayoutChange;

  TKSMonitorLayout = class
  private
    FMonitors: TKSMonitorInfoArray;
    FConfigID: LongWord;
    function GetCount: Integer; inline;
    function GetMonitor(Index: Integer): TKSMonitorInfo;
  public
    constructor Create; overload;
    constructor Create(const AMonitors: TKSMonitorInfoArray); overload;
    procedure Assign(Src: TKSMonitorLayout);
    { Replaces the monitors. Validates the list (raises EKorgScreen). }
    procedure SetMonitors(const AMonitors: TKSMonitorInfoArray);
    procedure Clear;
    function IndexOf(AID: TKSMonitorID): Integer;
    function Find(AID: TKSMonitorID; out Info: TKSMonitorInfo): Boolean;
    function PrimaryIndex: Integer;
    { Union of all monitor bounds in virtual-desktop coordinates. The
      origin is negative when monitors are left of / above (0,0). }
    function VirtualBounds: TKSRect;
    function TotalPixels: Int64;
    function SameAs(Other: TKSMonitorLayout): Boolean;
    function ToArray: TKSMonitorInfoArray;
    function ToString: string; override;
    property Count: Integer read GetCount;
    property Monitors[Index: Integer]: TKSMonitorInfo read GetMonitor; default;
    { Generation number assigned by the source each time the layout
      changes; carried on the wire to bind frames to a configuration. }
    property ConfigID: LongWord read FConfigID write FConfigID;
  end;

{ Validates a monitor list: unique non-zero IDs, positive sizes. }
procedure KSValidateMonitors(const AMonitors: TKSMonitorInfoArray);

{ What changed between two monitor lists (matched by MonitorID). }
function KSCompareLayouts(const OldList, NewList: TKSMonitorInfoArray): TKSLayoutChanges;

function KSLayoutChangesToStr(C: TKSLayoutChanges): string;

{ Makes IDs unique by incrementing duplicates (used by backends whose
  stable IDs are derived from names). }
procedure KSMakeIDsUnique(var AMonitors: TKSMonitorInfoArray);

implementation

procedure KSValidateMonitors(const AMonitors: TKSMonitorInfoArray);
var
  I, J: Integer;
begin
  for I := 0 to High(AMonitors) do
  begin
    if AMonitors[I].MonitorID = 0 then
      raise EKorgScreen.Create('MonitorID 0 is reserved');
    if (AMonitors[I].Width <= 0) or (AMonitors[I].Height <= 0) then
      raise EKorgScreen.CreateFmt('Monitor %u has invalid size %dx%d',
        [QWord(AMonitors[I].MonitorID), AMonitors[I].Width, AMonitors[I].Height]);
    for J := 0 to I - 1 do
      if AMonitors[J].MonitorID = AMonitors[I].MonitorID then
        raise EKorgScreen.CreateFmt('Duplicate MonitorID %u', [QWord(AMonitors[I].MonitorID)]);
  end;
end;

function FindIn(const L: TKSMonitorInfoArray; AID: TKSMonitorID): Integer;
var
  I: Integer;
begin
  for I := 0 to High(L) do
    if L[I].MonitorID = AID then
      Exit(I);
  Result := -1;
end;

function KSCompareLayouts(const OldList, NewList: TKSMonitorInfoArray): TKSLayoutChanges;
var
  I, J: Integer;
  A, B: TKSMonitorInfo;
begin
  Result := [];
  for I := 0 to High(OldList) do
    if FindIn(NewList, OldList[I].MonitorID) < 0 then
      Include(Result, klcMonitorRemoved);
  for I := 0 to High(NewList) do
  begin
    J := FindIn(OldList, NewList[I].MonitorID);
    if J < 0 then
    begin
      Include(Result, klcMonitorAdded);
      Continue;
    end;
    A := OldList[J];
    B := NewList[I];
    if (A.Width <> B.Width) or (A.Height <> B.Height) then
      Include(Result, klcResolutionChanged);
    if (A.PositionX <> B.PositionX) or (A.PositionY <> B.PositionY) then
      Include(Result, klcPositionChanged);
    if A.Orientation <> B.Orientation then
      Include(Result, klcOrientationChanged);
    if A.Primary <> B.Primary then
      Include(Result, klcPrimaryChanged);
    if (A.BitsPerPixel <> B.BitsPerPixel) or (A.Name <> B.Name) or
      (Abs(A.ScaleFactor - B.ScaleFactor) >= 0.001) then
      Include(Result, klcOtherChanged);
  end;
end;

function KSLayoutChangesToStr(C: TKSLayoutChanges): string;
const
  Names: array[TKSLayoutChange] of string = ('added', 'removed', 'resolution',
    'position', 'orientation', 'primary', 'other');
var
  X: TKSLayoutChange;
begin
  Result := '';
  for X in C do
  begin
    if Result <> '' then
      Result := Result + ',';
    Result := Result + Names[X];
  end;
  if Result = '' then
    Result := 'none';
end;

procedure KSMakeIDsUnique(var AMonitors: TKSMonitorInfoArray);
var
  I, J: Integer;
  Clash: Boolean;
begin
  for I := 0 to High(AMonitors) do
  begin
    if AMonitors[I].MonitorID = 0 then
      AMonitors[I].MonitorID := 1;
    repeat
      Clash := False;
      for J := 0 to I - 1 do
        if AMonitors[J].MonitorID = AMonitors[I].MonitorID then
        begin
          Clash := True;
          Inc(AMonitors[I].MonitorID);
          if AMonitors[I].MonitorID = 0 then
            AMonitors[I].MonitorID := 1;
          Break;
        end;
    until not Clash;
  end;
end;

{ TKSMonitorLayout }

constructor TKSMonitorLayout.Create;
begin
  inherited Create;
end;

constructor TKSMonitorLayout.Create(const AMonitors: TKSMonitorInfoArray);
begin
  Create;
  SetMonitors(AMonitors);
end;

procedure TKSMonitorLayout.Assign(Src: TKSMonitorLayout);
begin
  FMonitors := Copy(Src.FMonitors);
  FConfigID := Src.FConfigID;
end;

procedure TKSMonitorLayout.SetMonitors(const AMonitors: TKSMonitorInfoArray);
begin
  KSValidateMonitors(AMonitors);
  FMonitors := Copy(AMonitors);
end;

procedure TKSMonitorLayout.Clear;
begin
  FMonitors := nil;
end;

function TKSMonitorLayout.GetCount: Integer;
begin
  Result := Length(FMonitors);
end;

function TKSMonitorLayout.GetMonitor(Index: Integer): TKSMonitorInfo;
begin
  if (Index < 0) or (Index >= Length(FMonitors)) then
    raise EKorgScreen.CreateFmt('Monitor index %d out of range', [Index]);
  Result := FMonitors[Index];
end;

function TKSMonitorLayout.IndexOf(AID: TKSMonitorID): Integer;
begin
  Result := FindIn(FMonitors, AID);
end;

function TKSMonitorLayout.Find(AID: TKSMonitorID; out Info: TKSMonitorInfo): Boolean;
var
  I: Integer;
begin
  I := IndexOf(AID);
  Result := I >= 0;
  if Result then
    Info := FMonitors[I]
  else
    Info := Default(TKSMonitorInfo);
end;

function TKSMonitorLayout.PrimaryIndex: Integer;
var
  I: Integer;
begin
  for I := 0 to High(FMonitors) do
    if FMonitors[I].Primary then
      Exit(I);
  if Length(FMonitors) > 0 then
    Result := 0
  else
    Result := -1;
end;

function TKSMonitorLayout.VirtualBounds: TKSRect;
var
  I: Integer;
begin
  Result := TKSRect.Make(0, 0, 0, 0);
  for I := 0 to High(FMonitors) do
    if I = 0 then
      Result := FMonitors[I].Bounds
    else
      Result := Result.Union(FMonitors[I].Bounds);
end;

function TKSMonitorLayout.TotalPixels: Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FMonitors) do
    Inc(Result, Int64(FMonitors[I].Width) * FMonitors[I].Height);
end;

function TKSMonitorLayout.SameAs(Other: TKSMonitorLayout): Boolean;
begin
  Result := (Other <> nil) and (Other.Count = Count) and
    (KSCompareLayouts(FMonitors, Other.FMonitors) = []);
end;

function TKSMonitorLayout.ToArray: TKSMonitorInfoArray;
begin
  Result := Copy(FMonitors);
end;

function TKSMonitorLayout.ToString: string;
var
  I: Integer;
begin
  Result := Format('Layout config=%u monitors=%d virtual=%s',
    [QWord(FConfigID), Count, VirtualBounds.ToString]);
  for I := 0 to High(FMonitors) do
    Result := Result + LineEnding + '  ' + FMonitors[I].ToString;
end;

end.
