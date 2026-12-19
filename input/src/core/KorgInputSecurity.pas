{ KorgInputLibrary - session permissions and input security.

  The receiver applies remote input only through a TKISecurityPolicy:
  * the session must be open (SessionID chosen when the session is
    authorized by the application / transport layer);
  * per-category permissions (view-only, mouse-only, no text, ...);
  * blocked shortcuts (e.g. Ctrl+Alt+Backspace that kills the X server,
    Ctrl+Alt+Fn virtual-terminal switches);
  * monitor restrictions (absolute pointer confined to allowed monitors);
  * token-bucket rate limiting (protection against floods);
  * replay protection: SequenceIDs must strictly increase per session;
  * local pause: the local user can suspend remote control at any time.

  Authentication and encryption of the channel are the transport
  library's responsibility: this layer assumes messages come from the
  peer the transport authenticated, and limits what that peer can do. }
unit KorgInputSecurity;

{$I ../KorgInput.inc}

interface

uses
  SysUtils, SyncObjs, KorgInputTypes;

type
  TKIPermission = (
    kpMouseMove,
    kpMouseButtons,
    kpMouseWheel,
    kpKeyboard,       // key events
    kpText,           // text (Unicode) events
    kpSystemKeys      // Meta/Win/Command, PrintScreen, Power, media keys
  );
  TKIPermissions = set of TKIPermission;

  { Generic modifiers of a shortcut: left/right are not distinguished. }
  TKIShortcutMod = (ksmCtrl, ksmAlt, ksmShift, ksmMeta);
  TKIShortcutMods = set of TKIShortcutMod;

  TKIShortcut = record
    Mods: TKIShortcutMods;
    KeyCode: LongWord;    // HID usage of the non-modifier key
    function ToString: string;
  end;
  TKIShortcutArray = array of TKIShortcut;

  TKISecurityPolicy = class
  private
    FLock: TCriticalSection;
    FPermissions: TKIPermissions;
    FBlocked: TKIShortcutArray;
    FAllowedMonitors: array of TKIMonitorID;
    FMaxEventsPerSecond: Integer;
    FBurst: Integer;
    FReplayProtection: Boolean;
    FClampToAllowedMonitors: Boolean;
    function GetPermissions: TKIPermissions;
    procedure SetPermissions(AValue: TKIPermissions);
  public
    constructor Create;
    destructor Destroy; override;
    { Presets }
    procedure SetFullControl;
    procedure SetViewOnly;
    procedure SetMouseOnly;
    procedure BlockShortcut(Mods: TKIShortcutMods; KeyCode: LongWord);
    procedure ClearBlockedShortcuts;
    { Ctrl+Alt+Backspace, Ctrl+Alt+F1..F12. }
    procedure AddDefaultBlockedShortcuts;
    function IsShortcutBlocked(Held: TKIModifiers; KeyCode: LongWord): Boolean;
    { Empty list = every monitor allowed. }
    procedure SetAllowedMonitors(const IDs: array of TKIMonitorID);
    function IsMonitorAllowed(ID: TKIMonitorID): Boolean;
    function HasMonitorRestriction: Boolean;
    function AllowedMonitorList: specialize TArray<TKIMonitorID>;
    function Has(P: TKIPermission): Boolean;
    property Permissions: TKIPermissions read GetPermissions write SetPermissions;
    { 0 = unlimited. Burst = bucket size (default 2 x rate). }
    property MaxEventsPerSecond: Integer read FMaxEventsPerSecond write FMaxEventsPerSecond;
    property Burst: Integer read FBurst write FBurst;
    property ReplayProtection: Boolean read FReplayProtection write FReplayProtection;
    { True: absolute positions outside the allowed monitors are moved onto
      the nearest allowed monitor; False: rejected. }
    property ClampToAllowedMonitors: Boolean read FClampToAllowedMonitors
      write FClampToAllowedMonitors;
  end;

  { Per-session runtime state (owned by the receiver, single thread). }
  TKISessionGuard = class
  private
    FSessionID: TKISessionID;
    FOpen: Boolean;
    FLastSeq: TKISequenceID;
    FHasSeq: Boolean;
    FTokens: Double;
    FLastRefill: TKITimestamp;
    FLastActivity: TKITimestamp;
    FPaused: Boolean;
  public
    procedure Open(ASession: TKISessionID);
    procedure Close;
    function CheckSession(ASession: TKISessionID): Boolean;
    { Strictly increasing sequence (when replay protection is on).
      Accepting updates the last sequence. }
    function CheckSequence(Seq: TKISequenceID; Protection: Boolean): Boolean;
    { Token bucket; Now in microseconds. }
    function TakeToken(Policy: TKISecurityPolicy; Now: TKITimestamp): Boolean;
    procedure Touch(Now: TKITimestamp);
    property SessionID: TKISessionID read FSessionID;
    property IsOpen: Boolean read FOpen;
    property LastSequence: TKISequenceID read FLastSeq;
    property LastActivity: TKITimestamp read FLastActivity;
    property Paused: Boolean read FPaused write FPaused;
  end;

function KIShortcut(Mods: TKIShortcutMods; KeyCode: LongWord): TKIShortcut;
function KIShortcutModsOf(M: TKIModifiers): TKIShortcutMods;
{ Keys that need kpSystemKeys. }
function KIIsSystemKey(KeyCode: LongWord): Boolean;
{ Random non-zero session identifier. }
function KINewSessionID: TKISessionID;

implementation

uses
  KorgInputKeyboard;

function KIShortcut(Mods: TKIShortcutMods; KeyCode: LongWord): TKIShortcut;
begin
  Result.Mods := Mods;
  Result.KeyCode := KeyCode;
end;

function KIShortcutModsOf(M: TKIModifiers): TKIShortcutMods;
begin
  Result := [];
  if M * [kmCtrlLeft, kmCtrlRight] <> [] then Include(Result, ksmCtrl);
  if M * [kmAltLeft, kmAltRight] <> [] then Include(Result, ksmAlt);
  if M * [kmShiftLeft, kmShiftRight] <> [] then Include(Result, ksmShift);
  if M * [kmMetaLeft, kmMetaRight] <> [] then Include(Result, ksmMeta);
end;

function KIIsSystemKey(KeyCode: LongWord): Boolean;
begin
  Result := (KeyCode = KIK_METALEFT) or (KeyCode = KIK_METARIGHT) or
    (KeyCode = KIK_PRINTSCREEN) or (KeyCode = KIK_POWER) or
    ((KeyCode shr 16) = KI_HID_PAGE_CONSUMER);
end;

function KINewSessionID: TKISessionID;
begin
  repeat
    Result := (TKISessionID(Random($7FFFFFFF)) shl 33) xor
      (TKISessionID(Random($7FFFFFFF)) shl 2) xor KINowMicros;
  until Result <> 0;
end;

function TKIShortcut.ToString: string;
begin
  Result := '';
  if ksmCtrl in Mods then Result := Result + 'Ctrl+';
  if ksmAlt in Mods then Result := Result + 'Alt+';
  if ksmShift in Mods then Result := Result + 'Shift+';
  if ksmMeta in Mods then Result := Result + 'Meta+';
  Result := Result + KIKeyName(KeyCode);
end;

{ TKISecurityPolicy }

constructor TKISecurityPolicy.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FPermissions := [kpMouseMove, kpMouseButtons, kpMouseWheel, kpKeyboard, kpText, kpSystemKeys];
  FMaxEventsPerSecond := 2000;
  FBurst := 0;
  FReplayProtection := True;
  FClampToAllowedMonitors := True;
  AddDefaultBlockedShortcuts;
end;

destructor TKISecurityPolicy.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

function TKISecurityPolicy.GetPermissions: TKIPermissions;
begin
  FLock.Enter;
  Result := FPermissions;
  FLock.Leave;
end;

procedure TKISecurityPolicy.SetPermissions(AValue: TKIPermissions);
begin
  FLock.Enter;
  FPermissions := AValue;
  FLock.Leave;
end;

function TKISecurityPolicy.Has(P: TKIPermission): Boolean;
begin
  Result := P in Permissions;
end;

procedure TKISecurityPolicy.SetFullControl;
begin
  Permissions := [Low(TKIPermission)..High(TKIPermission)];
end;

procedure TKISecurityPolicy.SetViewOnly;
begin
  Permissions := [];
end;

procedure TKISecurityPolicy.SetMouseOnly;
begin
  Permissions := [kpMouseMove, kpMouseButtons, kpMouseWheel];
end;

procedure TKISecurityPolicy.BlockShortcut(Mods: TKIShortcutMods; KeyCode: LongWord);
begin
  FLock.Enter;
  try
    SetLength(FBlocked, Length(FBlocked) + 1);
    FBlocked[High(FBlocked)] := KIShortcut(Mods, KeyCode);
  finally
    FLock.Leave;
  end;
end;

procedure TKISecurityPolicy.ClearBlockedShortcuts;
begin
  FLock.Enter;
  FBlocked := nil;
  FLock.Leave;
end;

procedure TKISecurityPolicy.AddDefaultBlockedShortcuts;
var
  K: LongWord;
begin
  BlockShortcut([ksmCtrl, ksmAlt], KIK_BACKSPACE);
  for K := KIK_F1 to KIK_F12 do
    BlockShortcut([ksmCtrl, ksmAlt], K);
end;

function TKISecurityPolicy.IsShortcutBlocked(Held: TKIModifiers; KeyCode: LongWord): Boolean;
var
  I: Integer;
  M: TKIShortcutMods;
begin
  Result := False;
  if KIIsModifierKey(KeyCode) then
    Exit;
  M := KIShortcutModsOf(Held);
  FLock.Enter;
  try
    for I := 0 to High(FBlocked) do
      { Blocked when all the shortcut's modifiers are held (extra
        modifiers do not bypass the block). }
      if (FBlocked[I].KeyCode = KeyCode) and (FBlocked[I].Mods <= M) then
        Exit(True);
  finally
    FLock.Leave;
  end;
end;

procedure TKISecurityPolicy.SetAllowedMonitors(const IDs: array of TKIMonitorID);
var
  I: Integer;
begin
  FLock.Enter;
  try
    SetLength(FAllowedMonitors, Length(IDs));
    for I := 0 to High(IDs) do
      FAllowedMonitors[I] := IDs[I];
  finally
    FLock.Leave;
  end;
end;

function TKISecurityPolicy.IsMonitorAllowed(ID: TKIMonitorID): Boolean;
var
  I: Integer;
begin
  FLock.Enter;
  try
    if Length(FAllowedMonitors) = 0 then
      Exit(True);
    for I := 0 to High(FAllowedMonitors) do
      if FAllowedMonitors[I] = ID then
        Exit(True);
    Result := False;
  finally
    FLock.Leave;
  end;
end;

function TKISecurityPolicy.HasMonitorRestriction: Boolean;
begin
  FLock.Enter;
  Result := Length(FAllowedMonitors) > 0;
  FLock.Leave;
end;

function TKISecurityPolicy.AllowedMonitorList: specialize TArray<TKIMonitorID>;
var
  I: Integer;
begin
  Result := nil;
  FLock.Enter;
  try
    SetLength(Result, Length(FAllowedMonitors));
    for I := 0 to High(FAllowedMonitors) do
      Result[I] := FAllowedMonitors[I];
  finally
    FLock.Leave;
  end;
end;

{ TKISessionGuard }

procedure TKISessionGuard.Open(ASession: TKISessionID);
begin
  FSessionID := ASession;
  FOpen := ASession <> 0;
  FLastSeq := 0;
  FHasSeq := False;
  FTokens := -1;
  FLastRefill := 0;
  FLastActivity := KINowMicros;
  FPaused := False;
end;

procedure TKISessionGuard.Close;
begin
  FOpen := False;
end;

function TKISessionGuard.CheckSession(ASession: TKISessionID): Boolean;
begin
  Result := FOpen and (ASession = FSessionID);
end;

function TKISessionGuard.CheckSequence(Seq: TKISequenceID; Protection: Boolean): Boolean;
begin
  if Protection and FHasSeq and (Seq <= FLastSeq) then
    Exit(False);
  if (not FHasSeq) or (Seq > FLastSeq) then
    FLastSeq := Seq;
  FHasSeq := True;
  Result := True;
end;

function TKISessionGuard.TakeToken(Policy: TKISecurityPolicy; Now: TKITimestamp): Boolean;
var
  Rate, Cap: Double;
begin
  if Policy.MaxEventsPerSecond <= 0 then
    Exit(True);
  Rate := Policy.MaxEventsPerSecond;
  if Policy.Burst > 0 then
    Cap := Policy.Burst
  else
    Cap := Rate * 2;
  if FTokens < 0 then
  begin
    FTokens := Cap;
    FLastRefill := Now;
  end
  else if Now > FLastRefill then
  begin
    FTokens := FTokens + (Now - FLastRefill) * Rate / 1000000;
    if FTokens > Cap then
      FTokens := Cap;
    FLastRefill := Now;
  end;
  Result := FTokens >= 1;
  if Result then
    FTokens := FTokens - 1;
end;

procedure TKISessionGuard.Touch(Now: TKITimestamp);
begin
  FLastActivity := Now;
end;

initialization
  Randomize;
end.
