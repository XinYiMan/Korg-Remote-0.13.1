{ KorgRemote - request to be enabled to give assistance: name, operator
  id and the password that protects the operator key on this computer. }
unit uOperatorRequest;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, KRLang, KRUILang, KRProvisioning;

{ AKeyExists: the key was already created (only its password is asked).
  False if the user cancelled. }
function KRRequestOperatorDialog(AKeyExists: Boolean; var AName, AId: string; out APassword: string): Boolean;

implementation

const
  MIN_PASSWORD = 8;

function KRRequestOperatorDialog(AKeyExists: Boolean; var AName, AId: string; out APassword: string): Boolean;
var
  F: TForm;
  EdName, EdId, EdPwd, EdPwd2: TEdit;
  Y: Integer;
  Ok: TButton;

  function Lbl(const S: string; AY: Integer): TLabel;
  begin
    Result := TLabel.Create(F);
    Result.Parent := F;
    Result.Caption := S;
    Result.Left := 16;
    Result.Top := AY + 4;
  end;

  function Ed(AY: Integer; const AText: string; APwd: Boolean): TEdit;
  begin
    Result := TEdit.Create(F);
    Result.Parent := F;
    Result.SetBounds(200, AY, 260, 26);
    Result.Text := AText;
    if APwd then Result.PasswordChar := '*';
  end;

begin
  Result := False;
  APassword := '';
  F := TForm.CreateNew(nil);
  KRUIFitOnShow(F);
  try
    F.Caption := _('Korg Remote - abilitazione a dare assistenza');
    F.BorderStyle := bsDialog;
    F.Position := poScreenCenter;
    F.Width := 480;
    with TLabel.Create(F) do
    begin
      Parent := F;
      Left := 16;
      Top := 12;
      Width := 448;
      AutoSize := False;
      WordWrap := True;
      Height := 54;
      Caption := _('La richiesta viene inviata al server aziendale e approvata dall''amministratore. ' +
        'La password protegge la tua chiave su questo computer e ti verrà chiesta ' +
        'quando darai assistenza: non viene inviata al server.');
    end;
    Y := 76;
    Lbl(_('Nome e cognome:'), Y);
    EdName := Ed(Y, AName, False);
    Inc(Y, 34);
    Lbl(_('Identificativo (login):'), Y);
    EdId := Ed(Y, AId, False);
    Inc(Y, 34);
    if AKeyExists then
      Lbl(_('Password della tua chiave:'), Y)
    else
      Lbl(_('Nuova password (min. ') + IntToStr(MIN_PASSWORD) + '):', Y);
    EdPwd := Ed(Y, '', True);
    Inc(Y, 34);
    EdPwd2 := nil;
    if not AKeyExists then
    begin
      Lbl(_('Ripeti la password:'), Y);
      EdPwd2 := Ed(Y, '', True);
      Inc(Y, 34);
    end;
    Ok := TButton.Create(F);
    Ok.Parent := F;
    Ok.Caption := _('Invia la richiesta');
    Ok.SetBounds(200, Y + 8, 150, 32);
    Ok.ModalResult := mrOk;
    Ok.Default := True;
    with TButton.Create(F) do
    begin
      Parent := F;
      Caption := _('Annulla');
      SetBounds(360, Y + 8, 100, 32);
      ModalResult := mrCancel;
      Cancel := True;
    end;
    F.Height := Y + 56;
    repeat
      if F.ShowModal <> mrOk then Exit;
      if Trim(EdName.Text) = '' then
        MessageDlg(_('Inserisci il nome.'), mtWarning, [mbOK], 0)
      else if KRSanitizeOperatorId(EdId.Text) = '' then
        MessageDlg(_('Inserisci l''identificativo (lettere, numeri, punto).'), mtWarning, [mbOK], 0)
      else if not AKeyExists and (Length(EdPwd.Text) < MIN_PASSWORD) then
        MessageDlg(Format(_('La password deve avere almeno %d caratteri.'), [MIN_PASSWORD]), mtWarning, [mbOK], 0)
      else if Assigned(EdPwd2) and (EdPwd.Text <> EdPwd2.Text) then
        MessageDlg(_('Le due password non coincidono.'), mtWarning, [mbOK], 0)
      else if EdPwd.Text = '' then
        MessageDlg(_('Inserisci la password.'), mtWarning, [mbOK], 0)
      else
        Break;
    until False;
    AName := Trim(EdName.Text);
    AId := KRSanitizeOperatorId(EdId.Text);
    APassword := EdPwd.Text;
    EdPwd.Text := '';
    if Assigned(EdPwd2) then EdPwd2.Text := '';
    Result := True;
  finally
    F.Free;
  end;
end;

end.
