{ KorgRemote - "Dai assistenza": the operator side.

  Left: id of the remote computer, connection mode, recent and saved
  computers. Right: one tab per session (several at the same time) with
  the viewer and its toolbar: monitor, quality, view (fit / real size),
  mouse / keyboard, pause, full screen, refresh, chat, disconnect;
  statistics in the status line. 0.12.0: chat panel on the right of the
  viewer (opens by itself when a message arrives).
  0.12.1: in full screen a small bar at the top centre ("Esci da schermo
  intero", "Disconnetti") is visible for a few seconds after entering and
  every time the mouse touches the top edge of the screen: before, the
  only way back was Ctrl+Alt+Invio with the keyboard focus in the viewer.

  The operator service starts only when it is needed (first use of this
  page, or --connect): the password of the operator key is asked then,
  not at every start of the program. A person without operator
  certificate can ask for it here: the key is created on this computer
  (protected by a password of the person) and the request is sent to the
  company server; the certificate arrives after the approval of the
  administrator (or at once, if the server approves automatically).

  Command line (see KorgRemote.lpr): --connect=<id> [--unattended]
  [--viewonly] [--selftest=<png>] [--selftest-input=<x>,<y>,<text>] }
unit uClientPanel;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Graphics, Dialogs,
  IniFiles, Spin, LCLType, StrUtils, Menus,
  KRTypes, KRGeometry, KRConfig, KRHandshake, KRSession, KRManager, KRUIShared, uViewer,
  KRLang, KorgInputTypes, KRCrypto, KRCertificates, KRProvisioning, KRProvisionClient, KRProtocol,
  KRFileProtocol, KRFileTransfer, uFiles, uJobs;

type
  TSessionTab = class(TTabSheet)
  public
    Session: TKRClientSession;    // nil after the session finished (released)
    Target: string;
    Viewer: TKRViewer;
    Scroll: TScrollBox;           // parent of the viewer (scroll bars at real size)
    Toolbar: TFlowPanel;          // wraps when the window is narrow
    CbMonitor, CbQuality, CbView: TComboBox;
    SpFps: TSpinEdit;
    ChkMouse, ChkKeyboard: TCheckBox;
    BtnPause, BtnFull, BtnFiles, BtnKeys, BtnRefresh, BtnChat, BtnClose: TButton;
    LblStatus: TLabel;
    { chat }
    PnlChat: TPanel;
    MemoChat: TMemo;
    EdChat: TEdit;
    BtnSend: TButton;
    ChatSerial: QWord;
    { files and key combinations }
    Files: TFormFiles;            // nil until opened
    FilesFinished: QWord;
    KeysSerial: QWord;            // last outcome already shown
    Notice: string;               // shown in the status line until NoticeUntil
    NoticeUntil: QWord;
    MonitorIds: array of LongWord;
    KnownMonitors: Integer;
    Paused: Boolean;
    ShownGranted: TKRPermissions;  // the check boxes follow the permissions granted
    FinalText: string;
  end;

  TKRFullScreenEvent = procedure(AOn: Boolean) of object;

  TClientPanel = class(TPanel)
  private
    FConfigFile: string;
    FConfig: TKRConfig;
    FIdentity: TKRIdentity;
    FManager: TKRManager;
    FBridge: TKRUIBridge;
    FStarted: Boolean;           // StartManager done (successfully or not)
    FHasCredentials: Boolean;    // operator certificate loaded
    FFullScreenTab: TSessionTab;
    FKeysMenu: TPopupMenu;
    FFullBar: TPanel;            // 0.12.1: exit bar shown in full screen
    FFullBarUntil: QWord;
    FFullTimer: TTimer;
    FSelfTestFile: string;
    FSelfTestStart: QWord;
    FSelfTestInput: string;
    FSelfTestInputAt: QWord;
    FSelfTestExtra: Integer;     // 0 = files and keys not started, 1 = running, 2 = done
    FPendingConnect: Boolean;
    FProvHost: string;
    FProvPort: Word;
    FProvName: string;
    FEnrollJob: TKRJob;
    FNextPoll: QWord;
    FOnFullScreen: TKRFullScreenEvent;
    FOnBalloon: TKRUITextEvent;
    { widgets }
    PnlLeft: TPanel;
    LblMe, LblServer, LblInsecure: TLabel;
    CbTarget: TComboBox;
    LblAccessPwd: TLabel;
    EdAccessPwd: TEdit;
    RbAttended, RbUnattended: TRadioButton;
    ChkViewOnly: TCheckBox;
    BtnConnect: TButton;
    LbRecent, LbDevices: TListBox;
    BtnAddDevice, BtnDelDevice: TButton;
    Pages: TPageControl;
    TabWelcome: TTabSheet;
    PnlEnroll: TPanel;
    LblEnroll: TLabel;
    BtnEnroll: TButton;
    FastTimer, SlowTimer: TTimer;
    procedure BuildUi;
    procedure LoadSettings;
    procedure LoadLists;
    procedure AddRecent(const AId: string);
    function HasOperatorFiles: Boolean;
    procedure StartManager(const APassword: string; AHavePassword: Boolean);
    procedure StopManager;
    procedure UpdateEnrollPanel;
    procedure EnrollStep;
    function TabOf(S: TKRSession): TSessionTab;
    function NewTab(S: TKRClientSession): TSessionTab;
    procedure UpdateTab(T: TSessionTab);
    procedure UpdateMonitors(T: TSessionTab);
    procedure DoConnect(const ATypedId: string; AMode: TKRSessionMode; AViewOnly: Boolean);
    procedure SetFullScreen(T: TSessionTab; AOn: Boolean);
    function TabFromSender(Sender: TObject): TSessionTab;
    procedure SelfTestStep;
    function SelfTestExtra(T: TSessionTab): Boolean;
    { bridge }
    procedure UiAdded(S: TKRSession);
    procedure UiState(S: TKRSession; AOld, ANew: TKRSessionState);
    procedure UiFinished(S: TKRSession);
    procedure UiLog(const T: string);
    procedure UiRegistration;
    { actions }
    procedure ConnectClick(Sender: TObject);
    procedure ModeClick(Sender: TObject);
    procedure EnrollClick(Sender: TObject);
    procedure ListDblClick(Sender: TObject);
    procedure AddDeviceClick(Sender: TObject);
    procedure DelDeviceClick(Sender: TObject);
    procedure MonitorChange(Sender: TObject);
    procedure QualityChange(Sender: TObject);
    procedure InputChange(Sender: TObject);
    procedure PauseClick(Sender: TObject);
    procedure FullClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure CloseTabClick(Sender: TObject);
    procedure ViewChange(Sender: TObject);
    procedure ChatClick(Sender: TObject);
    procedure SendChatClick(Sender: TObject);
    procedure ChatKeyPress(Sender: TObject; var Key: Char);
    procedure UpdateChat(T: TSessionTab);
    procedure FilesClick(Sender: TObject);
    procedure KeysClick(Sender: TObject);
    procedure KeyItemClick(Sender: TObject);
    procedure UpdateExtras(T: TSessionTab);
    procedure Notify(T: TSessionTab; const AText: string);
    procedure ViewerFullScreen(Sender: TObject);
    procedure FullExitClick(Sender: TObject);
    procedure FullDisconnectClick(Sender: TObject);
    procedure FullTick(Sender: TObject);
    procedure FocusViewerAsync(Data: PtrInt);
    procedure FastTick(Sender: TObject);
    procedure SlowTick(Sender: TObject);
  public
    constructor CreatePanel(AOwner: TComponent; AParent: TWinControl);
    destructor Destroy; override;
    { Starts the operator service if not yet done (asks the password of the
      operator key). False if the user cancelled. }
    function EnsureStarted: Boolean;
    { After the automatic configuration: reloads, restarts if running. }
    procedure Reload;
    procedure Shutdown;
    { --connect / --selftest options of the command line }
    procedure ApplyCommandLine;
    function SessionCount: Integer;
    { Files dropped on the window: to the desktop of the session shown. }
    procedure DropFiles(const ANames: array of string);
    property OnFullScreen: TKRFullScreenEvent read FOnFullScreen write FOnFullScreen;
    property OnBalloon: TKRUITextEvent read FOnBalloon write FOnBalloon;
  end;

implementation

uses
  uOperatorRequest;

const
  POLL_INTERVAL_MS = 20000;

constructor TClientPanel.CreatePanel(AOwner: TComponent; AParent: TWinControl);
begin
  inherited Create(AOwner);
  Parent := AParent;
  Align := alClient;
  BevelOuter := bvNone;
  FBridge := TKRUIBridge.Create;
  FBridge.OnAdded := @UiAdded;
  FBridge.OnState := @UiState;
  FBridge.OnFinished := @UiFinished;
  FBridge.OnLog := @UiLog;
  FBridge.OnRegistration := @UiRegistration;
  FConfigFile := KRUIConfigFile('client');
  LoadSettings;
  BuildUi;
  LoadLists;
  UpdateEnrollPanel;
  SlowTimer.Enabled := True;
end;

destructor TClientPanel.Destroy;
begin
  Shutdown;
  FBridge.Free;
  inherited Destroy;
end;

function TClientPanel.SessionCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to Pages.PageCount - 1 do
    if (Pages.Pages[I] is TSessionTab) and Assigned(TSessionTab(Pages.Pages[I]).Session) then
      Inc(Result);
end;

procedure TClientPanel.ApplyCommandLine;
var
  Id: string;
  Mode: TKRSessionMode;
begin
  FSelfTestFile := KRUIParam('selftest');
  FSelfTestInput := KRUIParam('selftest-input');
  Id := KRUIParam('connect');
  if Id = '' then Exit;
  if KRUIHasFlag('unattended') then Mode := ksmUnattended else Mode := ksmAttended;
  CbTarget.Text := Id;
  RbUnattended.Checked := Mode = ksmUnattended;
  ModeClick(nil);
  // not on the command line (visible to every user of the computer)
  EdAccessPwd.Text := GetEnvironmentVariable('KR_ACCESS_PASSWORD');
  ChkViewOnly.Checked := KRUIHasFlag('viewonly');
  FSelfTestStart := GetTickCount64;
  if EnsureStarted then
    FPendingConnect := True;   // as soon as the registration is done (SlowTick)
end;

procedure TClientPanel.LoadSettings;
var
  Ini: TIniFile;
  R: Integer;
  User: string;
begin
  FConfig := KRLoadConfig(FConfigFile, nil);
  if FConfig.LogDirectory = '' then FConfig.LogDirectory := KRUIConfigDir + 'audit-client';
  User := KRLocalUserName;
  Ini := TIniFile.Create(FConfigFile);
  try
    FIdentity := Default(TKRIdentity);
    FIdentity.Id := Ini.ReadString('Identity', 'Id', User);
    FIdentity.DisplayName := Ini.ReadString('Identity', 'Name', User);
    R := Ini.ReadInteger('Identity', 'Role', Ord(krrOperator));
    if (R < 0) or (R > Ord(High(TKRRole))) then R := Ord(krrViewer);
    FIdentity.Role := TKRRole(R);
    FIdentity.IsDevice := False;
    FProvHost := Trim(Ini.ReadString('Provisioning', 'Server', ''));
    FProvPort := Ini.ReadInteger('Provisioning', 'Port', KR_PROVISION_DEFAULT_PORT);
    FProvName := Ini.ReadString('Provisioning', 'ServerName', FProvHost);
  finally
    Ini.Free;
  end;
end;

procedure TClientPanel.LoadLists;
var
  Ini: TIniFile;
  SL: TStringList;
  I: Integer;
begin
  Ini := TIniFile.Create(FConfigFile);
  SL := TStringList.Create;
  try
    LbRecent.Items.Clear;
    CbTarget.Items.Clear;
    Ini.ReadSection('Recent', SL);
    for I := 0 to SL.Count - 1 do
    begin
      LbRecent.Items.Add(Ini.ReadString('Recent', SL[I], ''));
      CbTarget.Items.Add(Ini.ReadString('Recent', SL[I], ''));
    end;
    SL.Clear;
    LbDevices.Items.Clear;
    Ini.ReadSectionValues('Devices', SL);
    for I := 0 to SL.Count - 1 do
      LbDevices.Items.Add(SL.Names[I] + ' = ' + SL.ValueFromIndex[I]);
  finally
    SL.Free;
    Ini.Free;
  end;
end;

procedure TClientPanel.AddRecent(const AId: string);
var
  Ini: TIniFile;
  L: TStringList;
  I: Integer;
begin
  L := TStringList.Create;
  Ini := TIniFile.Create(FConfigFile);
  try
    L.Add(AId);
    for I := 0 to LbRecent.Items.Count - 1 do
      if (LbRecent.Items[I] <> AId) and (L.Count < 10) then L.Add(LbRecent.Items[I]);
    Ini.EraseSection('Recent');
    for I := 0 to L.Count - 1 do
      Ini.WriteString('Recent', 'R' + IntToStr(I), L[I]);
  finally
    Ini.Free;
    L.Free;
  end;
  LoadLists;
end;

procedure TClientPanel.BuildUi;
var
  Y: Integer;

  function Lbl(AParent: TWinControl; const S: string; AY: Integer): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Parent := AParent;
    Result.Caption := S;
    Result.Left := 12;
    Result.Top := AY;
  end;

  procedure FullButton(const ACaption: string; H: TNotifyEvent);
  var
    B: TButton;
  begin
    B := TButton.Create(FFullBar);
    B.Parent := FFullBar;
    B.Left := 1000 + 10 * FFullBar.ControlCount;
    B.Align := alLeft;
    B.AutoSize := True;
    B.BorderSpacing.Around := 4;
    B.Caption := ACaption;
    B.OnClick := H;
  end;

begin
  PnlLeft := TPanel.Create(Self);
  PnlLeft.Parent := Self;
  PnlLeft.Align := alLeft;
  PnlLeft.Width := 260;
  PnlLeft.BevelOuter := bvNone;
  LblMe := Lbl(PnlLeft, FIdentity.DisplayName, 8);
  LblMe.Font.Style := [fsBold];
  LblServer := Lbl(PnlLeft, _('Servizio operatore non avviato'), 28);
  Y := 56;
  Lbl(PnlLeft, _('ID del computer da assistere:'), Y);
  CbTarget := TComboBox.Create(Self);
  CbTarget.Parent := PnlLeft;
  CbTarget.SetBounds(12, Y + 20, 236, 28);
  CbTarget.Font.Size := 12;
  Inc(Y, 58);
  LblAccessPwd := Lbl(PnlLeft, _('Password mostrata sul computer:'), Y);
  EdAccessPwd := TEdit.Create(Self);
  EdAccessPwd.Parent := PnlLeft;
  EdAccessPwd.SetBounds(12, Y + 20, 236, 28);
  EdAccessPwd.Font.Size := 12;
  EdAccessPwd.MaxLength := KR_MAX_PASSWORD_LENGTH;
  EdAccessPwd.Hint := _('La password che il computer da assistere mostra nella scheda "Ricevi assistenza"');
  EdAccessPwd.ShowHint := True;
  Inc(Y, 56);
  RbAttended := TRadioButton.Create(Self);
  RbAttended.Parent := PnlLeft;
  RbAttended.SetBounds(12, Y, 236, 22);
  RbAttended.Caption := _('Assistenza (l''utente approva)');
  RbAttended.Checked := True;
  RbAttended.OnClick := @ModeClick;
  RbUnattended := TRadioButton.Create(Self);
  RbUnattended.Parent := PnlLeft;
  RbUnattended.SetBounds(12, Y + 22, 236, 22);
  RbUnattended.Caption := _('Accesso non presidiato');
  RbUnattended.OnClick := @ModeClick;
  ChkViewOnly := TCheckBox.Create(Self);
  ChkViewOnly.Parent := PnlLeft;
  ChkViewOnly.SetBounds(12, Y + 46, 236, 22);
  ChkViewOnly.Caption := _('Solo visualizzazione');
  BtnConnect := TButton.Create(Self);
  BtnConnect.Parent := PnlLeft;
  BtnConnect.SetBounds(12, Y + 74, 236, 34);
  BtnConnect.Caption := _('Connetti');
  BtnConnect.OnClick := @ConnectClick;
  Inc(Y, 120);
  Lbl(PnlLeft, _('Recenti:'), Y);
  LbRecent := TListBox.Create(Self);
  LbRecent.Parent := PnlLeft;
  LbRecent.SetBounds(12, Y + 20, 236, 110);
  LbRecent.OnDblClick := @ListDblClick;
  Inc(Y, 138);
  Lbl(PnlLeft, _('Computer salvati:'), Y);
  LbDevices := TListBox.Create(Self);
  LbDevices.Parent := PnlLeft;
  LbDevices.SetBounds(12, Y + 20, 236, 120);
  LbDevices.OnDblClick := @ListDblClick;
  BtnAddDevice := TButton.Create(Self);
  BtnAddDevice.Parent := PnlLeft;
  BtnAddDevice.SetBounds(12, Y + 146, 114, 28);
  BtnAddDevice.Caption := _('Salva ID...');
  BtnAddDevice.OnClick := @AddDeviceClick;
  BtnDelDevice := TButton.Create(Self);
  BtnDelDevice.Parent := PnlLeft;
  BtnDelDevice.SetBounds(134, Y + 146, 114, 28);
  BtnDelDevice.Caption := _('Rimuovi');
  BtnDelDevice.OnClick := @DelDeviceClick;
  LblInsecure := Lbl(PnlLeft, _('MODALITÀ DI SVILUPPO') + LineEnding + _('NON SICURA'), Y + 184);
  LblInsecure.Font.Color := clRed;
  LblInsecure.Font.Style := [fsBold];
  LblInsecure.Visible := FConfig.AllowInsecureDevelopment;

  Pages := TPageControl.Create(Self);
  Pages.Parent := Self;
  Pages.Align := alClient;
  TabWelcome := Pages.AddTabSheet;
  TabWelcome.Caption := _('Inizio');
  with TLabel.Create(Self) do
  begin
    Parent := TabWelcome;
    Left := 24;
    Top := 24;
    AutoSize := False;
    WordWrap := True;
    SetBounds(24, 24, 620, 190);
    Anchors := [akLeft, akTop, akRight];
    Caption := _('Inserisci l''ID del computer da assistere e premi Connetti.') + LineEnding +
      _('Ogni sessione si apre in una scheda; puoi aprirne più di una.') + LineEnding + LineEnding +
      _('Schermo intero: pulsante nella barra della sessione oppure Ctrl+Alt+Invio nel visualizzatore. Per ' +
        'tornare alla finestra normale porta il mouse sul bordo superiore dello schermo e premi «Esci da ' +
        'schermo intero» (oppure di nuovo Ctrl+Alt+Invio).') + LineEnding + LineEnding +
      _('File: trascinali sull''immagine del computer remoto, oppure premi il pulsante «File» per scegliere le ' +
        'cartelle e per riceverne.');
  end;
  PnlEnroll := TPanel.Create(Self);
  PnlEnroll.Parent := TabWelcome;
  PnlEnroll.SetBounds(16, 120, 620, 130);
  // below the text, whatever its height (0.12.1: two more lines)
  PnlEnroll.AnchorSideTop.Control := TabWelcome.Controls[TabWelcome.ControlCount - 2];
  PnlEnroll.AnchorSideTop.Side := asrBottom;
  PnlEnroll.BorderSpacing.Top := 16;
  PnlEnroll.Anchors := [akLeft, akTop];
  PnlEnroll.BevelOuter := bvLowered;
  LblEnroll := TLabel.Create(Self);
  LblEnroll.Parent := PnlEnroll;
  LblEnroll.SetBounds(12, 10, 596, 60);
  LblEnroll.AutoSize := False;
  LblEnroll.WordWrap := True;
  BtnEnroll := TButton.Create(Self);
  BtnEnroll.Parent := PnlEnroll;
  BtnEnroll.SetBounds(12, 84, 360, 32);
  BtnEnroll.Caption := _('Richiedi l''abilitazione a dare assistenza...');
  BtnEnroll.OnClick := @EnrollClick;

  FastTimer := TTimer.Create(Self);
  FastTimer.Interval := 33;
  FastTimer.OnTimer := @FastTick;
  SlowTimer := TTimer.Create(Self);
  SlowTimer.Enabled := False;
  SlowTimer.Interval := 500;
  SlowTimer.OnTimer := @SlowTick;
  // full screen: bar to go back (hidden until full screen)
  FFullBar := TPanel.Create(Self);
  FFullBar.Parent := Self;
  FFullBar.Visible := False;
  FFullBar.BevelOuter := bvRaised;
  FFullBar.Color := clBtnFace;
  FFullBar.SetBounds(0, 0, Scale96ToFont(450), Scale96ToFont(40));
  with TButton.Create(FFullBar) do
  begin
    Parent := FFullBar;
    Left := 1000 + 10 * FFullBar.ControlCount;
    Align := alLeft;
    AutoSize := True;
    BorderSpacing.Around := 4;
    Caption := _('Esci da schermo intero (Ctrl+Alt+Invio)');
    OnClick := @FullExitClick;
  end;
  FullButton(_('File'), @FilesClick);
  FullButton(_('Tasti') + ' ▾', @KeysClick);
  with TButton.Create(FFullBar) do
  begin
    Parent := FFullBar;
    Left := 1000 + 10 * FFullBar.ControlCount;
    Align := alLeft;
    AutoSize := True;
    BorderSpacing.Around := 4;
    Caption := _('Disconnetti');
    OnClick := @FullDisconnectClick;
  end;
  FFullBar.AutoSize := True;
  FKeysMenu := TPopupMenu.Create(Self);
  FFullTimer := TTimer.Create(Self);
  FFullTimer.Enabled := False;
  FFullTimer.Interval := 150;
  FFullTimer.OnTimer := @FullTick;
end;

function TClientPanel.HasOperatorFiles: Boolean;
var
  F: TKRUISecurityFiles;
begin
  F := KRUIReadSecurityFiles(FConfigFile);
  Result := (F.PrivateKey <> '') and (F.Certificate <> '') and
    FileExists(KRUIResolvePath(FConfigFile, F.PrivateKey)) and
    FileExists(KRUIResolvePath(FConfigFile, F.Certificate));
end;

procedure TClientPanel.UpdateEnrollPanel;
var
  Dir: string;
  Usable, Requested: Boolean;
begin
  Dir := KRUIConfigDir;
  Usable := KRCertificateUsable(Dir, KR_OPERATOR_CERT_FILE, kckOperator);
  Requested := FileExists(Dir + 'operatore.req');
  PnlEnroll.Visible := (FProvHost <> '') and not (Usable and HasOperatorFiles);
  if not PnlEnroll.Visible then Exit;
  BtnEnroll.Enabled := not Assigned(FEnrollJob);
  if Requested and FileExists(Dir + KR_OPERATOR_CERT_FILE) and not Usable then
  begin
    LblEnroll.Caption := _('Il certificato di operatore è scaduto o sta per scadere: richiedine il rinnovo.');
    BtnEnroll.Caption := _('Rinnova l''abilitazione...');
  end
  else if Requested then
  begin
    LblEnroll.Caption := Format(_('Richiesta di abilitazione inviata al server %s: in attesa ' +
      'dell''approvazione dell''amministratore. Il certificato arriverà da solo; puoi ' +
      'lasciare Korg Remote aperto.'), [FProvName]);
    BtnEnroll.Caption := _('Invia di nuovo la richiesta...');
  end
  else
  begin
    LblEnroll.Caption := _('Per dare assistenza ad altri computer serve un''abilitazione rilasciata ' +
      'dall''amministratore di Korg Remote. La chiave viene creata su questo computer e ' +
      'protetta da una password scelta da te.');
    BtnEnroll.Caption := _('Richiedi l''abilitazione a dare assistenza...');
  end;
end;

function TClientPanel.EnsureStarted: Boolean;
var
  Pwd: string;
  Asked: Boolean;
begin
  if FStarted then Exit(Assigned(FManager));
  Pwd := '';
  Asked := False;
  if HasOperatorFiles then
  begin
    Pwd := GetEnvironmentVariable('KR_KEY_PASSWORD');
    if Pwd = '' then
    begin
      if not InputQuery('Korg Remote', _('Password della chiave dell''operatore:'), True, Pwd) then
        Exit(False);
    end;
    Asked := True;
  end;
  StartManager(Pwd, Asked);
  Pwd := StringOfChar(' ', Length(Pwd));
  Result := Assigned(FManager);
end;

procedure TClientPanel.StartManager(const APassword: string; AHavePassword: Boolean);
var
  O: TKRManagerOptions;
  Status: string;
  Ok: Boolean;
begin
  FStarted := True;
  O := KRDefaultManagerOptions;
  O.Config := FConfig;
  O.Identity := FIdentity;
  Ok := False;
  Status := _('nessun certificato di operatore');
  if AHavePassword then
    Ok := KRUILoadOperatorCredentials(FConfigFile, APassword, O.Credentials, O.RevocationList, Status);
  FHasCredentials := Ok;
  if Ok then
  begin
    LblMe.Caption := O.Credentials.Cert.DisplayName + ' - ' + KRUIRoleText(O.Credentials.Cert.Role);
    LblMe.Hint := Status;
    LblMe.ShowHint := True;
    LblInsecure.Visible := False;
  end
  else
  begin
    LblMe.Caption := FIdentity.DisplayName + _(' (non abilitato)');
    LblMe.Hint := Status;
    LblMe.ShowHint := True;
    LblInsecure.Visible := FConfig.AllowInsecureDevelopment;
    if FSelfTestFile <> '' then Writeln('security: ', Status);
    if AHavePassword and (Status = _('password della chiave errata')) then
    begin
      MessageDlg(_('Password errata.'), mtError, [mbOK], 0);
      FStarted := False;   // ask again next time
      Exit;
    end;
  end;
  if FConfig.RendezvousHost = '' then
  begin
    LblServer.Caption := _('Nessun server configurato');
    FStarted := False;
    Exit;
  end;
  O.EnableHost := False;
  O.EnableClient := True;
  O.ManualRelease := True;
  O.SecurityCacheDir := KRUIConfigDir + 'security-client';
  try
    FManager := TKRManager.Create(O);
  except
    on E: Exception do
    begin
      LblServer.Caption := _('Errore: ') + _(E.Message);
      FManager := nil;
      Exit;
    end;
  end;
  FBridge.Attach(FManager);
  FManager.Start;
  UiRegistration;
end;

procedure TClientPanel.StopManager;
var
  I: Integer;
begin
  for I := Pages.PageCount - 1 downto 0 do
    if Pages.Pages[I] is TSessionTab then
    begin
      TSessionTab(Pages.Pages[I]).Viewer.SetSession(nil);
      TSessionTab(Pages.Pages[I]).Session := nil;
    end;
  if Assigned(FManager) then
  begin
    FManager.Stop;
    FreeAndNil(FManager);
  end;
  FBridge.DropSessionEvents; // events of the stopped manager: its sessions are gone
  FStarted := False;
end;

procedure TClientPanel.Reload;
var
  WasRunning: Boolean;
begin
  WasRunning := FStarted;
  StopManager;
  LoadSettings;
  UpdateEnrollPanel;
  LblServer.Caption := _('Servizio operatore non avviato');
  if WasRunning then EnsureStarted;
end;

procedure TClientPanel.Shutdown;
begin
  if Assigned(FastTimer) then FastTimer.Enabled := False;
  if Assigned(SlowTimer) then SlowTimer.Enabled := False;
  KRFreeJob(FEnrollJob);
  StopManager;
  if Assigned(FBridge) then FBridge.Shutdown;
end;

{ --- operator enrollment --- }

procedure TClientPanel.EnrollClick(Sender: TObject);
var
  OpName, Id, Pwd: string;
begin
  if FProvHost = '' then Exit;
  OpName := FIdentity.DisplayName;
  Id := KRSanitizeOperatorId(KRLocalUserName);
  if not KRRequestOperatorDialog(FileExists(KRUIConfigDir + KR_OPERATOR_KEY_FILE), OpName, Id, Pwd) then Exit;
  FEnrollJob := TKRJob.Create(jkEnrollOperator);
  FEnrollJob.DataDir := KRUIConfigDir;
  FEnrollJob.Host := FProvHost;
  FEnrollJob.Port := FProvPort;
  FEnrollJob.Password := Pwd;
  FEnrollJob.OperatorId := Id;
  FEnrollJob.OperatorName := OpName;
  FEnrollJob.ComputerName := KRLocalComputerName;
  FEnrollJob.Run;
  Pwd := StringOfChar(' ', Length(Pwd));
  LblEnroll.Caption := _('Invio della richiesta al server ') + FProvName + '...';
  BtnEnroll.Enabled := False;
end;

procedure TClientPanel.EnrollStep;
var
  A: TKREnrollAnswer;
  Ini: TIniFile;
begin
  if Assigned(FEnrollJob) then
  begin
    if not FEnrollJob.Finished then Exit;
    A := FEnrollJob.Answer;
    KRFreeJob(FEnrollJob);
    case A.Status of
      kesIssued:
        begin
          // the operator files become the credentials of this page
          Ini := TIniFile.Create(FConfigFile);
          try
            Ini.WriteString('Security', 'Certificate', KR_OPERATOR_CERT_FILE);
            Ini.WriteString('Security', 'PrivateKey', KR_OPERATOR_KEY_FILE);
          finally
            Ini.Free;
          end;
          if Assigned(FOnBalloon) then FOnBalloon(_('Abilitazione a dare assistenza concessa'));
          if FStarted and (SessionCount = 0) then Reload;
          UpdateEnrollPanel;
          if PnlEnroll.Visible then
            LblEnroll.Caption := _('Certificato ricevuto.');
          FNextPoll := 0;
        end;
      kesPending:
        begin
          UpdateEnrollPanel;
          FNextPoll := GetTickCount64 + POLL_INTERVAL_MS;
        end;
    else
      UpdateEnrollPanel;
      LblEnroll.Caption := _('Richiesta non accettata: ') + A.Message;
      if A.Status = kesInvalid then FNextPoll := GetTickCount64 + 3 * POLL_INTERVAL_MS
      else FNextPoll := 0;
    end;
    Exit;
  end;
  if (FNextPoll = 0) and PnlEnroll.Visible and FileExists(KRUIConfigDir + 'operatore.req') and
     not FileExists(KRUIConfigDir + KR_OPERATOR_CERT_FILE) then
    FNextPoll := GetTickCount64 + 1000;   // after a restart: keep polling
  if (FNextPoll = 0) or (GetTickCount64 < FNextPoll) or (FProvHost = '') then Exit;
  FNextPoll := 0;
  FEnrollJob := TKRJob.Create(jkPollOperator);
  FEnrollJob.DataDir := KRUIConfigDir;
  FEnrollJob.Host := FProvHost;
  FEnrollJob.Port := FProvPort;
  FEnrollJob.Run;
end;

{ --- sessions --- }

function TClientPanel.TabOf(S: TKRSession): TSessionTab;
var
  I: Integer;
begin
  for I := 0 to Pages.PageCount - 1 do
    if (Pages.Pages[I] is TSessionTab) and (TSessionTab(Pages.Pages[I]).Session = S) then
      Exit(TSessionTab(Pages.Pages[I]));
  Result := nil;
end;

function TClientPanel.TabFromSender(Sender: TObject): TSessionTab;
var
  C: TControl;
begin
  Result := nil;
  if not (Sender is TControl) then Exit;
  C := TControl(Sender);
  while Assigned(C) and not (C is TSessionTab) do
    C := C.Parent;
  Result := TSessionTab(C);
end;

function TClientPanel.NewTab(S: TKRClientSession): TSessionTab;
var
  T: TSessionTab;
  PB: TPanel;

  procedure Place(C: TControl; W: Integer);
  begin
    C.Parent := T.Toolbar;
    if W > 0 then C.Width := Scale96ToFont(W);
    C.BorderSpacing.Around := 3;
    T.Toolbar.ControlList.Items[T.Toolbar.ControlList.IndexOf(C)].WrapAfter := waAuto;
  end;

  function Btn(const ACaption: string; W: Integer; H: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(T);
    Result.AutoSize := True;
    Result.Constraints.MinWidth := W;
    Result.Caption := ACaption;
    Place(Result, 0);
    Result.OnClick := H;
  end;

  function Chk(const ACaption: string): TCheckBox;
  begin
    Result := TCheckBox.Create(T);
    Result.Caption := ACaption;
    Place(Result, 0);
    Result.OnChange := @InputChange;
  end;

begin
  T := TSessionTab.Create(Pages);
  T.PageControl := Pages;
  T.Session := S;
  T.Target := S.Target;
  T.Caption := S.Target;
  T.Toolbar := TFlowPanel.Create(T);
  T.Toolbar.Parent := T;
  T.Toolbar.Align := alTop;
  T.Toolbar.AutoSize := True;
  T.Toolbar.BevelOuter := bvNone;
  T.CbMonitor := TComboBox.Create(T);
  T.CbMonitor.Style := csDropDownList;
  Place(T.CbMonitor, 170);
  T.CbMonitor.Items.Add(_('Tutti i monitor'));
  T.CbMonitor.ItemIndex := 0;
  T.CbMonitor.OnChange := @MonitorChange;
  T.CbQuality := TComboBox.Create(T);
  T.CbQuality.Style := csDropDownList;
  Place(T.CbQuality, 120);
  T.CbQuality.Items.Add(_('Automatica'));
  T.CbQuality.Items.Add(_('Velocità'));
  T.CbQuality.Items.Add(_('Qualità'));
  T.CbQuality.ItemIndex := 0;
  T.CbQuality.OnChange := @QualityChange;
  T.SpFps := TSpinEdit.Create(T);
  Place(T.SpFps, 60);
  T.SpFps.MinValue := 1;
  T.SpFps.MaxValue := 60;
  T.SpFps.Value := FConfig.MaxFps;
  T.SpFps.OnChange := @QualityChange;
  T.ChkMouse := Chk(_('Mouse'));
  T.ChkKeyboard := Chk(_('Tastiera'));
  T.CbView := TComboBox.Create(T);
  T.CbView.Style := csDropDownList;
  Place(T.CbView, 160);
  T.CbView.Items.Add(_('Adatta alla finestra'));
  T.CbView.Items.Add(_('Dimensione reale'));
  T.CbView.ItemIndex := 0;
  T.CbView.Hint := _('Dimensione reale: un pixel remoto per pixel, con le barre di scorrimento');
  T.CbView.ShowHint := True;
  T.CbView.OnChange := @ViewChange;
  T.BtnPause := Btn(_('Pausa'), 70, @PauseClick);
  T.BtnFull := Btn(_('Schermo intero'), 120, @FullClick);
  T.BtnFiles := Btn(_('File'), 60, @FilesClick);
  T.BtnFiles.Hint := _('Invia e ricevi file e cartelle. Puoi anche trascinare i file sull''immagine: arrivano sul desktop del computer remoto.');
  T.BtnFiles.ShowHint := True;
  T.BtnFiles.Enabled := False;
  T.BtnKeys := Btn(_('Tasti') + ' ▾', 60, @KeysClick);
  T.BtnKeys.Hint := _('Invia una combinazione di tasti, per esempio Ctrl+Alt+Canc');
  T.BtnKeys.ShowHint := True;
  T.BtnKeys.Enabled := False;
  T.BtnRefresh := Btn(_('Aggiorna'), 80, @RefreshClick);
  T.BtnChat := Btn(_('Chat'), 60, @ChatClick);
  T.BtnClose := Btn(_('Disconnetti'), 100, @CloseTabClick);
  T.LblStatus := TLabel.Create(T);
  T.LblStatus.Parent := T;
  T.LblStatus.Align := alBottom;
  T.LblStatus.BorderSpacing.Around := 4;
  // chat (hidden until opened or until a message arrives)
  T.PnlChat := TPanel.Create(T);
  T.PnlChat.Parent := T;
  T.PnlChat.Align := alRight;
  T.PnlChat.Width := 300;
  T.PnlChat.BevelOuter := bvNone;
  T.PnlChat.Visible := False;
  with TLabel.Create(T) do
  begin
    Parent := T.PnlChat;
    Align := alTop;
    Caption := _('Chat della sessione');
    Font.Style := [fsBold];
    BorderSpacing.Around := 4;
  end;
  PB := TPanel.Create(T);
  PB.Parent := T.PnlChat;
  PB.Align := alBottom;
  PB.Height := 36;
  PB.BevelOuter := bvNone;
  T.BtnSend := TButton.Create(T);
  T.BtnSend.Parent := PB;
  T.BtnSend.Align := alRight;
  T.BtnSend.Width := 70;
  T.BtnSend.Caption := _('Invia');
  T.BtnSend.BorderSpacing.Around := 4;
  T.BtnSend.OnClick := @SendChatClick;
  T.EdChat := TEdit.Create(T);
  T.EdChat.Parent := PB;
  T.EdChat.Align := alClient;
  T.EdChat.BorderSpacing.Around := 4;
  T.EdChat.MaxLength := 2000;
  T.EdChat.TextHint := _('Scrivi un messaggio e premi Invio');
  T.EdChat.OnKeyPress := @ChatKeyPress;
  T.MemoChat := TMemo.Create(T);
  T.MemoChat.Parent := T.PnlChat;
  T.MemoChat.Align := alClient;
  T.MemoChat.ReadOnly := True;
  T.MemoChat.ScrollBars := ssAutoVertical;
  T.MemoChat.WordWrap := True;
  T.MemoChat.BorderSpacing.Around := 4;
  T.MemoChat.TabStop := False;
  with TSplitter.Create(T) do
  begin
    Parent := T;
    Align := alRight;
    Width := 5;
  end;
  T.Scroll := TScrollBox.Create(T);
  T.Scroll.Parent := T;
  T.Scroll.Align := alClient;
  T.Scroll.BorderStyle := bsNone;
  T.Scroll.Color := clBlack;
  T.Scroll.HorzScrollBar.Tracking := True;
  T.Scroll.VertScrollBar.Tracking := True;
  T.Viewer := TKRViewer.Create(T);
  T.Viewer.Parent := T.Scroll;
  T.Viewer.Align := alClient;
  T.Viewer.OnToggleFullScreen := @ViewerFullScreen;
  T.Viewer.SetSession(S);
  Pages.ActivePage := T;
  Result := T;
end;

procedure TClientPanel.UpdateMonitors(T: TSessionTab);
var
  M: TKRMonitorArray;
  I, Sel: Integer;
  SelId: LongWord;
  ItemName: string;
begin
  if not Assigned(T.Session) then Exit;
  // the list only grows: after selecting one monitor the host transmits
  // only that one, but the others must stay selectable
  M := T.Session.Monitors;
  if Length(M) <= T.KnownMonitors then Exit;
  SelId := 0;
  if (T.CbMonitor.ItemIndex > 0) and (T.CbMonitor.ItemIndex <= Length(T.MonitorIds)) then
    SelId := T.MonitorIds[T.CbMonitor.ItemIndex - 1];
  T.KnownMonitors := Length(M);
  SetLength(T.MonitorIds, Length(M));
  T.CbMonitor.Items.BeginUpdate;
  try
    T.CbMonitor.Items.Clear;
    T.CbMonitor.Items.Add(_('Tutti i monitor'));
    Sel := 0;
    for I := 0 to High(M) do
    begin
      T.MonitorIds[I] := M[I].MonitorID;
      ItemName := Format('%d: %s %dx%d', [I + 1, M[I].Name, M[I].Width, M[I].Height]);
      if M[I].Primary then ItemName := ItemName + _(' (principale)');
      T.CbMonitor.Items.Add(ItemName);
      if M[I].MonitorID = SelId then Sel := I + 1;
    end;
  finally
    T.CbMonitor.Items.EndUpdate;
  end;
  T.CbMonitor.ItemIndex := Sel;
end;

procedure TClientPanel.UpdateTab(T: TSessionTab);
var
  S: TKRClientSession;
  St: TKRSessionStats;
  Txt, Ident: string;
  M, K: Boolean;
begin
  S := T.Session;
  if not Assigned(S) then
  begin
    T.LblStatus.Caption := T.FinalText;
    Exit;
  end;
  St := S.GetStats;
  if S.Peer.Id = '' then Ident := ''
  else if S.Peer.Verified then Ident := _('   identità verificata')
  else Ident := _('   identità NON verificata');
  Txt := KRUIStateText(S.State);
  if S.State in [kssActive, kssPaused, kssConnected] then
  begin
    Txt := Txt + Format(_('   %s   RTT %s   %.0f fps   %.0f kbit/s   permessi: %s'),
      [KRUITransportText(St.Transport), IfThen(St.RttMs >= 0, IntToStr(St.RttMs) + ' ms', '-'),
       St.FpsIn, St.KbpsIn, KRUIPermissionsText(S.Granted)]);
    if S.ScreenScale < 100 then
      Txt := Txt + Format(_('   immagine ridotta al %d%% dal server'), [S.ScreenScale]);
    if not St.Secure then Txt := Txt + _('   NON CIFRATA');
  end;
  if (T.Notice <> '') and (GetTickCount64 < T.NoticeUntil) then
    T.LblStatus.Caption := T.Notice
  else
  begin
    T.Notice := '';
    T.LblStatus.Caption := Txt + Ident;
  end;
  UpdateExtras(T);
  if S.Peer.DisplayName <> '' then
    T.Caption := S.Peer.DisplayName + ' (' + S.Target + ')';
  T.ChkMouse.Enabled := krpControlMouse in S.Granted;
  T.ChkKeyboard.Enabled := krpControlKeyboard in S.Granted;
  // 0.13.0: the tab is created before the permissions arrive: the boxes stayed
  // empty with the control working, and one click on them took it away
  if S.Granted <> T.ShownGranted then
  begin
    T.ShownGranted := S.Granted;
    S.InputEnabled(M, K);
    T.ChkMouse.OnChange := nil;
    T.ChkKeyboard.OnChange := nil;
    T.ChkMouse.Checked := M;
    T.ChkKeyboard.Checked := K;
    T.ChkMouse.OnChange := @InputChange;
    T.ChkKeyboard.OnChange := @InputChange;
  end;
  T.BtnPause.Enabled := S.State in [kssActive, kssPaused];
  if S.State = kssWaitingForApproval then
    T.Viewer.Message := _('In attesa che l''utente del computer remoto approvi la richiesta...')
  else if S.State = kssReconnecting then
    T.Viewer.Message := _('Connessione persa: riconnessione in corso...')
  else if S.State in [kssConnecting, kssAuthenticating] then
    T.Viewer.Message := _('Connessione in corso...')
  else
    T.Viewer.Message := '';
  UpdateMonitors(T);
end;

procedure TClientPanel.DoConnect(const ATypedId: string; AMode: TKRSessionMode; AViewOnly: Boolean);
var
  P: TKRPermissions;
  S: TKRClientSession;
  Pwd, AId: string;
begin
  // "kr-560-805-644", "560 805 644"... -> "KR-560-805-644" (the server
  // distinguishes upper and lower case)
  AId := KRNormalizeDeviceId(ATypedId);
  if AId = '' then AId := Trim(ATypedId);
  if AId = '' then Exit;
  if CbTarget.Text <> AId then CbTarget.Text := AId;
  if not EnsureStarted then Exit;
  if not FHasCredentials and not FConfig.AllowInsecureDevelopment and (FSelfTestFile = '') then
  begin
    Pages.ActivePage := TabWelcome;
    if PnlEnroll.Visible then
      MessageDlg(_('Per dare assistenza serve l''abilitazione dell''amministratore: usa il pulsante ' +
        '"Richiedi l''abilitazione" nella scheda Inizio.'), mtInformation, [mbOK], 0)
    else
      MessageDlg(_('Per dare assistenza servono il certificato e la chiave di operatore ' +
        '(chiedili all''amministratore di Korg Remote).'), mtInformation, [mbOK], 0);
    Exit;
  end;
  if not FManager.Registered then
  begin
    // just started: connect as soon as the registration is done (SlowTick)
    FPendingConnect := True;
    LblServer.Caption := _('Connessione al server in corso: la sessione partirà appena possibile');
    Exit;
  end;
  if AViewOnly then P := [krpViewScreen]
  else P := [krpViewScreen, krpControlMouse, krpControlKeyboard, krpFileTransfer];
  if AMode = ksmAttended then
  begin
    Pwd := Trim(EdAccessPwd.Text);
    if (Pwd = '') and (FSelfTestFile = '') then
    begin
      MessageDlg(_('Scrivi la password che il computer da assistere mostra nella scheda ' +
        '"Ricevi assistenza".'), mtInformation, [mbOK], 0);
      EdAccessPwd.SetFocus;
      Exit;
    end;
  end
  else
    Pwd := '';
  try
    S := FManager.Connect(AId, AMode, P, Pwd);
  except
    on E: Exception do
    begin
      MessageDlg(_(E.Message), mtWarning, [mbOK], 0);
      Exit;
    end;
  end;
  if TabOf(S) = nil then NewTab(S);
  AddRecent(AId);
end;

procedure TClientPanel.SetFullScreen(T: TSessionTab; AOn: Boolean);
begin
  if AOn then
  begin
    FFullScreenTab := T;
    PnlLeft.Visible := False;
    Pages.ShowTabs := False;
    T.Toolbar.Visible := False;
    T.LblStatus.Visible := False;
    if Assigned(FOnFullScreen) then FOnFullScreen(True);
    if T.Viewer.CanFocus then T.Viewer.SetFocus;
    // on Windows the change of border recreates the window: focus again later
    Application.QueueAsyncCall(@FocusViewerAsync, 0);
    // the exit bar is visible for a few seconds, then at the top edge
    FFullBarUntil := GetTickCount64 + 4000;
    FullTick(nil);
    FFullTimer.Enabled := True;
  end
  else
  begin
    FFullScreenTab := nil;
    FFullTimer.Enabled := False;
    FFullBar.Visible := False;
    if Assigned(FOnFullScreen) then FOnFullScreen(False);
    PnlLeft.Visible := True;
    Pages.ShowTabs := True;
    T.Toolbar.Visible := True;
    T.LblStatus.Visible := True;
  end;
end;

{ --- bridge (main thread) --- }

procedure TClientPanel.UiAdded(S: TKRSession);
begin
  if not S.IsHost and (TabOf(S) = nil) then
    NewTab(TKRClientSession(S));
end;

procedure TClientPanel.UiState(S: TKRSession; AOld, ANew: TKRSessionState);
var
  T: TSessionTab;
begin
  T := TabOf(S);
  if Assigned(T) then UpdateTab(T);
end;

procedure TClientPanel.UiFinished(S: TKRSession);
var
  T: TSessionTab;
begin
  T := TabOf(S);
  if Assigned(T) then
  begin
    T.FinalText := _('Sessione chiusa: ') + KRUIReasonText(S.CloseReason);
    if S.CloseDetail <> '' then T.FinalText := T.FinalText + ' (' + _(S.CloseDetail) + ')';
    if T = FFullScreenTab then SetFullScreen(T, False);
    T.Viewer.SetSession(nil);   // keeps the last image
    T.Viewer.Message := T.FinalText;
    T.Viewer.Invalidate;
    if Assigned(T.Files) then T.Files.SessionGone;
    T.Session := nil;
    T.BtnFiles.Enabled := Assigned(T.Files);   // the list of the copies stays readable
    T.BtnKeys.Enabled := False;
    T.BtnClose.Caption := _('Chiudi scheda');
    T.ChkMouse.Enabled := False;
    T.ChkKeyboard.Enabled := False;
    T.BtnPause.Enabled := False;
    T.BtnRefresh.Enabled := False;
    T.CbMonitor.Enabled := False;
    T.CbQuality.Enabled := False;
    T.SpFps.Enabled := False;
    UpdateTab(T);
    if FSelfTestFile <> '' then
    begin
      Writeln('SELFTEST FAILED: ', T.FinalText);
      ExitCode := 1;
      Application.Terminate;
    end
    else if S.CloseReason = kcrWrongPassword then
    begin
      EdAccessPwd.SelectAll;
      if EdAccessPwd.CanFocus then EdAccessPwd.SetFocus;
      if Assigned(FOnBalloon) then FOnBalloon(_('Password di accesso errata'));
    end;
  end;
  FManager.ReleaseSession(S); // S must not be used after this line
end;

procedure TClientPanel.UiLog(const T: string);
begin
  if FSelfTestFile <> '' then Writeln(T);
end;

procedure TClientPanel.UiRegistration;
begin
  if not Assigned(FManager) then Exit;
  if FManager.Registered then
  begin
    LblServer.Caption := _('Connesso al server (') + FManager.NetworkId + ')';
    LblServer.Font.Color := clGreen;
  end
  else
  begin
    LblServer.Caption := _('Connessione al server in corso...');
    LblServer.Font.Color := clMaroon;
  end;
end;

{ --- actions --- }

procedure TClientPanel.ConnectClick(Sender: TObject);
var
  M: TKRSessionMode;
begin
  if RbUnattended.Checked then M := ksmUnattended else M := ksmAttended;
  DoConnect(Trim(CbTarget.Text), M, ChkViewOnly.Checked);
end;

procedure TClientPanel.ModeClick(Sender: TObject);
begin
  // the access password is only for the attended sessions
  EdAccessPwd.Enabled := not RbUnattended.Checked;
  LblAccessPwd.Enabled := EdAccessPwd.Enabled;
end;

procedure TClientPanel.ListDblClick(Sender: TObject);
var
  S: string;
  P: Integer;
begin
  if TListBox(Sender).ItemIndex < 0 then Exit;
  S := TListBox(Sender).Items[TListBox(Sender).ItemIndex];
  P := Pos(' = ', S);
  if P > 0 then S := Copy(S, P + 3, MaxInt);
  CbTarget.Text := S;
  ConnectClick(nil);
end;

procedure TClientPanel.AddDeviceClick(Sender: TObject);
var
  ItemName: string;
  Ini: TIniFile;
begin
  if Trim(CbTarget.Text) = '' then Exit;
  ItemName := InputBox(_('Salva computer'), _('Nome per ') + Trim(CbTarget.Text) + ':', '');
  if Trim(ItemName) = '' then Exit;
  Ini := TIniFile.Create(FConfigFile);
  try
    Ini.WriteString('Devices', StringReplace(Trim(ItemName), '=', '-', [rfReplaceAll]), Trim(CbTarget.Text));
  finally
    Ini.Free;
  end;
  LoadLists;
end;

procedure TClientPanel.DelDeviceClick(Sender: TObject);
var
  S: string;
  Ini: TIniFile;
begin
  if LbDevices.ItemIndex < 0 then Exit;
  S := LbDevices.Items[LbDevices.ItemIndex];
  S := Copy(S, 1, Pos(' = ', S) - 1);
  Ini := TIniFile.Create(FConfigFile);
  try
    Ini.DeleteKey('Devices', S);
  finally
    Ini.Free;
  end;
  LoadLists;
end;

procedure TClientPanel.MonitorChange(Sender: TObject);
var
  T: TSessionTab;
  I: Integer;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) or not Assigned(T.Session) then Exit;
  I := T.CbMonitor.ItemIndex;
  if (I <= 0) or (I > Length(T.MonitorIds)) then
    T.Session.SelectMonitors([])
  else
    T.Session.SelectMonitors([T.MonitorIds[I - 1]]);
  T.Viewer.SetFocus;
end;

procedure TClientPanel.QualityChange(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) or not Assigned(T.Session) then Exit;
  T.Session.SetQuality(TKRQualityProfile(T.CbQuality.ItemIndex), T.SpFps.Value);
end;

procedure TClientPanel.InputChange(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) or not Assigned(T.Session) then Exit;
  T.Session.SetInputEnabled(T.ChkMouse.Checked, T.ChkKeyboard.Checked);
end;

procedure TClientPanel.PauseClick(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) or not Assigned(T.Session) then Exit;
  T.Paused := not T.Paused;
  if T.Paused then
  begin
    T.Session.PauseControl;
    T.BtnPause.Caption := _('Riprendi');
  end
  else
  begin
    T.Session.ResumeControl;
    T.BtnPause.Caption := _('Pausa');
  end;
end;

procedure TClientPanel.FullClick(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if Assigned(T) then SetFullScreen(T, True);
end;

procedure TClientPanel.ViewerFullScreen(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if Assigned(T) then SetFullScreen(T, FFullScreenTab <> T);
end;

procedure TClientPanel.FullExitClick(Sender: TObject);
begin
  if Assigned(FFullScreenTab) then SetFullScreen(FFullScreenTab, False);
end;

procedure TClientPanel.FullDisconnectClick(Sender: TObject);
var
  T: TSessionTab;
begin
  T := FFullScreenTab;
  if not Assigned(T) then Exit;
  SetFullScreen(T, False);
  CloseTabClick(T.BtnClose);
end;

procedure TClientPanel.FocusViewerAsync(Data: PtrInt);
begin
  if Assigned(FFullScreenTab) and FFullScreenTab.Viewer.CanFocus then
    FFullScreenTab.Viewer.SetFocus;
end;

{ Full screen: the bar appears when the mouse touches the top edge and stays
  while the mouse is on it (plus a short delay). }
procedure TClientPanel.FullTick(Sender: TObject);
var
  P: TPoint;
  Now: QWord;
  Over: Boolean;
begin
  if not Assigned(FFullScreenTab) then
  begin
    FFullTimer.Enabled := False;
    FFullBar.Visible := False;
    Exit;
  end;
  Now := GetTickCount64;
  P := ScreenToClient(Mouse.CursorPos);
  Over := FFullBar.Visible and PtInRect(FFullBar.BoundsRect, P);
  if (P.Y <= Scale96ToFont(3)) and (P.X >= 0) and (P.X < ClientWidth) then
    FFullBarUntil := Now + 2500
  else if Over and (FFullBarUntil < Now + 1500) then
    FFullBarUntil := Now + 1500;
  if Now < FFullBarUntil then
  begin
    FFullBar.Left := (ClientWidth - FFullBar.Width) div 2;
    FFullBar.Top := 0;
    if not FFullBar.Visible then
    begin
      FFullBar.Visible := True;
      FFullBar.BringToFront;
    end;
  end
  else if FFullBar.Visible then
  begin
    FFullBar.Visible := False;
    if FFullScreenTab.Viewer.CanFocus then FFullScreenTab.Viewer.SetFocus;
  end;
end;

procedure TClientPanel.ViewChange(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) then Exit;
  T.Viewer.ZoomActual := T.CbView.ItemIndex = 1;
  if T.Viewer.CanFocus then T.Viewer.SetFocus;
end;

procedure TClientPanel.ChatClick(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) then Exit;
  T.PnlChat.Visible := not T.PnlChat.Visible;
  if T.PnlChat.Visible then
  begin
    UpdateChat(T);
    if T.EdChat.CanFocus then T.EdChat.SetFocus;
  end;
end;

procedure TClientPanel.ChatKeyPress(Sender: TObject; var Key: Char);
begin
  if Key = #13 then
  begin
    Key := #0;
    SendChatClick(Sender);
  end;
end;

procedure TClientPanel.SendChatClick(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) or (Trim(T.EdChat.Text) = '') then Exit;
  if not Assigned(T.Session) or not T.Session.ChatAvailable then
  begin
    T.MemoChat.Lines.Add(_('(messaggio non inviato: il computer remoto non è collegato o non ha la chat)'));
    Exit;
  end;
  if T.Session.SendChatText(T.EdChat.Text) then
    T.EdChat.Text := '';
  UpdateChat(T);
end;

procedure TClientPanel.UpdateChat(T: TSessionTab);
var
  L: TKRChatLines;
  I: Integer;
  Incoming: Boolean;
begin
  if not Assigned(T.Session) then Exit;
  L := T.Session.Chat.Since(T.ChatSerial);
  if Length(L) = 0 then Exit;
  Incoming := False;
  T.MemoChat.Lines.BeginUpdate;
  try
    for I := 0 to High(L) do
    begin
      T.MemoChat.Lines.Add(Format('[%s] %s: %s', [FormatDateTime('hh:nn', L[I].At),
        IfThen(L[I].Mine, _('io'), L[I].From), StringReplace(L[I].Text, #10, sLineBreak + '    ', [rfReplaceAll])]));
      T.ChatSerial := L[I].Serial;
      if not L[I].Mine then Incoming := True;
    end;
  finally
    T.MemoChat.Lines.EndUpdate;
  end;
  T.MemoChat.SelStart := Length(T.MemoChat.Text);
  if Incoming and not T.PnlChat.Visible then
  begin
    // a message from the remote computer: the chat opens by itself
    T.PnlChat.Visible := True;
    if Assigned(FOnBalloon) and not Application.Active then
      FOnBalloon(_('Messaggio da ') + L[High(L)].From + ': ' + L[High(L)].Text);
  end;
end;

{ --- files and key combinations --- }

procedure TClientPanel.Notify(T: TSessionTab; const AText: string);
begin
  T.Notice := AText;
  T.NoticeUntil := GetTickCount64 + 6000;
  T.LblStatus.Caption := AText;
end;

procedure TClientPanel.FilesClick(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) then T := FFullScreenTab;       // button of the full screen bar
  if not Assigned(T) then Exit;
  if not Assigned(T.Files) then
  begin
    if not Assigned(T.Session) then Exit;
    if not T.Session.FilesAvailable then
    begin
      Notify(T, _('Il computer remoto non permette la copia di file in questa sessione.'));
      Exit;
    end;
    T.Files := TFormFiles.CreateFor(T, T.Session.Files, T.Caption);
  end;
  T.Files.Show;
  T.Files.BringToFront;
end;

procedure TClientPanel.DropFiles(const ANames: array of string);
var
  T: TSessionTab;
  I: Integer;
begin
  if not (Pages.ActivePage is TSessionTab) then Exit;
  T := TSessionTab(Pages.ActivePage);
  if not Assigned(T.Session) then Exit;
  if not T.Session.FilesAvailable then
  begin
    Notify(T, _('Il computer remoto non permette la copia di file in questa sessione.'));
    Exit;
  end;
  for I := 0 to High(ANames) do
    T.Session.Files.Upload(ANames[I], '', kfcKeepBoth);
  Notify(T, Format(_('Invio di %d elementi sul desktop del computer remoto...'), [Length(ANames)]));
end;

{ What the system calls the combination, for who does not know it. }
function ShortcutPurpose(S: TKRShortcut): string;
begin
  case S of
    kscCtrlAltDel:    Result := _('schermata di sicurezza');
    kscCtrlShiftEsc:  Result := _('Gestione attività');
    kscCtrlEsc, kscWin: Result := _('menu Start');
    kscAltTab:        Result := _('cambia finestra');
    kscAltF4:         Result := _('chiudi la finestra');
    kscAltF2, kscWinR: Result := _('esegui un comando');
    kscWinD:          Result := _('mostra il desktop');
    kscWinE:          Result := _('esplora i file');
    kscWinL:          Result := _('blocca il computer');
    kscWinTab:        Result := _('attività aperte');
    kscPrintScreen:   Result := _('copia lo schermo');
    kscAltPrintScreen: Result := _('copia la finestra');
  else
    Result := '';
  end;
end;

procedure TClientPanel.KeysClick(Sender: TObject);
var
  T: TSessionTab;
  S: TKRShortcut;
  L: TKRShortcutList;
  MI: TMenuItem;
  P: TPoint;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) then T := FFullScreenTab;
  if not Assigned(T) or not Assigned(T.Session) then Exit;
  L := T.Session.ShortcutsAvailable;
  FKeysMenu.Items.Clear;
  for S in L.Enabled do
  begin
    MI := TMenuItem.Create(FKeysMenu);
    MI.Caption := _(KRShortcutCaption(S)) + '   –   ' + ShortcutPurpose(S);
    MI.Tag := Ord(S);
    MI.OnClick := @KeyItemClick;
    FKeysMenu.Items.Add(MI);
  end;
  if FKeysMenu.Items.Count = 0 then
  begin
    MI := TMenuItem.Create(FKeysMenu);
    MI.Caption := _('Nessuna combinazione abilitata');
    MI.Enabled := False;
    FKeysMenu.Items.Add(MI);
  end;
  FKeysMenu.Tag := PtrInt(T);
  P := TControl(Sender).ClientToScreen(Point(0, TControl(Sender).Height));
  FKeysMenu.PopUp(P.X, P.Y);
end;

procedure TClientPanel.KeyItemClick(Sender: TObject);
var
  T: TSessionTab;
  S: TKRShortcut;
  Q: string;

  { the tab may be gone while the menu or the question was open }
  function StillThere: Boolean;
  var
    J: Integer;
  begin
    Result := False;
    for J := 0 to Pages.PageCount - 1 do
      if PtrInt(Pages.Pages[J]) = PtrInt(T) then Exit(Assigned(T.Session));
  end;

begin
  T := TSessionTab(Pointer(FKeysMenu.Tag));
  if not StillThere then Exit;
  S := TKRShortcut(TMenuItem(Sender).Tag);
  Q := '';
  if T.Session.ShortcutsAvailable.SecureDesktop then
    case S of
      kscCtrlAltDel:
        Q := _('Sul computer remoto si aprirà la schermata di sicurezza di Windows: da qui non si vede e non si ' +
          'può usare, quindi serve una persona davanti a quel computer.') + LineEnding + LineEnding +
          _('Per aprire Gestione attività usa invece Ctrl+Shift+Esc.') + LineEnding + LineEnding +
          _('Inviare comunque?');
      kscWinL:
        Q := _('Il computer remoto verrà bloccato: per sbloccarlo una persona dovrà scrivere la password davanti a ' +
          'quel computer.') + LineEnding + LineEnding + _('Inviare comunque?');
    end;
  if (Q <> '') and (MessageDlg(Q, mtWarning, [mbYes, mbNo], 0) <> mrYes) then Exit;
  if not StillThere then Exit;
  if not T.Session.SendShortcut(S) then
    Notify(T, _('Combinazione non inviata: il controllo della tastiera non è attivo.'));
  if T.Viewer.CanFocus then T.Viewer.SetFocus;
end;

{ Buttons, outcome of the combinations, progress of the copies. }
procedure TClientPanel.UpdateExtras(T: TSessionTab);
var
  M: TKRShortcutMsg;
  N: QWord;
  It: TKRFileItems;
  I: Integer;
  Txt: string;
begin
  T.BtnFiles.Enabled := T.Session.FilesAvailable or Assigned(T.Files);
  T.BtnKeys.Enabled := (T.Session.State = kssActive) and
    (krpControlKeyboard in T.Session.Granted) and (T.Session.ShortcutsAvailable.Enabled <> []);
  N := T.Session.ShortcutOutcome(M);
  if N <> T.KeysSerial then
  begin
    T.KeysSerial := N;
    Txt := _(KRShortcutCaption(M.Shortcut)) + ': ';
    case M.Outcome of
      ksrSent:        Txt := Txt + _('inviato');
      ksrNotAllowed:  Txt := Txt + _('non permesso in questa sessione');
      ksrDisabled:    Txt := Txt + _('disabilitato dall''amministratore');
      ksrUnavailable: Txt := Txt + _('su quel computer manca il servizio di Korg Remote per Ctrl+Alt+Canc ' +
        '(scheda Configurazione, «Attiva Ctrl+Alt+Canc»)');
    else
      Txt := Txt + _('non riuscito');
    end;
    Notify(T, Txt);
  end;
  // copies running: shown also without the window; the end stays a while
  It := T.Session.Files.Items;
  N := T.Session.Files.FinishedCount;
  if (N <> T.FilesFinished) and (Length(It) > 0) then
  begin
    for I := High(It) downto 0 do
      if KRFileItemFinished(It[I].State) then
      begin
        Notify(T, KRFileItemText(It[I]));
        Break;
      end;
    if (T.Files = nil) or not T.Files.Visible then
      if Assigned(FOnBalloon) and not T.Session.Files.Busy then FOnBalloon(T.Notice);
  end
  else if (T.Notice = '') and T.Session.Files.Busy then
    for I := 0 to High(It) do
      if It[I].State in [kfiPreparing, kfiCopying] then
      begin
        T.LblStatus.Caption := KRFileItemText(It[I]) + '      ' + T.LblStatus.Caption;
        Break;
      end;
  T.FilesFinished := N;
end;

procedure TClientPanel.RefreshClick(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if Assigned(T) and Assigned(T.Session) then T.Session.RequestKeyFrame;
end;

procedure TClientPanel.CloseTabClick(Sender: TObject);
var
  T: TSessionTab;
begin
  T := TabFromSender(Sender);
  if not Assigned(T) then Exit;
  if Assigned(T.Session) then
    T.Session.Close(kcrLocalClose, '', True) // the tab stays until UiFinished
  else
    T.Free;
end;

procedure TClientPanel.FastTick(Sender: TObject);
var
  T: TTabSheet;
begin
  T := Pages.ActivePage;
  if (T is TSessionTab) and Assigned(TSessionTab(T).Session) then
  begin
    TSessionTab(T).Viewer.UpdateFromSession;
    UpdateChat(TSessionTab(T));
  end;
end;

procedure TClientPanel.SlowTick(Sender: TObject);
var
  I: Integer;
begin
  FastTimer.Enabled := Assigned(FManager);
  EnrollStep;
  for I := 0 to Pages.PageCount - 1 do
    if Pages.Pages[I] is TSessionTab then
    begin
      UpdateTab(TSessionTab(Pages.Pages[I]));
      UpdateChat(TSessionTab(Pages.Pages[I]));
    end;
  // --connect: as soon as the registration is done
  if FPendingConnect and Assigned(FManager) and FManager.Registered then
  begin
    FPendingConnect := False;
    ConnectClick(nil);
  end;
  if FSelfTestFile <> '' then SelfTestStep;
end;

{ --selftest-send=<file or folder>,<remote folder>
  --selftest-receive=<remote file>,<folder>
  --selftest-keys=<name of a combination>
  True when nothing is (or is still) to be done. }
function TClientPanel.SelfTestExtra(T: TSessionTab): Boolean;
var
  P: TStringArray;
  K: TKRShortcuts;
  S: TKRShortcut;
  M: TKRShortcutMsg;
  It: TKRFileItem;
  Send, Receive, Keys: string;
begin
  Send := KRUIParam('selftest-send');
  Receive := KRUIParam('selftest-receive');
  Keys := KRUIParam('selftest-keys');
  Result := (Send + Receive + Keys = '') or (FSelfTestExtra = 2);
  if Result then Exit;
  if FSelfTestExtra = 0 then
  begin
    if (Send + Receive <> '') and not T.Session.FilesAvailable then Exit;
    if (Keys <> '') and (T.Session.ShortcutsAvailable.Enabled = []) then Exit;
    FSelfTestExtra := 1;
    P := Send.Split(',');
    if Length(P) = 2 then T.Session.Files.Upload(P[0], P[1], kfcKeepBoth);
    P := Receive.Split(',');
    if Length(P) = 2 then T.Session.Files.Download(P[0], False, P[1], kfcKeepBoth);
    K := KRShortcutsFromText(Keys);
    for S in K do
      if not T.Session.SendShortcut(S) then Writeln('SELFTEST KEYS: ', KRShortcutName(S), ' not enabled');
    Exit;
  end;
  if T.Session.Files.Busy then Exit;
  K := KRShortcutsFromText(Keys) * T.Session.ShortcutsAvailable.Enabled;
  if (K <> []) and (T.Session.ShortcutOutcome(M) = 0) then Exit;
  for It in T.Session.Files.Items do
    Writeln('SELFTEST FILE: ', It.Name, ' state ', Ord(It.State), ' (', KRFileStatusName(It.Status), ') -> ', It.ResultPath);
  if K <> [] then Writeln('SELFTEST KEYS: ', KRShortcutName(M.Shortcut), ' outcome ', Ord(M.Outcome));
  FSelfTestExtra := 2;
  Result := True;
end;

procedure TClientPanel.SelfTestStep;
var
  I: Integer;
  T: TSessionTab;
  St: TKRSessionStats;
  Sz: TPoint;
  Parts: TStringArray;
begin
  if GetTickCount64 - FSelfTestStart > 60000 then
  begin
    Writeln('SELFTEST FAILED: timeout');
    ExitCode := 1;
    Application.Terminate;
    Exit;
  end;
  for I := 0 to Pages.PageCount - 1 do
    if Pages.Pages[I] is TSessionTab then
    begin
      T := TSessionTab(Pages.Pages[I]);
      if not Assigned(T.Session) or (T.Session.State <> kssActive) then Continue;
      T.Viewer.UpdateFromSession;
      St := T.Session.GetStats;
      Sz := T.Viewer.ImageSize;
      if (St.FramesCompleted >= 3) and (Sz.X > 0) and (St.RttMs >= 0) and
         (FSelfTestInput <> '') and (FSelfTestInputAt = 0) then
      begin
        Parts := FSelfTestInput.Split(',');
        if (Length(Parts) < 3) or not Assigned(T.Session.InputSender) or
           not ([krpControlMouse, krpControlKeyboard] <= T.Session.Granted) then
        begin
          Writeln('SELFTEST FAILED: input not possible (granted ',
            KRPermissionsToText(T.Session.Granted), ')');
          ExitCode := 1;
          Application.Terminate;
          Exit;
        end;
        T.Session.InputSender.Click(kmbLeft, StrToInt(Parts[0]), StrToInt(Parts[1]));
        T.Session.InputSender.SendText(UTF8String(Parts[2]));
        T.Session.InputSender.Flush;
        FSelfTestInputAt := GetTickCount64;
        Writeln(Format('SELFTEST INPUT: click %s,%s text "%s"', [Parts[0], Parts[1], Parts[2]]));
        Exit;
      end;
      if (FSelfTestInputAt > 0) and (GetTickCount64 - FSelfTestInputAt < 2000) then Exit;
      if not SelfTestExtra(T) then Exit;
      if (St.FramesCompleted >= 3) and (Sz.X > 0) and (St.RttMs >= 0) then
      begin
        T.Viewer.SaveImage(FSelfTestFile);
        Writeln(Format('SELFTEST OK: desktop %dx%d, %d monitor(s), frames %d, RTT %d ms, %s, ' +
          'bytes in %d, decode %.1f ms, cursor %d,%d shape %s',
          [Sz.X, Sz.Y, Length(T.Session.Monitors), St.FramesCompleted, St.RttMs,
           KRUITransportText(St.Transport), St.BytesIn, St.DecodeMs, T.Session.Cursor.X,
           T.Session.Cursor.Y, BoolToStr(T.Session.Cursor.HasShape, 'yes', 'no')]));
        FSelfTestFile := '';
        T.Session.Close(kcrLocalClose, 'selftest done', True);
        Application.Terminate;
        Exit;
      end;
    end;
end;

end.
