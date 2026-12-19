{ KorgRemoteServerConfig - visual configurator of the Korg Remote server.

  One folder holds the whole server (default C:\korgremote\server on
  Windows, ~/korgremote-server on Linux):
      rendezvous.ini, relay.ini     configuration of the two services
      ca\                           company certification authority
      ca.pub                        its public key (used by the services)
      ca.password                   only with automatic approval
      enroll\                       requests of the computers (KRProvisioning)
      publish\                      revocation list / policy for the rendezvous
      status\                       online.json, relay.json, server audit
  Pages: Server (addresses, ports, defaults for the computers), Autorità
  (CA, automatic approval), Richieste (approve / reject the computers and
  the operators), Certificati (revoke), Servizi (start / stop the two
  services, their log, check of the automatic configuration). }
unit uServerConfig;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Graphics, Dialogs, Spin, CheckLst,
  IniFiles, Process, DateUtils, StrUtils,
  IdStack, IdGlobal,
  KRTypes, KRCrypto, KRCertificates, KRKeyStore, KRAuthority, KRProvisioning, KRProvisionClient,
  KRUICredits, KRLang, KRUILang;

type
  TServiceProc = record
    Name: string;
    Exe: string;
    Proc: TProcess;
    Memo: TMemo;
    Status: TLabel;
    LogFile: string;
  end;

  TFormServerConfig = class(TForm)
  private
    FAuthority: TKRAuthority;
    FSvc: array[0..1] of TServiceProc;  // 0 rendezvous, 1 relay
    FLastPendingCount: Integer;
    Pages: TPageControl;
    TabServer, TabCa, TabRequests, TabCerts, TabServices: TTabSheet;
    { server }
    EdDir, EdName: TEdit;
    CbPublic: TComboBox;
    SpRdvTcp, SpRdvUdp, SpRelay, SpProv, SpDisc, SpLookups, SpTtl, SpRetention: TSpinEdit;
    ClbKeys: TCheckListBox;  // 0.13.0: [Keyboard] Shortcuts
    SpScale: TSpinEdit;    // 0.12.0: [Screen] ScalePercent
    EdRelayHost: TEdit;
    CbTransport: TComboBox;
    ChkHostAttended, ChkHostUnattended, ChkDiscovery,
      ChkAutostart: TCheckBox;  // ChkAutostart: 0.13.1, [Computers] Autostart
    { CA }
    LblCaState, LblFingerprint: TLabel;
    BtnCaCreate, BtnCaUnlock: TButton;
    CbDevices, CbOperators, CbRole: TComboBox;
    ChkStorePassword: TCheckBox;
    SpDeviceDays, SpOperatorDays: TSpinEdit;
    { requests / certificates }
    LvRequests, LvCerts: TListView;
    LblRequests: TLabel;
    { services }
    LblCheck: TLabel;
    Timer: TTimer;
    function Dir: string;
    function CaDir: string;
    procedure BuildUi;
    procedure BuildServerTab;
    procedure SetShortcuts(const AValue: TKRShortcuts);
    function GetShortcuts: TKRShortcuts;
    procedure BuildCaTab;
    procedure BuildRequestsTab;
    procedure BuildCertsTab;
    procedure BuildServicesTab;
    procedure LoadFromDir;
    procedure SaveToDir;
    procedure RefreshCa;
    procedure RefreshRequests;
    procedure RefreshCerts;
    function Unlock: Boolean;
    procedure PublishRevocation;
    function FindServerExe(const AName: string): string;
    procedure StartService(I: Integer);
    procedure StopService(I: Integer);
    procedure PumpService(I: Integer);
    { events }
    procedure BrowseClick(Sender: TObject);
    procedure LoadClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure CaCreateClick(Sender: TObject);
    procedure CaUnlockClick(Sender: TObject);
    procedure ApproveClick(Sender: TObject);
    procedure RejectClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure RevokeClick(Sender: TObject);
    procedure StartAllClick(Sender: TObject);
    procedure StopAllClick(Sender: TObject);
    procedure CheckClick(Sender: TObject);
    procedure ExportClientIniClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormDestroy(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    { Without window, for scripted installations and the automated tests:
        --init            creates the CA (password: KR_CA_PASSWORD) if missing,
                          then writes the configuration
        --server-name= --public-host= --relay-host= --rdv-tcp= --rdv-udp=
        --relay-port= --prov-port= --disc-port= --devices= --operators=
        (auto|manual|off) --unattended=0|1 --autostart=0|1 --store-password
        --list            prints the pending requests
        --approve-all     approves every pending request (KR_CA_PASSWORD)
      Returns the exit code. }
    function RunScripted: Integer;
  end;

function KRScriptedMode: Boolean;

var
  FormServerConfig: TFormServerConfig;

{ Default server folder: C:\korgremote\server (Windows), ~/korgremote-server. }
function KRDefaultServerDir: string;

implementation

const
  ROLE_NAMES: array[TKRRole] of string = ('Visualizzatore', 'Operatore', 'Amministratore');

function KRScriptedMode: Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if (ParamStr(I) = '--init') or (ParamStr(I) = '--list') or (ParamStr(I) = '--approve-all') then
      Exit(True);
end;

function Param(const AName: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to ParamCount do
    if Pos('--' + AName + '=', ParamStr(I)) = 1 then
      Exit(Copy(ParamStr(I), Length(AName) + 4, MaxInt));
end;

function HasParam(const AName: string): Boolean;
var
  I: Integer;
begin
  for I := 1 to ParamCount do
    if Pos('--' + AName + '=', ParamStr(I)) = 1 then Exit(True);
  Result := False;
end;

function HasFlag(const AName: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if ParamStr(I) = '--' + AName then Exit(True);
end;

function KRDefaultServerDir: string;
var
  Drive: string;
begin
  {$IFDEF WINDOWS}
  Drive := GetEnvironmentVariable('SystemDrive');
  if Drive = '' then Drive := 'C:';
  Result := Drive + '\korgremote\server';
  {$ELSE}
  Drive := '';
  Result := IncludeTrailingPathDelimiter(GetEnvironmentVariable('HOME')) + 'korgremote-server' + Drive;
  {$ENDIF}
end;

function ModeIndex(const S: string): Integer;
begin
  if SameText(S, 'auto') then Result := 0
  else if SameText(S, 'manual') then Result := 1
  else Result := 2;
end;

function ModeName(AIndex: Integer): string;
begin
  case AIndex of
    0: Result := 'auto';
    1: Result := 'manual';
  else
    Result := 'off';
  end;
end;

function KindText(K: TKRCertKind): string;
begin
  if K = kckDevice then Result := _('Computer') else Result := _('Operatore');
end;

constructor TFormServerConfig.Create(AOwner: TComponent);
var
  P: string;
begin
  inherited CreateNew(AOwner);
  KRUIFitOnShow(Self);
  Caption := _('Korg Remote - Configuratore del server');
  Width := 980;
  Height := 720;
  Position := poScreenCenter;
  OnCloseQuery := @FormCloseQuery;
  OnDestroy := @FormDestroy;
  FSvc[0].Name := 'KorgRemoteRendezvous';
  FSvc[1].Name := 'KorgRemoteRelay';
  BuildUi;
  P := Param('dir');
  if P = '' then P := KRDefaultServerDir;
  EdDir.Text := P;
  LoadFromDir;
  Timer := TTimer.Create(Self);
  Timer.Interval := 500;
  Timer.OnTimer := @TimerTick;
end;

function TFormServerConfig.Dir: string;
begin
  Result := IncludeTrailingPathDelimiter(ExpandFileName(Trim(EdDir.Text)));
end;

function TFormServerConfig.CaDir: string;
begin
  Result := Dir + 'ca';
end;

function TFormServerConfig.RunScripted: Integer;
var
  Pwd, S: string;
  St: TKREnrollStore;
  P: TKREnrollRequests;
  I: Integer;
  C: TKRCertificate;
  Id: string;
begin
  Result := 0;
  Pwd := GetEnvironmentVariable('KR_CA_PASSWORD');
  try
    if HasFlag('init') then
    begin
      if not TKRAuthority.ExistsIn(CaDir) then
      begin
        if Length(Pwd) < 10 then raise Exception.Create('KR_CA_PASSWORD (at least 10 characters) is required');
        ForceDirectories(Dir);
        with TKRAuthority.Create(CaDir) do
        try
          Init(Pwd);
          Lock;
        finally
          Free;
        end;
        Writeln('CA created in ', CaDir);
      end;
      S := Param('server-name');           if S <> '' then EdName.Text := S;
      S := Param('public-host');     if S <> '' then CbPublic.Text := S;
      S := Param('relay-host');      if S <> '' then EdRelayHost.Text := S;
      S := Param('rdv-tcp');         if S <> '' then SpRdvTcp.Value := StrToInt(S);
      S := Param('rdv-udp');         if S <> '' then SpRdvUdp.Value := StrToInt(S);
      S := Param('relay-port');      if S <> '' then SpRelay.Value := StrToInt(S);
      S := Param('prov-port');       if S <> '' then SpProv.Value := StrToInt(S);
      S := Param('disc-port');       if S <> '' then SpDisc.Value := StrToInt(S);
      S := Param('devices');         if S <> '' then CbDevices.ItemIndex := ModeIndex(S);
      S := Param('operators');       if S <> '' then CbOperators.ItemIndex := ModeIndex(S);
      S := Param('unattended');      if S <> '' then ChkHostUnattended.Checked := S = '1';
      S := Param('autostart');       if S <> '' then ChkAutostart.Checked := S = '1';
      if HasParam('shortcuts') then SetShortcuts(KRShortcutsFromText(Param('shortcuts')));
      S := Param('screen-scale');    if S <> '' then SpScale.Value := StrToInt(S);
      if HasFlag('store-password') then
      begin
        with TKRAuthority.Create(CaDir) do
        try
          if not Unlock(Pwd) then raise Exception.Create('wrong KR_CA_PASSWORD');
          Lock;
        finally
          Free;
        end;
        KRSaveCaPasswordFile(Dir + 'ca.password', Pwd);
        ChkStorePassword.Checked := True;
      end;
      SaveToDir;
      Writeln('configuration written in ', Dir, '  CA fingerprint ', KRCaFingerprint(KRLoadPublicKey(Dir + 'ca.pub')));
    end;
    St := TKREnrollStore.Create(Dir + 'enroll');
    try
      P := St.Pending;
      if HasFlag('list') then
        for I := 0 to High(P) do
          Writeln(Format('pending %s %s "%s" id=%s computer=%s from %s', [KREnrollRequestId(P[I].PublicKey),
            BoolToStr(P[I].Kind = kckDevice, 'Computer', 'Operatore'), P[I].Name, P[I].RequestedId, P[I].Computer, P[I].PeerIP]));
      if HasFlag('approve-all') and (Length(P) > 0) then
      begin
        FAuthority := TKRAuthority.Create(CaDir);
        if not FAuthority.Unlock(Pwd) then raise Exception.Create('wrong KR_CA_PASSWORD');
        for I := 0 to High(P) do
        begin
          Id := P[I].RequestedId;
          if P[I].Kind = kckDevice then
            C := St.Approve(KREnrollRequestId(P[I].PublicKey), FAuthority, '', P[I].Name, krrViewer, SpDeviceDays.Value)
          else
            C := St.Approve(KREnrollRequestId(P[I].PublicKey), FAuthority, Id, P[I].Name,
              TKRRole(CbRole.ItemIndex), SpOperatorDays.Value);
          Writeln('approved ', C.SubjectId, ' "', C.DisplayName, '"');
        end;
      end;
    finally
      St.Free;
    end;
  except
    on E: Exception do
    begin
      Writeln(StdErr, 'KorgRemoteServerConfig: ', E.Message);
      Result := 1;
    end;
  end;
  Pwd := StringOfChar(' ', Length(Pwd));
end;

{ --- UI --- }

function MkLabel(AOwner: TComponent; AParent: TWinControl; const S: string; X, Y: Integer): TLabel;
begin
  Result := TLabel.Create(AOwner);
  Result.Parent := AParent;
  Result.Caption := S;
  Result.Left := X;
  Result.Top := Y + 4;
end;

function MkEdit(AOwner: TComponent; AParent: TWinControl; X, Y, W: Integer): TEdit;
begin
  Result := TEdit.Create(AOwner);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, 26);
end;

function MkSpin(AOwner: TComponent; AParent: TWinControl; X, Y, AMin, AMax, AValue: Integer): TSpinEdit;
begin
  Result := TSpinEdit.Create(AOwner);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, 90, 26);
  Result.MinValue := AMin;
  Result.MaxValue := AMax;
  Result.Value := AValue;
end;

function MkButton(AOwner: TComponent; AParent: TWinControl; const S: string; X, Y, W: Integer;
  H: TNotifyEvent): TButton;
begin
  Result := TButton.Create(AOwner);
  Result.Parent := AParent;
  Result.Caption := S;
  Result.SetBounds(X, Y, W, 30);
  Result.OnClick := H;
end;

function MkCheck(AOwner: TComponent; AParent: TWinControl; const S: string; X, Y: Integer): TCheckBox;
begin
  Result := TCheckBox.Create(AOwner);
  Result.Parent := AParent;
  Result.Caption := S;
  Result.Left := X;
  Result.Top := Y;
end;

function MkCombo(AOwner: TComponent; AParent: TWinControl; X, Y, W: Integer; const AItems: array of string): TComboBox;
var
  I: Integer;
begin
  Result := TComboBox.Create(AOwner);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, 26);
  Result.Style := csDropDownList;
  for I := 0 to High(AItems) do Result.Items.Add(AItems[I]);
  Result.ItemIndex := 0;
end;

procedure TFormServerConfig.BuildUi;
var
  P: TPanel;
begin
  P := TPanel.Create(Self);
  P.Parent := Self;
  P.Align := alTop;
  P.Height := 48;
  P.BevelOuter := bvNone;
  MkLabel(Self, P, _('Cartella del server:'), 12, 10);
  EdDir := MkEdit(Self, P, 150, 10, 420);
  MkButton(Self, P, _('Sfoglia...'), 578, 8, 90, @BrowseClick);
  MkButton(Self, P, _('Carica'), 674, 8, 80, @LoadClick);
  MkButton(Self, P, _('Salva la configurazione'), 760, 8, 200, @SaveClick);

  Pages := TPageControl.Create(Self);
  Pages.Parent := Self;
  Pages.Align := alClient;
  TabServer := Pages.AddTabSheet;
  TabServer.Caption := _('Server');
  TabCa := Pages.AddTabSheet;
  TabCa.Caption := _('Autorità (CA)');
  TabRequests := Pages.AddTabSheet;
  TabRequests.Caption := _('Richieste');
  TabCerts := Pages.AddTabSheet;
  TabCerts.Caption := _('Certificati');
  TabServices := Pages.AddTabSheet;
  TabServices.Caption := _('Servizi');
  BuildServerTab;
  BuildCaTab;
  BuildRequestsTab;
  BuildCertsTab;
  BuildServicesTab;
  KRUIAddCreditsTab(Pages, _('Korg Remote - Configuratore del server'));
end;

procedure TFormServerConfig.BuildServerTab;
var
  T: TTabSheet;
  Y: Integer;
  L: TIdStackLocalAddressList;
  I: Integer;
  K: TKRShortcut;
begin
  T := TabServer;
  Y := 12;
  MkLabel(Self, T, _('Nome del server (lo vedono i computer):'), 16, Y);
  EdName := MkEdit(Self, T, 300, Y, 360);
  Inc(Y, 36);
  MkLabel(Self, T, _('Indirizzo del server per i computer:'), 16, Y);
  CbPublic := TComboBox.Create(Self);
  CbPublic.Parent := T;
  CbPublic.SetBounds(300, Y, 360, 26);
  CbPublic.Items.Add(_('(automatico: l''indirizzo usato dal computer)'));
  try
    TIdStack.IncUsage;
    try
      L := TIdStackLocalAddressList.Create;
      try
        GStack.GetLocalAddressList(L);
        for I := 0 to L.Count - 1 do
          if L[I].IPVersion = Id_IPv4 then CbPublic.Items.Add(L[I].IPAddress);
      finally
        L.Free;
      end;
    finally
      TIdStack.DecUsage;
    end;
  except
    // no network stack: the address can be typed
  end;
  CbPublic.ItemIndex := 0;
  MkLabel(Self, T, _('oppure un nome DNS'), 670, Y);
  Inc(Y, 40);
  MkLabel(Self, T, _('Rendezvous: porta TCP'), 16, Y);
  SpRdvTcp := MkSpin(Self, T, 300, Y, 1, 65535, 5900);
  MkLabel(Self, T, 'UDP', 400, Y);
  SpRdvUdp := MkSpin(Self, T, 440, Y, 1, 65535, 5901);
  Inc(Y, 34);
  MkLabel(Self, T, _('Relay: indirizzo e porta TCP'), 16, Y);
  EdRelayHost := MkEdit(Self, T, 300, Y, 220);
  EdRelayHost.TextHint := _('vuoto = indirizzo del server');
  SpRelay := MkSpin(Self, T, 530, Y, 1, 65535, 5902);
  Inc(Y, 34);
  MkLabel(Self, T, _('Configurazione automatica: porta HTTP'), 16, Y);
  SpProv := MkSpin(Self, T, 300, Y, 1, 65535, KR_PROVISION_DEFAULT_PORT);
  ChkDiscovery := MkCheck(Self, T, _('Ricerca in rete (UDP)'), 400, Y + 2);
  ChkDiscovery.Checked := True;
  SpDisc := MkSpin(Self, T, 580, Y, 1, 65535, KR_DISCOVERY_DEFAULT_PORT);
  Inc(Y, 34);
  MkLabel(Self, T, _('Collegamento dei computer:'), 16, Y);
  CbTransport := MkCombo(Self, T, 300, Y, 360, [_('automatico (UDP, TCP, relay)'), _('solo TCP (reti senza UDP)'),
    _('sempre tramite relay')]);
  Inc(Y, 44);
  with MkLabel(Self, T, _('Impostazioni iniziali dei computer'), 16, Y) do Font.Style := [fsBold];
  Inc(Y, 26);
  ChkHostAttended := MkCheck(Self, T, _('Accettano richieste di assistenza (con approvazione dell''utente)'), 16, Y);
  ChkHostAttended.Checked := True;
  Inc(Y, 24);
  ChkHostUnattended := MkCheck(Self, T, _('Accesso non presidiato (senza approvazione, solo operatori autorizzati)'), 16, Y);
  Inc(Y, 24);
  ChkAutostart := MkCheck(Self, T, _('Avvia sempre Korg Remote all''accesso dell''utente (subito, anche sui computer già configurati)'), 16, Y);
  Inc(Y, 30);
  MkLabel(Self, T, _('Risoluzione dello schermo trasmesso (%):'), 16, Y);
  SpScale := MkSpin(Self, T, 300, Y, 10, 100, 100);
  with MkLabel(Self, T, _('100 = piena risoluzione; meno = meno dati su reti lente (subito, anche alle sessioni aperte)'), 375, Y - 4) do
  begin
    AutoSize := False;
    WordWrap := True;
    SetBounds(375, Y - 4, 560, 36);
  end;
  Inc(Y, 40);
  with MkLabel(Self, T, _('Limiti e registri'), 16, Y) do Font.Style := [fsBold];
  Inc(Y, 26);
  MkLabel(Self, T, _('Ricerche al minuto per operatore:'), 16, Y);
  SpLookups := MkSpin(Self, T, 300, Y, 0, 10000, 30);
  Inc(Y, 32);
  MkLabel(Self, T, _('Scadenza della registrazione (s):'), 16, Y);
  SpTtl := MkSpin(Self, T, 300, Y, 10, 3600, 120);
  Inc(Y, 32);
  MkLabel(Self, T, _('Conservazione dell''audit (giorni):'), 16, Y);
  SpRetention := MkSpin(Self, T, 300, Y, 1, 3650, 365);
  // key combinations, beside the limits
  with MkLabel(Self, T, _('Combinazioni di tasti che gli operatori possono inviare'), 480, Y - 90) do
    Font.Style := [fsBold];
  ClbKeys := TCheckListBox.Create(Self);
  ClbKeys.Parent := T;
  ClbKeys.SetBounds(480, Y - 66, 440, 180);
  for K := Low(TKRShortcut) to High(TKRShortcut) do ClbKeys.Items.Add(_(KRShortcutCaption(K)));
  SetShortcuts(KR_ALL_SHORTCUTS);
end;

procedure TFormServerConfig.SetShortcuts(const AValue: TKRShortcuts);
var
  K: TKRShortcut;
begin
  for K := Low(TKRShortcut) to High(TKRShortcut) do ClbKeys.Checked[Ord(K)] := K in AValue;
end;

function TFormServerConfig.GetShortcuts: TKRShortcuts;
var
  K: TKRShortcut;
begin
  Result := [];
  for K := Low(TKRShortcut) to High(TKRShortcut) do
    if ClbKeys.Checked[Ord(K)] then Include(Result, K);
end;

procedure TFormServerConfig.BuildCaTab;
var
  T: TTabSheet;
  Y: Integer;
begin
  T := TabCa;
  Y := 12;
  LblCaState := MkLabel(Self, T, '', 16, Y);
  LblCaState.Font.Style := [fsBold];
  Inc(Y, 28);
  MkLabel(Self, T, _('Impronta della CA (da comunicare agli utenti, per verifica):'), 16, Y);
  Inc(Y, 22);
  LblFingerprint := MkLabel(Self, T, '-', 16, Y);
  LblFingerprint.Font.Size := 16;
  LblFingerprint.Font.Name := 'Monospace';
  Inc(Y, 42);
  BtnCaCreate := MkButton(Self, T, _('Crea la CA aziendale...'), 16, Y, 220, @CaCreateClick);
  BtnCaUnlock := MkButton(Self, T, _('Sblocca con la password...'), 246, Y, 220, @CaUnlockClick);
  Inc(Y, 50);
  with MkLabel(Self, T, _('Rilascio dei certificati ai computer che lo chiedono'), 16, Y) do Font.Style := [fsBold];
  Inc(Y, 28);
  MkLabel(Self, T, _('Computer (per ricevere assistenza):'), 16, Y);
  CbDevices := MkCombo(Self, T, 300, Y, 330, [_('automatico'), _('con approvazione nella scheda Richieste'), _('disattivato')]);
  Inc(Y, 34);
  MkLabel(Self, T, _('Operatori (per dare assistenza):'), 16, Y);
  CbOperators := MkCombo(Self, T, 300, Y, 330, [_('automatico (sconsigliato)'), _('con approvazione nella scheda Richieste'),
    _('disattivato')]);
  CbOperators.ItemIndex := 1;
  Inc(Y, 34);
  MkLabel(Self, T, _('Ruolo degli operatori approvati automaticamente:'), 16, Y);
  CbRole := MkCombo(Self, T, 330, Y, 300, [_(ROLE_NAMES[krrViewer]), _(ROLE_NAMES[krrOperator]), _(ROLE_NAMES[krrAdministrator])]);
  CbRole.ItemIndex := 1;
  Inc(Y, 34);
  MkLabel(Self, T, _('Validità dei certificati (giorni): computer'), 16, Y);
  SpDeviceDays := MkSpin(Self, T, 330, Y, 1, 3650, 365);
  MkLabel(Self, T, _('operatori'), 430, Y);
  SpOperatorDays := MkSpin(Self, T, 500, Y, 1, 3650, 365);
  Inc(Y, 40);
  ChkStorePassword := MkCheck(Self, T, _('Conserva la password della CA sul server (necessario per il rilascio ' +
    'automatico)'), 16, Y);
  Inc(Y, 26);
  with MkLabel(Self, T, _('Attenzione: chi può leggere il file ca.password può emettere certificati. ' +
    'Proteggere la cartella del server.'), 16, Y) do Font.Color := clMaroon;
end;

procedure TFormServerConfig.BuildRequestsTab;
var
  P: TPanel;
begin
  P := TPanel.Create(Self);
  P.Parent := TabRequests;
  P.Align := alBottom;
  P.Height := 48;
  P.BevelOuter := bvNone;
  MkButton(Self, P, _('Approva...'), 8, 8, 140, @ApproveClick);
  MkButton(Self, P, _('Rifiuta...'), 156, 8, 140, @RejectClick);
  MkButton(Self, P, _('Aggiorna'), 304, 8, 120, @RefreshClick);
  LblRequests := MkLabel(Self, P, '', 440, 10);
  LvRequests := TListView.Create(Self);
  LvRequests.Parent := TabRequests;
  LvRequests.Align := alClient;
  LvRequests.ViewStyle := vsReport;
  LvRequests.ReadOnly := True;
  LvRequests.RowSelect := True;
  with LvRequests.Columns.Add do begin Caption := _('Tipo'); Width := 90; end;
  with LvRequests.Columns.Add do begin Caption := _('Nome'); Width := 180; end;
  with LvRequests.Columns.Add do begin Caption := _('ID richiesto'); Width := 150; end;
  with LvRequests.Columns.Add do begin Caption := _('Computer'); Width := 130; end;
  with LvRequests.Columns.Add do begin Caption := _('Utente'); Width := 100; end;
  with LvRequests.Columns.Add do begin Caption := _('Indirizzo'); Width := 110; end;
  with LvRequests.Columns.Add do begin Caption := _('Ricevuta'); Width := 150; end;
end;

procedure TFormServerConfig.BuildCertsTab;
var
  P: TPanel;
begin
  P := TPanel.Create(Self);
  P.Parent := TabCerts;
  P.Align := alBottom;
  P.Height := 48;
  P.BevelOuter := bvNone;
  MkButton(Self, P, _('Revoca il certificato...'), 8, 8, 200, @RevokeClick);
  MkButton(Self, P, _('Aggiorna'), 216, 8, 120, @RefreshClick);
  MkLabel(Self, P, _('La revoca viene pubblicata subito ai computer collegati.'), 350, 10);
  LvCerts := TListView.Create(Self);
  LvCerts.Parent := TabCerts;
  LvCerts.Align := alClient;
  LvCerts.ViewStyle := vsReport;
  LvCerts.ReadOnly := True;
  LvCerts.RowSelect := True;
  with LvCerts.Columns.Add do begin Caption := 'N.'; Width := 50; end;
  with LvCerts.Columns.Add do begin Caption := _('Tipo'); Width := 90; end;
  with LvCerts.Columns.Add do begin Caption := 'ID'; Width := 170; end;
  with LvCerts.Columns.Add do begin Caption := _('Nome'); Width := 200; end;
  with LvCerts.Columns.Add do begin Caption := _('Ruolo'); Width := 120; end;
  with LvCerts.Columns.Add do begin Caption := _('Scadenza'); Width := 100; end;
  with LvCerts.Columns.Add do begin Caption := _('Stato'); Width := 90; end;
end;

procedure TFormServerConfig.BuildServicesTab;
var
  P: TPanel;
  Split: TPanel;
  I: Integer;
begin
  P := TPanel.Create(Self);
  P.Parent := TabServices;
  P.Align := alTop;
  P.Height := 96;
  P.BevelOuter := bvNone;
  MkButton(Self, P, _('Avvia i servizi'), 8, 8, 160, @StartAllClick);
  MkButton(Self, P, _('Ferma i servizi'), 176, 8, 160, @StopAllClick);
  MkButton(Self, P, _('Verifica la configurazione automatica'), 344, 8, 300, @CheckClick);
  MkButton(Self, P, _('Esporta config.ini per i computer...'), 652, 8, 300, @ExportClientIniClick);
  FSvc[0].Status := MkLabel(Self, P, '', 8, 44);
  FSvc[1].Status := MkLabel(Self, P, '', 330, 44);
  LblCheck := MkLabel(Self, P, '', 8, 68);
  LblCheck.Font.Color := clNavy;
  Split := TPanel.Create(Self);
  Split.Parent := TabServices;
  Split.Align := alClient;
  Split.BevelOuter := bvNone;
  for I := 0 to 1 do
  begin
    FSvc[I].Memo := TMemo.Create(Self);
    FSvc[I].Memo.Parent := Split;
    FSvc[I].Memo.ReadOnly := True;
    FSvc[I].Memo.ScrollBars := ssAutoBoth;
    FSvc[I].Memo.Font.Name := 'Monospace';
    if I = 0 then
    begin
      FSvc[I].Memo.Align := alTop;
      FSvc[I].Memo.Height := 260;
    end
    else
      FSvc[I].Memo.Align := alClient;
  end;
end;

{ --- load / save --- }

procedure TFormServerConfig.LoadFromDir;
var
  Ini: TIniFile;
  S: string;
  I: Integer;
begin
  FreeAndNil(FAuthority);
  if FileExists(Dir + 'rendezvous.ini') then
  begin
    Ini := TIniFile.Create(Dir + 'rendezvous.ini');
    try
      SpRdvTcp.Value := Ini.ReadInteger('Rendezvous', 'TcpPort', 5900);
      SpRdvUdp.Value := Ini.ReadInteger('Rendezvous', 'UdpPort', 5901);
      EdRelayHost.Text := Ini.ReadString('Relay', 'Host', '');
      SpRelay.Value := Ini.ReadInteger('Relay', 'Port', 5902);
      SpLookups.Value := Ini.ReadInteger('Limits', 'MaxLookupsPerMinute', 30);
      SpTtl.Value := Ini.ReadInteger('Limits', 'ClientTtlSeconds', 120);
      SpRetention.Value := Ini.ReadInteger('Status', 'AuditRetentionDays', 365);
      EdName.Text := Ini.ReadString('Provisioning', 'ServerName', 'Korg Remote');
      S := Ini.ReadString('Provisioning', 'PublicHost', '');
      if S = '' then CbPublic.ItemIndex := 0 else CbPublic.Text := S;
      SpProv.Value := Ini.ReadInteger('Provisioning', 'Port', KR_PROVISION_DEFAULT_PORT);
      I := Ini.ReadInteger('Provisioning', 'DiscoveryPort', KR_DISCOVERY_DEFAULT_PORT);
      ChkDiscovery.Checked := I <> 0;
      if I <> 0 then SpDisc.Value := I;
      S := Ini.ReadString('Provisioning', 'Transport', 'auto');
      if S = 'tcp' then CbTransport.ItemIndex := 1
      else if S = 'relay' then CbTransport.ItemIndex := 2
      else CbTransport.ItemIndex := 0;
      ChkHostAttended.Checked := Ini.ReadBool('Provisioning', 'HostAllowAttended', True);
      ChkHostUnattended.Checked := Ini.ReadBool('Provisioning', 'HostAllowUnattended', False);
      ChkAutostart.Checked := Ini.ReadBool('Computers', 'Autostart', False);
      SpScale.Value := Ini.ReadInteger('Screen', 'ScalePercent', 100);
      if Ini.ValueExists('Keyboard', 'Shortcuts') then
        SetShortcuts(KRShortcutsFromText(Ini.ReadString('Keyboard', 'Shortcuts', '')))
      else
        SetShortcuts(KR_ALL_SHORTCUTS);
      CbDevices.ItemIndex := ModeIndex(Ini.ReadString('Enrollment', 'Devices', 'auto'));
      CbOperators.ItemIndex := ModeIndex(Ini.ReadString('Enrollment', 'Operators', 'manual'));
      I := Ini.ReadInteger('Enrollment', 'OperatorRole', 1);
      if (I >= 0) and (I <= 2) then CbRole.ItemIndex := I;
      SpDeviceDays.Value := Ini.ReadInteger('Enrollment', 'DeviceDays', 365);
      SpOperatorDays.Value := Ini.ReadInteger('Enrollment', 'OperatorDays', 365);
    finally
      Ini.Free;
    end;
  end
  else
    EdName.Text := 'Korg Remote';
  ChkStorePassword.Checked := FileExists(Dir + 'ca.password');
  RefreshCa;
  RefreshRequests;
  RefreshCerts;
end;

procedure TFormServerConfig.SaveToDir;
var
  Ini: TIniFile;
  PubHost, RelayHost: string;
  Pwd: string;
begin
  ForceDirectories(Dir);
  ForceDirectories(Dir + 'publish');
  ForceDirectories(Dir + 'status');
  ForceDirectories(Dir + 'enroll');
  if CbPublic.ItemIndex = 0 then PubHost := '' else PubHost := Trim(CbPublic.Text);
  RelayHost := Trim(EdRelayHost.Text);
  if RelayHost = '' then RelayHost := PubHost;
  if RelayHost = '' then
    raise Exception.Create(_('Indicare l''indirizzo del relay o l''indirizzo del server: i computer ' +
      'devono poter raggiungere il relay.'));
  if not TKRAuthority.ExistsIn(CaDir) then
    raise Exception.Create(_('Creare prima la CA aziendale (scheda Autorità).'));
  with TKRAuthority.Create(CaDir) do
  try
    KRSavePublicKey(Self.Dir + 'ca.pub', PublicKey);
  finally
    Free;
  end;

  Ini := TIniFile.Create(Dir + 'rendezvous.ini');
  try
    Ini.WriteInteger('Rendezvous', 'TcpPort', SpRdvTcp.Value);
    Ini.WriteInteger('Rendezvous', 'UdpPort', SpRdvUdp.Value);
    Ini.WriteString('Relay', 'Host', RelayHost);
    Ini.WriteInteger('Relay', 'Port', SpRelay.Value);
    Ini.WriteString('Security', 'CaPublicKey', Dir + 'ca.pub');
    Ini.WriteString('Security', 'PublishDirectory', Dir + 'publish');
    Ini.WriteInteger('Limits', 'MaxLookupsPerMinute', SpLookups.Value);
    Ini.WriteInteger('Limits', 'ClientTtlSeconds', SpTtl.Value);
    Ini.WriteString('Status', 'Directory', Dir + 'status');
    Ini.WriteInteger('Status', 'AuditRetentionDays', SpRetention.Value);
    Ini.WriteBool('Provisioning', 'Enabled', True);
    Ini.WriteString('Provisioning', 'ServerName', KRCleanText(EdName.Text, 64));
    Ini.WriteString('Provisioning', 'PublicHost', PubHost);
    Ini.WriteInteger('Provisioning', 'Port', SpProv.Value);
    if ChkDiscovery.Checked then
      Ini.WriteInteger('Provisioning', 'DiscoveryPort', SpDisc.Value)
    else
      Ini.WriteInteger('Provisioning', 'DiscoveryPort', 0);
    case CbTransport.ItemIndex of
      1: Ini.WriteString('Provisioning', 'Transport', 'tcp');
      2: Ini.WriteString('Provisioning', 'Transport', 'relay');
    else
      Ini.WriteString('Provisioning', 'Transport', 'auto');
    end;
    Ini.WriteBool('Provisioning', 'HostAllowAttended', ChkHostAttended.Checked);
    Ini.WriteBool('Provisioning', 'HostAllowUnattended', ChkHostUnattended.Checked);
    Ini.WriteBool('Computers', 'Autostart', ChkAutostart.Checked);
    Ini.WriteInteger('Screen', 'ScalePercent', SpScale.Value);
    Ini.WriteString('Keyboard', 'Shortcuts', KRShortcutsToText(GetShortcuts));
    Ini.WriteString('Enrollment', 'Directory', Dir + 'enroll');
    Ini.WriteString('Enrollment', 'CaDirectory', CaDir);
    Ini.WriteString('Enrollment', 'CaPasswordFile', Dir + 'ca.password');
    Ini.WriteString('Enrollment', 'Devices', ModeName(CbDevices.ItemIndex));
    Ini.WriteString('Enrollment', 'Operators', ModeName(CbOperators.ItemIndex));
    Ini.WriteInteger('Enrollment', 'OperatorRole', CbRole.ItemIndex);
    Ini.WriteInteger('Enrollment', 'DeviceDays', SpDeviceDays.Value);
    Ini.WriteInteger('Enrollment', 'OperatorDays', SpOperatorDays.Value);
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;

  Ini := TIniFile.Create(Dir + 'relay.ini');
  try
    Ini.WriteInteger('Relay', 'TcpPort', SpRelay.Value);
    if not Ini.ValueExists('Limits', 'MaxPairings') then Ini.WriteInteger('Limits', 'MaxPairings', 4096);
    if not Ini.ValueExists('Limits', 'MaxBytesPerSecondPerPairing') then
      Ini.WriteInteger('Limits', 'MaxBytesPerSecondPerPairing', 0);
    Ini.WriteString('Status', 'Directory', Dir + 'status');
    if not Ini.ValueExists('Status', 'StatsIntervalSec') then Ini.WriteInteger('Status', 'StatsIntervalSec', 60);
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;

  // password for the automatic approval
  if ChkStorePassword.Checked and not FileExists(Dir + 'ca.password') then
  begin
    Pwd := '';
    if not InputQuery('Korg Remote', _('Password della CA da conservare sul server:'), True, Pwd) then
      ChkStorePassword.Checked := False
    else
    begin
      with TKRAuthority.Create(CaDir) do
      try
        if not Unlock(Pwd) then
        begin
          ChkStorePassword.Checked := False;
          raise Exception.Create(_('Password della CA errata: non conservata.'));
        end;
        Lock;
      finally
        Free;
      end;
      KRSaveCaPasswordFile(Dir + 'ca.password', Pwd);
    end;
    Pwd := StringOfChar(' ', Length(Pwd));
  end
  else if not ChkStorePassword.Checked and FileExists(Dir + 'ca.password') then
    DeleteFile(Dir + 'ca.password');
end;

{ --- CA --- }

procedure TFormServerConfig.RefreshCa;
var
  A: TKRAuthority;
begin
  if TKRAuthority.ExistsIn(CaDir) then
  begin
    A := TKRAuthority.Create(CaDir);
    try
      LblFingerprint.Caption := KRCaFingerprint(A.PublicKey);
    finally
      A.Free;
    end;
    if Assigned(FAuthority) and FAuthority.Unlocked then
      LblCaState.Caption := _('CA aziendale presente (sbloccata in questa finestra): ') + CaDir
    else
      LblCaState.Caption := _('CA aziendale presente: ') + CaDir;
    LblCaState.Font.Color := clGreen;
    BtnCaCreate.Enabled := False;
    BtnCaUnlock.Enabled := not (Assigned(FAuthority) and FAuthority.Unlocked);
  end
  else
  begin
    LblCaState.Caption := _('Nessuna CA in ') + CaDir + _(': crearla per iniziare.');
    LblCaState.Font.Color := clMaroon;
    LblFingerprint.Caption := '-';
    BtnCaCreate.Enabled := True;
    BtnCaUnlock.Enabled := False;
  end;
end;

function TFormServerConfig.Unlock: Boolean;
var
  Pwd: string;
begin
  if Assigned(FAuthority) and FAuthority.Unlocked then Exit(True);
  Result := False;
  if not TKRAuthority.ExistsIn(CaDir) then
  begin
    MessageDlg(_('Nessuna CA aziendale in questa cartella.'), mtWarning, [mbOK], 0);
    Exit;
  end;
  Pwd := KRLoadCaPasswordFile(Dir + 'ca.password');
  if (Pwd = '') and not InputQuery('Korg Remote', _('Password della CA aziendale:'), True, Pwd) then Exit;
  FreeAndNil(FAuthority);
  FAuthority := TKRAuthority.Create(CaDir);
  Result := FAuthority.Unlock(Pwd);
  Pwd := StringOfChar(' ', Length(Pwd));
  if not Result then
  begin
    FreeAndNil(FAuthority);
    MessageDlg(_('Password errata.'), mtError, [mbOK], 0);
  end;
  RefreshCa;
end;

procedure TFormServerConfig.CaCreateClick(Sender: TObject);
var
  P1, P2: string;
begin
  if TKRAuthority.ExistsIn(CaDir) then Exit;
  P1 := '';
  P2 := '';
  if not InputQuery(_('Nuova CA aziendale'), _('Password della CA (almeno 10 caratteri, da custodire):'), True, P1) then Exit;
  if Length(P1) < 10 then
  begin
    MessageDlg(_('La password deve avere almeno 10 caratteri.'), mtWarning, [mbOK], 0);
    Exit;
  end;
  if not InputQuery(_('Nuova CA aziendale'), _('Ripeti la password:'), True, P2) or (P1 <> P2) then
  begin
    MessageDlg(_('Le password non coincidono.'), mtWarning, [mbOK], 0);
    Exit;
  end;
  ForceDirectories(Dir);
  FreeAndNil(FAuthority);
  FAuthority := TKRAuthority.Create(CaDir);
  try
    FAuthority.Init(P1);
  except
    on E: Exception do
    begin
      FreeAndNil(FAuthority);
      MessageDlg(_('CA non creata: ') + _(E.Message), mtError, [mbOK], 0);
      Exit;
    end;
  end;
  if ChkStorePassword.Checked then KRSaveCaPasswordFile(Dir + 'ca.password', P1);
  P1 := StringOfChar(' ', Length(P1));
  P2 := StringOfChar(' ', Length(P2));
  RefreshCa;
  MessageDlg(_('CA creata. Impronta: ') + LblFingerprint.Caption + LineEnding + LineEnding +
    _('Conservare una copia della cartella "ca" e la password in un luogo sicuro.'), mtInformation, [mbOK], 0);
end;

procedure TFormServerConfig.CaUnlockClick(Sender: TObject);
begin
  Unlock;
end;

{ --- requests --- }

procedure TFormServerConfig.RefreshRequests;
var
  S: TKREnrollStore;
  P: TKREnrollRequests;
  I: Integer;
  It: TListItem;
begin
  S := TKREnrollStore.Create(Dir + 'enroll');
  try
    P := S.Pending;
  finally
    S.Free;
  end;
  LvRequests.Items.BeginUpdate;
  try
    LvRequests.Items.Clear;
    for I := 0 to High(P) do
    begin
      It := LvRequests.Items.Add;
      It.Caption := KindText(P[I].Kind);
      It.SubItems.Add(P[I].Name);
      if P[I].Kind = kckDevice then
        It.SubItems.Add(KRDeviceIdFromPublicKey(P[I].PublicKey))
      else
        It.SubItems.Add(P[I].RequestedId);
      It.SubItems.Add(P[I].Computer);
      It.SubItems.Add(P[I].UserName);
      It.SubItems.Add(P[I].PeerIP);
      It.SubItems.Add(P[I].ReceivedAt);
      It.SubItems.Add(KREnrollRequestId(P[I].PublicKey));  // hidden key of the request
    end;
  finally
    LvRequests.Items.EndUpdate;
  end;
  FLastPendingCount := Length(P);
  if FLastPendingCount > 0 then
    TabRequests.Caption := Format(_('Richieste (%d)'), [FLastPendingCount])
  else
    TabRequests.Caption := _('Richieste');
  LblRequests.Caption := Format(_('%d richieste in attesa'), [FLastPendingCount]);
end;

function ApproveDialog(AKind: TKRCertKind; var AId, AName: string; var ARole: TKRRole; var ADays: Integer): Boolean;
var
  F: TForm;
  EdId, EdNm: TEdit;
  Cb: TComboBox;
  Sp: TSpinEdit;
  Y: Integer;
begin
  F := TForm.CreateNew(nil);
  KRUIFitOnShow(F);
  try
    F.Caption := _('Approva la richiesta');
    F.BorderStyle := bsDialog;
    F.Position := poScreenCenter;
    F.Width := 460;
    Y := 16;
    MkLabel(F, F, _('Nome:'), 16, Y);
    EdNm := MkEdit(F, F, 160, Y, 280);
    EdNm.Text := AName;
    Inc(Y, 34);
    MkLabel(F, F, 'ID:', 16, Y);
    EdId := MkEdit(F, F, 160, Y, 280);
    EdId.Text := AId;
    EdId.Enabled := AKind = kckOperator;  // the id of a computer comes from its key
    Inc(Y, 34);
    Cb := nil;
    if AKind = kckOperator then
    begin
      MkLabel(F, F, _('Ruolo:'), 16, Y);
      Cb := MkCombo(F, F, 160, Y, 280, [_(ROLE_NAMES[krrViewer]), _(ROLE_NAMES[krrOperator]), _(ROLE_NAMES[krrAdministrator])]);
      Cb.ItemIndex := Ord(ARole);
      Inc(Y, 34);
    end;
    MkLabel(F, F, _('Validità (giorni):'), 16, Y);
    Sp := MkSpin(F, F, 160, Y, 1, 3650, ADays);
    Inc(Y, 44);
    with MkButton(F, F, _('Approva'), 230, Y, 100, nil) do begin ModalResult := mrOk; Default := True; end;
    with MkButton(F, F, _('Annulla'), 340, Y, 100, nil) do begin ModalResult := mrCancel; Cancel := True; end;
    F.Height := Y + 46;
    Result := F.ShowModal = mrOk;
    if Result then
    begin
      AId := Trim(EdId.Text);
      AName := Trim(EdNm.Text);
      if Assigned(Cb) then ARole := TKRRole(Cb.ItemIndex);
      ADays := Sp.Value;
    end;
  finally
    F.Free;
  end;
end;

procedure TFormServerConfig.ApproveClick(Sender: TObject);
var
  It: TListItem;
  Rid, Id, Nm: string;
  Kind: TKRCertKind;
  Role: TKRRole;
  Days: Integer;
  S: TKREnrollStore;
  C: TKRCertificate;
begin
  It := LvRequests.Selected;
  if not Assigned(It) then
  begin
    MessageDlg(_('Selezionare una richiesta.'), mtInformation, [mbOK], 0);
    Exit;
  end;
  if It.Caption = KindText(kckDevice) then Kind := kckDevice else Kind := kckOperator;
  Nm := It.SubItems[0];
  Id := It.SubItems[1];
  Rid := It.SubItems[6];
  Role := TKRRole(CbRole.ItemIndex);
  if Kind = kckDevice then Days := SpDeviceDays.Value else Days := SpOperatorDays.Value;
  if not ApproveDialog(Kind, Id, Nm, Role, Days) then Exit;
  if not Unlock then Exit;
  S := TKREnrollStore.Create(Dir + 'enroll');
  try
    try
      C := S.Approve(Rid, FAuthority, Id, Nm, Role, Days);
      MessageDlg(Format(_('Certificato %s rilasciato a "%s" fino al %s. Il computer lo riceverà ' +
        'automaticamente entro pochi secondi.'), [C.SubjectId, C.DisplayName,
        FormatDateTime('dd/mm/yyyy', UnixToDateTime(C.NotAfter))]), mtInformation, [mbOK], 0);
    except
      on E: Exception do MessageDlg(_('Approvazione non riuscita: ') + _(E.Message), mtError, [mbOK], 0);
    end;
  finally
    S.Free;
  end;
  RefreshRequests;
  RefreshCerts;
end;

procedure TFormServerConfig.RejectClick(Sender: TObject);
var
  It: TListItem;
  Why: string;
  S: TKREnrollStore;
begin
  It := LvRequests.Selected;
  if not Assigned(It) then Exit;
  Why := _('richiesta non autorizzata');
  if not InputQuery(_('Rifiuta la richiesta'), _('Motivo (lo vede chi ha fatto la richiesta):'), Why) then Exit;
  S := TKREnrollStore.Create(Dir + 'enroll');
  try
    S.Reject(It.SubItems[6], Why);
  finally
    S.Free;
  end;
  RefreshRequests;
end;

procedure TFormServerConfig.RefreshClick(Sender: TObject);
begin
  RefreshRequests;
  RefreshCerts;
end;

{ --- certificates --- }

procedure TFormServerConfig.RefreshCerts;
var
  A: TKRAuthority;
  E: TKRIssuedEntries;
  I: Integer;
  It: TListItem;
begin
  LvCerts.Items.BeginUpdate;
  try
    LvCerts.Items.Clear;
    if not TKRAuthority.ExistsIn(CaDir) then Exit;
    A := TKRAuthority.Create(CaDir);
    try
      E := A.Issued;
    finally
      A.Free;
    end;
    for I := High(E) downto 0 do
    begin
      It := LvCerts.Items.Add;
      It.Caption := IntToStr(E[I].Serial);
      It.SubItems.Add(KindText(E[I].Kind));
      It.SubItems.Add(E[I].SubjectId);
      It.SubItems.Add(E[I].DisplayName);
      if E[I].Kind = kckOperator then It.SubItems.Add(_(ROLE_NAMES[E[I].Role])) else It.SubItems.Add('-');
      It.SubItems.Add(E[I].NotAfter);
      if E[I].Revoked then It.SubItems.Add('REVOCATO') else It.SubItems.Add(_('valido'));
    end;
  finally
    LvCerts.Items.EndUpdate;
  end;
end;

procedure TFormServerConfig.PublishRevocation;
var
  Raw: TBytes;
begin
  if not KRCaLock(CaDir) then raise Exception.Create(_('CA occupata, riprovare'));
  try
    Raw := FAuthority.MakeRevocationList(30);
  finally
    KRCaUnlock(CaDir);
  end;
  ForceDirectories(Dir + 'publish');
  KRSaveBytes(Dir + 'publish' + PathDelim + 'revocation.krl', Raw);
end;

procedure TFormServerConfig.RevokeClick(Sender: TObject);
var
  It: TListItem;
begin
  It := LvCerts.Selected;
  if not Assigned(It) then Exit;
  if MessageDlg(Format(_('Revocare il certificato %s di "%s"? Le sue sessioni vengono chiuse e il ' +
     'computer non potrà più usarlo.'), [It.SubItems[1], It.SubItems[2]]), mtConfirmation,
     [mbYes, mbNo], 0) <> mrYes then Exit;
  if not Unlock then Exit;
  try
    if not KRCaLock(CaDir) then raise Exception.Create(_('CA occupata, riprovare'));
    try
      FAuthority.Revoke(StrToQWord(It.Caption));
    finally
      KRCaUnlock(CaDir);
    end;
    PublishRevocation;
    MessageDlg(_('Certificato revocato e lista di revoca pubblicata.'), mtInformation, [mbOK], 0);
  except
    on E: Exception do MessageDlg(_('Revoca non riuscita: ') + _(E.Message), mtError, [mbOK], 0);
  end;
  RefreshCerts;
end;

{ --- services --- }

function TFormServerConfig.FindServerExe(const AName: string): string;
var
  Base, N: string;
begin
  N := AName{$IFDEF WINDOWS} + '.exe'{$ENDIF};
  Base := ExtractFilePath(ExpandFileName(ParamStr(0)));
  Result := Base + N;
  if FileExists(Result) then Exit;
  Result := ExpandFileName(Base + '..' + PathDelim + '..' + PathDelim + 'server' + PathDelim + 'build' +
    PathDelim + N);
  if not FileExists(Result) then Result := '';
end;

procedure TFormServerConfig.StartService(I: Integer);
var
  Ini: string;
begin
  if Assigned(FSvc[I].Proc) and FSvc[I].Proc.Running then Exit;
  FreeAndNil(FSvc[I].Proc);
  FSvc[I].Exe := FindServerExe(FSvc[I].Name);
  if FSvc[I].Exe = '' then
  begin
    FSvc[I].Memo.Lines.Add(FSvc[I].Name + _(' non trovato accanto al configuratore.'));
    Exit;
  end;
  if I = 0 then Ini := Dir + 'rendezvous.ini' else Ini := Dir + 'relay.ini';
  FSvc[I].LogFile := Dir + 'status' + PathDelim + LowerCase(Copy(FSvc[I].Name, 10, MaxInt)) + '.log';
  FSvc[I].Proc := TProcess.Create(nil);
  FSvc[I].Proc.Executable := FSvc[I].Exe;
  FSvc[I].Proc.Parameters.Add('--config=' + Ini);
  FSvc[I].Proc.CurrentDirectory := Dir;
  FSvc[I].Proc.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
  try
    FSvc[I].Proc.Execute;
    FSvc[I].Memo.Lines.Add('--- avviato ' + FSvc[I].Exe);
  except
    on E: Exception do
    begin
      FSvc[I].Memo.Lines.Add(_('avvio non riuscito: ') + _(E.Message));
      FreeAndNil(FSvc[I].Proc);
    end;
  end;
end;

procedure TFormServerConfig.StopService(I: Integer);
var
  T0: QWord;
begin
  if not Assigned(FSvc[I].Proc) then Exit;
  if FSvc[I].Proc.Running then
  begin
    FSvc[I].Proc.Terminate(0);   // SIGTERM on Unix: orderly stop
    T0 := GetTickCount64;
    while FSvc[I].Proc.Running and (GetTickCount64 - T0 < 5000) do Sleep(50);
  end;
  PumpService(I);
  FSvc[I].Memo.Lines.Add('--- fermato');
  FreeAndNil(FSvc[I].Proc);
end;

procedure TFormServerConfig.PumpService(I: Integer);
var
  Buf: string;
  N: Integer;
  F: TFileStream;
  SL: TStringList;
begin
  if not Assigned(FSvc[I].Proc) or not Assigned(FSvc[I].Proc.Output) then Exit;
  while FSvc[I].Proc.Output.NumBytesAvailable > 0 do
  begin
    SetLength(Buf, FSvc[I].Proc.Output.NumBytesAvailable);
    N := FSvc[I].Proc.Output.Read(Buf[1], Length(Buf));
    SetLength(Buf, N);
    if N <= 0 then Break;
    try
      if FileExists(FSvc[I].LogFile) then
        F := TFileStream.Create(FSvc[I].LogFile, fmOpenWrite or fmShareDenyNone)
      else
        F := TFileStream.Create(FSvc[I].LogFile, fmCreate);
      try
        F.Seek(0, soEnd);
        F.WriteBuffer(Buf[1], N);
      finally
        F.Free;
      end;
    except
      // log file not writable: the window still shows the output
    end;
    SL := TStringList.Create;
    try
      SL.Text := Buf;
      FSvc[I].Memo.Lines.AddStrings(SL);
    finally
      SL.Free;
    end;
    while FSvc[I].Memo.Lines.Count > 3000 do FSvc[I].Memo.Lines.Delete(0);
  end;
end;

procedure TFormServerConfig.StartAllClick(Sender: TObject);
begin
  if not FileExists(Dir + 'rendezvous.ini') or not FileExists(Dir + 'relay.ini') then
  begin
    MessageDlg(_('Salvare prima la configurazione.'), mtInformation, [mbOK], 0);
    Exit;
  end;
  StartService(1);
  StartService(0);
end;

procedure TFormServerConfig.StopAllClick(Sender: TObject);
begin
  StopService(0);
  StopService(1);
end;

procedure TFormServerConfig.CheckClick(Sender: TObject);
var
  L: TKRServerInfos;
  Txt, Err: string;
  Ok: Boolean;
  I: Integer;
  Found: string;
begin
  Screen.Cursor := crHourGlass;
  try
    Ok := KRFetchServerConfig('127.0.0.1', SpProv.Value, Txt, Err);
    if ChkDiscovery.Checked then
      L := KRDiscoverServers(SpDisc.Value, 1500, ['127.0.0.1'])
    else
      L := nil;
  finally
    Screen.Cursor := crDefault;
  end;
  Found := '';
  for I := 0 to High(L) do
    Found := Found + Format('%s (%s:%d)  ', [L[I].Name, L[I].Host, L[I].Port]);
  if Ok then
    LblCheck.Caption := _('Configurazione automatica attiva sulla porta ') + IntToStr(SpProv.Value) +
      _('. Ricerca in rete: ') + IfThen(Found <> '', Found, _('nessuna risposta'))
  else
    LblCheck.Caption := _('Configurazione automatica NON raggiungibile: ') + Err;
end;

procedure TFormServerConfig.ExportClientIniClick(Sender: TObject);
var
  D: TSaveDialog;
  SL: TStringList;
  Host: string;
begin
  if not TKRAuthority.ExistsIn(CaDir) then Exit;
  D := TSaveDialog.Create(Self);
  try
    D.FileName := 'config.ini';
    D.Filter := 'config.ini|config.ini|INI|*.ini';
    if not D.Execute then Exit;
    if CbPublic.ItemIndex = 0 then Host := '' else Host := Trim(CbPublic.Text);
    SL := TStringList.Create;
    try
      SL.Add('; Korg Remote - impostazioni da mettere accanto a KorgRemote.exe');
      SL.Add('[KorgRemote]');
      SL.Add('; cartella dei dati (predefinita C:\korgremote)');
      SL.Add(';DataDir=C:\korgremote');
      SL.Add('; server proposti al primo avvio, oltre a quelli trovati in rete');
      if Host <> '' then SL.Add('Servers=' + Host + ':' + IntToStr(SpProv.Value))
      else SL.Add(';Servers=server.azienda.local:' + IntToStr(SpProv.Value));
      SL.Add('; la configurazione viene accettata solo da un server con questa CA');
      SL.Add('CaFingerprint=' + LblFingerprint.Caption);
      SL.SaveToFile(D.FileName);
    finally
      SL.Free;
    end;
  finally
    D.Free;
  end;
end;

procedure TFormServerConfig.TimerTick(Sender: TObject);
var
  I: Integer;
  Running: Boolean;
  Prev: Integer;
begin
  for I := 0 to 1 do
  begin
    PumpService(I);
    Running := Assigned(FSvc[I].Proc) and FSvc[I].Proc.Running;
    if Running then
    begin
      FSvc[I].Status.Caption := FSvc[I].Name + _(': in esecuzione');
      FSvc[I].Status.Font.Color := clGreen;
    end
    else
    begin
      if Assigned(FSvc[I].Proc) then
      begin
        FSvc[I].Memo.Lines.Add(Format('--- terminato (codice %d)', [FSvc[I].Proc.ExitStatus]));
        FreeAndNil(FSvc[I].Proc);
      end;
      FSvc[I].Status.Caption := FSvc[I].Name + _(': fermo');
      FSvc[I].Status.Font.Color := clMaroon;
    end;
  end;
  // new requests every 5 s
  if (GetTickCount64 div 500) mod 10 = 0 then
  begin
    Prev := FLastPendingCount;
    RefreshRequests;
    if FLastPendingCount > Prev then
      LblRequests.Caption := LblRequests.Caption + _(' - NUOVE RICHIESTE');
  end;
end;

{ --- events --- }

procedure TFormServerConfig.BrowseClick(Sender: TObject);
var
  D: TSelectDirectoryDialog;
begin
  D := TSelectDirectoryDialog.Create(Self);
  try
    D.InitialDir := Trim(EdDir.Text);
    if D.Execute then
    begin
      EdDir.Text := D.FileName;
      LoadFromDir;
    end;
  finally
    D.Free;
  end;
end;

procedure TFormServerConfig.LoadClick(Sender: TObject);
begin
  LoadFromDir;
end;

procedure TFormServerConfig.SaveClick(Sender: TObject);
var
  Restart: Boolean;
begin
  try
    SaveToDir;
  except
    on E: Exception do
    begin
      MessageDlg(_(E.Message), mtError, [mbOK], 0);
      Exit;
    end;
  end;
  RefreshCa;
  Restart := (Assigned(FSvc[0].Proc) and FSvc[0].Proc.Running) or (Assigned(FSvc[1].Proc) and FSvc[1].Proc.Running);
  if Restart and (MessageDlg(_('Configurazione salvata. Riavviare i servizi per applicarla?'), mtConfirmation,
     [mbYes, mbNo], 0) = mrYes) then
  begin
    StopAllClick(nil);
    StartAllClick(nil);
  end
  else if not Restart then
    MessageDlg(_('Configurazione salvata in ') + Dir + '.' + LineEnding +
      _('Avviare i servizi dalla scheda Servizi. Su Windows consentire i programmi nel firewall ' +
      '(TCP ') + IntToStr(SpRdvTcp.Value) + ', ' + IntToStr(SpRelay.Value) + ', ' + IntToStr(SpProv.Value) +
      '; UDP ' + IntToStr(SpRdvUdp.Value) + ', ' + IntToStr(SpDisc.Value) + ').', mtInformation, [mbOK], 0);
end;

procedure TFormServerConfig.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if (Assigned(FSvc[0].Proc) and FSvc[0].Proc.Running) or (Assigned(FSvc[1].Proc) and FSvc[1].Proc.Running) then
    CanClose := MessageDlg(_('Chiudendo il configuratore i servizi avviati da qui vengono fermati. Continuare?'),
      mtConfirmation, [mbYes, mbNo], 0) = mrYes;
end;

procedure TFormServerConfig.FormDestroy(Sender: TObject);
begin
  if Assigned(Timer) then Timer.Enabled := False;
  StopService(0);
  StopService(1);
  if Assigned(FAuthority) then FAuthority.Lock;
  FreeAndNil(FAuthority);
end;

end.
