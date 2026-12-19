{ KorgRemoteCommon - audit log (shared by the applications and the servers) (docs/ARCHITECTURE.md §12).

  One JSON object per line, one file per UTC day (audit-YYYY-MM-DD.jsonl)
  in the configured directory, append only, thread-safe. Files older than
  the retention period are deleted. Export to CSV for the administrators.

  NEVER logged: passwords, keys, typed content, text sent, screen content.
  For input only counters exist (in the statistics, not here). Callers pass
  structured fields; free text (Detail) is limited and stripped of control
  characters, so a hostile peer cannot inject lines into the log. }
unit KRAudit;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, DateUtils, KRTypes;

type
  TKRAuditEvent = (
    kaeServiceStart,
    kaeServiceStop,
    kaeRegistered,
    kaeRegistrationFailed,
    kaeConnectRequested,
    kaeSessionConnected,
    kaeSessionClosed,
    kaeAuthenticationSucceeded,
    kaeAuthenticationFailed,
    kaeApprovalRequested,
    kaeApproved,
    kaeRejected,
    kaePermissionsChanged,
    kaeControlEnabled,
    kaeControlDisabled,
    kaePaused,
    kaeResumed,
    kaeInterrupted,
    kaeReconnecting,
    kaeReconnected,
    kaeNetworkError,
    kaeSecurityError,
    kaeInsecureMode,
    kaeConfigChanged,
    kaeAuthorizedUnattended,
    kaePeerLookup,
    kaeLookupRefused,
    kaeDocumentPublished,
    { 0.13.0 }
    kaeFileReceived,       // this computer received a file
    kaeFileSent,           // a file of this computer was sent
    kaeFileRefused,        // refused, failed or cancelled
    kaeShortcut            // key combination sent by the operator
  );

  TKRAuditRecord = record
    TimeUtc: TDateTime;
    Event: TKRAuditEvent;
    SessionId: string;     // hex, '' if none
    LocalId: string;       // this device / operator
    PeerId: string;        // other side (device id or operator id)
    PeerName: string;
    Permissions: string;   // KRPermissionsToText
    Reason: string;        // KRCloseReasonText or short code
    Detail: string;
  end;

  TKRAuditLog = class
  private
    FLock: TCriticalSection;
    FDirectory: string;
    FRetentionDays: Integer;
    FLocalId: string;
    FLastPurgeDay: Integer;
    FMemory: TStringList;      // last lines, for the UI and tests
    FMaxMemory: Integer;
    FWriteErrors: Integer;
    function FileForDay(const ADay: TDateTime): string;
    procedure PurgeOld;
  public
    { ADirectory = '' : memory only (tests, or no writable location). }
    constructor Create(const ADirectory: string; ARetentionDays: Integer; const ALocalId: string);
    destructor Destroy; override;
    procedure Add(AEvent: TKRAuditEvent; const ASessionId, APeerId, APeerName: string;
      APermissions: TKRPermissions; const AReason, ADetail: string); overload;
    procedure Add(AEvent: TKRAuditEvent; const ADetail: string); overload;
    { Last lines kept in memory (newest last). }
    function RecentLines(AMax: Integer = 200): TStringArray;
    function CountEvent(AEvent: TKRAuditEvent): Integer;
    { Converts every audit file of the directory to one CSV file. }
    function ExportCsv(const AFileName: string): Integer;
    property Directory: string read FDirectory;
    property LocalId: string read FLocalId write FLocalId;
    property WriteErrors: Integer read FWriteErrors;
  end;

function KRAuditEventName(E: TKRAuditEvent): string;
function KRJsonEscape(const S: string; AMaxLen: Integer = 512): string;

implementation

function KRAuditEventName(E: TKRAuditEvent): string;
const
  Names: array[TKRAuditEvent] of string = (
    'service-start', 'service-stop', 'registered', 'registration-failed',
    'connect-requested', 'session-connected', 'session-closed',
    'authentication-succeeded', 'authentication-failed', 'approval-requested',
    'approved', 'rejected', 'permissions-changed', 'control-enabled',
    'control-disabled', 'paused', 'resumed', 'interrupted', 'reconnecting',
    'reconnected', 'network-error', 'security-error', 'insecure-mode',
    'config-changed', 'authorized-unattended', 'peer-lookup', 'lookup-refused',
    'document-published', 'file-received', 'file-sent', 'file-refused', 'shortcut');
begin
  Result := Names[E];
end;

function KRJsonEscape(const S: string; AMaxLen: Integer): string;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    if Length(Result) >= AMaxLen then
    begin
      Result := Result + '...';
      Break;
    end;
    C := S[I];
    case C of
      '"': Result := Result + '\"';
      '\': Result := Result + '\\';
      #0..#31, #127: Result := Result + ' '; // no control characters, no line breaks
    else
      Result := Result + C;
    end;
  end;
end;

function IsoUtc(const T: TDateTime): string;
begin
  Result := FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"."zzz"Z"', T);
end;

{ TKRAuditLog }

constructor TKRAuditLog.Create(const ADirectory: string; ARetentionDays: Integer; const ALocalId: string);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FMemory := TStringList.Create;
  FMaxMemory := 1000;
  FDirectory := ADirectory;
  if FDirectory <> '' then
  begin
    FDirectory := IncludeTrailingPathDelimiter(FDirectory);
    ForceDirectories(FDirectory);
  end;
  FRetentionDays := ARetentionDays;
  if FRetentionDays < 1 then FRetentionDays := 1;
  FLocalId := ALocalId;
  FLastPurgeDay := -1;
end;

destructor TKRAuditLog.Destroy;
begin
  FMemory.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKRAuditLog.FileForDay(const ADay: TDateTime): string;
begin
  Result := FDirectory + 'audit-' + FormatDateTime('yyyy"-"mm"-"dd', ADay) + '.jsonl';
end;

procedure TKRAuditLog.PurgeOld;
var
  SR: TSearchRec;
  Limit: TDateTime;
  DayStr: string;
  Y, M, D: Integer;
begin
  if FDirectory = '' then Exit;
  Limit := IncDay(LocalTimeToUniversal(Now), -FRetentionDays);
  if FindFirst(FDirectory + 'audit-*.jsonl', faAnyFile, SR) = 0 then
  try
    repeat
      DayStr := Copy(SR.Name, 7, 10); // audit-YYYY-MM-DD.jsonl
      if TryStrToInt(Copy(DayStr, 1, 4), Y) and TryStrToInt(Copy(DayStr, 6, 2), M) and
         TryStrToInt(Copy(DayStr, 9, 2), D) and IsValidDate(Y, M, D) and
         (EncodeDate(Y, M, D) < Trunc(Limit)) then
        DeleteFile(FDirectory + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

procedure TKRAuditLog.Add(AEvent: TKRAuditEvent; const ASessionId, APeerId, APeerName: string;
  APermissions: TKRPermissions; const AReason, ADetail: string);
var
  T: TDateTime;
  Line, Perm: string;
  F: TextFile;
begin
  T := LocalTimeToUniversal(Now);
  if APermissions = [] then Perm := '' else Perm := KRPermissionsToText(APermissions);
  Line := Format('{"time":"%s","event":"%s","local":"%s","session":"%s","peer":"%s",' +
    '"peerName":"%s","permissions":"%s","reason":"%s","detail":"%s"}',
    [IsoUtc(T), KRAuditEventName(AEvent), KRJsonEscape(FLocalId, 64), KRJsonEscape(ASessionId, 64),
     KRJsonEscape(APeerId, 64), KRJsonEscape(APeerName, 128), KRJsonEscape(Perm, 256),
     KRJsonEscape(AReason, 128), KRJsonEscape(ADetail)]);
  FLock.Enter;
  try
    FMemory.Add(Line);
    while FMemory.Count > FMaxMemory do
      FMemory.Delete(0);
    if FDirectory <> '' then
    begin
      try
        AssignFile(F, FileForDay(T));
        if FileExists(FileForDay(T)) then
          Append(F)
        else
          Rewrite(F);
        try
          Writeln(F, Line);
        finally
          CloseFile(F);
        end;
      except
        Inc(FWriteErrors); // the in-memory copy is kept; reported through WriteErrors
      end;
      if Trunc(T) <> FLastPurgeDay then
      begin
        FLastPurgeDay := Trunc(T);
        PurgeOld;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TKRAuditLog.Add(AEvent: TKRAuditEvent; const ADetail: string);
begin
  Add(AEvent, '', '', '', [], '', ADetail);
end;

function TKRAuditLog.RecentLines(AMax: Integer): TStringArray;
var
  I, First: Integer;
begin
  Result := nil;
  FLock.Enter;
  try
    First := FMemory.Count - AMax;
    if First < 0 then First := 0;
    SetLength(Result, FMemory.Count - First);
    for I := First to FMemory.Count - 1 do
      Result[I - First] := FMemory[I];
  finally
    FLock.Leave;
  end;
end;

function TKRAuditLog.CountEvent(AEvent: TKRAuditEvent): Integer;
var
  I: Integer;
  Key: string;
begin
  Result := 0;
  Key := '"event":"' + KRAuditEventName(AEvent) + '"';
  FLock.Enter;
  try
    for I := 0 to FMemory.Count - 1 do
      if Pos(Key, FMemory[I]) > 0 then
        Inc(Result);
  finally
    FLock.Leave;
  end;
end;

function TKRAuditLog.ExportCsv(const AFileName: string): Integer;
const
  Fields: array[0..8] of string = ('time', 'event', 'local', 'session', 'peer', 'peerName',
    'permissions', 'reason', 'detail');
var
  SR: TSearchRec;
  Files, Lines, OutL: TStringList;
  I, J, K: Integer;
  Row, V: string;

  function FieldValue(const L, Name: string): string;
  var
    P, Q: Integer;
  begin
    Result := '';
    P := Pos('"' + Name + '":"', L);
    if P = 0 then Exit;
    P := P + Length(Name) + 4;
    Q := P;
    while (Q <= Length(L)) and not ((L[Q] = '"') and (L[Q - 1] <> '\')) do
      Inc(Q);
    Result := StringReplace(StringReplace(Copy(L, P, Q - P), '\"', '"', [rfReplaceAll]),
      '\\', '\', [rfReplaceAll]);
  end;

begin
  Result := 0;
  Files := TStringList.Create;
  Lines := TStringList.Create;
  OutL := TStringList.Create;
  try
    Row := '';
    for K := 0 to High(Fields) do
    begin
      if K > 0 then Row := Row + ';';
      Row := Row + Fields[K];
    end;
    OutL.Add(Row);
    FLock.Enter;
    try
      if (FDirectory <> '') and (FindFirst(FDirectory + 'audit-*.jsonl', faAnyFile, SR) = 0) then
      try
        repeat
          Files.Add(SR.Name);
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
      Files.Sort;
      for I := 0 to Files.Count - 1 do
      begin
        Lines.LoadFromFile(FDirectory + Files[I]);
        for J := 0 to Lines.Count - 1 do
        begin
          Row := '';
          for K := 0 to High(Fields) do
          begin
            V := StringReplace(FieldValue(Lines[J], Fields[K]), '"', '""', [rfReplaceAll]);
            if K > 0 then Row := Row + ';';
            Row := Row + '"' + V + '"';
          end;
          OutL.Add(Row);
          Inc(Result);
        end;
      end;
    finally
      FLock.Leave;
    end;
    OutL.SaveToFile(AFileName);
  finally
    OutL.Free;
    Lines.Free;
    Files.Free;
  end;
end;

end.
