{ KorgRemote - first start: choice of the company server.

  The only question asked to the user: which server. The servers of the
  LAN answer the discovery broadcast and are listed; the addresses of
  config.ini ([KorgRemote] Servers=a,b) and an address typed by hand are
  asked directly. "Configura" downloads the configuration of the server
  and writes everything in the data directory (KRApplyServerConfig);
  the certificate of the computer is then requested by the host page. }
unit uSetupWizard;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Dialogs, Graphics,
  KRLang, KRUILang, KRProvisioning, KRProvisionClient, KRUIShared, uJobs;

type
  TFormSetup = class(TForm)
  private
    FJob: TKRJob;
    FServers: TKRServerInfos;
    FApplied: TKRAppliedConfig;
    LblIntro, LblStatus: TLabel;
    LvServers: TListView;
    EdAddress: TEdit;
    BtnSearch, BtnConfigure, BtnCancel: TButton;
    Timer: TTimer;
    procedure StartDiscovery;
    procedure StartConfigure(const AHostPort: string);
    procedure SearchClick(Sender: TObject);
    procedure ConfigureClick(Sender: TObject);
    procedure ListDblClick(Sender: TObject);
    procedure ListSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure TimerTick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure SetBusy(ABusy: Boolean; const AText: string);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    property Applied: TKRAppliedConfig read FApplied;
  end;

{ True when the computer was configured (data directory written). }
function KRRunSetupWizard(out AApplied: TKRAppliedConfig): Boolean;
{ Configured servers of config.ini ([KorgRemote] Servers=), may be empty. }
function KRConfiguredServers: TStringArray;

implementation

function KRConfiguredServers: TStringArray;
var
  S: string;
  I: Integer;
begin
  S := KRUIAppSetting('Servers');
  if S = '' then S := KRUIAppSetting(_('Server'));
  Result := S.Split([',', ';', ' '], TStringSplitOptions.ExcludeEmpty);
  for I := 0 to High(Result) do Result[I] := Trim(Result[I]);
end;

function KRRunSetupWizard(out AApplied: TKRAppliedConfig): Boolean;
var
  F: TFormSetup;
begin
  F := TFormSetup.Create(nil);
  try
    Result := F.ShowModal = mrOk;
    AApplied := F.Applied;
  finally
    F.Free;
  end;
end;

constructor TFormSetup.Create(AOwner: TComponent);
var
  P: TPanel;
begin
  inherited CreateNew(AOwner);
  KRUIFitOnShow(Self);
  Caption := _('Korg Remote - configurazione');
  Width := 640;
  Height := 450;
  Position := poScreenCenter;
  BorderStyle := bsDialog;
  OnCloseQuery := @FormCloseQuery;

  LblIntro := TLabel.Create(Self);
  LblIntro.Parent := Self;
  LblIntro.SetBounds(16, 12, 608, 40);
  LblIntro.AutoSize := False;
  LblIntro.WordWrap := True;
  LblIntro.Caption := _('Scegli il server di Korg Remote della tua azienda: tutto il resto viene ' +
    'configurato automaticamente.');
  with TLabel.Create(Self) do
  begin
    Parent := Self;
    AutoSize := False;
    SetBounds(16, 368, 608, 20);
    Caption := _('Cartella dei dati: ') + KRUIConfigDir;
    Hint := KRUIConfigDir;
    ShowHint := True;
  end;

  LvServers := TListView.Create(Self);
  LvServers.Parent := Self;
  LvServers.SetBounds(16, 60, 608, 210);
  LvServers.ViewStyle := vsReport;
  LvServers.ReadOnly := True;
  LvServers.RowSelect := True;
  LvServers.OnDblClick := @ListDblClick;
  LvServers.OnSelectItem := @ListSelect;
  with LvServers.Columns.Add do begin Caption := _('Server'); Width := 230; end;
  with LvServers.Columns.Add do begin Caption := _('Indirizzo'); Width := 170; end;
  with LvServers.Columns.Add do begin Caption := _('Impronta della CA'); Width := 200; end;

  with TLabel.Create(Self) do
  begin
    Parent := Self;
    SetBounds(16, 284, 300, 20);
    Caption := _('Se il server non compare, scrivi il suo indirizzo:');
  end;
  EdAddress := TEdit.Create(Self);
  EdAddress.Parent := Self;
  EdAddress.SetBounds(16, 306, 300, 28);
  EdAddress.TextHint := _('es. 192.168.1.10 oppure server.azienda.local');
  BtnSearch := TButton.Create(Self);
  BtnSearch.Parent := Self;
  BtnSearch.SetBounds(330, 304, 150, 32);
  BtnSearch.Caption := _('Cerca di nuovo');
  BtnSearch.OnClick := @SearchClick;

  LblStatus := TLabel.Create(Self);
  LblStatus.Parent := Self;
  LblStatus.SetBounds(16, 346, 608, 20);
  LblStatus.Font.Color := clNavy;

  P := TPanel.Create(Self);
  P.Parent := Self;
  P.Align := alBottom;
  P.Height := 52;
  P.BevelOuter := bvNone;
  BtnConfigure := TButton.Create(Self);
  BtnConfigure.Parent := P;
  BtnConfigure.SetBounds(360, 10, 150, 34);
  BtnConfigure.Caption := _('Configura');
  BtnConfigure.Default := True;
  BtnConfigure.OnClick := @ConfigureClick;
  BtnCancel := TButton.Create(Self);
  BtnCancel.Parent := P;
  BtnCancel.SetBounds(518, 10, 106, 34);
  BtnCancel.Caption := _('Più tardi');
  BtnCancel.ModalResult := mrCancel;
  BtnCancel.Cancel := True;

  Timer := TTimer.Create(Self);
  Timer.Interval := 100;
  Timer.OnTimer := @TimerTick;
  StartDiscovery;
end;

destructor TFormSetup.Destroy;
begin
  Timer.Enabled := False;
  KRFreeJob(FJob);
  inherited Destroy;
end;

procedure TFormSetup.SetBusy(ABusy: Boolean; const AText: string);
begin
  BtnSearch.Enabled := not ABusy;
  BtnConfigure.Enabled := not ABusy;
  LblStatus.Caption := AText;
  if ABusy then Screen.Cursor := crAppStart else Screen.Cursor := crDefault;
end;

procedure TFormSetup.StartDiscovery;
var
  Extra: TStringArray;
begin
  if Assigned(FJob) then Exit;
  Extra := KRConfiguredServers;
  if Trim(EdAddress.Text) <> '' then
  begin
    SetLength(Extra, Length(Extra) + 1);
    Extra[High(Extra)] := Trim(EdAddress.Text);
  end;
  FJob := TKRJob.Create(jkDiscover);
  FJob.ExtraHosts := Extra;
  FJob.Run;
  SetBusy(True, _('Ricerca dei server nella rete...'));
end;

procedure TFormSetup.StartConfigure(const AHostPort: string);
var
  H: string;
  P: Word;
begin
  if Assigned(FJob) or (Trim(AHostPort) = '') then Exit;
  KRSplitHostPort(AHostPort, H, P);
  FJob := TKRJob.Create(jkConfigure);
  FJob.DataDir := KRUIConfigDir;
  FJob.Host := H;
  FJob.Port := P;
  FJob.PinFingerprint := KRUIAppSetting('CaFingerprint');
  FJob.Run;
  SetBusy(True, _('Configurazione dal server ') + H + '...');
end;

procedure TFormSetup.SearchClick(Sender: TObject);
begin
  StartDiscovery;
end;

procedure TFormSetup.ConfigureClick(Sender: TObject);
var
  I: Integer;
begin
  if Trim(EdAddress.Text) <> '' then
    StartConfigure(EdAddress.Text)
  else if Assigned(LvServers.Selected) then
  begin
    I := PtrInt(LvServers.Selected.Data);
    StartConfigure(FServers[I].Host + ':' + IntToStr(FServers[I].Port));
  end
  else
    MessageDlg(_('Scegli un server dall''elenco o scrivi il suo indirizzo.'), mtInformation, [mbOK], 0);
end;

procedure TFormSetup.ListDblClick(Sender: TObject);
begin
  if Assigned(LvServers.Selected) then
  begin
    EdAddress.Text := '';
    ConfigureClick(nil);
  end;
end;

procedure TFormSetup.ListSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  if Selected then EdAddress.Text := '';
end;

procedure TFormSetup.TimerTick(Sender: TObject);
var
  I: Integer;
  It: TListItem;
  Kind: TKRJobKind;
  Ok: Boolean;
  Err: string;
begin
  // system shutdown / SIGTERM while the wizard is open: leave it, the main
  // window then closes the application in order
  if KRUITerminationRequested then
  begin
    ModalResult := mrCancel;
    Exit;
  end;
  if not Assigned(FJob) or not FJob.Finished then Exit;
  Kind := FJob.Kind;
  Ok := FJob.Ok;
  Err := FJob.Error;
  if Kind = jkDiscover then FServers := FJob.Servers;
  if Kind = jkConfigure then FApplied := FJob.Applied;
  KRFreeJob(FJob);
  if Kind = jkDiscover then
  begin
    LvServers.Items.BeginUpdate;
    try
      LvServers.Items.Clear;
      for I := 0 to High(FServers) do
      begin
        It := LvServers.Items.Add;
        It.Caption := FServers[I].Name;
        It.SubItems.Add(FServers[I].Host + ':' + IntToStr(FServers[I].Port));
        It.SubItems.Add(FServers[I].Fingerprint);
        It.Data := Pointer(PtrInt(I));
      end;
    finally
      LvServers.Items.EndUpdate;
    end;
    if Length(FServers) = 1 then LvServers.Items[0].Selected := True;
    if Length(FServers) = 0 then
      SetBusy(False, _('Nessun server trovato nella rete: scrivi l''indirizzo del server.'))
    else
      SetBusy(False, Format(_('%d server trovati.'), [Length(FServers)]));
    Exit;
  end;
  // configure
  if not Ok then
  begin
    SetBusy(False, '');
    MessageDlg(_('Configurazione non riuscita: ') + Err, mtError, [mbOK], 0);
    Exit;
  end;
  SetBusy(False, _('Configurato.'));
  MessageDlg(Format(_('Korg Remote è configurato per il server "%s".') + LineEnding + LineEnding +
    _('Impronta della CA aziendale: %s') + LineEnding +
    _('Se l''amministratore te l''ha comunicata, verifica che sia la stessa.') + LineEnding + LineEnding +
    _('Il certificato del computer viene richiesto automaticamente%s.'),
    [FApplied.ServerName, FApplied.Fingerprint,
     BoolToStr(SameText(FApplied.DevicesMode, 'auto'), '', _(' (serve l''approvazione dell''amministratore)'))]),
    mtInformation, [mbOK], 0);
  ModalResult := mrOk;
end;

procedure TFormSetup.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  Screen.Cursor := crDefault;
  CanClose := True;
end;

end.
