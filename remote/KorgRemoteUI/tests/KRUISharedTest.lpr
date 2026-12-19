{ Checks of the installation-related helpers of KRUIShared (phase 9):
  company default configuration, relative security paths, single instance,
  XDG autostart with a system-wide entry. Runs in a temporary directory. }
program KRUISharedTest;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads, BaseUnix,{$ENDIF}
  Interfaces, Classes, SysUtils, Process, KRUIShared;

var
  Passed, Failed: Integer;
  Tmp: string;

procedure Check(ACond: Boolean; const AMsg: string);
begin
  if ACond then
  begin
    Inc(Passed);
    Writeln('  [PASS] ', AMsg);
  end
  else
  begin
    Inc(Failed);
    Writeln('  [FAIL] ', AMsg);
  end;
end;

procedure WriteText(const F, S: string);
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.Text := S;
    ForceDirectories(ExtractFileDir(F));
    SL.SaveToFile(F);
  finally
    SL.Free;
  end;
end;

function ReadText(const F: string): string;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.LoadFromFile(F);
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

var
  F, Sys, Auto: string;
  Child: Integer;
function RunCapture(const AExe: string; const AArgs: array of string; const AEnv: string = ''): string;
var
  P: TProcess;
  I: Integer;
  SL: TStringList;
begin
  P := TProcess.Create(nil);
  SL := TStringList.Create;
  try
    if AEnv <> '' then
    begin
      for I := 1 to GetEnvironmentVariableCount do P.Environment.Add(GetEnvironmentString(I));
      P.Environment.Add(AEnv);
    end;
    P.Executable := AExe;
    for I := 0 to High(AArgs) do P.Parameters.Add(AArgs[I]);
    P.Options := [poUsePipes, poWaitOnExit];
    P.Execute;
    SL.LoadFromStream(P.Output);
    Result := Trim(SL.Text);
  finally
    SL.Free;
    P.Free;
  end;
end;

procedure CopyFile(const ASrc, ADst: string);
var
  M: TMemoryStream;
begin
  M := TMemoryStream.Create;
  try
    M.LoadFromFile(ASrc);
    M.SaveToFile(ADst);
  finally
    M.Free;
  end;
  {$IFDEF UNIX}FpChmod(ADst, &755);{$ENDIF}
end;

var
  Exe2, Portable: string;
begin
  if ParamStr(1) = '--try-lock' then
  begin
    if KRUISingleInstance('host') then Halt(4) else Halt(3);
  end;
  if (ParamStr(1) = '--print-datadir') or (Pos('--datadir=', ParamStr(1)) = 1) then
  begin
    Writeln(KRUIConfigDir);
    Halt(0);
  end;
  // run.sh sets XDG_CONFIG_HOME=<tmp>/home, KR_SYSTEM_CONFIG_DIR=<tmp>/etc,
  // KR_SYSTEM_AUTOSTART_DIR=<tmp>/xdg-autostart
  Tmp := IncludeTrailingPathDelimiter(ExtractFileDir(GetEnvironmentVariable('XDG_CONFIG_HOME')));
  if (GetEnvironmentVariable('KR_SYSTEM_CONFIG_DIR') <> Tmp + 'etc') or
     (GetEnvironmentVariable('KR_SYSTEM_AUTOSTART_DIR') <> Tmp + 'xdg-autostart') then
  begin
    Writeln('run through run.sh');
    Halt(2);
  end;

  Writeln('-- company default configuration');
  Sys := Tmp + 'etc' + PathDelim + 'host.ini';
  WriteText(Sys, '[Server]' + LineEnding + 'RendezvousHost=rdv.azienda.local' + LineEnding);
  F := KRUIConfigFile('host');
  Check(F = Tmp + 'home' + PathDelim + 'korgremote' + PathDelim + 'host.ini', 'user file path ' + F);
  Check(FileExists(F) and (Pos('rdv.azienda.local', ReadText(F)) > 0), 'company file copied at first start');
  WriteText(F, '[Server]' + LineEnding + 'RendezvousHost=changed.by.user' + LineEnding);
  KRUIConfigFile('host');
  Check(Pos('changed.by.user', ReadText(F)) > 0, 'an existing user file is never overwritten');
  F := KRUIConfigFile('client');
  Check(not FileExists(F), 'no company file: nothing created (defaults)');

  Writeln('-- data directory');
  Check(KRUIConfigDir = Tmp + 'home' + PathDelim + 'korgremote' + PathDelim, 'default (Linux: XDG) ' + KRUIConfigDir);
  // a copy of this program in a "portable" folder with its config.ini
  Portable := Tmp + 'portable' + PathDelim;
  ForceDirectories(Portable);
  Exe2 := Portable + ExtractFileName(ParamStr(0));
  CopyFile(ParamStr(0), Exe2);
  Check(RunCapture(Exe2, ['--print-datadir']) = Tmp + 'home' + PathDelim + 'korgremote' + PathDelim,
    'no config.ini: default');
  WriteText(Portable + 'config.ini', '[KorgRemote]' + LineEnding + 'DataDir=dati' + LineEnding);
  Check(RunCapture(Exe2, ['--print-datadir']) = Portable + 'dati' + PathDelim,
    'config.ini DataDir relative to the program');
  WriteText(Portable + 'config.ini', '[KorgRemote]' + LineEnding + 'DataDir=%KR_TEST_BASE%/korg' + LineEnding);
  Check(RunCapture(Exe2, ['--print-datadir']) = '/korg' + PathDelim, 'undefined %VARIABLE% expands to empty');
  Check(RunCapture(Exe2, ['--print-datadir'], 'KR_DATA_DIR=' + Tmp + 'env') = Tmp + 'env' + PathDelim,
    'KR_DATA_DIR wins over config.ini');
  Check(RunCapture(Exe2, ['--datadir=' + Tmp + 'other'], 'KR_DATA_DIR=' + Tmp + 'env') = Tmp + 'other' + PathDelim,
    '--datadir wins over everything');
  DeleteFile(Portable + 'config.ini');

  Writeln('-- relative security paths');
  Check(KRUIResolvePath('/home/u/.config/korgremote/host.ini', 'device.krc') =
    '/home/u/.config/korgremote/device.krc', 'relative to the configuration file');
  Check(KRUIResolvePath('/home/u/.config/korgremote/host.ini', '/etc/korgremote/ca.pub') =
    '/etc/korgremote/ca.pub', 'absolute path unchanged');
  Check(KRUIResolvePath('/x/host.ini', '') = '', 'empty stays empty');

  Writeln('-- single instance');
  Check(KRUISingleInstance('host'), 'first instance gets the lock');
  Check(KRUISingleInstance('host'), 'idempotent in the same process');
  // another process (this program again): must not get the lock
  Child := ExecuteProcess(ParamStr(0), ['--try-lock']);
  Check(Child = 3, 'a second process is refused');

  Writeln('-- autostart with a system-wide entry');
  Auto := Tmp + 'home' + PathDelim + 'autostart' + PathDelim + 'korgremote.desktop';
  Check(not KRUIAutostartEnabled('korgremote'), 'nothing installed: disabled');
  WriteText(Tmp + 'xdg-autostart' + PathDelim + 'korgremote.desktop',
    '[Desktop Entry]' + LineEnding + 'Type=Application' + LineEnding);
  Check(KRUIAutostartEnabled('korgremote'), 'system entry installed by the package: enabled');
  Check(KRUISetAutostart('korgremote', 'Korg Remote', '/opt/korgremote/KorgRemote', '--minimized', False),
    'user disables it');
  Check(FileExists(Auto) and (Pos('Hidden=true', ReadText(Auto)) > 0), 'user entry with Hidden=true');
  Check(not KRUIAutostartEnabled('korgremote'), 'disabled for this user');
  Check(KRUISetAutostart('korgremote', 'Korg Remote', '/opt/korgremote/KorgRemote', '--minimized', True),
    'user enables it again');
  Check(not FileExists(Auto) and KRUIAutostartEnabled('korgremote'), 'back to the system entry');
  DeleteFile(Tmp + 'xdg-autostart' + PathDelim + 'korgremote.desktop');
  KRUISetAutostart('korgremote', 'Korg Remote', '/opt/korgremote/KorgRemote', '--minimized', True);
  Check(FileExists(Auto) and KRUIAutostartEnabled('korgremote'), 'without system entry: user entry');
  KRUISetAutostart('korgremote', 'Korg Remote', '/opt/korgremote/KorgRemote', '--minimized', False);
  Check(not FileExists(Auto) and not KRUIAutostartEnabled('korgremote'), 'and removed');

  Writeln(Format('passed %d, failed %d', [Passed, Failed]));
  if Failed > 0 then Halt(1);
end.
