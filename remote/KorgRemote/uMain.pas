{ KorgRemote - main window: one program to receive and to give assistance.

  Pages: "Ricevi assistenza" (THostPanel, resident, in the notification
  area), "Dai assistenza" (TClientPanel, started when used), "Informazioni".
  At the first start, when no server is configured, the setup wizard asks
  only for the company server and configures everything else. }
unit uMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Graphics, Dialogs, Menus,
  IniFiles, {$IFNDEF WINDOWS}Process, FileUtil,{$ENDIF} KRUICredits, KRUILang, KRLang, KRTypes, KRUIShared, KRProvisionClient, uHostPanel, uClientPanel, uSetupWizard;

type
  TFormMain = class(TForm)
  private
    FHost: THostPanel;
    FClient: TClientPanel;
    FHostEnabled: Boolean;
    FQuitting: Boolean;
    FSetupDone: Boolean;
    FSavedBounds: TRect;
    FSavedState: TWindowState;
    Pages: TPageControl;
    TabReceive, TabGive, TabAbout: TTabSheet;
    Tray: TTrayIcon;
    TrayMenu: TPopupMenu;
    MainTimer: TTimer;
    {$IFNDEF WINDOWS}
    FNotifiers: TList;   // notify-send processes still running (reaped by MainTick)
    procedure ReapNotifiers;
    {$ENDIF}
    procedure BuildAbout;
    procedure BuildTray;
    function NeedsSetup: Boolean;
    procedure RunSetup;
    procedure HostStatus(Sender: TObject);
    procedure Balloon(const AText: string);
    procedure ChangeServer(Sender: TObject);
    procedure FullScreen(AOn: Boolean);
    procedure FilesDropped(Sender: TObject; const FileNames: array of string);
    procedure RestartForLanguage(Sender: TObject);
    function RestartWarning: string;
    procedure TrayShow(Sender: TObject);
    procedure TrayInterruptAll(Sender: TObject);
    procedure TrayQuit(Sender: TObject);
    procedure MainTick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormDestroy(Sender: TObject);
  public
    { MainHostEnabled must be set before Application.CreateForm }
    constructor Create(AOwner: TComponent); override;
  end;

var
  FormMain: TFormMain;
  { False: another process of this computer receives assistance }
  MainHostEnabled: Boolean = True;

implementation

constructor TFormMain.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  KRUIFitOnShow(Self);
  FHostEnabled := MainHostEnabled;
  Caption := 'Korg Remote';
  Width := 1200;
  Height := 760;
  Position := poScreenCenter;
  OnCloseQuery := @FormCloseQuery;
  OnDestroy := @FormDestroy;
  AllowDropFiles := True;
  OnDropFiles := @FilesDropped;
  KRUICloseForRestart := @RestartForLanguage;
  KRUIRestartWarning := @RestartWarning;
  KRUIInstallTerminationHandler;

  Pages := TPageControl.Create(Self);
  Pages.Parent := Self;
  Pages.Align := alClient;
  TabReceive := Pages.AddTabSheet;
  TabReceive.Caption := _('Ricevi assistenza');
  TabGive := Pages.AddTabSheet;
  TabGive.Caption := _('Dai assistenza');
  TabAbout := Pages.AddTabSheet;
  TabAbout.Caption := _('Informazioni');

  FHost := THostPanel.CreatePanel(Self, TabReceive, FHostEnabled);
  FHost.OnStatus := @HostStatus;
  FHost.OnBalloon := @Balloon;
  FHost.OnChangeServer := @ChangeServer;
  FClient := TClientPanel.CreatePanel(Self, TabGive);
  FClient.OnFullScreen := @FullScreen;
  FClient.OnBalloon := @Balloon;
  BuildAbout;
  KRUIAddCreditsTab(Pages, 'Korg Remote');
  if FHostEnabled then BuildTray;

  if (KRUIParam('connect') <> '') or not FHostEnabled then
    Pages.ActivePage := TabGive
  else
    Pages.ActivePage := TabReceive;
  FClient.ApplyCommandLine;

  // --minimized (autostart), --selftest (no window: the host on the same
  // display must capture the desktop, not this window)
  if KRUIHasFlag('minimized') or (KRUIParam('selftest') <> '') then
    Application.ShowMainForm := False;
  FSetupDone := not NeedsSetup;

  MainTimer := TTimer.Create(Self);
  MainTimer.Interval := 300;
  MainTimer.OnTimer := @MainTick;
end;

procedure TFormMain.BuildAbout;
var
  M: TMemo;
begin
  M := TMemo.Create(Self);
  M.Parent := TabAbout;
  M.Align := alClient;
  M.ReadOnly := True;
  M.ScrollBars := ssAutoVertical;
  M.WordWrap := True;
  M.Lines.Add('Korg Remote ' + KR_PRODUCT_VERSION + ' - ' + _('protocollo') + ' ' +
    IntToStr(KR_PROTOCOL_MAJOR) + '.' + IntToStr(KR_PROTOCOL_MINOR));
  M.Lines.Add('');
  M.Lines.Add(_('Lo stesso programma serve per ricevere assistenza (scheda "Ricevi assistenza": comunica l''ID a chi ' +
    'ti aiuta; puoi sospendere o interrompere una sessione in qualsiasi momento) e per darla (scheda "Dai ' +
    'assistenza", se l''amministratore ti ha abilitato).'));
  M.Lines.Add('');
  M.Lines.Add(_('Cartella dei dati:     ') + KRUIConfigDir);
  M.Lines.Add(_('Configurazione host:   ') + KRUIConfigFile('host'));
  M.Lines.Add(_('Configurazione client: ') + KRUIConfigFile('client'));
  if FileExists(KRUIAppIniFile) then
    M.Lines.Add(_('Impostazioni locali:   ') + KRUIAppIniFile)
  else
    M.Lines.Add(_('Impostazioni locali:   nessun config.ini accanto al programma (') + KRUIAppIniFile + ')');
  if not FHostEnabled then
  begin
    M.Lines.Add('');
    M.Lines.Add(_('Korg Remote è già in esecuzione su questo computer: questa finestra serve solo a dare assistenza.'));
  end;
end;

procedure TFormMain.BuildTray;
var
  MI: TMenuItem;

  procedure Item(const ACaption: string; AHandler: TNotifyEvent);
  begin
    MI := TMenuItem.Create(TrayMenu);
    MI.Caption := ACaption;
    MI.OnClick := AHandler;
    TrayMenu.Items.Add(MI);
  end;

begin
  TrayMenu := TPopupMenu.Create(Self);
  Item(_('Mostra'), @TrayShow);
  Item(_('Interrompi le sessioni ricevute'), @TrayInterruptAll);
  Item(_('Configura server aziendale...'), @ChangeServer);
  Item(_('Esci'), @TrayQuit);
  Tray := TTrayIcon.Create(Self);
  Tray.Hint := 'Korg Remote';
  Tray.PopUpMenu := TrayMenu;
  Tray.OnClick := @TrayShow;
  Tray.Icon.Assign(Application.Icon);
  Tray.Visible := True;
end;

function TFormMain.NeedsSetup: Boolean;

  function ServerOf(const AFile: string): string;
  var
    Ini: TIniFile;
  begin
    Result := '';
    if not FileExists(AFile) then Exit;
    Ini := TIniFile.Create(AFile);
    try
      Result := Trim(Ini.ReadString('Server', 'RendezvousHost', ''));
    finally
      Ini.Free;
    end;
  end;

begin
  Result := not KRUIHasFlag('no-setup') and (KRUIParam('selftest') = '') and
    (ServerOf(KRUIConfigFile('host')) = '') and (ServerOf(KRUIConfigFile('client')) = '');
end;

procedure TFormMain.RunSetup;
var
  A: TKRAppliedConfig;
begin
  if KRRunSetupWizard(A) then
  begin
    FHost.Reload;
    FClient.Reload;
    if FHostEnabled then Balloon(_('Configurato per il server ') + A.ServerName);
  end;
end;

procedure TFormMain.ChangeServer(Sender: TObject);
begin
  if ((FHost.SessionCount > 0) or (FClient.SessionCount > 0)) and
     (MessageDlg(_('Cambiare server chiude le sessioni aperte. Continuare?'), mtConfirmation,
       [mbYes, mbNo], 0) <> mrYes) then Exit;
  RunSetup;
end;

procedure TFormMain.HostStatus(Sender: TObject);
begin
  if Assigned(Tray) then Tray.Hint := 'Korg Remote - ' + FHost.IdText;
end;

procedure TFormMain.Balloon(const AText: string);
{$IFNDEF WINDOWS}
var
  Exe: string;
  P: TProcess;
{$ENDIF}
begin
  if not Assigned(Tray) then Exit;
  {$IFDEF WINDOWS}
  Tray.BalloonTitle := 'Korg Remote';
  Tray.BalloonHint := AText;
  Tray.ShowBalloonHint; // native notification: takes no focus
  {$ELSE}
  // GTK has no native balloon: the LCL shows an ordinary window, which takes
  // the keyboard focus of the assisted desktop (the operator's typing would
  // end up there). A desktop notification instead, when available.
  Exe := FindDefaultExecutablePath('notify-send');
  if Exe = '' then Exit;
  P := TProcess.Create(nil);
  try
    P.Executable := Exe;
    P.Parameters.Add('--app-name=Korg Remote');
    P.Parameters.Add('Korg Remote');
    P.Parameters.Add(AText);
    P.Options := [];
    P.Execute;
    if not Assigned(FNotifiers) then FNotifiers := TList.Create;
    FNotifiers.Add(P);
  except
    P.Free;
  end;
  {$ENDIF}
end;

{$IFNDEF WINDOWS}
procedure TFormMain.ReapNotifiers;
var
  I: Integer;
begin
  if not Assigned(FNotifiers) then Exit;
  for I := FNotifiers.Count - 1 downto 0 do
    if not TProcess(FNotifiers[I]).Running then // waitpid: no zombie
    begin
      TProcess(FNotifiers[I]).Free;
      FNotifiers.Delete(I);
    end;
end;
{$ENDIF}

{ 0.12.1: only WindowState. Before, BorderStyle was changed too: that
  recreates the window (GTK2 and Windows) and the window could stay at 1x1
  pixels or lose its border / keyboard focus when going back. The full
  screen state removes the border by itself (window manager on Linux, LCL on
  Windows). }
procedure TFormMain.FullScreen(AOn: Boolean);
begin
  if AOn then
  begin
    if WindowState <> wsFullScreen then
    begin
      FSavedBounds := BoundsRect;
      FSavedState := WindowState;
    end;
    Pages.ShowTabs := False;
    WindowState := wsFullScreen;
  end
  else
  begin
    Pages.ShowTabs := True;
    { GTK2: when the window manager confirms the full screen, the LCL turns
      WindowState back to wsNormal (its window-state callback does not know
      SIZE_FULLSCREEN): "WindowState := wsNormal" was then a no-op and the
      window stayed in full screen. This was the bug "cannot go back to the
      normal window". Resync first, then leave: wsNormal / wsMaximized call
      gtk_window_unfullscreen on the real state of the window. }
    if WindowState <> wsFullScreen then WindowState := wsFullScreen;
    if FSavedState = wsMaximized then
      WindowState := wsMaximized
    else
    begin
      WindowState := wsNormal;
      BoundsRect := FSavedBounds;
    end;
  end;
end;

procedure TFormMain.FilesDropped(Sender: TObject; const FileNames: array of string);
begin
  if Pages.ActivePage = TabGive then FClient.DropFiles(FileNames);
end;

procedure TFormMain.RestartForLanguage(Sender: TObject);
begin
  FQuitting := True;
  Close;
end;

function TFormMain.RestartWarning: string;
begin
  Result := '';
  if (FHost.SessionCount > 0) or (FClient.SessionCount > 0) then
    Result := _('Il riavvio chiude le sessioni aperte.');
end;

procedure TFormMain.TrayShow(Sender: TObject);
begin
  Show;
  WindowState := wsNormal;
  BringToFront;
end;

procedure TFormMain.TrayInterruptAll(Sender: TObject);
begin
  FHost.InterruptAll;
end;

procedure TFormMain.TrayQuit(Sender: TObject);
begin
  FQuitting := True;
  Close;
end;

procedure TFormMain.MainTick(Sender: TObject);
begin
  {$IFNDEF WINDOWS}
  ReapNotifiers;
  {$ENDIF}
  if KRUITerminationRequested and not FQuitting then
  begin
    // system shutdown / kill: close the sessions in order (RELEASE_ALL, audit)
    FQuitting := True;
    Close;
    Exit;
  end;
  if not FSetupDone then
  begin
    FSetupDone := True;
    if not Visible then TrayShow(nil);
    RunSetup;
  end;
end;

procedure TFormMain.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  // closing the window keeps "Ricevi assistenza" running in the notification area
  if not FQuitting and FHostEnabled and Assigned(Tray) and Tray.Visible then
  begin
    CanClose := False;
    Hide;
  end;
end;

procedure TFormMain.FormDestroy(Sender: TObject);
begin
  if Assigned(MainTimer) then MainTimer.Enabled := False;
  FClient.Shutdown;
  FHost.Shutdown;
  {$IFNDEF WINDOWS}
  if Assigned(FNotifiers) then
  begin
    ReapNotifiers;
    FNotifiers.Free; // the ones still running are left to finish by themselves
  end;
  {$ENDIF}
end;

end.
