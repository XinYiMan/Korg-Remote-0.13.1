{ KorgRemoteSAS - Ctrl+Alt+Del for the assisted Windows computers.

  Windows accepts Ctrl+Alt+Del only from the keyboard or from a service
  (SendSAS, sas.dll). This is that service and nothing else: it waits on the
  event Global\KorgRemoteSAS and, when KorgRemote signals it, presses
  Ctrl+Alt+Del. It opens no port, reads no file, takes no parameter; a
  program that signals the event only obtains the security screen, which the
  person at the keyboard can open anyway.

    KorgRemoteSAS --install     (administrator) copies itself to
                                %ProgramFiles%\KorgRemote, allows the services
                                to generate the sequence, starts the service
    KorgRemoteSAS --uninstall   (administrator) removes the service
    KorgRemoteSAS --status      exit code 0 = ready

  The copy in Program Files matters: a service runs as SYSTEM, so its file
  must not be in a folder that normal users can write (C:\korgremote). }
program KorgRemoteSAS;

{$mode objfpc}{$H+}
{$APPTYPE CONSOLE}

{$IFNDEF WINDOWS}
begin
  Writeln('KorgRemoteSAS: only for Windows');
  Halt(2);
end.
{$ELSE}

uses
  Windows, SysUtils, KRTypes, KRSecureAttention;

const
  SERVICE_NAME = 'KorgRemoteSAS';
  SERVICE_TITLE = 'Korg Remote - Ctrl+Alt+Del';
  POLICY_KEY = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System';
  POLICY_VALUE = 'SoftwareSASGeneration';   // bit 0: services may generate it

  SC_MANAGER_ALL = $F003F;
  SERVICE_ALL = $F01FF;
  SERVICE_OWN = $10;
  START_AUTO = 2;
  ERROR_NORMAL = 1;
  CTRL_STOP = 1;
  CTRL_INTERROGATE = 4;
  CTRL_SHUTDOWN = 5;
  STATE_STOPPED = 1;
  STATE_START_PENDING = 2;
  STATE_STOP_PENDING = 3;
  STATE_RUNNING = 4;
  ACCEPT_STOP_SHUTDOWN = 5;
  ERR_SERVICE_EXISTS = 1073;

type
  SC_HANDLE = THandle;
  TStatus = record
    dwServiceType, dwCurrentState, dwControlsAccepted, dwWin32ExitCode,
    dwServiceSpecificExitCode, dwCheckPoint, dwWaitHint: DWORD;
  end;
  TMainProc = procedure(ArgC: DWORD; ArgV: Pointer); stdcall;
  THandlerProc = procedure(Control: DWORD); stdcall;
  TTableEntry = record
    Name: PWideChar;
    Proc: TMainProc;
  end;
  TSendSAS = procedure(AsUser: BOOL); stdcall;

function OpenSCManagerW(Machine, Database: PWideChar; Access: DWORD): SC_HANDLE; stdcall;
  external 'advapi32.dll';
function CreateServiceW(Mgr: SC_HANDLE; Name, Title: PWideChar; Access, Kind, Start, ErrorControl: DWORD;
  Path, Group: PWideChar; Tag: PDWORD; Deps, User, Password: PWideChar): SC_HANDLE; stdcall;
  external 'advapi32.dll';
function OpenServiceW(Mgr: SC_HANDLE; Name: PWideChar; Access: DWORD): SC_HANDLE; stdcall;
  external 'advapi32.dll';
function StartServiceW(Svc: SC_HANDLE; ArgC: DWORD; ArgV: Pointer): BOOL; stdcall;
  external 'advapi32.dll';
function ControlService(Svc: SC_HANDLE; Control: DWORD; out Status: TStatus): BOOL; stdcall;
  external 'advapi32.dll';
function DeleteService(Svc: SC_HANDLE): BOOL; stdcall; external 'advapi32.dll';
function CloseServiceHandle(H: SC_HANDLE): BOOL; stdcall; external 'advapi32.dll';
function StartServiceCtrlDispatcherW(Table: Pointer): BOOL; stdcall; external 'advapi32.dll';
function RegisterServiceCtrlHandlerW(Name: PWideChar; Handler: THandlerProc): THandle; stdcall;
  external 'advapi32.dll';
function SetServiceStatus(H: THandle; var Status: TStatus): BOOL; stdcall; external 'advapi32.dll';
function ConvertStringSecurityDescriptorToSecurityDescriptorW(S: PWideChar; Revision: DWORD;
  out Descriptor: Pointer; Size: PDWORD): BOOL; stdcall; external 'advapi32.dll';

var
  GStatusHandle: THandle;
  GStatus: TStatus;
  GStop, GSignal: THandle;

procedure Fail(const AWhat: string);
begin
  Writeln(AWhat, ': ', SysErrorMessage(GetLastOSError));
  Halt(1);
end;

{ --- service --- }

procedure Report(AState: DWORD; AExitCode: DWORD = 0);
begin
  GStatus.dwServiceType := SERVICE_OWN;
  GStatus.dwCurrentState := AState;
  if AState = STATE_RUNNING then GStatus.dwControlsAccepted := ACCEPT_STOP_SHUTDOWN
  else GStatus.dwControlsAccepted := 0;
  GStatus.dwWin32ExitCode := AExitCode;
  GStatus.dwWaitHint := 3000;
  SetServiceStatus(GStatusHandle, GStatus);
end;

procedure Handler(Control: DWORD); stdcall;
begin
  case Control of
    CTRL_STOP, CTRL_SHUTDOWN:
      begin
        Report(STATE_STOP_PENDING);
        SetEvent(GStop);
      end;
    CTRL_INTERROGATE:
      SetServiceStatus(GStatusHandle, GStatus);
  end;
end;

procedure ServiceMain(ArgC: DWORD; ArgV: Pointer); stdcall;
var
  SA: TSecurityAttributes;
  Desc: Pointer;
  Lib: HMODULE;
  SendSAS: TSendSAS;
  H: array[0..1] of THandle;
  Dir: array[0..MAX_PATH] of WideChar;
begin
  GStatusHandle := RegisterServiceCtrlHandlerW(PWideChar(WideString(SERVICE_NAME)), @Handler);
  if GStatusHandle = 0 then Exit;
  Report(STATE_START_PENDING);
  GStop := CreateEventW(nil, True, False, nil);
  // the system: everything; who is logged on at this computer: only signal
  // it (EVENT_MODIFY_STATE + SYNCHRONIZE); nobody else
  Desc := nil;
  if not ConvertStringSecurityDescriptorToSecurityDescriptorW('D:P(A;;GA;;;SY)(A;;0x100002;;;IU)', 1,
     Desc, nil) then
  begin
    Report(STATE_STOPPED, GetLastError);
    Exit;
  end;
  SA.nLength := SizeOf(SA);
  SA.lpSecurityDescriptor := Desc;
  SA.bInheritHandle := False;
  GSignal := CreateEventW(@SA, False, False, PWideChar(WideString(KR_SAS_EVENT)));
  LocalFree(HLOCAL(Desc));
  // always the one of the system, never one left next to the program
  GetSystemDirectoryW(@Dir[0], MAX_PATH);
  Lib := LoadLibraryW(PWideChar(WideString(Dir) + '\sas.dll'));
  Pointer(SendSAS) := nil;
  if Lib <> 0 then Pointer(SendSAS) := GetProcAddress(Lib, 'SendSAS');
  if (GSignal = 0) or not Assigned(SendSAS) then
  begin
    Report(STATE_STOPPED, ERROR_PROC_NOT_FOUND);
    Exit;
  end;
  Report(STATE_RUNNING);
  H[0] := GStop;
  H[1] := GSignal;
  while WaitForMultipleObjects(2, @H[0], False, INFINITE) = WAIT_OBJECT_0 + 1 do
  begin
    SendSAS(False);
    // at most once per second
    if WaitForSingleObject(GStop, 1000) = WAIT_OBJECT_0 then Break;
  end;
  CloseHandle(GSignal);
  Report(STATE_STOPPED);
end;

procedure RunService;
var
  T: array[0..1] of TTableEntry;
  N: WideString;
begin
  N := SERVICE_NAME;
  T[0].Name := PWideChar(N);
  T[0].Proc := @ServiceMain;
  T[1].Name := nil;
  T[1].Proc := nil;
  if not StartServiceCtrlDispatcherW(@T[0]) then Fail('not started by the service manager');
end;

{ --- installation --- }

{ Adds bit 0 to the policy; what an administrator already allowed stays. }
procedure AllowServices;
var
  K: HKEY;
  V, Size, Kind: DWORD;
begin
  if RegCreateKeyExW(HKEY_LOCAL_MACHINE, PWideChar(WideString(POLICY_KEY)), 0, nil, 0,
     KEY_QUERY_VALUE or KEY_SET_VALUE or $0100 {KEY_WOW64_64KEY}, nil, K, nil) <> ERROR_SUCCESS then
    Fail('policy not writable (run as administrator)');
  V := 0;
  Size := SizeOf(V);
  Kind := REG_DWORD;
  if RegQueryValueExW(K, PWideChar(WideString(POLICY_VALUE)), nil, @Kind, @V, @Size) <> ERROR_SUCCESS then
    V := 0;
  if (V and 1) = 0 then
  begin
    V := V or 1;
    if RegSetValueExW(K, PWideChar(WideString(POLICY_VALUE)), 0, REG_DWORD, @V, SizeOf(V)) <> ERROR_SUCCESS then
      Fail('policy not written');
  end;
  RegCloseKey(K);
end;

procedure StopOld(Mgr: SC_HANDLE);
var
  S: SC_HANDLE;
  St: TStatus;
  I: Integer;
begin
  S := OpenServiceW(Mgr, PWideChar(WideString(SERVICE_NAME)), SERVICE_ALL);
  if S = 0 then Exit;
  ControlService(S, CTRL_STOP, St);
  for I := 1 to 50 do
  begin
    if not ControlService(S, CTRL_INTERROGATE, St) then Break;
    Sleep(100);
  end;
  CloseServiceHandle(S);
end;

procedure Install;
var
  Mgr, S: SC_HANDLE;
  Dir, Target: UnicodeString;
begin
  Mgr := OpenSCManagerW(nil, nil, SC_MANAGER_ALL);
  if Mgr = 0 then Fail('service manager (run as administrator)');
  StopOld(Mgr);
  Dir := GetEnvironmentVariable(UnicodeString('ProgramW6432'));
  if Dir = '' then Dir := GetEnvironmentVariable(UnicodeString('ProgramFiles'));
  Dir := Dir + '\KorgRemote';
  Target := Dir + '\KorgRemoteSAS.exe';
  CreateDirectoryW(PWideChar(Dir), nil);
  if not SameText(string(Target), ParamStr(0)) then
    if not CopyFileW(PWideChar(UnicodeString(ParamStr(0))), PWideChar(Target), False) then
      Fail('copy to ' + string(Target));
  AllowServices;
  S := CreateServiceW(Mgr, PWideChar(WideString(SERVICE_NAME)), PWideChar(WideString(SERVICE_TITLE)),
    SERVICE_ALL, SERVICE_OWN, START_AUTO, ERROR_NORMAL, PWideChar('"' + Target + '" --service'),
    nil, nil, nil, nil, nil);
  if (S = 0) and (GetLastOSError = ERR_SERVICE_EXISTS) then
    S := OpenServiceW(Mgr, PWideChar(WideString(SERVICE_NAME)), SERVICE_ALL);
  if S = 0 then Fail('service not created');
  if not StartServiceW(S, 0, nil) and (GetLastOSError <> 1056 {already running}) then
    Fail('service not started');
  CloseServiceHandle(S);
  CloseServiceHandle(Mgr);
  Writeln('KorgRemoteSAS installed: ', string(Target));
end;

procedure Uninstall;
var
  Mgr, S: SC_HANDLE;
begin
  Mgr := OpenSCManagerW(nil, nil, SC_MANAGER_ALL);
  if Mgr = 0 then Fail('service manager (run as administrator)');
  StopOld(Mgr);
  S := OpenServiceW(Mgr, PWideChar(WideString(SERVICE_NAME)), SERVICE_ALL);
  if S = 0 then Fail('service not found');
  if not DeleteService(S) then Fail('service not removed');
  CloseServiceHandle(S);
  CloseServiceHandle(Mgr);
  Writeln('KorgRemoteSAS removed (the policy ', POLICY_VALUE, ' is left as it is)');
end;

begin
  case ParamStr(1) of
    '--service':   RunService;
    '--install':   Install;
    '--uninstall': Uninstall;
    '--status':
      if KRSecureAttentionReady then
        Writeln('ready')
      else
      begin
        Writeln('not installed or not running');
        Halt(1);
      end;
  else
    Writeln('KorgRemoteSAS ', KR_PRODUCT_VERSION, ' - Ctrl+Alt+Del service of Korg Remote');
    Writeln('usage: KorgRemoteSAS --install | --uninstall | --status   (as administrator)');
    Halt(2);
  end;
end.
{$ENDIF}
