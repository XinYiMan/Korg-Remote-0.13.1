{ KorgRemoteAdmin - administration console of the company.

  * Autorità: the company CA (TKRAuthority, same code as KorgRemoteCA).
  * Computer / Operatori: certificates issued, new certificates from the
    public keys the computers (device.pub) and operators produce, revocation.
  * Policy: rules "which operators / roles, on which computers, with which
    permissions, attended / unattended", signed by the CA.
  * Pubblicazione: revocation list and policy copied into the directory the
    rendezvous watches; the rendezvous verifies and announces them.
  * Server: computers online and installed versions (online.json), relay
    statistics, server audit.
  * Registri: audit files exported by the computers (JSON lines), filtered.

  Command line: --config=<file>, --check (opens the CA with KR_CA_PASSWORD,
  prints a summary and exits: used by the automated checks). }
unit uAdminMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Graphics, Dialogs, Grids,
  IniFiles, Spin, DateUtils, StrUtils, Math,
  KRTypes, KRAudit, KRCrypto, KRCertificates, KRKeyStore, KRPolicy, KRAuthority, KRUIShared, KRUICredits, KRLang, KRUILang;

type
  TFormAdmin = class(TForm)
  private
    FConfigFile: string;
    FAuthority: TKRAuthority;
    { widgets }
    Pages: TPageControl;
    EdCaDir, EdPublishDir, EdStatusDir: TEdit;
    LblCa, LblPublish: TLabel;
    LvDevices, LvOperators, LvOnline, LvLog: TListView;
    GridPolicy: TStringGrid;
    MemoServer: TMemo;
    EdFilter: TEdit;
    FLogLines: TStringList;
    procedure BuildUi;
    procedure LoadSettings;
    procedure SaveSettings;
    function NeedCa: Boolean;
    procedure RefreshCertificates;
    procedure LoadPolicyGrid;
    procedure RefreshServer;
    procedure ApplyLogFilter;
    function AskPassword(const ACaption: string; AConfirm: Boolean; out APassword: string): Boolean;
    function SelectedSerial(LV: TListView): QWord;
    { actions }
    procedure OpenCaClick(Sender: TObject);
    procedure NewCaClick(Sender: TObject);
    procedure IssueDeviceClick(Sender: TObject);
    procedure IssueOperatorClick(Sender: TObject);
    procedure OperatorKeyClick(Sender: TObject);
    procedure RevokeClick(Sender: TObject);
    procedure AddRuleClick(Sender: TObject);
    procedure DelRuleClick(Sender: TObject);
    procedure SignPolicyClick(Sender: TObject);
    procedure CrlClick(Sender: TObject);
    procedure PublishClick(Sender: TObject);
    procedure ServerRefreshClick(Sender: TObject);
    procedure OpenLogClick(Sender: TObject);
    procedure FilterChange(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    { --check: returns the exit code }
    function RunCheck: Integer;
  end;

var
  FormAdmin: TFormAdmin;

implementation

const
  POLICY_COLS: array[0..7] of string = ('Computer (ID o *)', 'Operatore (ID, role:..., *)',
    'Vedere', 'Mouse', 'Tastiera', 'File', 'Presidiata', 'Non presidiata');

constructor TFormAdmin.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  KRUIFitOnShow(Self);
  FLogLines := TStringList.Create;
  OnDestroy := @FormDestroy;
  FConfigFile := KRUIConfigFile('admin');
  BuildUi;
  LoadSettings;
end;

procedure TFormAdmin.FormDestroy(Sender: TObject);
begin
  SaveSettings;
  FAuthority.Free;   // wipes the CA private key
  FLogLines.Free;
end;

{ --- UI --- }

procedure TFormAdmin.BuildUi;
var
  T: TTabSheet;
  P: TPanel;
  Y: Integer;
  C: TGridColumn;
  I: Integer;

  function Lbl(AParent: TWinControl; const S: string; X, AY: Integer): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Parent := AParent;
    Result.Caption := S;
    Result.Left := X;
    Result.Top := AY + 4;
  end;

  function Edit(AParent: TWinControl; X, AY, W: Integer): TEdit;
  begin
    Result := TEdit.Create(Self);
    Result.Parent := AParent;
    Result.SetBounds(X, AY, W, 26);
  end;

  function Btn(AParent: TWinControl; const S: string; X, AY, W: Integer; H: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := AParent;
    Result.Caption := S;
    Result.SetBounds(X, AY, W, 30);
    Result.OnClick := H;
  end;

  function Bar(AParent: TWinControl): TPanel;
  begin
    Result := TPanel.Create(Self);
    Result.Parent := AParent;
    Result.Align := alBottom;
    Result.Height := 46;
    Result.BevelOuter := bvNone;
  end;

  function List(AParent: TWinControl; const Cols: array of string; const Widths: array of Integer): TListView;
  var
    J: Integer;
  begin
    Result := TListView.Create(Self);
    Result.Parent := AParent;
    Result.Align := alClient;
    Result.ViewStyle := vsReport;
    Result.ReadOnly := True;
    Result.RowSelect := True;
    for J := 0 to High(Cols) do
      with Result.Columns.Add do
      begin
        Caption := Cols[J];
        Width := Widths[J];
      end;
  end;

begin
  Caption := _('Korg Remote - Amministrazione');
  Width := 1100;
  Height := 700;
  Position := poScreenCenter;
  Pages := TPageControl.Create(Self);
  Pages.Parent := Self;
  Pages.Align := alClient;

  { Autorità }
  T := Pages.AddTabSheet;
  T.Caption := _('Autorità');
  Y := 16;
  Lbl(T, _('Cartella della CA:'), 16, Y);
  EdCaDir := Edit(T, 200, Y, 520);
  Btn(T, _('Apri (password)'), 730, Y - 2, 150, @OpenCaClick);
  Btn(T, _('Crea nuova CA...'), 890, Y - 2, 150, @NewCaClick);
  Inc(Y, 44);
  LblCa := Lbl(T, _('CA non aperta'), 16, Y);
  LblCa.Font.Style := [fsBold];
  Inc(Y, 32);
  with TMemo.Create(Self) do
  begin
    Parent := T;
    SetBounds(16, Y, 1020, 300);
    ReadOnly := True;
    Lines.Add(_('La chiave privata della CA (ca.key, cifrata con la password) deve restare su questo computer, con una ' +
      'copia di sicurezza offline. ca.pub va distribuita a computer, operatori e server rendezvous.'));
    Lines.Add('');
    Lines.Add(_('Procedura: con la configurazione automatica (KorgRemoteServerConfig) i computer chiedono da soli il ' +
      'certificato. Altrimenti: i computer creano la propria chiave al primo avvio di KorgRemote (device.pub nella ' +
      'cartella dei dati: C:\korgremote su Windows, ~/.config/korgremote su Linux); gli operatori con "Genera ' +
      'chiave operatore". Qui si certificano solo le chiavi PUBBLICHE: le chiavi private non lasciano mai il ' +
      'computer o l''operatore che le possiede.'));
  end;

  { Computer }
  T := Pages.AddTabSheet;
  T.Caption := _('Computer');
  P := Bar(T);
  Btn(P, _('Certifica computer (device.pub)...'), 8, 8, 260, @IssueDeviceClick);
  Btn(P, _('Revoca'), 276, 8, 120, @RevokeClick).Tag := 1;
  LvDevices := List(T, [_('Seriale'), 'ID', _('Nome'), _('Scadenza'), _('Stato')], [70, 160, 300, 120, 120]);

  { Operatori }
  T := Pages.AddTabSheet;
  T.Caption := _('Operatori');
  P := Bar(T);
  Btn(P, _('Genera chiave operatore...'), 8, 8, 220, @OperatorKeyClick);
  Btn(P, _('Certifica operatore...'), 236, 8, 200, @IssueOperatorClick);
  Btn(P, _('Revoca'), 444, 8, 120, @RevokeClick).Tag := 2;
  LvOperators := List(T, [_('Seriale'), 'ID', _('Nome'), _('Ruolo'), _('Scadenza'), _('Stato')], [70, 160, 260, 140, 120, 120]);

  { Policy }
  T := Pages.AddTabSheet;
  T.Caption := _('Policy');
  P := Bar(T);
  Btn(P, _('Aggiungi regola'), 8, 8, 150, @AddRuleClick);
  Btn(P, _('Rimuovi regola'), 166, 8, 150, @DelRuleClick);
  Btn(P, _('Firma la policy'), 324, 8, 160, @SignPolicyClick);
  with TLabel.Create(Self) do
  begin
    Parent := P;
    Left := 500;
    Top := 14;
    Caption := _('Nessuna regola che consenta l''accesso = accesso negato (se la policy esiste).');
  end;
  GridPolicy := TStringGrid.Create(Self);
  GridPolicy.Parent := T;
  GridPolicy.Align := alClient;
  GridPolicy.Options := GridPolicy.Options + [goEditing, goRowSelect] - [goRowSelect];
  GridPolicy.FixedCols := 0;
  GridPolicy.RowCount := 1;
  for I := 0 to High(POLICY_COLS) do
  begin
    C := GridPolicy.Columns.Add;
    C.Title.Caption := _(POLICY_COLS[I]);
    if I >= 2 then
    begin
      C.ButtonStyle := cbsCheckboxColumn;
      if I >= 6 then C.Width := 140 else C.Width := 80;
    end
    else
      C.Width := 230;
  end;

  { Pubblicazione }
  T := Pages.AddTabSheet;
  T.Caption := _('Pubblicazione');
  Y := 16;
  Lbl(T, _('Cartella osservata dal rendezvous:'), 16, Y);
  EdPublishDir := Edit(T, 260, Y, 560);
  Inc(Y, 44);
  Btn(T, _('Genera lista di revoca'), 16, Y, 220, @CrlClick);
  Btn(T, _('Pubblica revoca e policy'), 246, Y, 220, @PublishClick);
  Inc(Y, 44);
  LblPublish := Lbl(T, '', 16, Y);

  { Server }
  T := Pages.AddTabSheet;
  T.Caption := _('Server');
  P := TPanel.Create(Self);
  P.Parent := T;
  P.Align := alTop;
  P.Height := 46;
  P.BevelOuter := bvNone;
  Lbl(P, _('Cartella di stato dei server:'), 8, 10);
  EdStatusDir := Edit(P, 220, 10, 520);
  Btn(P, _('Aggiorna'), 750, 8, 120, @ServerRefreshClick);
  MemoServer := TMemo.Create(Self);
  MemoServer.Parent := T;
  MemoServer.Align := alBottom;
  MemoServer.Height := 220;
  MemoServer.ReadOnly := True;
  MemoServer.ScrollBars := ssAutoBoth;
  LvOnline := List(T, ['ID', _('Versione'), _('Certificato')], [240, 140, 120]);

  { Registri }
  T := Pages.AddTabSheet;
  T.Caption := _('Registri');
  P := TPanel.Create(Self);
  P.Parent := T;
  P.Align := alTop;
  P.Height := 46;
  P.BevelOuter := bvNone;
  Btn(P, _('Apri file di audit...'), 8, 8, 180, @OpenLogClick);
  Lbl(P, _('Filtro:'), 200, 10);
  EdFilter := Edit(P, 250, 10, 300);
  EdFilter.OnChange := @FilterChange;
  LvLog := List(T, [_('Ora (UTC)'), _('Evento'), _('Sessione'), _('Peer'), _('Nome'), _('Permessi'), _('Motivo'), _('Dettaglio')],
    [170, 160, 120, 140, 160, 160, 140, 300]);

  KRUIAddCreditsTab(Pages, _('Korg Remote - Amministrazione'));
end;

procedure TFormAdmin.LoadSettings;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(FConfigFile);
  try
    EdCaDir.Text := Ini.ReadString('Admin', 'CaDirectory', KRUIConfigDir + 'ca');
    EdPublishDir.Text := Ini.ReadString('Admin', 'PublishDirectory', '');
    EdStatusDir.Text := Ini.ReadString('Admin', 'StatusDirectory', '');
  finally
    Ini.Free;
  end;
end;

procedure TFormAdmin.SaveSettings;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(FConfigFile);
  try
    Ini.WriteString('Admin', 'CaDirectory', Trim(EdCaDir.Text));
    Ini.WriteString('Admin', 'PublishDirectory', Trim(EdPublishDir.Text));
    Ini.WriteString('Admin', 'StatusDirectory', Trim(EdStatusDir.Text));
  finally
    Ini.Free;
  end;
end;

function TFormAdmin.AskPassword(const ACaption: string; AConfirm: Boolean; out APassword: string): Boolean;
var
  P2: string;
begin
  APassword := '';
  Result := InputQuery('Korg Remote', ACaption, True, APassword);
  if not Result then Exit;
  if Length(APassword) < 8 then
  begin
    MessageDlg(_('La password deve avere almeno 8 caratteri.'), mtWarning, [mbOK], 0);
    Exit(False);
  end;
  if AConfirm then
  begin
    P2 := '';
    if not InputQuery('Korg Remote', _('Ripetere la password:'), True, P2) or (P2 <> APassword) then
    begin
      MessageDlg(_('Le password non coincidono.'), mtWarning, [mbOK], 0);
      Exit(False);
    end;
  end;
end;

function TFormAdmin.NeedCa: Boolean;
begin
  Result := Assigned(FAuthority) and FAuthority.Unlocked;
  if not Result then
    MessageDlg(_('Aprire prima la CA (scheda Autorità).'), mtInformation, [mbOK], 0);
end;

{ --- CA --- }

procedure TFormAdmin.OpenCaClick(Sender: TObject);
var
  Pwd: string;
begin
  if not TKRAuthority.ExistsIn(Trim(EdCaDir.Text)) then
  begin
    MessageDlg(_('Nessuna CA in questa cartella.'), mtWarning, [mbOK], 0);
    Exit;
  end;
  if not AskPassword(_('Password della CA:'), False, Pwd) then Exit;
  FreeAndNil(FAuthority);
  FAuthority := TKRAuthority.Create(Trim(EdCaDir.Text));
  if not FAuthority.Unlock(Pwd) then
  begin
    FreeAndNil(FAuthority);
    MessageDlg(_('Password errata o file danneggiato.'), mtError, [mbOK], 0);
    Exit;
  end;
  LblCa.Caption := _('CA aperta: ') + FAuthority.Directory + _('   impronta ') +
    KRToHex(KRIssuerKeyId(FAuthority.PublicKey));
  SaveSettings;
  RefreshCertificates;
  LoadPolicyGrid;
end;

procedure TFormAdmin.NewCaClick(Sender: TObject);
var
  Pwd: string;
begin
  if TKRAuthority.ExistsIn(Trim(EdCaDir.Text)) then
  begin
    MessageDlg(_('Esiste già una CA in questa cartella.'), mtWarning, [mbOK], 0);
    Exit;
  end;
  if not AskPassword(_('Nuova password della CA:'), True, Pwd) then Exit;
  FreeAndNil(FAuthority);
  FAuthority := TKRAuthority.Create(Trim(EdCaDir.Text));
  try
    FAuthority.Init(Pwd);
  except
    on E: Exception do
    begin
      FreeAndNil(FAuthority);
      MessageDlg(_(E.Message), mtError, [mbOK], 0);
      Exit;
    end;
  end;
  LblCa.Caption := _('CA creata e aperta: ') + FAuthority.Directory;
  SaveSettings;
  RefreshCertificates;
end;

procedure TFormAdmin.RefreshCertificates;
var
  E: TKRIssuedEntry;
  It: TListItem;
  LV: TListView;
  State: string;
begin
  LvDevices.Items.Clear;
  LvOperators.Items.Clear;
  if not Assigned(FAuthority) then Exit;
  for E in FAuthority.Issued do
  begin
    if E.Kind = kckDevice then LV := LvDevices else LV := LvOperators;
    It := LV.Items.Add;
    It.Caption := IntToStr(E.Serial);
    It.SubItems.Add(E.SubjectId);
    It.SubItems.Add(E.DisplayName);
    if E.Kind = kckOperator then It.SubItems.Add(KRUIRoleText(E.Role));
    It.SubItems.Add(E.NotAfter);
    if E.Revoked then State := 'REVOCATO'
    else if E.NotAfter < FormatDateTime('yyyy-mm-dd', Now) then State := _('scaduto')
    else State := _('valido');
    It.SubItems.Add(State);
  end;
end;

function TFormAdmin.SelectedSerial(LV: TListView): QWord;
begin
  Result := 0;
  if Assigned(LV.Selected) then Result := StrToQWordDef(LV.Selected.Caption, 0);
end;

procedure TFormAdmin.IssueDeviceClick(Sender: TObject);
var
  D: TOpenDialog;
  CertName, Days, F: string;
  C: TKRCertificate;
begin
  if not NeedCa then Exit;
  D := TOpenDialog.Create(Self);
  try
    D.Title := _('Chiave pubblica del computer (device.pub)');
    D.Filter := _('Chiave pubblica|*.pub|Tutti i file|*');
    if not D.Execute then Exit;
    CertName := '';
    if not InputQuery(_('Certifica computer'), _('Nome del computer:'), CertName) or (Trim(CertName) = '') then Exit;
    Days := '365';
    if not InputQuery(_('Certifica computer'), _('Validità (giorni):'), Days) then Exit;
    try
      C := FAuthority.IssueDevice(KRLoadPublicKey(D.FileName), Trim(CertName), StrToInt(Days), F);
      MessageDlg(Format(_('Certificato %d emesso per %s.') + LineEnding + LineEnding +
        _('Copiare sul computer:') + LineEnding + '  %s' + LineEnding + '  %sca.pub' + LineEnding +
        _('e indicarli in host.ini (sezione [Security]) nella cartella dei dati di KorgRemote.'), [C.Serial, C.SubjectId, F,
        FAuthority.Directory]), mtInformation, [mbOK], 0);
    except
      on E: Exception do MessageDlg(_(E.Message), mtError, [mbOK], 0);
    end;
  finally
    D.Free;
  end;
  RefreshCertificates;
end;

procedure TFormAdmin.OperatorKeyClick(Sender: TObject);
var
  D: TSaveDialog;
  Pwd: string;
  Priv, Pub: TBytes;
begin
  D := TSaveDialog.Create(Self);
  try
    D.Title := _('File della chiave privata dell''operatore');
    D.DefaultExt := 'key';
    D.Filter := _('Chiave|*.key');
    if not D.Execute then Exit;
    if not AskPassword(_('Password della chiave (la sceglie l''operatore):'), True, Pwd) then Exit;
    KREd25519NewKeyPair(Priv, Pub);
    KRSaveProtectedKey(D.FileName, Priv, KRBytesOf(Pwd), KRDefaultKdfParams);
    KRSavePublicKey(ChangeFileExt(D.FileName, '.pub'), Pub);
    KRWipe(Priv);
    MessageDlg(_('Chiave creata: ') + D.FileName + LineEnding + _('Chiave pubblica: ') +
      ChangeFileExt(D.FileName, '.pub'), mtInformation, [mbOK], 0);
  finally
    D.Free;
  end;
end;

procedure TFormAdmin.IssueOperatorClick(Sender: TObject);
var
  D: TOpenDialog;
  Id, CertName, RoleS, Days, F: string;
  Role: TKRRole;
  C: TKRCertificate;
begin
  if not NeedCa then Exit;
  D := TOpenDialog.Create(Self);
  try
    D.Title := _('Chiave pubblica dell''operatore');
    D.Filter := _('Chiave pubblica|*.pub|Tutti i file|*');
    if not D.Execute then Exit;
    Id := '';
    CertName := '';
    RoleS := 'operator';
    Days := '365';
    if not InputQuery(_('Certifica operatore'), _('ID (es. mario.rossi):'), Id) or (Trim(Id) = '') then Exit;
    if not InputQuery(_('Certifica operatore'), _('Nome e cognome:'), CertName) then Exit;
    if not InputQuery(_('Certifica operatore'), _('Ruolo (viewer, operator, administrator):'), RoleS) then Exit;
    case Trim(RoleS) of
      'viewer': Role := krrViewer;
      'operator': Role := krrOperator;
      'administrator': Role := krrAdministrator;
    else
      MessageDlg(_('Ruolo non valido.'), mtWarning, [mbOK], 0);
      Exit;
    end;
    if not InputQuery(_('Certifica operatore'), _('Validità (giorni):'), Days) then Exit;
    try
      C := FAuthority.IssueOperator(KRLoadPublicKey(D.FileName), Trim(Id), Trim(CertName), Role,
        StrToInt(Days), F);
      MessageDlg(Format(_('Certificato %d emesso per %s: %s'), [C.Serial, C.SubjectId, F]),
        mtInformation, [mbOK], 0);
    except
      on E: Exception do MessageDlg(_(E.Message), mtError, [mbOK], 0);
    end;
  finally
    D.Free;
  end;
  RefreshCertificates;
end;

procedure TFormAdmin.RevokeClick(Sender: TObject);
var
  Serial: QWord;
begin
  if not Assigned(FAuthority) then Exit;
  if TButton(Sender).Tag = 1 then Serial := SelectedSerial(LvDevices) else Serial := SelectedSerial(LvOperators);
  if Serial = 0 then Exit;
  if MessageDlg(Format(_('Revocare il certificato %d? Le sessioni in corso si chiuderanno quando la ' +
     'lista di revoca sarà pubblicata.'), [Serial]), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  FAuthority.Revoke(Serial);
  RefreshCertificates;
  Pages.ActivePageIndex := 4;
  LblPublish.Caption := _('Revoca registrata: generare e pubblicare la lista di revoca.');
end;

{ --- policy --- }

procedure TFormAdmin.LoadPolicyGrid;
var
  R: TKRPolicyRules;
  I: Integer;
begin
  GridPolicy.RowCount := 1;
  if not Assigned(FAuthority) then Exit;
  R := FAuthority.CurrentPolicyRules;
  GridPolicy.RowCount := 1 + Length(R);
  for I := 0 to High(R) do
  begin
    GridPolicy.Cells[0, I + 1] := R[I].Device;
    GridPolicy.Cells[1, I + 1] := R[I].Subject;
    GridPolicy.Cells[2, I + 1] := IfThen(krpViewScreen in R[I].Permissions, '1', '0');
    GridPolicy.Cells[3, I + 1] := IfThen(krpControlMouse in R[I].Permissions, '1', '0');
    GridPolicy.Cells[4, I + 1] := IfThen(krpControlKeyboard in R[I].Permissions, '1', '0');
    GridPolicy.Cells[5, I + 1] := IfThen(krpFileTransfer in R[I].Permissions, '1', '0');
    GridPolicy.Cells[6, I + 1] := IfThen((R[I].Flags and KR_RULE_ATTENDED) <> 0, '1', '0');
    GridPolicy.Cells[7, I + 1] := IfThen((R[I].Flags and KR_RULE_UNATTENDED) <> 0, '1', '0');
  end;
end;

procedure TFormAdmin.AddRuleClick(Sender: TObject);
var
  R: Integer;
begin
  GridPolicy.RowCount := GridPolicy.RowCount + 1;
  R := GridPolicy.RowCount - 1;
  GridPolicy.Cells[0, R] := '*';
  GridPolicy.Cells[1, R] := 'role:operator';
  GridPolicy.Cells[2, R] := '1';
  GridPolicy.Cells[3, R] := '1';
  GridPolicy.Cells[4, R] := '1';
  GridPolicy.Cells[5, R] := '1';
  GridPolicy.Cells[6, R] := '1';
  GridPolicy.Cells[7, R] := '0';
end;

procedure TFormAdmin.DelRuleClick(Sender: TObject);
begin
  if GridPolicy.Row >= 1 then GridPolicy.DeleteRow(GridPolicy.Row);
end;

procedure TFormAdmin.SignPolicyClick(Sender: TObject);
var
  R: TKRPolicyRules;
  I: Integer;
begin
  if not NeedCa then Exit;
  R := nil;
  SetLength(R, GridPolicy.RowCount - 1);
  for I := 1 to GridPolicy.RowCount - 1 do
  begin
    R[I - 1] := Default(TKRPolicyRule);
    R[I - 1].Device := Trim(GridPolicy.Cells[0, I]);
    R[I - 1].Subject := Trim(GridPolicy.Cells[1, I]);
    if (R[I - 1].Device = '') or (R[I - 1].Subject = '') then
    begin
      MessageDlg(Format(_('Regola %d: computer e operatore sono obbligatori (usare * per tutti).'), [I]),
        mtWarning, [mbOK], 0);
      Exit;
    end;
    if (R[I - 1].Device <> '*') and not KRIsValidDeviceId(R[I - 1].Device) then
    begin
      MessageDlg(Format(_('Regola %d: "%s" non è un ID di computer (KR-ddd-ddd-ddd).'), [I, R[I - 1].Device]),
        mtWarning, [mbOK], 0);
      Exit;
    end;
    if GridPolicy.Cells[2, I] = '1' then Include(R[I - 1].Permissions, krpViewScreen);
    if GridPolicy.Cells[3, I] = '1' then Include(R[I - 1].Permissions, krpControlMouse);
    if GridPolicy.Cells[4, I] = '1' then Include(R[I - 1].Permissions, krpControlKeyboard);
    if GridPolicy.Cells[5, I] = '1' then Include(R[I - 1].Permissions, krpFileTransfer);
    if GridPolicy.Cells[6, I] = '1' then R[I - 1].Flags := R[I - 1].Flags or KR_RULE_ATTENDED;
    if GridPolicy.Cells[7, I] = '1' then R[I - 1].Flags := R[I - 1].Flags or KR_RULE_UNATTENDED;
  end;
  FAuthority.SignPolicy(R);
  LblPublish.Caption := Format(_('Policy firmata (%d regole): pubblicarla.'), [Length(R)]);
  Pages.ActivePageIndex := 4;
end;

{ --- publication --- }

procedure TFormAdmin.CrlClick(Sender: TObject);
var
  Days: string;
begin
  if not NeedCa then Exit;
  Days := '30';
  if not InputQuery(_('Lista di revoca'), _('Validità (giorni):'), Days) then Exit;
  FAuthority.MakeRevocationList(StrToIntDef(Days, 30));
  LblPublish.Caption := Format(_('Lista di revoca generata (%d certificati revocati): pubblicarla.'),
    [Length(FAuthority.RevokedSerials)]);
end;

procedure TFormAdmin.PublishClick(Sender: TObject);
var
  D, Done: string;
  Src: string;
begin
  if not Assigned(FAuthority) then
  begin
    NeedCa;
    Exit;
  end;
  D := Trim(EdPublishDir.Text);
  if (D = '') or not DirectoryExists(D) then
  begin
    MessageDlg(_('Indicare la cartella osservata dal rendezvous (PublishDirectory).'), mtWarning, [mbOK], 0);
    Exit;
  end;
  D := IncludeTrailingPathDelimiter(D);
  Done := '';
  for Src in ['revocation.krl', 'policy.krp'] do
    if FileExists(FAuthority.Directory + Src) then
    begin
      // write next to the destination and rename: the watcher never reads a half file
      KRSaveBytes(D + Src + '.tmp', KRLoadBytes(FAuthority.Directory + Src));
      DeleteFile(D + Src);
      RenameFile(D + Src + '.tmp', D + Src);
      Done := Done + ' ' + Src;
    end;
  SaveSettings;
  if Done = '' then
    LblPublish.Caption := _('Niente da pubblicare: generare la lista di revoca o firmare una policy.')
  else
    LblPublish.Caption := _('Pubblicati:') + Done + _(' (il rendezvous li verifica e li annuncia ai computer).');
end;

{ --- server --- }

procedure TFormAdmin.RefreshServer;
var
  D, S, Line: string;
  SL: TStringList;
  I, P: Integer;
  It: TListItem;
  Versions: TStringList;

  function Field(const L, Name: string): string;
  var
    A, B: Integer;
  begin
    Result := '';
    A := Pos('"' + Name + '": ', L);
    if A = 0 then Exit;
    A := A + Length(Name) + 4;
    if (A <= Length(L)) and (L[A] = '"') then
    begin
      Inc(A);
      B := PosEx('"', L, A);
    end
    else
    begin
      B := A;
      while (B <= Length(L)) and not (L[B] in [',', '}']) do Inc(B);
    end;
    Result := Copy(L, A, B - A);
  end;

begin
  LvOnline.Items.Clear;
  MemoServer.Lines.Clear;
  D := IncludeTrailingPathDelimiter(Trim(EdStatusDir.Text));
  SL := TStringList.Create;
  Versions := TStringList.Create;
  try
    Versions.Sorted := True;
    Versions.Duplicates := dupIgnore;
    if FileExists(D + 'online.json') then
    begin
      SL.LoadFromFile(D + 'online.json');
      for I := 0 to SL.Count - 1 do
      begin
        Line := SL[I];
        if Pos('"id": ', Line) = 0 then
        begin
          if (Pos('Sequence', Line) > 0) or (Pos('"time"', Line) > 0) then
            MemoServer.Lines.Add('rendezvous ' + Trim(Line));
          Continue;
        end;
        It := LvOnline.Items.Add;
        It.Caption := Field(Line, 'id');
        S := Field(Line, 'version');
        if S = '' then S := _('(precedente alla 0.4)');
        It.SubItems.Add(S);
        It.SubItems.Add(IfThen(Field(Line, 'certified') = 'true', _('sì'), _('no')));
        P := Versions.IndexOf(S);
        if P < 0 then Versions.AddObject(S, TObject(PtrInt(1)))
        else Versions.Objects[P] := TObject(PtrInt(Versions.Objects[P]) + 1);
      end;
      MemoServer.Lines.Add(Format(_('client collegati: %d'), [LvOnline.Items.Count]));
      for I := 0 to Versions.Count - 1 do
        MemoServer.Lines.Add(Format('  ' + _('versione') + ' %s: %d', [Versions[I], PtrInt(Versions.Objects[I])]));
    end
    else
      MemoServer.Lines.Add(_('online.json non trovato in ') + D);
    if FileExists(D + 'relay.json') then
    begin
      SL.LoadFromFile(D + 'relay.json');
      MemoServer.Lines.Add('relay ' + SL.Text);
    end;
    // last lines of the server audit of today
    S := D + 'audit-' + FormatDateTime('yyyy"-"mm"-"dd', LocalTimeToUniversal(Now)) + '.jsonl';
    if FileExists(S) then
    begin
      SL.LoadFromFile(S);
      MemoServer.Lines.Add(_('--- audit del server (ultime righe) ---'));
      for I := Max(0, SL.Count - 50) to SL.Count - 1 do
        MemoServer.Lines.Add(SL[I]);
    end;
  finally
    Versions.Free;
    SL.Free;
  end;
end;

procedure TFormAdmin.ServerRefreshClick(Sender: TObject);
begin
  SaveSettings;
  RefreshServer;
end;

{ --- logs --- }

procedure TFormAdmin.OpenLogClick(Sender: TObject);
var
  D: TOpenDialog;
  SL: TStringList;
  I: Integer;
begin
  D := TOpenDialog.Create(Self);
  SL := TStringList.Create;
  try
    D.Filter := _('Audit Korg Remote|*.jsonl|Tutti i file|*');
    D.Options := D.Options + [ofAllowMultiSelect];
    if not D.Execute then Exit;
    FLogLines.Clear;
    for I := 0 to D.Files.Count - 1 do
    begin
      SL.LoadFromFile(D.Files[I]);
      FLogLines.AddStrings(SL);
    end;
    ApplyLogFilter;
  finally
    SL.Free;
    D.Free;
  end;
end;

procedure TFormAdmin.FilterChange(Sender: TObject);
begin
  ApplyLogFilter;
end;

procedure TFormAdmin.ApplyLogFilter;
const
  F: array[0..7] of string = ('time', 'event', 'session', 'peer', 'peerName', 'permissions', 'reason', 'detail');
var
  I, J: Integer;
  It: TListItem;
  Filter: string;

  function FieldValue(const L, Name: string): string;
  var
    P, Q: Integer;
  begin
    Result := '';
    P := Pos('"' + Name + '":"', L);
    if P = 0 then Exit;
    P := P + Length(Name) + 4;
    Q := P;
    while (Q <= Length(L)) and not ((L[Q] = '"') and (L[Q - 1] <> '\')) do Inc(Q);
    Result := Copy(L, P, Q - P);
  end;

begin
  Filter := LowerCase(Trim(EdFilter.Text));
  LvLog.Items.BeginUpdate;
  try
    LvLog.Items.Clear;
    for I := 0 to FLogLines.Count - 1 do
    begin
      if (Filter <> '') and (Pos(Filter, LowerCase(FLogLines[I])) = 0) then Continue;
      It := LvLog.Items.Add;
      It.Caption := FieldValue(FLogLines[I], F[0]);
      for J := 1 to High(F) do
        It.SubItems.Add(FieldValue(FLogLines[I], F[J]));
    end;
  finally
    LvLog.Items.EndUpdate;
  end;
end;

{ --- --check --- }

function TFormAdmin.RunCheck: Integer;
var
  A: TKRAuthority;
  E: TKRIssuedEntry;
  NDev, NOp, NRev: Integer;
begin
  Result := 1;
  if not TKRAuthority.ExistsIn(Trim(EdCaDir.Text)) then
  begin
    Writeln('CHECK FAILED: no CA in ', Trim(EdCaDir.Text));
    Exit;
  end;
  A := TKRAuthority.Create(Trim(EdCaDir.Text));
  try
    if not A.Unlock(GetEnvironmentVariable('KR_CA_PASSWORD')) then
    begin
      Writeln('CHECK FAILED: cannot open the CA in ', A.Directory);
      A.Free;
      Exit;
    end;
    NDev := 0;
    NOp := 0;
    NRev := 0;
    for E in A.Issued do
    begin
      if E.Kind = kckDevice then Inc(NDev) else Inc(NOp);
      if E.Revoked then Inc(NRev);
    end;
    Writeln(Format('CHECK OK: CA %s, %d computers, %d operators, %d revoked, %d policy rules',
      [KRToHex(KRIssuerKeyId(A.PublicKey)), NDev, NOp, NRev, Length(A.CurrentPolicyRules)]));
    Result := 0;
  except
    on E: Exception do
      Writeln('CHECK FAILED: ', E.Message); // never a dialog in --check mode
  end;
  A.Free;
end;

end.
