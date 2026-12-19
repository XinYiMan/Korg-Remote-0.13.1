{ KorgRemoteCommon - shared types of Korg Remote.

  Only definitions shared by Security, Manager, applications and servers.
  No dependency on the three libraries, on cryptography or on the LCL
  (see docs/ARCHITECTURE.md §4.1). Things that need a secure random source
  or a hash (new session ids, device ids derived from a public key) live in
  KorgRemoteSecurity; here are only their types, formats and validation. }
unit KRTypes;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

const
  { --- application protocol version (docs/ARCHITECTURE.md §6.4) --- }
  KR_PROTOCOL_MAJOR = 1;
  KR_PROTOCOL_MINOR = 1;  // 1.1: access password in ClientAuth (optional field)
  KR_PRODUCT_VERSION = '0.13.1';

  { --- credits (every program shows them: window "Crediti", --credits) --- }
  KR_CREDITS_AUTHOR = 'Sammarco Francesco';
  KR_CREDITS_EMAIL = 'francesco.sammarco@gmail.com';

  { --- channels of the network session (docs/ARCHITECTURE.md §6.1). Same
    numbers as the korgChannel* constants of KorgNetworkLibrary: the
    Manager checks the equality at compile time; Common cannot use the
    library. Channels 0 and 3 are scheduled at High priority by the
    library, 4 at Normal, 5 Low, 6 Bulk. }
  KR_CHANNEL_CONTROL   = 0;
  KR_CHANNEL_INPUT     = 3;
  KR_CHANNEL_SCREEN    = 4;
  KR_CHANNEL_TELEMETRY = 5;
  KR_CHANNEL_FILE      = 6;

  { --- cipher suites (docs/ARCHITECTURE.md §7.1) --- }
  KR_SUITE_X25519_ED25519_AES256CTR_HMACSHA256 = 1;
  { Development only: no encryption, unverified identities. Accepted only
    when both sides enable AllowInsecureDevelopment (docs/STATUS.md). }
  KR_SUITE_INSECURE_DEVELOPMENT = 0;

  { --- sizes --- }
  KR_SESSION_ID_SIZE   = 16;
  KR_RESUME_TOKEN_SIZE = 32;
  KR_NONCE_SIZE        = 32;
  KR_X25519_KEY_SIZE   = 32;
  KR_ED25519_PUBLIC_KEY_SIZE = 32;
  KR_ED25519_SIGNATURE_SIZE  = 64;

  { --- limits applied by every decoder --- }
  KR_MAX_CONTROL_MESSAGE = 1024 * 1024; // cursor shapes are the largest control messages
  KR_MAX_NAME_LENGTH     = 255;
  KR_MAX_DETAIL_LENGTH   = 1024;
  KR_MAX_PASSWORD_LENGTH = 128;
  KR_MAX_CERTIFICATE     = 8192;
  KR_MAX_MONITORS        = 16;
  KR_MAX_CURSOR_SIDE     = 256;
  KR_MAX_LIST_ITEMS      = 64;

  { 0.12.0: announcement of the rendezvous with the settings the company
    server gives to every computer ("Name=Value" lines, not signed: only
    settings that cannot weaken the security travel this way) }
  KR_TOPIC_SETTINGS = 'kr.settings';
  KR_SETTING_SCREEN_SCALE = 'ScreenScalePercent';
  { 0.13.0: key combinations the operators may send (KRShortcutsToText).
    Missing = all of them, empty = none. It only narrows a fixed list, so it
    can travel unsigned. }
  KR_SETTING_SHORTCUTS = 'Shortcuts';
  { 0.13.1: '1' = Korg Remote starts when the user logs on and the user cannot
    change it. Missing or '0' = the user decides. It never starts a session nor
    grants anything, so it can travel unsigned. }
  KR_SETTING_AUTOSTART = 'Autostart';

  { Device ids are shown and typed by people: 'KR-' + 3 groups of 3 digits. }
  KR_DEVICE_ID_PREFIX = 'KR-';

type
  TKRSessionId = array[0..KR_SESSION_ID_SIZE - 1] of Byte;

  TKRRole = (
    krrViewer,
    krrOperator,
    krrAdministrator
  );

  TKRPermission = (
    krpViewScreen,
    krpControlMouse,
    krpControlKeyboard,
    krpUnattended,
    krpManageConfig,
    krpFileTransfer
  );
  TKRPermissions = set of TKRPermission;

  TKRSessionMode = (
    ksmAttended,     // the local user approves the session
    ksmUnattended    // no approval: requires krpUnattended + device policy
  );

  { docs/ARCHITECTURE.md §8.1 }
  TKRSessionState = (
    kssDisconnected,
    kssConnecting,
    kssAuthenticating,
    kssWaitingForApproval,
    kssConnected,
    kssActive,
    kssPaused,
    kssReconnecting,
    kssClosing,
    kssClosed,
    kssError
  );

  TKRTransportKind = (
    ktkUnknown,
    ktkUdpDirect,
    ktkTcpDirect,
    ktkRelay
  );

  { Optional functions negotiated with Capabilities (§6.4). }
  TKRCapability = (
    kcapScreen,
    kcapInput,
    kcapMultiMonitor,
    kcapCursor,
    kcapFileTransfer,
    kcapClipboard,
    { 0.12.0 }
    kcapScreenScale,   // understands KR_MSG_SCREEN_SCALE (reduced image)
    kcapChat,          // shows KR_MSG_CHAT
    { 0.13.0 }
    kcapShortcuts      // host: understands KR_MSG_SHORTCUT
  );
  TKRCapabilities = set of TKRCapability;

  { 0.13.0: key combinations sent as a command (the operator's own computer
    would keep most of them for itself). Values are part of the protocol:
    append only. }
  TKRShortcut = (
    kscCtrlAltDel,
    kscCtrlShiftEsc,     // Windows: task manager
    kscCtrlEsc,
    kscAltTab,
    kscAltF4,
    kscAltF2,            // Linux desktops: run a command
    kscWin,
    kscWinD,
    kscWinE,
    kscWinR,
    kscWinL,
    kscWinTab,
    kscPrintScreen,
    kscAltPrintScreen
  );
  TKRShortcuts = set of TKRShortcut;

  TKRShortcutResult = (
    ksrSent,
    ksrNotAllowed,       // no keyboard permission, or the control is off
    ksrDisabled,         // not enabled by the company server
    ksrUnavailable,      // the remote system does not let this program do it
    ksrFailed
  );

  { Why a session ended or was refused. Values are part of the protocol:
    append only, never renumber. }
  TKRCloseReason = (
    kcrNone,
    kcrLocalClose,
    kcrRemoteClose,
    kcrUserRejected,
    kcrApprovalTimeout,
    kcrPolicyDenied,
    kcrAuthenticationFailed,
    kcrCertificateRevoked,
    kcrCertificateExpired,
    kcrIncompatibleVersion,
    kcrTimeout,
    kcrNetworkLost,
    kcrProtocolError,
    kcrSecurityError,
    kcrBusy,
    kcrAdminRevoked,
    kcrReconnectExpired,
    kcrShutdown,
    kcrUserInterrupted,
    kcrWrongPassword          // attended session: access password missing or wrong
  );

function KRProtocolVersion(AMajor, AMinor: Byte): Word; inline;
function KRVersionMajor(AVersion: Word): Byte; inline;
function KRVersionMinor(AVersion: Word): Byte; inline;

{ --- session ids --- }
function KRSessionIdToString(const AId: TKRSessionId): string;
function KRTryParseSessionId(const S: string; out AId: TKRSessionId): Boolean;
function KRSameSessionId(const A, B: TKRSessionId): Boolean;
function KRIsNullSessionId(const AId: TKRSessionId): Boolean;
function KRSessionIdFromBytes(const B: TBytes; out AId: TKRSessionId): Boolean;
function KRSessionIdToBytes(const AId: TKRSessionId): TBytes;

{ --- device ids --- }
{ 'KR-123-456-789'. }
function KRIsValidDeviceId(const S: string): Boolean;
{ Accepts what people type ('kr 123 456 789', '123456789', 'KR-123456789')
  and returns the canonical form, or '' if it cannot be a device id. }
function KRNormalizeDeviceId(const S: string): string;
{ Canonical id from a 9-digit number (0..999 999 999). }
function KRDeviceIdFromNumber(N: LongWord): string;

{ --- permissions --- }
function KRPermissionsToBits(P: TKRPermissions): LongWord;
{ Unknown bits (permissions of a newer version) are ignored. }
function KRPermissionsFromBits(B: LongWord): TKRPermissions;
{ Upper bound of what a role may be granted. }
function KRRolePermissions(R: TKRRole): TKRPermissions;
function KRPermissionName(P: TKRPermission): string;
function KRPermissionsToText(P: TKRPermissions): string;
function KRRoleName(R: TKRRole): string;
function KRTryRoleFromByte(B: Byte; out R: TKRRole): Boolean;

{ --- capabilities --- }
function KRCapabilitiesToBits(C: TKRCapabilities): LongWord;
function KRCapabilitiesFromBits(B: LongWord): TKRCapabilities;

{ --- key combinations --- }
const
  KR_ALL_SHORTCUTS = [Low(TKRShortcut)..High(TKRShortcut)];
{ stable name, used in rendezvous.ini and in the audit ('ctrl-alt-del') }
function KRShortcutName(S: TKRShortcut): string;
{ what people read on the keys ('Ctrl+Alt+Del') }
function KRShortcutCaption(S: TKRShortcut): string;
function KRShortcutsToText(S: TKRShortcuts): string;
{ Comma separated names; unknown names are ignored. }
function KRShortcutsFromText(const S: string): TKRShortcuts;
function KRShortcutsToBits(S: TKRShortcuts): LongWord;
function KRShortcutsFromBits(B: LongWord): TKRShortcuts;

{ --- session state machine (pure, unit tested) --- }
function KRIsValidTransition(AFrom, ATo: TKRSessionState): Boolean;
function KRSessionStateName(S: TKRSessionState): string;
{ States in which a session holds a working network path. }
function KRStateHasLink(S: TKRSessionState): Boolean;
{ States in which remote input may be applied (still subject to permissions). }
function KRStateAllowsInput(S: TKRSessionState): Boolean;

{ --- close reasons --- }
function KRTryCloseReasonFromByte(B: Byte; out R: TKRCloseReason): Boolean;
function KRCloseReasonText(R: TKRCloseReason): string;

function KRTransportKindName(K: TKRTransportKind): string;

{ Credits of Korg Remote in the current language, paragraphs separated by
  sLineBreak (the windows wrap them).
  AProgram: name of the program that shows them. }
function KRCreditsText(const AProgram: string): string;
{ One line, for logs and the start of console programs. }
function KRCreditsLine: string;

implementation

uses
  KRLang;

function KRProtocolVersion(AMajor, AMinor: Byte): Word;
begin
  Result := (Word(AMajor) shl 8) or AMinor;
end;

function KRVersionMajor(AVersion: Word): Byte;
begin
  Result := Byte(AVersion shr 8);
end;

function KRVersionMinor(AVersion: Word): Byte;
begin
  Result := Byte(AVersion);
end;

{ --- session ids --- }

function KRSessionIdToString(const AId: TKRSessionId): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(AId) do
    Result := Result + IntToHex(AId[I], 2);
  Result := LowerCase(Result);
end;

function KRTryParseSessionId(const S: string; out AId: TKRSessionId): Boolean;
var
  I, V: Integer;
begin
  Result := False;
  FillChar(AId, SizeOf(AId), 0);
  if Length(S) <> 2 * KR_SESSION_ID_SIZE then Exit;
  for I := 0 to KR_SESSION_ID_SIZE - 1 do
  begin
    if not TryStrToInt('$' + Copy(S, 2 * I + 1, 2), V) then Exit;
    AId[I] := Byte(V);
  end;
  Result := True;
end;

function KRSameSessionId(const A, B: TKRSessionId): Boolean;
begin
  Result := CompareByte(A, B, SizeOf(TKRSessionId)) = 0;
end;

function KRIsNullSessionId(const AId: TKRSessionId): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(AId) do
    if AId[I] <> 0 then Exit(False);
  Result := True;
end;

function KRSessionIdFromBytes(const B: TBytes; out AId: TKRSessionId): Boolean;
begin
  FillChar(AId, SizeOf(AId), 0);
  Result := Length(B) = KR_SESSION_ID_SIZE;
  if Result then
    Move(B[0], AId[0], KR_SESSION_ID_SIZE);
end;

function KRSessionIdToBytes(const AId: TKRSessionId): TBytes;
begin
  Result := nil;
  SetLength(Result, KR_SESSION_ID_SIZE);
  Move(AId[0], Result[0], KR_SESSION_ID_SIZE);
end;

{ --- device ids --- }

function KRIsValidDeviceId(const S: string): Boolean;
var
  I: Integer;
begin
  // KR-ddd-ddd-ddd
  Result := (Length(S) = 14) and (Copy(S, 1, 3) = KR_DEVICE_ID_PREFIX) and
    (S[7] = '-') and (S[11] = '-');
  if not Result then Exit;
  for I := 4 to 14 do
    if (I <> 7) and (I <> 11) and not (S[I] in ['0'..'9']) then
      Exit(False);
end;

function KRNormalizeDeviceId(const S: string): string;
var
  U, Digits: string;
  I: Integer;
begin
  Result := '';
  U := UpperCase(Trim(S));
  if Copy(U, 1, 2) = 'KR' then
    Delete(U, 1, 2);
  Digits := '';
  for I := 1 to Length(U) do
    case U[I] of
      '0'..'9': Digits := Digits + U[I];
      ' ', '-', '.', '_': ; // separators people type
    else
      Exit; // anything else: not a device id
    end;
  if Length(Digits) <> 9 then Exit;
  Result := KR_DEVICE_ID_PREFIX + Copy(Digits, 1, 3) + '-' + Copy(Digits, 4, 3) + '-' +
    Copy(Digits, 7, 3);
end;

function KRDeviceIdFromNumber(N: LongWord): string;
var
  D: string;
begin
  N := N mod 1000000000;
  D := Format('%.9d', [N]);
  Result := KR_DEVICE_ID_PREFIX + Copy(D, 1, 3) + '-' + Copy(D, 4, 3) + '-' + Copy(D, 7, 3);
end;

{ --- permissions --- }

function KRPermissionsToBits(P: TKRPermissions): LongWord;
var
  X: TKRPermission;
begin
  Result := 0;
  for X in P do
    Result := Result or (LongWord(1) shl Ord(X));
end;

function KRPermissionsFromBits(B: LongWord): TKRPermissions;
var
  X: TKRPermission;
begin
  Result := [];
  for X := Low(TKRPermission) to High(TKRPermission) do
    if (B and (LongWord(1) shl Ord(X))) <> 0 then
      Include(Result, X);
end;

function KRRolePermissions(R: TKRRole): TKRPermissions;
begin
  case R of
    krrViewer:
      Result := [krpViewScreen];
    krrOperator:
      Result := [krpViewScreen, krpControlMouse, krpControlKeyboard, krpUnattended,
        krpFileTransfer];
    krrAdministrator:
      Result := [Low(TKRPermission)..High(TKRPermission)];
  else
    Result := [];
  end;
end;

function KRPermissionName(P: TKRPermission): string;
begin
  case P of
    krpViewScreen:      Result := 'view-screen';
    krpControlMouse:    Result := 'control-mouse';
    krpControlKeyboard: Result := 'control-keyboard';
    krpUnattended:      Result := 'unattended';
    krpManageConfig:    Result := 'manage-config';
    krpFileTransfer:    Result := 'file-transfer';
  else
    Result := '?';
  end;
end;

function KRPermissionsToText(P: TKRPermissions): string;
var
  X: TKRPermission;
begin
  Result := '';
  for X in P do
  begin
    if Result <> '' then Result := Result + ',';
    Result := Result + KRPermissionName(X);
  end;
  if Result = '' then Result := 'none';
end;

function KRRoleName(R: TKRRole): string;
begin
  case R of
    krrViewer:        Result := 'Viewer';
    krrOperator:      Result := 'Operator';
    krrAdministrator: Result := 'Administrator';
  else
    Result := '?';
  end;
end;

function KRTryRoleFromByte(B: Byte; out R: TKRRole): Boolean;
begin
  Result := B <= Ord(High(TKRRole));
  if Result then R := TKRRole(B) else R := krrViewer;
end;

{ --- capabilities --- }

function KRCapabilitiesToBits(C: TKRCapabilities): LongWord;
var
  X: TKRCapability;
begin
  Result := 0;
  for X in C do
    Result := Result or (LongWord(1) shl Ord(X));
end;

function KRCapabilitiesFromBits(B: LongWord): TKRCapabilities;
var
  X: TKRCapability;
begin
  Result := [];
  for X := Low(TKRCapability) to High(TKRCapability) do
    if (B and (LongWord(1) shl Ord(X))) <> 0 then
      Include(Result, X);
end;

{ --- key combinations --- }

const
  SHORTCUT_NAMES: array[TKRShortcut] of string = ('ctrl-alt-del', 'ctrl-shift-esc', 'ctrl-esc',
    'alt-tab', 'alt-f4', 'alt-f2', 'win', 'win-d', 'win-e', 'win-r', 'win-l', 'win-tab',
    'print-screen', 'alt-print-screen');
  SHORTCUT_CAPTIONS: array[TKRShortcut] of string = ('Ctrl+Alt+Del', 'Ctrl+Shift+Esc', 'Ctrl+Esc',
    'Alt+Tab', 'Alt+F4', 'Alt+F2', 'Win', 'Win+D', 'Win+E', 'Win+R', 'Win+L', 'Win+Tab',
    'Print Screen', 'Alt+Print Screen');

function KRShortcutName(S: TKRShortcut): string;
begin
  Result := SHORTCUT_NAMES[S];
end;

function KRShortcutCaption(S: TKRShortcut): string;
begin
  Result := SHORTCUT_CAPTIONS[S];
end;

function KRShortcutsToText(S: TKRShortcuts): string;
var
  X: TKRShortcut;
begin
  Result := '';
  for X in S do
  begin
    if Result <> '' then Result := Result + ',';
    Result := Result + SHORTCUT_NAMES[X];
  end;
end;

function KRShortcutsFromText(const S: string): TKRShortcuts;
var
  X: TKRShortcut;
  L: string;
begin
  Result := [];
  L := ',' + LowerCase(StringReplace(S, ' ', '', [rfReplaceAll])) + ',';
  for X := Low(TKRShortcut) to High(TKRShortcut) do
    if Pos(',' + SHORTCUT_NAMES[X] + ',', L) > 0 then Include(Result, X);
end;

function KRShortcutsToBits(S: TKRShortcuts): LongWord;
var
  X: TKRShortcut;
begin
  Result := 0;
  for X in S do
    Result := Result or (LongWord(1) shl Ord(X));
end;

function KRShortcutsFromBits(B: LongWord): TKRShortcuts;
var
  X: TKRShortcut;
begin
  Result := [];
  for X := Low(TKRShortcut) to High(TKRShortcut) do
    if (B and (LongWord(1) shl Ord(X))) <> 0 then Include(Result, X);
end;

{ --- state machine --- }

function KRIsValidTransition(AFrom, ATo: TKRSessionState): Boolean;
begin
  if AFrom = ATo then Exit(False);
  // Error and Closing are reachable from every state with a session behind it
  if (ATo = kssError) and not (AFrom in [kssClosed, kssDisconnected]) then Exit(True);
  if (ATo = kssClosing) and (AFrom in [kssConnecting, kssAuthenticating,
     kssWaitingForApproval, kssConnected, kssActive, kssPaused, kssReconnecting, kssError]) then
    Exit(True);
  case AFrom of
    kssDisconnected:       Result := ATo in [kssConnecting];
    // ->Reconnecting: an attempt made inside the reconnection window failed
    kssConnecting:         Result := ATo in [kssAuthenticating, kssReconnecting];
    kssAuthenticating:     Result := ATo in [kssWaitingForApproval, kssConnected, kssReconnecting];
    kssWaitingForApproval: Result := ATo in [kssConnected];
    kssConnected:          Result := ATo in [kssActive, kssReconnecting];
    kssActive:             Result := ATo in [kssPaused, kssConnected, kssReconnecting];
    kssPaused:             Result := ATo in [kssActive, kssConnected, kssReconnecting];
    // a reconnection runs the full handshake again
    kssReconnecting:       Result := ATo in [kssConnecting, kssAuthenticating];
    kssClosing:            Result := ATo in [kssClosed];
    kssClosed:             Result := False;  // a closed session object is not reused
    kssError:              Result := ATo in [kssClosed];
  else
    Result := False;
  end;
end;

function KRSessionStateName(S: TKRSessionState): string;
begin
  case S of
    kssDisconnected:       Result := 'Disconnected';
    kssConnecting:         Result := 'Connecting';
    kssAuthenticating:     Result := 'Authenticating';
    kssWaitingForApproval: Result := 'WaitingForApproval';
    kssConnected:          Result := 'Connected';
    kssActive:             Result := 'Active';
    kssPaused:             Result := 'Paused';
    kssReconnecting:       Result := 'Reconnecting';
    kssClosing:            Result := 'Closing';
    kssClosed:             Result := 'Closed';
    kssError:              Result := 'Error';
  else
    Result := '?';
  end;
end;

function KRStateHasLink(S: TKRSessionState): Boolean;
begin
  Result := S in [kssAuthenticating, kssWaitingForApproval, kssConnected, kssActive, kssPaused];
end;

function KRStateAllowsInput(S: TKRSessionState): Boolean;
begin
  Result := S = kssActive;
end;

{ --- close reasons --- }

function KRTryCloseReasonFromByte(B: Byte; out R: TKRCloseReason): Boolean;
begin
  Result := B <= Ord(High(TKRCloseReason));
  if Result then R := TKRCloseReason(B) else R := kcrProtocolError;
end;

function KRCloseReasonText(R: TKRCloseReason): string;
begin
  case R of
    kcrNone:                 Result := 'no reason';
    kcrLocalClose:           Result := 'closed locally';
    kcrRemoteClose:          Result := 'closed by the other side';
    kcrUserRejected:         Result := 'rejected by the user';
    kcrApprovalTimeout:      Result := 'approval timed out';
    kcrPolicyDenied:         Result := 'denied by policy';
    kcrAuthenticationFailed: Result := 'authentication failed';
    kcrCertificateRevoked:   Result := 'certificate revoked';
    kcrCertificateExpired:   Result := 'certificate expired';
    kcrIncompatibleVersion:  Result := 'incompatible version';
    kcrTimeout:              Result := 'timeout';
    kcrNetworkLost:          Result := 'network connection lost';
    kcrProtocolError:        Result := 'protocol error';
    kcrSecurityError:        Result := 'security error';
    kcrBusy:                 Result := 'computer busy';
    kcrAdminRevoked:         Result := 'access revoked by the administrator';
    kcrReconnectExpired:     Result := 'reconnection window expired';
    kcrShutdown:             Result := 'application shutting down';
    kcrUserInterrupted:      Result := 'interrupted by the local user';
    kcrWrongPassword:        Result := 'wrong access password';
  else
    Result := '?';
  end;
end;

function KRTransportKindName(K: TKRTransportKind): string;
begin
  case K of
    ktkUdpDirect: Result := 'UDP direct';
    ktkTcpDirect: Result := 'TCP direct';
    ktkRelay:     Result := 'relay';
  else
    Result := 'unknown';
  end;
end;

function KRCreditsText(const AProgram: string): string;
const
  NL = sLineBreak;
var
  Title: string;
begin
  if (AProgram = '') or (AProgram = 'Korg Remote') then
    Title := 'Korg Remote ' + KR_PRODUCT_VERSION
  else
    Title := AProgram + ' - Korg Remote ' + KR_PRODUCT_VERSION;
  Result :=
    _('CREDITI') + NL +
    NL +
    Title + NL +
    NL +
    Format(_('Korg Remote è stato realizzato da %s.'), [KR_CREDITS_AUTHOR]) + NL +
    _('Contatti:') + ' ' + KR_CREDITS_EMAIL + NL +
    NL +
    Format(_('Korg Remote è software open source, distribuito con licenza MIT (Copyright (c) 2026 %s, ' +
      'file LICENSE). È fornito "così com''è", senza garanzie di alcun tipo. L''autore non si assume ' +
      'alcuna responsabilità per danni, diretti o indiretti, derivanti dall''uso del software: chi lo ' +
      'usa lo fa sotto la propria responsabilità.'), [KR_CREDITS_AUTHOR]) + NL +
    NL +
    _('Librerie di terze parti: CryptoLib4Pascal, HashLib4Pascal e SimpleBaseLib4Pascal (Ugochukwu ' +
      'Mmaduekwe, licenza MIT), Indy (Indy Pit Crew), Free Pascal e Lazarus.');
end;

function KRCreditsLine: string;
begin
  Result := 'Korg Remote ' + KR_PRODUCT_VERSION + ' - by ' + KR_CREDITS_AUTHOR + ' (' + KR_CREDITS_EMAIL +
    ') - open source, MIT license, without warranty';
end;

end.
