{ KorgRemote - "Ricevi assistenza": the computer being assisted.

  Shows the id of this computer, the connection state, the open sessions
  (who, how, with which permissions) with Pause / view-only / Interrupt,
  the configuration and the log; 0.12.0: the chat with the operators
  connected (every operator sees what the others write). With a company server configured by the
  automatic configuration ([Provisioning] in host.ini) the device key asks
  for its certificate by itself, waits for the approval if needed, and
  restarts the service when the certificate arrives (also renewals). }
unit uHostPanel;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Graphics, Dialogs,
  Clipbrd, IniFiles, Spin, LCLType,
  KRTypes, KRConfig, KRHandshake, KRSession, KRManager, KRAudit, KRUIShared, uHostApproval,
  KRLang, KRKeyStore, KRCertificates, KRProvisioning, KRProvisionClient, uJobs;

type
  THostPanel = class(TPanel)
  private
    FConfigFile: string;
    FConfig: TKRConfig;
    FDeviceName: string;
    FManager: TKRManager;
    FBridge: TKRUIBridge;
    FSessions: TList;            // TKRSession alive for the UI (until ReleaseSession)
    FApprovals: TList;           // open TFormApproval
    FWarnings: string;
    FSecurityStatus, FDeviceId: string;
    FHasCredentials: Boolean;
    FEnabled: Boolean;           // False: this process does not receive assistance
    { automatic certificate }
    FProvHost: string;
    FProvPort: Word;
    FProvName: string;
    FEnrollJob: TKRJob;
    FNextEnroll: QWord;          // GetTickCount64 of the next attempt (0 = none)
    FEnrollText: string;
    FRestartPending: Boolean;    // certificate received while sessions were open
    { access password of the attended sessions }
    FRandomPassword: string;     // shown on the screen (new at every start)
    FRandomVerifier: TKRPasswordVerifier;
    FPersonalVerifier: TKRPasswordVerifier; // set by the user (host.ini [Access])
    FOnStatus: TNotifyEvent;
    FOnBalloon: TKRUITextEvent;
    FOnChangeServer: TNotifyEvent;
    { widgets }
    PnlTop: TPanel;
    LblIdCaption, LblId, LblServer, LblInsecure, LblSecurity, LblEnroll: TLabel;
    LblPwdCaption, LblPwd: TLabel;
    BtnNewPwd: TButton;
    LblPersonal: TLabel;
    EdPersonal1, EdPersonal2: TEdit;
    BtnSetPersonal, BtnClearPersonal: TButton;
    EdCaPub, EdCert, EdCrl: TEdit;
    LblDeviceKey, LblProv: TLabel;
    BtnCopy, BtnChangeServer: TButton;
    Pages: TPageControl;
    TabSessions, TabChat, TabConfig, TabLog: TTabSheet;
    MemoChat: TMemo;
    EdChat: TEdit;
    BtnSendChat: TButton;
    FChatSerial: QWord;
    SbConfig: TScrollBox;
    LvSessions: TListView;
    BtnPause, BtnViewOnly, BtnInterrupt, BtnInterruptAll: TButton;
    EdServer: TEdit;
    SpTcp, SpUdp, SpFps, SpApproval, SpReconnect: TSpinEdit;
    EdName, EdLogDir: TEdit;
    ChkAttended, ChkUnattended, ChkInsecure, ChkAutostart, ChkDiag, ChkFiles: TCheckBox;
    BtnSas: TButton;               // only Windows: service for Ctrl+Alt+Del
    LblSas: TLabel;
    FAutostartServer: Boolean;     // 0.13.1: the server decides the start at logon
    LblFiles: TLabel;              // copies of files in progress
    BtnSave: TButton;
    MemoLog: TMemo;
    BtnAudit, BtnExport: TButton;
    RefreshTimer: TTimer;
    procedure BuildUi;
    procedure LoadSettings;
    procedure FillConfigTab;
    procedure SaveSettings;
    procedure StartManager;
    procedure StopManager;
    procedure RefreshSessions;
    procedure RefreshHeader;
    procedure CheckEnrollment;
    procedure EnrollStep;
    function SelectedSession: TKRHostSession;
    function ApprovalFor(S: TKRSession): TFormApproval;
    procedure AddLog(const S: string);
    procedure NewRandomPassword;
    procedure ApplyAccessPassword;
    procedure RefreshPassword;
    { bridge }
    procedure UiAdded(S: TKRSession);
    procedure UiState(S: TKRSession; AOld, ANew: TKRSessionState);
    procedure UiFinished(S: TKRSession);
    procedure UiApproval(S: TKRHostSession);
    procedure UiLog(const T: string);
    procedure UiRegistration;
    procedure ApprovalDone(Sender: TObject);
    { actions }
    procedure CopyClick(Sender: TObject);
    procedure NewPwdClick(Sender: TObject);
    procedure SetPersonalClick(Sender: TObject);
    procedure ClearPersonalClick(Sender: TObject);
    procedure ChangeServerClick(Sender: TObject);
    procedure PauseClick(Sender: TObject);
    procedure ViewOnlyClick(Sender: TObject);
    procedure InterruptClick(Sender: TObject);
    procedure InterruptAllClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure AuditClick(Sender: TObject);
    procedure ExportClick(Sender: TObject);
    procedure UpdateAutostart;
    procedure TimerTick(Sender: TObject);
    procedure UpdateFiles;
    {$IFDEF WINDOWS}
    procedure UpdateSas;
    procedure SasClick(Sender: TObject);
    {$ENDIF}
    procedure SendChatClick(Sender: TObject);
    procedure ChatKeyPress(Sender: TObject; var Key: Char);
    procedure UpdateChat;
    function ChatName: string;
    procedure SessionsSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
  public
    constructor CreatePanel(AOwner: TComponent; AParent: TWinControl; AEnabled: Boolean);
    destructor Destroy; override;
    { Reloads the configuration (after the automatic configuration) and
      restarts the service. }
    procedure Reload;
    procedure InterruptAll;
    { Before the application ends: sessions closed, inputs released, audit. }
    procedure Shutdown;
    function IdText: string;
    function SessionCount: Integer;
    property Enabled: Boolean read FEnabled;
    property ConfigFile: string read FConfigFile;
    property OnStatus: TNotifyEvent read FOnStatus write FOnStatus;
    property OnBalloon: TKRUITextEvent read FOnBalloon write FOnBalloon;
    property OnChangeServer: TNotifyEvent read FOnChangeServer write FOnChangeServer;
  end;

const
  KR_AUTOSTART_ID = 'korgremote';
  KR_PERSONAL_PASSWORD_MIN = 6;

{ Personal access password of this computer in AConfigFile ([Access]
  PersonalPassword, Argon2id verifier); APassword = '' removes it. }
procedure KRHostSetPersonalPassword(const AConfigFile, APassword: string);
function KRHostReadPersonalPassword(const AConfigFile: string): TKRPasswordVerifier;

implementation

uses
  {$IFDEF WINDOWS}Windows, ShellApi, KRSecureAttention,{$ENDIF}
  KRFileTransfer;

procedure KRHostSetPersonalPassword(const AConfigFile, APassword: string);
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(AConfigFile);
  try
    if APassword = '' then
      Ini.DeleteKey('Access', 'PersonalPassword')
    else
      Ini.WriteString('Access', 'PersonalPassword',
        KRPasswordVerifierToText(KRMakePasswordVerifier(APassword)));
  finally
    Ini.Free;
  end;
end;

function KRHostReadPersonalPassword(const AConfigFile: string): TKRPasswordVerifier;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(AConfigFile);
  try
    if not KRPasswordVerifierFromText(Ini.ReadString('Access', 'PersonalPassword', ''), Result) then
      Result := KRNoPassword;
  finally
    Ini.Free;
  end;
end;

const
  ENROLL_RETRY_PENDING_MS = 30000;
  ENROLL_RETRY_ERROR_MS = 60000;
  ENROLL_RETRY_REFUSED_MS = 3600000;
  ENROLL_RECHECK_MS = 6 * 3600000;

constructor THostPanel.CreatePanel(AOwner: TComponent; AParent: TWinControl; AEnabled: Boolean);
begin
  inherited Create(AOwner);
  Parent := AParent;
  Align := alClient;
  BevelOuter := bvNone;
  FEnabled := AEnabled;
  FSessions := TList.Create;
  FApprovals := TList.Create;
  FBridge := TKRUIBridge.Create;
  FBridge.OnAdded := @UiAdded;
  FBridge.OnState := @UiState;
  FBridge.OnFinished := @UiFinished;
  FBridge.OnApproval := @UiApproval;
  FBridge.OnLog := @UiLog;
  FBridge.OnRegistration := @UiRegistration;
  FConfigFile := KRUIConfigFile('host');
  NewRandomPassword;
  LoadSettings;
  BuildUi;
  FillConfigTab;
  if FEnabled then
  begin
    StartManager;
    RefreshTimer.Enabled := True;
  end
  else
  begin
    LblId.Caption := '-';
    LblServer.Caption := _('Ricezione dell''assistenza non attiva in questo processo ' +
      '(Korg Remote è già in esecuzione su questo computer)');
    LblSecurity.Caption := '';
    Pages.Enabled := False;
    RefreshPassword;
  end;
end;

destructor THostPanel.Destroy;
begin
  Shutdown;
  FBridge.Free;
  FApprovals.Free;
  FSessions.Free;
  inherited Destroy;
end;

procedure THostPanel.Shutdown;
begin
  if Assigned(RefreshTimer) then RefreshTimer.Enabled := False;
  KRFreeJob(FEnrollJob);
  StopManager;
  if Assigned(FBridge) then FBridge.Shutdown;
end;

function THostPanel.IdText: string;
begin
  if Assigned(LblId) then Result := LblId.Caption else Result := '';
end;

function THostPanel.SessionCount: Integer;
begin
  Result := FSessions.Count;
end;

procedure THostPanel.BuildUi;
var
  P: TPanel;
  Y: Integer;

  function Lbl(AParent: TWinControl; const S: string; X, AY: Integer): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Parent := AParent;
    Result.Caption := S;
    Result.Left := X;
    Result.Top := AY + 4;
  end;

  function Spin(AParent: TWinControl; X, AY, AMin, AMax: Integer): TSpinEdit;
  begin
    Result := TSpinEdit.Create(Self);
    Result.Parent := AParent;
    Result.SetBounds(X, AY, 100, 26);
    Result.MinValue := AMin;
    Result.MaxValue := AMax;
  end;

  function Chk(AParent: TWinControl; const S: string; X, AY: Integer): TCheckBox;
  begin
    Result := TCheckBox.Create(Self);
    Result.Parent := AParent;
    Result.Caption := S;
    Result.Left := X;
    Result.Top := AY;
  end;

  function Btn(AParent: TWinControl; const S: string; X, AY, W: Integer; H: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := AParent;
    Result.Caption := S;
    Result.SetBounds(X, AY, W, 30);
    Result.OnClick := H;
  end;

  function Edit(AParent: TWinControl; X, AY, W: Integer): TEdit;
  begin
    Result := TEdit.Create(Self);
    Result.Parent := AParent;
    Result.SetBounds(X, AY, W, 26);
  end;

begin
  PnlTop := TPanel.Create(Self);
  PnlTop.Parent := Self;
  PnlTop.Align := alTop;
  PnlTop.Height := 142;
  PnlTop.BevelOuter := bvNone;
  LblIdCaption := Lbl(PnlTop, _('ID di questo computer (comunicalo a chi ti assiste):'), 16, 6);
  LblId := Lbl(PnlTop, '...', 16, 26);
  LblId.Font.Size := 20;
  LblId.Font.Style := [fsBold];
  BtnCopy := Btn(PnlTop, _('Copia ID'), 340, 30, 100, @CopyClick);
  LblPwdCaption := Lbl(PnlTop, _('Password:'), 470, 6);
  LblPwd := Lbl(PnlTop, '', 470, 26);
  LblPwd.Font.Size := 20;
  LblPwd.Font.Style := [fsBold];
  LblPwd.Font.Name := 'Monospace';
  BtnNewPwd := Btn(PnlTop, _('Nuova password'), 700, 30, 140, @NewPwdClick);
  LblServer := Lbl(PnlTop, '', 16, 62);
  LblSecurity := Lbl(PnlTop, '', 16, 80);
  LblEnroll := Lbl(PnlTop, '', 16, 98);
  LblEnroll.Font.Color := clNavy;
  LblInsecure := Lbl(PnlTop, _(KRUI_INSECURE_BANNER), 16, 116);
  LblInsecure.Font.Color := clRed;
  LblInsecure.Font.Style := [fsBold];
  LblInsecure.Visible := FConfig.AllowInsecureDevelopment;

  Pages := TPageControl.Create(Self);
  Pages.Parent := Self;
  Pages.Align := alClient;
  TabSessions := Pages.AddTabSheet;
  TabSessions.Caption := _('Sessioni');
  TabChat := Pages.AddTabSheet;
  TabChat.Caption := _('Chat');
  TabConfig := Pages.AddTabSheet;
  TabConfig.Caption := _('Configurazione');
  TabLog := Pages.AddTabSheet;
  TabLog.Caption := _('Registro');

  { sessions }
  P := TPanel.Create(Self);
  P.Parent := TabSessions;
  P.Align := alBottom;
  P.Height := 48;
  P.BevelOuter := bvNone;
  BtnPause := Btn(P, _('Sospendi controllo'), 8, 8, 160, @PauseClick);
  BtnViewOnly := Btn(P, _('Solo visualizzazione'), 176, 8, 170, @ViewOnlyClick);
  BtnInterrupt := Btn(P, _('Interrompi sessione'), 354, 8, 160, @InterruptClick);
  BtnInterruptAll := Btn(P, _('Interrompi tutte'), 522, 8, 140, @InterruptAllClick);
  LblFiles := TLabel.Create(Self);
  LblFiles.Parent := TabSessions;
  LblFiles.Align := alBottom;
  LblFiles.Top := 0;
  LblFiles.BorderSpacing.Around := 6;
  LblFiles.Font.Style := [fsBold];
  LblFiles.Visible := False;
  LvSessions := TListView.Create(Self);
  LvSessions.Parent := TabSessions;
  LvSessions.Align := alClient;
  LvSessions.ViewStyle := vsReport;
  LvSessions.ReadOnly := True;
  LvSessions.RowSelect := True;
  LvSessions.OnSelectItem := @SessionsSelect;
  with LvSessions.Columns.Add do begin Caption := _('Operatore'); Width := 190; end;
  with LvSessions.Columns.Add do begin Caption := _('Identità'); Width := 100; end;
  with LvSessions.Columns.Add do begin Caption := _('Modalità'); Width := 100; end;
  with LvSessions.Columns.Add do begin Caption := _('Stato'); Width := 150; end;
  with LvSessions.Columns.Add do begin Caption := _('Permessi'); Width := 240; end;
  with LvSessions.Columns.Add do begin Caption := _('Rete'); Width := 90; end;
  with LvSessions.Columns.Add do begin Caption := 'RTT'; Width := 60; end;

  { chat with the operators }
  P := TPanel.Create(Self);
  P.Parent := TabChat;
  P.Align := alBottom;
  P.Height := 40;
  P.BevelOuter := bvNone;
  BtnSendChat := TButton.Create(Self);
  BtnSendChat.Parent := P;
  BtnSendChat.Align := alRight;
  BtnSendChat.Width := 90;
  BtnSendChat.Caption := _('Invia');
  BtnSendChat.BorderSpacing.Around := 6;
  BtnSendChat.OnClick := @SendChatClick;
  EdChat := TEdit.Create(Self);
  EdChat.Parent := P;
  EdChat.Align := alClient;
  EdChat.BorderSpacing.Around := 6;
  EdChat.MaxLength := 2000;
  EdChat.TextHint := _('Scrivi un messaggio agli operatori collegati e premi Invio');
  EdChat.OnKeyPress := @ChatKeyPress;
  MemoChat := TMemo.Create(Self);
  MemoChat.Parent := TabChat;
  MemoChat.Align := alClient;
  MemoChat.ReadOnly := True;
  MemoChat.ScrollBars := ssAutoVertical;
  MemoChat.WordWrap := True;
  MemoChat.BorderSpacing.Around := 6;
  MemoChat.TabStop := False;

  { configuration (scrolls when the window is small) }
  SbConfig := TScrollBox.Create(Self);
  SbConfig.Parent := TabConfig;
  SbConfig.Align := alClient;
  SbConfig.BorderStyle := bsNone;
  SbConfig.HorzScrollBar.Visible := False;
  SbConfig.VertScrollBar.Tracking := True;
  Y := 8;
  LblProv := Lbl(SbConfig, '', 16, Y);
  LblProv.Font.Style := [fsBold];
  BtnChangeServer := Btn(SbConfig, _('Cambia server aziendale...'), 520, Y, 220, @ChangeServerClick);
  Inc(Y, 38);
  Lbl(SbConfig, _('Server rendezvous:'), 16, Y);
  EdServer := Edit(SbConfig, 220, Y, 220);
  Lbl(SbConfig, 'TCP', 452, Y);
  SpTcp := Spin(SbConfig, 484, Y, 1, 65535);
  Lbl(SbConfig, 'UDP', 596, Y);
  SpUdp := Spin(SbConfig, 628, Y, 1, 65535);
  Inc(Y, 34);
  Lbl(SbConfig, _('Nome di questo computer:'), 16, Y);
  EdName := Edit(SbConfig, 220, Y, 220);
  Inc(Y, 36);
  ChkAttended := Chk(SbConfig, _('Accetta richieste di assistenza (con approvazione dell''utente)'), 16, Y);
  Inc(Y, 24);
  ChkUnattended := Chk(SbConfig, _('Accesso non presidiato (senza approvazione, solo operatori autorizzati)'), 16, Y);
  Inc(Y, 24);
  ChkFiles := Chk(SbConfig, _('Permetti agli operatori di inviare e ricevere file'), 16, Y);
  Inc(Y, 24);
  ChkInsecure := Chk(SbConfig, _('Modalità di sviluppo NON sicura (solo laboratorio)'), 16, Y);
  ChkInsecure.Font.Color := clRed;
  Inc(Y, 24);
  ChkAutostart := Chk(SbConfig, _('Avvia Korg Remote all''accesso dell''utente'), 16, Y);
  Inc(Y, 24);
  ChkDiag := Chk(SbConfig, _('Registro diagnostico dettagliato'), 16, Y);
  Inc(Y, 32);
  {$IFDEF WINDOWS}
  BtnSas := Btn(SbConfig, _('Attiva Ctrl+Alt+Canc...'), 16, Y - 4, 220, @SasClick);
  LblSas := Lbl(SbConfig, '', 250, Y);
  UpdateSas;
  Inc(Y, 34);
  {$ENDIF}
  LblPersonal := Lbl(SbConfig, '', 16, Y);
  Inc(Y, 26);
  Lbl(SbConfig, _('Password personale:'), 16, Y);
  EdPersonal1 := Edit(SbConfig, 220, Y, 150);
  EdPersonal1.PasswordChar := '*';
  EdPersonal1.MaxLength := KR_MAX_PASSWORD_LENGTH;
  Lbl(SbConfig, _('ripeti:'), 380, Y);
  EdPersonal2 := Edit(SbConfig, 430, Y, 150);
  EdPersonal2.PasswordChar := '*';
  EdPersonal2.MaxLength := KR_MAX_PASSWORD_LENGTH;
  BtnSetPersonal := Btn(SbConfig, _('Imposta'), 590, Y - 2, 90, @SetPersonalClick);
  BtnClearPersonal := Btn(SbConfig, _('Usa password casuale'), 688, Y - 2, 180, @ClearPersonalClick);
  Inc(Y, 36);
  Lbl(SbConfig, _('FPS massimi:'), 16, Y);
  SpFps := Spin(SbConfig, 220, Y, 1, 60);
  Lbl(SbConfig, _('Timeout approvazione (s):'), 340, Y);
  SpApproval := Spin(SbConfig, 530, Y, 5, 600);
  Inc(Y, 32);
  Lbl(SbConfig, _('Finestra di riconnessione (s):'), 16, Y);
  SpReconnect := Spin(SbConfig, 220, Y, 0, 3600);
  Inc(Y, 32);
  Lbl(SbConfig, _('Cartella registro di audit:'), 16, Y);
  EdLogDir := Edit(SbConfig, 220, Y, 420);
  Inc(Y, 36);
  Lbl(SbConfig, _('Chiave pubblica della CA:'), 16, Y);
  EdCaPub := Edit(SbConfig, 220, Y, 420);
  Inc(Y, 30);
  Lbl(SbConfig, _('Certificato del computer:'), 16, Y);
  EdCert := Edit(SbConfig, 220, Y, 420);
  Inc(Y, 30);
  Lbl(SbConfig, _('Lista di revoca:'), 16, Y);
  EdCrl := Edit(SbConfig, 220, Y, 420);
  Inc(Y, 30);
  LblDeviceKey := Lbl(SbConfig, '', 16, Y);
  Inc(Y, 32);
  BtnSave := Btn(SbConfig, _('Salva e riavvia il servizio'), 16, Y, 230, @SaveClick);
  Lbl(SbConfig, _('File: ') + FConfigFile, 260, Y + 2);

  { log }
  P := TPanel.Create(Self);
  P.Parent := TabLog;
  P.Align := alBottom;
  P.Height := 44;
  P.BevelOuter := bvNone;
  BtnAudit := Btn(P, _('Mostra registro di audit'), 8, 6, 200, @AuditClick);
  BtnExport := Btn(P, _('Esporta audit (CSV)...'), 216, 6, 190, @ExportClick);
  MemoLog := TMemo.Create(Self);
  MemoLog.Parent := TabLog;
  MemoLog.Align := alClient;
  MemoLog.ReadOnly := True;
  MemoLog.ScrollBars := ssAutoBoth;
  MemoLog.Font.Name := 'Monospace';

  RefreshTimer := TTimer.Create(Self);
  RefreshTimer.Enabled := False;
  RefreshTimer.Interval := 1000;
  RefreshTimer.OnTimer := @TimerTick;
  SessionsSelect(nil, nil, False);
end;

procedure THostPanel.FillConfigTab;
begin
  EdServer.Text := FConfig.RendezvousHost;
  SpTcp.Value := FConfig.RendezvousTcpPort;
  SpUdp.Value := FConfig.RendezvousUdpPort;
  EdName.Text := FDeviceName;
  ChkAttended.Checked := FConfig.AllowAttended;
  ChkUnattended.Checked := FConfig.AllowUnattended;
  ChkInsecure.Checked := FConfig.AllowInsecureDevelopment;
  ChkAutostart.Checked := KRUIAutostartEnabled(KR_AUTOSTART_ID);
  FAutostartServer := False;
  UpdateAutostart;
  ChkDiag.Checked := FConfig.DiagnosticLog;
  ChkFiles.Checked := FConfig.AllowFileTransfer;
  SpFps.Value := FConfig.MaxFps;
  SpApproval.Value := FConfig.ApprovalTimeoutSec;
  SpReconnect.Value := FConfig.ReconnectWindowSec;
  EdLogDir.Text := FConfig.LogDirectory;
  with KRUIReadSecurityFiles(FConfigFile) do
  begin
    EdCaPub.Text := CaPublicKey;
    EdCert.Text := Certificate;
    EdCrl.Text := RevocationList;
  end;
  if FProvHost <> '' then
    LblProv.Caption := Format(_('Server aziendale: %s (%s:%d)'), [FProvName, FProvHost, FProvPort])
  else
    LblProv.Caption := _('Server aziendale: non configurato automaticamente');
end;

procedure THostPanel.LoadSettings;
var
  W: TStringList;
  Ini: TIniFile;
begin
  W := TStringList.Create;
  try
    FConfig := KRLoadConfig(FConfigFile, W);
    if FConfig.LogDirectory = '' then FConfig.LogDirectory := KRUIConfigDir + 'audit-host';
    Ini := TIniFile.Create(FConfigFile);
    try
      FDeviceName := Ini.ReadString('Identity', 'Name', KRLocalComputerName);
      FProvHost := Trim(Ini.ReadString('Provisioning', 'Server', ''));
      FProvPort := Ini.ReadInteger('Provisioning', 'Port', KR_PROVISION_DEFAULT_PORT);
      FProvName := Ini.ReadString('Provisioning', 'ServerName', FProvHost);
    finally
      Ini.Free;
    end;
    FPersonalVerifier := KRHostReadPersonalPassword(FConfigFile);
    FWarnings := W.Text;
  finally
    W.Free;
  end;
end;

procedure THostPanel.SaveSettings;
var
  Ini: TIniFile;
  C: TKRConfig;
  Err: string;
  SecFiles: TKRUISecurityFiles;
begin
  C := FConfig;
  C.RendezvousHost := Trim(EdServer.Text);
  C.RendezvousTcpPort := SpTcp.Value;
  C.RendezvousUdpPort := SpUdp.Value;
  C.AllowAttended := ChkAttended.Checked;
  C.AllowUnattended := ChkUnattended.Checked;
  C.AllowInsecureDevelopment := ChkInsecure.Checked;
  C.DiagnosticLog := ChkDiag.Checked;
  C.AllowFileTransfer := ChkFiles.Checked;
  C.MaxFps := SpFps.Value;
  C.ApprovalTimeoutSec := SpApproval.Value;
  C.ReconnectWindowSec := SpReconnect.Value;
  C.LogDirectory := Trim(EdLogDir.Text);
  if not KRValidateConfig(C, Err) then
    raise Exception.Create(_('Configurazione non valida: ') + Err);
  KRSaveConfig(FConfigFile, C);
  Ini := TIniFile.Create(FConfigFile);
  try
    Ini.WriteString('Identity', 'Name', Trim(EdName.Text));
  finally
    Ini.Free;
  end;
  FConfig := C;
  FDeviceName := Trim(EdName.Text);
  SecFiles := KRUIReadSecurityFiles(FConfigFile);
  SecFiles.CaPublicKey := Trim(EdCaPub.Text);
  SecFiles.Certificate := Trim(EdCert.Text);
  SecFiles.RevocationList := Trim(EdCrl.Text);
  KRUIWriteSecurityFiles(FConfigFile, SecFiles);
  if ChkAutostart.Checked <> KRUIAutostartEnabled(KR_AUTOSTART_ID) then
    if not KRUISetAutostart(KR_AUTOSTART_ID, 'Korg Remote', Application.ExeName, '--minimized',
       ChkAutostart.Checked) then
      AddLog(_('impossibile modificare l''avvio automatico'));
end;

procedure THostPanel.Reload;
begin
  if not FEnabled then Exit;
  StopManager;
  LoadSettings;
  FillConfigTab;
  StartManager;
end;

procedure THostPanel.StartManager;
var
  O: TKRManagerOptions;
begin
  if FConfig.RendezvousHost = '' then
  begin
    AddLog(_('nessun server configurato'));
    LblSecurity.Caption := _('Nessun server configurato: usa "Cambia server aziendale" nella scheda Configurazione');
    LblSecurity.Font.Color := clMaroon;
    RefreshHeader;
    Exit;
  end;
  O := KRDefaultManagerOptions;
  O.Config := FConfig;
  O.Identity := Default(TKRIdentity);
  O.Identity.Id := 'this-device';      // replaced by the network id (OwnerIdentity)
  O.Identity.DisplayName := FDeviceName;
  O.Identity.IsDevice := True;
  O.EnableHost := True;
  O.EnableClient := False;
  O.ManualRelease := True;
  O.NativeCursor := True;
  // last revocation list / policy received from the server survive restarts
  O.SecurityCacheDir := KRUIConfigDir + 'security';
  FHasCredentials := KRUILoadDeviceCredentials(FConfigFile, O.Credentials, O.RevocationList,
    FDeviceId, FSecurityStatus);
  AddLog(_('sicurezza: ') + FSecurityStatus);
  try
    FManager := TKRManager.Create(O);
  except
    on E: Exception do
    begin
      AddLog(_('avvio non riuscito: ') + _(E.Message));
      FManager := nil;
      Exit;
    end;
  end;
  FBridge.Attach(FManager);
  ApplyAccessPassword;
  FManager.Start;
  LblInsecure.Visible := FConfig.AllowInsecureDevelopment;
  if FHasCredentials then
  begin
    LblSecurity.Caption := _('Sessioni cifrate - ') + FSecurityStatus;
    LblSecurity.Font.Color := clGreen;
  end
  else
  begin
    LblSecurity.Caption := _('Sessioni sicure NON disponibili: ') + FSecurityStatus;
    LblSecurity.Font.Color := clMaroon;
  end;
  LblDeviceKey.Caption := _('ID del dispositivo: ') + FDeviceId + _('   chiave pubblica: ') + KRUIDevicePublicKeyFile;
  RefreshHeader;
  CheckEnrollment;
end;

procedure THostPanel.StopManager;
var
  I: Integer;
begin
  for I := FApprovals.Count - 1 downto 0 do
    TFormApproval(FApprovals[I]).SessionGone;
  FApprovals.Clear;
  FSessions.Clear; // Stop frees every session, released or not
  if Assigned(FManager) then
  begin
    FManager.Stop;
    FreeAndNil(FManager);
  end;
  FChatSerial := 0; // the next manager numbers its chat lines from 1
  FBridge.DropSessionEvents; // events of the stopped manager: its sessions are gone
  if Assigned(LvSessions) then LvSessions.Items.Clear;
end;

{ --- automatic certificate --- }

procedure THostPanel.CheckEnrollment;
begin
  FNextEnroll := 0;
  if FProvHost = '' then
  begin
    FEnrollText := '';
    Exit;
  end;
  if KRCertificateUsable(KRUIConfigDir, KR_DEVICE_CERT_FILE, kckDevice) and FHasCredentials then
  begin
    FEnrollText := '';
    FNextEnroll := GetTickCount64 + ENROLL_RECHECK_MS;  // renewal check
  end
  else
    FNextEnroll := GetTickCount64;  // now
end;

procedure THostPanel.EnrollStep;
var
  A: TKREnrollAnswer;
begin
  if Assigned(FEnrollJob) then
  begin
    if not FEnrollJob.Finished then Exit;
    A := FEnrollJob.Answer;
    KRFreeJob(FEnrollJob);
    case A.Status of
      kesIssued:
        begin
          // requested only when the certificate was missing or to renew:
          // restart with it as soon as no session is open
          FEnrollText := '';
          AddLog(_('certificato del computer ricevuto dal server aziendale'));
          if Assigned(FOnBalloon) then FOnBalloon(_('Korg Remote è configurato e pronto'));
          FRestartPending := True;
          FNextEnroll := GetTickCount64 + ENROLL_RECHECK_MS;
        end;
      kesPending:
        begin
          FEnrollText := _('Certificato del computer richiesto: in attesa dell''approvazione dell''amministratore');
          FNextEnroll := GetTickCount64 + ENROLL_RETRY_PENDING_MS;
        end;
      kesRejected, kesDisabled:
        begin
          FEnrollText := _('Certificato del computer non rilasciato dal server: ') + A.Message;
          FNextEnroll := GetTickCount64 + ENROLL_RETRY_REFUSED_MS;
        end;
    else
      FEnrollText := _('Richiesta del certificato non riuscita: ') + A.Message;
      FNextEnroll := GetTickCount64 + ENROLL_RETRY_ERROR_MS;
    end;
    if FEnrollText <> '' then AddLog(FEnrollText);
    Exit;
  end;
  if FRestartPending and (FSessions.Count = 0) then
  begin
    FRestartPending := False;
    Reload;  // the new certificate is used from now on
    Exit;
  end;
  if (FNextEnroll = 0) or (GetTickCount64 < FNextEnroll) or (FProvHost = '') then Exit;
  FNextEnroll := 0;
  if FHasCredentials and KRCertificateUsable(KRUIConfigDir, KR_DEVICE_CERT_FILE, kckDevice) then
  begin
    FNextEnroll := GetTickCount64 + ENROLL_RECHECK_MS;  // still good
    Exit;
  end;
  FEnrollJob := TKRJob.Create(jkEnrollDevice);
  FEnrollJob.DataDir := KRUIConfigDir;
  FEnrollJob.Host := FProvHost;
  FEnrollJob.Port := FProvPort;
  FEnrollJob.ComputerName := FDeviceName;
  FEnrollJob.Run;
end;

procedure THostPanel.AddLog(const S: string);
begin
  if not Assigned(MemoLog) then Exit;
  MemoLog.Lines.Add(FormatDateTime('hh:nn:ss', Now) + '  ' + S);
  while MemoLog.Lines.Count > 2000 do
    MemoLog.Lines.Delete(0);
end;

procedure THostPanel.NewRandomPassword;
begin
  FRandomPassword := KRRandomAccessPassword(8);
  FRandomVerifier := KRMakePasswordVerifier(FRandomPassword);
end;

procedure THostPanel.ApplyAccessPassword;
begin
  if not Assigned(FManager) then Exit;
  if Length(FPersonalVerifier.Hash) > 0 then
    FManager.SetAccessPassword(FPersonalVerifier)
  else
    FManager.SetAccessPassword(FRandomVerifier);
end;

procedure THostPanel.RefreshPassword;
var
  Personal: Boolean;
begin
  if not Assigned(LblPwd) then Exit;
  Personal := Length(FPersonalVerifier.Hash) > 0;
  if not FEnabled or not FConfig.AllowAttended then
  begin
    LblPwdCaption.Caption := 'Password:';
    LblPwd.Caption := '-';
    LblPwd.Hint := _('Le richieste di assistenza sono disattivate su questo computer');
    BtnNewPwd.Visible := False;
  end
  else if Personal then
  begin
    LblPwdCaption.Caption := _('Password personale:');
    LblPwd.Caption := '********';
    LblPwd.Hint := _('Impostata nella scheda Configurazione');
    BtnNewPwd.Visible := False;
  end
  else
  begin
    LblPwdCaption.Caption := _('Password (comunicala insieme all''ID):');
    LblPwd.Caption := FRandomPassword;
    LblPwd.Hint := _('Generata a caso a ogni avvio; "Nuova password" la cambia subito');
    BtnNewPwd.Visible := True;
  end;
  LblPwd.ShowHint := True;
  if Personal then
    LblPersonal.Caption := _('Accesso con approvazione: è impostata una password personale ' +
      '(al posto di quella casuale)')
  else
    LblPersonal.Caption := _('Accesso con approvazione: password casuale mostrata in alto ' +
      '(oppure imposta una password personale)');
end;

procedure THostPanel.NewPwdClick(Sender: TObject);
begin
  NewRandomPassword;
  ApplyAccessPassword;
  RefreshPassword;
  AddLog(_('nuova password casuale generata'));
end;

procedure THostPanel.SetPersonalClick(Sender: TObject);
begin
  if Length(EdPersonal1.Text) < KR_PERSONAL_PASSWORD_MIN then
  begin
    MessageDlg(Format(_('La password personale deve avere almeno %d caratteri.'),
      [KR_PERSONAL_PASSWORD_MIN]), mtWarning, [mbOK], 0);
    Exit;
  end;
  if EdPersonal1.Text <> EdPersonal2.Text then
  begin
    MessageDlg(_('Le due password non coincidono.'), mtWarning, [mbOK], 0);
    Exit;
  end;
  try
    KRHostSetPersonalPassword(FConfigFile, EdPersonal1.Text);
  except
    on E: Exception do
    begin
      MessageDlg(_('Impossibile salvare la password: ') + _(E.Message), mtError, [mbOK], 0);
      Exit;
    end;
  end;
  EdPersonal1.Text := '';
  EdPersonal2.Text := '';
  FPersonalVerifier := KRHostReadPersonalPassword(FConfigFile);
  ApplyAccessPassword;
  RefreshPassword;
  AddLog(_('password personale impostata'));
  MessageDlg(_('Password personale impostata: vale da subito per le nuove richieste di assistenza.'),
    mtInformation, [mbOK], 0);
end;

procedure THostPanel.ClearPersonalClick(Sender: TObject);
begin
  if Length(FPersonalVerifier.Hash) = 0 then Exit;
  if MessageDlg(_('Rimuovere la password personale e usare quella casuale?'), mtConfirmation,
     [mbYes, mbNo], 0) <> mrYes then Exit;
  KRHostSetPersonalPassword(FConfigFile, '');
  FPersonalVerifier := KRNoPassword;
  NewRandomPassword;
  ApplyAccessPassword;
  RefreshPassword;
  AddLog(_('password personale rimossa: password casuale'));
end;

procedure THostPanel.RefreshHeader;
begin
  if not FEnabled then Exit;
  RefreshPassword;
  LblEnroll.Caption := FEnrollText;
  if not Assigned(FManager) then
  begin
    LblId.Caption := '-';
    LblServer.Caption := _('Servizio non avviato');
  end
  else if FManager.Registered then
  begin
    LblId.Caption := FManager.NetworkId;
    LblServer.Caption := _('Pronto - server ') + FConfig.RendezvousHost;
    LblServer.Font.Color := clGreen;
  end
  else
  begin
    LblId.Caption := '...';
    LblServer.Caption := _('Connessione al server ') + FConfig.RendezvousHost + _(' in corso');
    LblServer.Font.Color := clMaroon;
  end;
  if Assigned(FOnStatus) then FOnStatus(Self);
end;

procedure THostPanel.RefreshSessions;
var
  I: Integer;
  S: TKRHostSession;
  It: TListItem;
  St: TKRSessionStats;
  Ident, Rtt: string;
begin
  LvSessions.Items.BeginUpdate;
  try
    while LvSessions.Items.Count > FSessions.Count do
      LvSessions.Items.Delete(LvSessions.Items.Count - 1);
    while LvSessions.Items.Count < FSessions.Count do
      LvSessions.Items.Add;
    for I := 0 to FSessions.Count - 1 do
    begin
      S := TKRHostSession(FSessions[I]);
      It := LvSessions.Items[I];
      It.Data := S;
      St := S.GetStats;
      if S.Peer.Id = '' then
        It.Caption := S.PeerNetId
      else
        It.Caption := S.Peer.DisplayName + ' (' + S.Peer.Id + ')';
      if S.Peer.Id = '' then Ident := '-'
      else if S.Peer.Verified then Ident := _('verificata')
      else Ident := _('NON verificata');
      if St.RttMs >= 0 then Rtt := IntToStr(St.RttMs) + ' ms' else Rtt := '-';
      It.SubItems.Clear;
      It.SubItems.Add(Ident);
      It.SubItems.Add(KRUIModeText(S.Mode));
      if S.HasControl then
        It.SubItems.Add(KRUIStateText(S.State) + _(' - controllo'))
      else
        It.SubItems.Add(KRUIStateText(S.State));
      It.SubItems.Add(KRUIPermissionsText(S.Granted));
      It.SubItems.Add(KRUITransportText(St.Transport));
      It.SubItems.Add(Rtt);
    end;
  finally
    LvSessions.Items.EndUpdate;
  end;
end;

function THostPanel.SelectedSession: TKRHostSession;
begin
  Result := nil;
  if Assigned(LvSessions.Selected) and (FSessions.IndexOf(LvSessions.Selected.Data) >= 0) then
    Result := TKRHostSession(LvSessions.Selected.Data);
end;

function THostPanel.ApprovalFor(S: TKRSession): TFormApproval;
var
  I: Integer;
begin
  for I := 0 to FApprovals.Count - 1 do
    if TFormApproval(FApprovals[I]).Session = S then
      Exit(TFormApproval(FApprovals[I]));
  Result := nil;
end;

{ --- bridge (main thread) --- }

procedure THostPanel.UiAdded(S: TKRSession);
begin
  if FSessions.IndexOf(S) < 0 then FSessions.Add(S);
  RefreshSessions;
end;

procedure THostPanel.UiState(S: TKRSession; AOld, ANew: TKRSessionState);
begin
  if FSessions.IndexOf(S) < 0 then Exit;
  RefreshSessions;
  if (ANew = kssActive) and (AOld in [kssConnected, kssAuthenticating, kssWaitingForApproval]) and
     Assigned(FOnBalloon) then
    FOnBalloon(S.Peer.DisplayName + _(' è collegato a questo computer'));
end;

procedure THostPanel.UiFinished(S: TKRSession);
var
  A: TFormApproval;
begin
  if FSessions.IndexOf(S) < 0 then Exit;
  A := ApprovalFor(S);
  if Assigned(A) then
  begin
    FApprovals.Remove(A);
    A.SessionGone;
  end;
  AddLog(Format(_('sessione con %s chiusa: %s'), [S.Peer.DisplayName, KRUIReasonText(S.CloseReason)]));
  FSessions.Remove(S);
  RefreshSessions;
  FManager.ReleaseSession(S); // S must not be used after this line
end;

procedure THostPanel.UiApproval(S: TKRHostSession);
var
  A: TFormApproval;
begin
  if FSessions.IndexOf(S) < 0 then Exit;
  A := TFormApproval.CreateFor(Self, S, FConfig.ApprovalTimeoutSec);
  A.OnDone := @ApprovalDone;
  FApprovals.Add(A);
  A.Show;
  A.BringToFront;
end;

procedure THostPanel.ApprovalDone(Sender: TObject);
begin
  FApprovals.Remove(Sender);
end;

procedure THostPanel.UiLog(const T: string);
begin
  MemoLog.Lines.Add(T);
  while MemoLog.Lines.Count > 2000 do
    MemoLog.Lines.Delete(0);
end;

procedure THostPanel.UiRegistration;
begin
  RefreshHeader;
end;

{ --- actions --- }

procedure THostPanel.CopyClick(Sender: TObject);
begin
  Clipboard.AsText := LblId.Caption;
end;

procedure THostPanel.ChangeServerClick(Sender: TObject);
begin
  if Assigned(FOnChangeServer) then FOnChangeServer(Self);
end;

procedure THostPanel.SessionsSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
var
  S: TKRHostSession;
begin
  S := SelectedSession;
  BtnPause.Enabled := Assigned(S) and (S.State in [kssActive, kssPaused]);
  BtnViewOnly.Enabled := Assigned(S) and (S.State in [kssActive, kssPaused]);
  BtnInterrupt.Enabled := Assigned(S);
  BtnInterruptAll.Enabled := FSessions.Count > 0;
  if Assigned(S) and S.LocalPaused then
    BtnPause.Caption := _('Riprendi controllo')
  else
    BtnPause.Caption := _('Sospendi controllo');
end;

procedure THostPanel.PauseClick(Sender: TObject);
var
  S: TKRHostSession;
begin
  S := SelectedSession;
  if not Assigned(S) then Exit;
  if S.LocalPaused then S.ResumeControl else S.PauseControl;
end;

procedure THostPanel.ViewOnlyClick(Sender: TObject);
var
  S: TKRHostSession;
begin
  S := SelectedSession;
  if Assigned(S) then
    S.SetPermissions([krpViewScreen], kcrUserInterrupted);
end;

procedure THostPanel.InterruptClick(Sender: TObject);
var
  S: TKRHostSession;
begin
  S := SelectedSession;
  if Assigned(S) then S.Interrupt;
end;

procedure THostPanel.InterruptAllClick(Sender: TObject);
begin
  InterruptAll;
end;

procedure THostPanel.InterruptAll;
var
  I: Integer;
begin
  for I := 0 to FSessions.Count - 1 do
    TKRHostSession(FSessions[I]).Interrupt;
end;

procedure THostPanel.SaveClick(Sender: TObject);
begin
  if (FSessions.Count > 0) and
     (MessageDlg(_('Il riavvio chiude le sessioni aperte. Continuare?'), mtConfirmation,
       [mbYes, mbNo], 0) <> mrYes) then Exit;
  try
    SaveSettings;
  except
    on E: Exception do
    begin
      MessageDlg(_(E.Message), mtError, [mbOK], 0);
      Exit;
    end;
  end;
  StopManager;
  StartManager;
  AddLog(_('configurazione salvata, servizio riavviato'));
end;

procedure THostPanel.AuditClick(Sender: TObject);
var
  L: TStringArray;
  I: Integer;
begin
  if not Assigned(FManager) then Exit;
  L := FManager.Audit.RecentLines(500);
  MemoLog.Lines.BeginUpdate;
  try
    MemoLog.Lines.Clear;
    for I := 0 to High(L) do MemoLog.Lines.Add(L[I]);
  finally
    MemoLog.Lines.EndUpdate;
  end;
end;

procedure THostPanel.ExportClick(Sender: TObject);
var
  D: TSaveDialog;
  N: Integer;
begin
  if not Assigned(FManager) then Exit;
  D := TSaveDialog.Create(Self);
  try
    D.Filter := 'CSV|*.csv';
    D.DefaultExt := 'csv';
    D.FileName := 'korgremote-audit.csv';
    if D.Execute then
    begin
      N := FManager.Audit.ExportCsv(D.FileName);
      AddLog(Format(_('%d eventi esportati in %s'), [N, D.FileName]));
    end;
  finally
    D.Free;
  end;
end;

{ Start at logon: the server ('kr.settings') or, on Windows, an administrator
  of the computer may have decided it. The server's wish is applied once, when
  it arrives, for the user logged on. Nothing is removed when the server
  withdraws it: the box is only free again. }
procedure THostPanel.UpdateAutostart;
var
  Wanted, Everyone: Boolean;
  S: string;
begin
  Wanted := Assigned(FManager) and FManager.ServerAutostart;
  if Wanted and not FAutostartServer then
  begin
    if not KRUIAutostartEnabled(KR_AUTOSTART_ID) then
    begin
      if KRUISetAutostart(KR_AUTOSTART_ID, 'Korg Remote', Application.ExeName, '--minimized', True) then
        AddLog(_('avvio all''accesso attivato dal server aziendale'))
      else
        AddLog(_('impossibile modificare l''avvio automatico'));
    end;
    ChkAutostart.Checked := KRUIAutostartEnabled(KR_AUTOSTART_ID);
  end;
  FAutostartServer := Wanted;
  Everyone := KRUIAutostartForEveryone(KR_AUTOSTART_ID);
  S := _('Avvia Korg Remote all''accesso dell''utente');
  if Wanted then S := S + ' ' + _('(deciso dal server aziendale)')
  else if Everyone then S := S + ' ' + _('(deciso dall''amministratore del computer)');
  if ChkAutostart.Caption <> S then ChkAutostart.Caption := S;
  ChkAutostart.Enabled := not (Wanted or Everyone);
end;

procedure THostPanel.TimerTick(Sender: TObject);
begin
  EnrollStep;
  RefreshHeader;
  RefreshSessions;
  SessionsSelect(nil, nil, False);
  UpdateChat;
  UpdateFiles;
  UpdateAutostart;
  {$IFDEF WINDOWS}
  UpdateSas;
  {$ENDIF}
end;

{ The person at this computer sees every copy: which file, which way. }
procedure THostPanel.UpdateFiles;
var
  I, Got, Sent: Integer;
  A: TKRFileActivity;
  S: string;
begin
  S := '';
  Got := 0;
  Sent := 0;
  for I := 0 to FSessions.Count - 1 do
  begin
    A := TKRHostSession(FSessions[I]).FileActivity;
    Inc(Got, A.FilesReceived);
    Inc(Sent, A.FilesSent);
    if A.Active and (S = '') then
    begin
      if A.Sending then S := Format(_('L''operatore sta copiando da questo computer: %s'), [A.Name])
      else S := Format(_('L''operatore sta inviando a questo computer: %s'), [A.Name]);
      if A.Size > 0 then S := S + Format('  (%d%%)', [A.Done * 100 div A.Size]);
    end;
  end;
  if (S = '') and (Got + Sent > 0) then
    S := Format(_('File in questa sessione: %d ricevuti, %d inviati all''operatore'), [Got, Sent]);
  LblFiles.Caption := S;
  LblFiles.Visible := S <> '';
end;

{$IFDEF WINDOWS}
{ Windows accepts Ctrl+Alt+Del only from a service (KorgRemoteSAS.exe). }
procedure THostPanel.UpdateSas;
begin
  if KRSecureAttentionReady then
    LblSas.Caption := _('Ctrl+Alt+Canc a distanza: attivo')
  else
    LblSas.Caption := _('Ctrl+Alt+Canc a distanza: non attivo (serve un amministratore di Windows)');
  BtnSas.Enabled := not KRSecureAttentionReady;
end;

procedure THostPanel.SasClick(Sender: TObject);
var
  Exe: string;
begin
  Exe := ExtractFilePath(ParamStr(0)) + 'KorgRemoteSAS.exe';
  if not FileExists(Exe) then
  begin
    MessageDlg(Format(_('Manca il file %s.'), [Exe]), mtWarning, [mbOK], 0);
    Exit;
  end;
  // Windows asks the administrator to confirm
  if ShellExecuteW(0, 'runas', PWideChar(UTF8Decode(Exe)), '--install', nil, 0) <= 32 then
    MessageDlg(_('Attivazione non riuscita o annullata.'), mtWarning, [mbOK], 0);
end;
{$ENDIF}

function THostPanel.ChatName: string;
begin
  // the person in front of this computer
  Result := KRLocalUserName;
  if FDeviceName <> '' then
    Result := Result + ' (' + FDeviceName + ')';
end;

procedure THostPanel.ChatKeyPress(Sender: TObject; var Key: Char);
begin
  if Key = #13 then
  begin
    Key := #0;
    SendChatClick(Sender);
  end;
end;

procedure THostPanel.SendChatClick(Sender: TObject);
begin
  if Trim(EdChat.Text) = '' then Exit;
  if Assigned(FManager) and FManager.HostSendChat(ChatName, EdChat.Text) then
    EdChat.Text := ''
  else
    MemoChat.Lines.Add(_('(messaggio non inviato: nessun operatore è collegato a questo computer)'));
  UpdateChat;
end;

procedure THostPanel.UpdateChat;
var
  L: TKRChatLines;
  I: Integer;
  Incoming: Boolean;
begin
  if not Assigned(FManager) then Exit;
  L := FManager.HostChat.Since(FChatSerial);
  if Length(L) = 0 then Exit;
  Incoming := False;
  MemoChat.Lines.BeginUpdate;
  try
    for I := 0 to High(L) do
    begin
      if L[I].Mine then
        MemoChat.Lines.Add(Format('[%s] %s: %s', [FormatDateTime('hh:nn', L[I].At), _('io'),
          StringReplace(L[I].Text, #10, sLineBreak + '    ', [rfReplaceAll])]))
      else
        MemoChat.Lines.Add(Format('[%s] %s: %s', [FormatDateTime('hh:nn', L[I].At), L[I].From,
          StringReplace(L[I].Text, #10, sLineBreak + '    ', [rfReplaceAll])]));
      FChatSerial := L[I].Serial;
      if not L[I].Mine then Incoming := True;
    end;
  finally
    MemoChat.Lines.EndUpdate;
  end;
  MemoChat.SelStart := Length(MemoChat.Text);
  if Incoming then
  begin
    // the chat tab comes forward, without taking the keyboard focus (the
    // operator may be typing on this desktop)
    Pages.ActivePage := TabChat;
    if Assigned(FOnBalloon) then
      FOnBalloon(_('Messaggio da ') + L[High(L)].From + ': ' + L[High(L)].Text);
  end;
end;

end.
