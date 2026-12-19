{ KorgRemote - request for approval of an attended session.

  Non-modal, always on top. The local user sees who asks (and whether the
  identity is verified), may reduce the permissions, and allows or refuses.
  Without an answer the session expires on the session side
  (ApprovalTimeoutSec); the countdown here is informative. }
unit uHostApproval;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics,
  KRTypes, KRLang, KRUILang, KRSession, KRUIShared;

type
  TApprovalDone = procedure(Sender: TObject) of object;

  TFormApproval = class(TForm)
  private
    FSession: TKRHostSession;
    FDeadline: QWord;
    FAnswered: Boolean;
    LblWho, LblVerified, LblMode, LblCountdown: TLabel;
    ChkView, ChkMouse, ChkKeyboard, ChkFiles: TCheckBox;
    BtnAllow, BtnRefuse: TButton;
    FTimer: TTimer;
    FOnDone: TApprovalDone;
    procedure AllowClick(Sender: TObject);
    procedure RefuseClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
  public
    constructor CreateFor(AOwner: TComponent; ASession: TKRHostSession; ATimeoutSec: Integer);
    { The session ended meanwhile: close without answering. }
    procedure SessionGone;
    property Session: TKRHostSession read FSession;
    property OnDone: TApprovalDone read FOnDone write FOnDone;
  end;

implementation

constructor TFormApproval.CreateFor(AOwner: TComponent; ASession: TKRHostSession; ATimeoutSec: Integer);
var
  P: TKRPermissions;
  Y: Integer;

  function AddLabel(const S: string; ATop: Integer; ABold: Boolean = False): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Parent := Self;
    Result.Left := 16;
    Result.Top := ATop;
    Result.Caption := S;
    if ABold then Result.Font.Style := [fsBold];
  end;

  function AddCheck(const S: string; ATop: Integer; AEnabled: Boolean): TCheckBox;
  begin
    Result := TCheckBox.Create(Self);
    Result.Parent := Self;
    Result.Left := 24;
    Result.Top := ATop;
    Result.Caption := S;
    Result.Enabled := AEnabled;
    Result.Checked := AEnabled;
  end;

begin
  inherited CreateNew(AOwner);
  KRUIFitOnShow(Self);
  FSession := ASession;
  Caption := _('Korg Remote - richiesta di accesso');
  FormStyle := fsStayOnTop;
  BorderStyle := bsDialog;
  Position := poScreenCenter;
  Width := 460;
  Height := 324;
  OnClose := @FormClose;
  P := ASession.Granted; // what may be granted (requested ∩ allowed by role and policy)

  LblWho := AddLabel(Format('%s (%s)', [ASession.Peer.DisplayName, ASession.Peer.Id]), 16, True);
  LblWho.Font.Size := 11;
  AddLabel(_('chiede di collegarsi a questo computer.'), 40);
  if ASession.Peer.Verified then
    LblVerified := AddLabel(_('Identità verificata dalla credenziale aziendale.'), 64)
  else
  begin
    LblVerified := AddLabel(_('ATTENZIONE: identità NON verificata (modalità di sviluppo).'), 64, True);
    LblVerified.Font.Color := clRed;
  end;
  LblMode := AddLabel(_('Ruolo: ') + KRUIRoleText(ASession.Peer.Role) + _('   -   permessi da concedere:'), 88);
  Y := 112;
  ChkView := AddCheck(_('Vedere lo schermo'), Y, krpViewScreen in P);
  ChkMouse := AddCheck(_('Usare il mouse'), Y + 24, krpControlMouse in P);
  ChkKeyboard := AddCheck(_('Usare la tastiera'), Y + 48, krpControlKeyboard in P);
  ChkFiles := AddCheck(_('Inviare e ricevere file'), Y + 72, krpFileTransfer in P);
  LblCountdown := AddLabel('', Y + 104);

  BtnAllow := TButton.Create(Self);
  BtnAllow.Parent := Self;
  BtnAllow.Caption := _('Consenti');
  BtnAllow.SetBounds(Width - 220, Height - 48, 96, 32);
  BtnAllow.Anchors := [akRight, akBottom];
  BtnAllow.OnClick := @AllowClick;
  BtnAllow.Default := True;

  BtnRefuse := TButton.Create(Self);
  BtnRefuse.Parent := Self;
  BtnRefuse.Caption := _('Rifiuta');
  BtnRefuse.SetBounds(Width - 112, Height - 48, 96, 32);
  BtnRefuse.Anchors := [akRight, akBottom];
  BtnRefuse.OnClick := @RefuseClick;
  BtnRefuse.Cancel := True;

  FDeadline := GetTickCount64 + QWord(ATimeoutSec) * 1000;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 500;
  FTimer.OnTimer := @TimerTick;
  TimerTick(nil);
end;

procedure TFormApproval.AllowClick(Sender: TObject);
var
  P: TKRPermissions;
begin
  if FAnswered then Exit;
  P := [];
  if ChkView.Checked then Include(P, krpViewScreen);
  if ChkMouse.Checked then Include(P, krpControlMouse);
  if ChkKeyboard.Checked then Include(P, krpControlKeyboard);
  if ChkFiles.Checked then Include(P, krpFileTransfer);
  FAnswered := True;
  if P = [] then
    FSession.Reject('nessun permesso concesso')
  else
    FSession.Approve(P);
  Close;
end;

procedure TFormApproval.RefuseClick(Sender: TObject);
begin
  if FAnswered then Exit;
  FAnswered := True;
  // the operator reads the reasons in their language: the text is the key
  FSession.Reject('rifiutata dall''utente');
  Close;
end;

procedure TFormApproval.TimerTick(Sender: TObject);
var
  SecLeft: Int64;
begin
  SecLeft := (Int64(FDeadline) - Int64(GetTickCount64)) div 1000;
  if SecLeft < 0 then SecLeft := 0;
  LblCountdown.Caption := Format(_('La richiesta scade tra %d secondi.'), [SecLeft]);
  if SecLeft = 0 then
  begin
    FAnswered := True; // the session rejects it by itself
    Close;
  end;
end;

procedure TFormApproval.SessionGone;
begin
  FAnswered := True;
  Close;
end;

procedure TFormApproval.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if not FAnswered then
  begin
    FAnswered := True;
    FSession.Reject('finestra chiusa senza risposta');
  end;
  FTimer.Enabled := False;
  CloseAction := caFree;
  if Assigned(FOnDone) then FOnDone(Self);
end;

end.
