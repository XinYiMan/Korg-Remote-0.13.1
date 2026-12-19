{ Korg Remote - language of the programs with a window: which one to use at
  the start, the choice of the user, the texts of the LCL itself (buttons of
  the messages).

  The choice belongs to the person, not to the computer:
  ~/.config/korgremote/ui.ini, %APPDATA%\KorgRemote\ui.ini on Windows.
  The language is loaded when this unit starts, before any window. It
  changes with a restart of the program, which is offered at once.
  Depends only on the LCL and KRLang. }
unit KRUILang;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, KRLang;

{ "Lingua / Language" and the list, at AX, AY of AParent. }
function KRUIAddLanguageChoice(AOwner: TComponent; AParent: TWinControl; AX, AY: Integer): TComboBox;
{ True in a process started by the restart: the old one may still be closing. }
function KRUIRestarted: Boolean;

{ The windows are laid out for Italian: where a text of another language is
  longer, buttons and check boxes are widened and what is on their right is
  moved. Done once, when the form is shown (it is then already scaled to the
  screen). Uses OnShow of the form. }
procedure KRUIFitOnShow(AForm: TForm);

var
  { Closes the program for the restart, without questions (default:
    Application.Terminate). The new process has already been started. }
  KRUICloseForRestart: TNotifyEvent = nil;
  { Optional: False when restarting now would interrupt something; the text
    is shown in the question. }
  KRUIRestartWarning: function: string of object = nil;

implementation

uses
  IniFiles, Process, Graphics, Math;

const
  RESTART_FLAG = '--restarted';

function UserFile: string;
begin
  {$IFDEF WINDOWS}
  Result := GetEnvironmentVariable('APPDATA');
  if Result <> '' then Result := IncludeTrailingPathDelimiter(Result) + 'KorgRemote\ui.ini';
  {$ELSE}
  Result := GetEnvironmentVariable('XDG_CONFIG_HOME');
  if Result = '' then Result := IncludeTrailingPathDelimiter(GetUserDir) + '.config';
  Result := IncludeTrailingPathDelimiter(Result) + 'korgremote/ui.ini';
  {$ENDIF}
end;

function ReadChoice: string;
var
  Ini: TIniFile;
begin
  Result := '';
  if (UserFile = '') or not FileExists(UserFile) then Exit;
  try
    Ini := TIniFile.Create(UserFile);
    try
      Result := Ini.ReadString('UI', 'Language', '');
    finally
      Ini.Free;
    end;
  except
    // unreadable: the language of the system
  end;
end;

function WriteChoice(L: TKRLanguage): Boolean;
var
  Ini: TIniFile;
begin
  Result := False;
  if UserFile = '' then Exit;
  try
    ForceDirectories(ExtractFileDir(UserFile));
    Ini := TIniFile.Create(UserFile);
    try
      Ini.WriteString('UI', 'Language', KR_LANGUAGE_CODES[L]);
      Result := True;
    finally
      Ini.Free;
    end;
  except
    on E: Exception do
      MessageDlg(E.Message, mtError, [mbOK], 0);
  end;
end;

function KRUIRestarted: Boolean;
var
  I: Integer;
begin
  for I := 1 to ParamCount do
    if ParamStr(I) = RESTART_FLAG then Exit(True);
  Result := False;
end;

{ Yes / No / Cancel... of the messages are texts of the LCL }
function TranslateLcl(Name, Value: AnsiString; Hash: LongInt; Arg: Pointer): AnsiString;
begin
  Result := _(Value);
end;

procedure LoadLanguage;
var
  I: Integer;
  S: string;
  L: TKRLanguage;
begin
  S := '';
  for I := 1 to ParamCount do
    if Copy(ParamStr(I), 1, 7) = '--lang=' then S := Copy(ParamStr(I), 8, MaxInt);
  if not KRTryLanguage(S, L) and not KRTryLanguage(GetEnvironmentVariable('KR_LANG'), L) and
     not KRTryLanguage(ReadChoice, L) then
    L := KRSystemLanguage;
  KRSetLanguage(L);
  SetResourceStrings(@TranslateLcl, nil);
end;

type
  TLanguageCombo = class(TComboBox)
  private
    procedure Changed(Sender: TObject);
  end;

procedure TLanguageCombo.Changed(Sender: TObject);
var
  L, Old: TKRLanguage;
  Q: string;
  P: TProcess;
  I: Integer;
begin
  if ItemIndex < 0 then Exit;
  L := TKRLanguage(ItemIndex);
  if L = KRLanguage then Exit;
  if not WriteChoice(L) then Exit;
  // the question in the language just chosen
  Old := KRLanguage;
  KRSetLanguage(L);
  Q := _('La nuova lingua si vede dal prossimo avvio. Riavviare adesso?');
  if Assigned(KRUIRestartWarning) and (KRUIRestartWarning() <> '') then
    Q := KRUIRestartWarning() + LineEnding + LineEnding + Q;
  KRSetLanguage(Old);
  if MessageDlg(Q, mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  P := TProcess.Create(nil);
  try
    P.Executable := ParamStr(0);
    for I := 1 to ParamCount do
      if (ParamStr(I) <> RESTART_FLAG) and (Copy(ParamStr(I), 1, 7) <> '--lang=') then
        P.Parameters.Add(ParamStr(I));
    P.Parameters.Add(RESTART_FLAG);
    try
      P.Execute;
    except
      on E: Exception do
      begin
        MessageDlg(E.Message, mtError, [mbOK], 0);
        Exit;
      end;
    end;
  finally
    P.Free;
  end;
  if Assigned(KRUICloseForRestart) then KRUICloseForRestart(nil)
  else Application.Terminate;
end;

function KRUIAddLanguageChoice(AOwner: TComponent; AParent: TWinControl; AX, AY: Integer): TComboBox;
var
  Lb: TLabel;
  C: TLanguageCombo;
  L: TKRLanguage;
begin
  Lb := TLabel.Create(AOwner);
  Lb.Parent := AParent;
  Lb.Left := AX;
  Lb.Top := AY + 5;
  // in two languages: who needs it may not read the current one
  if KRLanguage = klEnglish then Lb.Caption := 'Language:'
  else Lb.Caption := _('Lingua') + ' / Language:';
  C := TLanguageCombo.Create(AOwner);
  C.Parent := AParent;
  C.Style := csDropDownList;
  for L := Low(TKRLanguage) to High(TKRLanguage) do C.Items.Add(KR_LANGUAGE_NAMES[L]);
  C.ItemIndex := Ord(KRLanguage);
  C.SetBounds(AX + 130, AY, 150, 28);
  C.AnchorSideLeft.Control := Lb;
  C.AnchorSideLeft.Side := asrRight;
  C.BorderSpacing.Left := 10;
  C.OnChange := @C.Changed;
  Result := C;
end;

procedure KRUIFitTexts(ARoot: TWinControl);
var
  Bmp: TBitmap;

  function WidthOf(C: TControl): Integer;
  var
    L: string;
    W: Integer;
  begin
    Result := C.Width;
    W := 0;
    Bmp.Canvas.Font.Assign(C.Font);
    if (C is TLabel) and TLabel(C).WordWrap then Exit;
    for L in string(C.Caption).Split([LineEnding]) do
      W := Max(W, Bmp.Canvas.TextWidth(StringReplace(L, '&', '', [])));
    if C is TLabel then Result := W
    else if C is TButton then Result := Max(Result, W + Bmp.Canvas.TextWidth('MM'))
    else if (C is TCheckBox) or (C is TRadioButton) then Result := W + 2 * Bmp.Canvas.TextHeight('M');
  end;

  procedure Fit(P: TWinControl);
  var
    L: TList;
    RightOf: array of Integer;
    I, J, W, Edge: Integer;
    A, B: TControl;
  begin
    L := TList.Create;
    try
      for I := 0 to P.ControlCount - 1 do
      begin
        A := P.Controls[I];
        if (A is TWinControl) and (TWinControl(A).ControlCount > 0) then Fit(TWinControl(A));
        // only what has a fixed place, not what follows an edge or another control
        if (A.Align <> alNone) or not (akLeft in A.Anchors) or (A.AnchorSideLeft.Control <> nil) then Continue;
        J := 0;
        while (J < L.Count) and (TControl(L[J]).Left <= A.Left) do Inc(J);
        L.Insert(J, A);
      end;
      RightOf := nil;
      SetLength(RightOf, L.Count);
      for I := 0 to L.Count - 1 do
      begin
        A := TControl(L[I]);
        Edge := 0;
        // the nearest one on the left on the same line
        for J := 0 to I - 1 do
        begin
          B := TControl(L[J]);
          if (B.Top + B.Height div 2 < A.Top + A.Height) and (B.Top + B.Height > A.Top + A.Height div 4) and
             (B.Top < A.Top + A.Height div 2) then
            Edge := Max(Edge, RightOf[J]);
        end;
        if (Edge > 0) and (A.Left < Edge + 4) then A.Left := Edge + 6;
        W := WidthOf(A);
        if (A is TButton) and (W > A.Width) then A.Width := W;
        RightOf[I] := A.Left + W;
      end;
    finally
      L.Free;
    end;
  end;

begin
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(1, 1);
    Fit(ARoot);
  finally
    Bmp.Free;
  end;
end;

type
  TFitter = class
    class procedure FormShow(Sender: TObject);
  end;

class procedure TFitter.FormShow(Sender: TObject);
begin
  TForm(Sender).OnShow := nil;
  KRUIFitTexts(TForm(Sender));
end;

procedure KRUIFitOnShow(AForm: TForm);
begin
  AForm.OnShow := @TFitter.FormShow;
end;

initialization
  LoadLanguage;
end.
