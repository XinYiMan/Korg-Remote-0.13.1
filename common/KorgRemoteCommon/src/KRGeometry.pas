{ KorgRemoteCommon - monitors and virtual desktop geometry, in a form that
  does not depend on KorgScreenLibrary or KorgInputLibrary. The Manager
  converts from/to TKSMonitorInfo and TKIMonitorInfo (same MonitorID by
  design of the two libraries); the user interfaces only use this. }
unit KRGeometry;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, KRTypes;

type
  TKRMonitorInfo = record
    MonitorID: LongWord;   // <> 0, stable, same value as KorgScreen / KorgInput
    Name: UTF8String;
    X, Y: LongInt;         // position in the virtual desktop (physical pixels, may be negative)
    Width, Height: LongWord;
    Primary: Boolean;
    Orientation: Byte;     // 0, 1 (90), 2 (180), 3 (270)
    ScaleX1000: LongWord;  // 0 = unknown (1.0)
  end;
  TKRMonitorArray = array of TKRMonitorInfo;

  TKRRect = record
    Left, Top: LongInt;
    Width, Height: LongWord;
  end;

function KRMonitor(AID: LongWord; const AName: UTF8String; AX, AY: LongInt;
  AW, AH: LongWord; APrimary: Boolean = False): TKRMonitorInfo;
function KRRect(ALeft, ATop: LongInt; AWidth, AHeight: LongWord): TKRRect;

{ Bounding box of all monitors (zero rectangle if none). }
function KRVirtualBounds(const M: TKRMonitorArray): TKRRect;
function KRFindMonitor(const M: TKRMonitorArray; AID: LongWord; out AIndex: Integer): Boolean;
function KRPrimaryMonitor(const M: TKRMonitorArray; out AIndex: Integer): Boolean;
{ Monitor containing the virtual point (X, Y); False when in a gap. }
function KRMonitorAt(const M: TKRMonitorArray; X, Y: LongInt; out AIndex: Integer): Boolean;
function KRSameLayout(const A, B: TKRMonitorArray): Boolean;
{ Ids non-zero and unique, sizes within limits, at most KR_MAX_MONITORS. }
function KRValidateMonitors(const M: TKRMonitorArray; out AError: string): Boolean;
{ Rectangle of one monitor, or of the whole desktop when AID = 0. }
function KRSourceRect(const M: TKRMonitorArray; AID: LongWord; out R: TKRRect): Boolean;

implementation

function KRMonitor(AID: LongWord; const AName: UTF8String; AX, AY: LongInt;
  AW, AH: LongWord; APrimary: Boolean): TKRMonitorInfo;
begin
  Result := Default(TKRMonitorInfo);
  Result.MonitorID := AID;
  Result.Name := AName;
  Result.X := AX;
  Result.Y := AY;
  Result.Width := AW;
  Result.Height := AH;
  Result.Primary := APrimary;
end;

function KRRect(ALeft, ATop: LongInt; AWidth, AHeight: LongWord): TKRRect;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Width := AWidth;
  Result.Height := AHeight;
end;

function KRVirtualBounds(const M: TKRMonitorArray): TKRRect;
var
  I: Integer;
  L, T, R, B: Int64;
begin
  Result := KRRect(0, 0, 0, 0);
  if Length(M) = 0 then Exit;
  L := M[0].X;
  T := M[0].Y;
  R := Int64(M[0].X) + M[0].Width;
  B := Int64(M[0].Y) + M[0].Height;
  for I := 1 to High(M) do
  begin
    if M[I].X < L then L := M[I].X;
    if M[I].Y < T then T := M[I].Y;
    if Int64(M[I].X) + M[I].Width > R then R := Int64(M[I].X) + M[I].Width;
    if Int64(M[I].Y) + M[I].Height > B then B := Int64(M[I].Y) + M[I].Height;
  end;
  Result := KRRect(LongInt(L), LongInt(T), LongWord(R - L), LongWord(B - T));
end;

function KRFindMonitor(const M: TKRMonitorArray; AID: LongWord; out AIndex: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(M) do
    if M[I].MonitorID = AID then
    begin
      AIndex := I;
      Exit(True);
    end;
  AIndex := -1;
  Result := False;
end;

function KRPrimaryMonitor(const M: TKRMonitorArray; out AIndex: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(M) do
    if M[I].Primary then
    begin
      AIndex := I;
      Exit(True);
    end;
  AIndex := -1;
  if Length(M) > 0 then AIndex := 0;
  Result := AIndex >= 0;
end;

function KRMonitorAt(const M: TKRMonitorArray; X, Y: LongInt; out AIndex: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(M) do
    if (X >= M[I].X) and (Int64(X) < Int64(M[I].X) + M[I].Width) and
       (Y >= M[I].Y) and (Int64(Y) < Int64(M[I].Y) + M[I].Height) then
    begin
      AIndex := I;
      Exit(True);
    end;
  AIndex := -1;
  Result := False;
end;

function KRSameLayout(const A, B: TKRMonitorArray): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then Exit;
  for I := 0 to High(A) do
    if (A[I].MonitorID <> B[I].MonitorID) or (A[I].X <> B[I].X) or (A[I].Y <> B[I].Y) or
       (A[I].Width <> B[I].Width) or (A[I].Height <> B[I].Height) or
       (A[I].Primary <> B[I].Primary) or (A[I].Orientation <> B[I].Orientation) or
       (A[I].ScaleX1000 <> B[I].ScaleX1000) or (A[I].Name <> B[I].Name) then
      Exit(False);
end;

function KRValidateMonitors(const M: TKRMonitorArray; out AError: string): Boolean;
var
  I, J: Integer;
begin
  AError := '';
  if Length(M) > KR_MAX_MONITORS then
  begin
    AError := 'too many monitors';
    Exit(False);
  end;
  for I := 0 to High(M) do
  begin
    if M[I].MonitorID = 0 then
    begin
      AError := 'monitor id 0';
      Exit(False);
    end;
    if (M[I].Width = 0) or (M[I].Height = 0) or (M[I].Width > 65536) or (M[I].Height > 65536) then
    begin
      AError := 'invalid monitor size';
      Exit(False);
    end;
    if M[I].Orientation > 3 then
    begin
      AError := 'invalid orientation';
      Exit(False);
    end;
    if Length(M[I].Name) > KR_MAX_NAME_LENGTH then
    begin
      AError := 'monitor name too long';
      Exit(False);
    end;
    for J := 0 to I - 1 do
      if M[J].MonitorID = M[I].MonitorID then
      begin
        AError := 'duplicate monitor id';
        Exit(False);
      end;
  end;
  Result := True;
end;

function KRSourceRect(const M: TKRMonitorArray; AID: LongWord; out R: TKRRect): Boolean;
var
  I: Integer;
begin
  if AID = 0 then
  begin
    R := KRVirtualBounds(M);
    Exit(Length(M) > 0);
  end;
  Result := KRFindMonitor(M, AID, I);
  if Result then
    R := KRRect(M[I].X, M[I].Y, M[I].Width, M[I].Height)
  else
    R := KRRect(0, 0, 0, 0);
end;

end.
