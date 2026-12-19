{ KorgRemoteManager - random bytes for session ids, resume tokens and nonces.

  PROVISIONAL (phase 4): reads the operating system generator
  (/dev/urandom on Unix; on other systems the OS UUID generator through
  CreateGUID, 122 random bits per GUID). Phase 6 replaces it with
  TSecureRandom of CryptoLib4Pascal inside KorgRemoteSecurity. Never uses
  the Pascal Random() generator. }
unit KRRandom;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, KRTypes;

{ Raises an exception if the operating system generator is unavailable:
  callers must not continue with predictable values. }
function KRRandomBytes(ACount: Integer): TBytes;
function KRNewSessionId: TKRSessionId;

implementation

{$IFDEF UNIX}
function KRRandomBytes(ACount: Integer): TBytes;
var
  F: TFileStream;
begin
  Result := nil;
  SetLength(Result, ACount);
  if ACount = 0 then Exit;
  F := TFileStream.Create('/dev/urandom', fmOpenRead or fmShareDenyNone);
  try
    F.ReadBuffer(Result[0], ACount);
  finally
    F.Free;
  end;
end;
{$ELSE}
function KRRandomBytes(ACount: Integer): TBytes;
var
  G: TGuid;
  P, N: Integer;
begin
  Result := nil;
  SetLength(Result, ACount);
  P := 0;
  while P < ACount do
  begin
    if CreateGUID(G) <> 0 then
      raise Exception.Create('operating system random generator unavailable');
    // bytes 8..15 of a v4 GUID carry random bits (except the variant bits)
    N := ACount - P;
    if N > 8 then N := 8;
    Move(G.D4[0], Result[P], N);
    Inc(P, N);
  end;
end;
{$ENDIF}

function KRNewSessionId: TKRSessionId;
var
  B: TBytes;
begin
  repeat
    B := KRRandomBytes(KR_SESSION_ID_SIZE);
    KRSessionIdFromBytes(B, Result);
  until not KRIsNullSessionId(Result);
end;

end.
