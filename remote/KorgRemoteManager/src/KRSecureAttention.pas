{ KorgRemoteManager - Ctrl+Alt+Del on the assisted computer.

  Windows does not let a program press it: only a service may ask for it
  (SendSAS of sas.dll). The small service KorgRemoteSAS, installed once by
  an administrator, waits on a named event and does it for us. Without the
  service the answer is ksrUnavailable and the operator is told why.

  On the other systems it is a key combination like the others. }
unit KRSecureAttention;

{$mode objfpc}{$H+}

interface

uses
  KRTypes;

const
  { created by the service; interactive users may only signal it }
  KR_SAS_EVENT = 'Global\KorgRemoteSAS';

{ True when Ctrl+Alt+Del must go through KRPressSecureAttention. }
function KRNeedsSecureAttention: Boolean;
{ True when the service is running (always on the other systems). }
function KRSecureAttentionReady: Boolean;
function KRPressSecureAttention: TKRShortcutResult;

implementation

{$IFDEF WINDOWS}
uses
  Windows;

function OpenSasEvent: HANDLE;
begin
  Result := OpenEventA(EVENT_MODIFY_STATE, False, PAnsiChar(KR_SAS_EVENT));
end;
{$ENDIF}

function KRNeedsSecureAttention: Boolean;
begin
  Result := {$IFDEF WINDOWS}True{$ELSE}False{$ENDIF};
end;

function KRSecureAttentionReady: Boolean;
{$IFDEF WINDOWS}
var
  H: HANDLE;
begin
  H := OpenSasEvent;
  Result := H <> 0;
  if Result then CloseHandle(H);
end;
{$ELSE}
begin
  Result := True;
end;
{$ENDIF}

function KRPressSecureAttention: TKRShortcutResult;
{$IFDEF WINDOWS}
var
  H: HANDLE;
begin
  H := OpenSasEvent;
  if H = 0 then Exit(ksrUnavailable);
  if SetEvent(H) then Result := ksrSent else Result := ksrFailed;
  CloseHandle(H);
end;
{$ELSE}
begin
  Result := ksrUnavailable;
end;
{$ENDIF}

end.
