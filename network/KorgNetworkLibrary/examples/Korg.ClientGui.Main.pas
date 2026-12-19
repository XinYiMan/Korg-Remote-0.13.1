{ ===========================================================================
  Korg.ClientGui.Main
  ---------------------------------------------------------------------------
  Main window of the graphical test client (Korg.Client.GUI).

  Layout and components live in Korg.ClientGui.Main.lfm (edit them in the
  Lazarus form designer); this unit only contains the behaviour.

  THREADING MODEL - the important part of this unit:
    Every TKorgClient / IKorgPeerSession event fires on a library worker
    thread (Indy reader threads, negotiation threads, session sender/
    watchdog threads). LCL controls may only be touched from the main
    thread. So every event handler below does nothing but copy its
    arguments into a TGuiEvent object and push it onto a lock-protected
    queue; a 30 ms TTimer on the main thread drains that queue and updates
    the UI. Blocking library calls (Register, Stop) run on short-lived
    TGuiWorker threads so the window never freezes.

  Test channels used by the "Test" tab (both sides must run this client):
    korgChannelTelemetry (5)  reliable "PING <tick>" / "PONG <tick>" -> RTT
    korgChannelScreen    (4)  unreliable "U <seq>" burst              -> loss %
    TestReliableChannel  (100) reliable "R <seq>" burst               -> order check
  =========================================================================== }
unit Korg.ClientGui.Main;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, Generics.Collections,
  Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Dialogs, Graphics, Spin,
  Clipbrd, LCLIntf,
  Korg.Network.Types, Korg.Network.Session, Korg.Network.Client;

const
  TestReliableChannel = Word(100);

type
  TGuiEventKind = (
    geLog, geError, geState, geConnected,
    geData, geDisconnected, geMsgDelivered, geMsgFailed,
    geFileStarted, geFileProgress, geFileCompleted, geFileFailed,
    geRegisterDone, geStopDone
  );

  { One marshalled library event (worker thread -> main thread). }
  TGuiEvent = class
  public
    Kind: TGuiEventKind;
    Text, Text2: string;
    Session: IKorgPeerSession;
    Channel: Word;
    DeliveryKind: TKorgDeliveryKind;
    Data: TBytes;
    Int1, Int2: Int64;
    Pct: Double;
    OldState, NewState: TKorgClientState;
    Ok: Boolean;
  end;

  TGuiWorkerProc = procedure of object;

  { Runs one blocking call off the main thread. }
  TGuiWorker = class(TThread)
  private
    FProc: TGuiWorkerProc;
  protected
    procedure Execute; override;
  public
    constructor Create(AProc: TGuiWorkerProc);
  end;

  { TKorgMainForm }
  TKorgMainForm = class(TForm)
    // --- designer-managed components (see Korg.ClientGui.Main.lfm)
    PnlTop: TPanel;
    PnlServer: TPanel;
    LblHost: TLabel;
    EdHost: TEdit;
    LblTcp: TLabel;
    SpTcp: TSpinEdit;
    LblUdp: TLabel;
    SpUdp: TSpinEdit;
    CbNoUdp: TCheckBox;
    CbNoTcp: TCheckBox;
    BtnRegister: TButton;
    PnlId: TPanel;
    LblMyIdCaption: TLabel;
    LblMyId: TLabel;
    BtnCopyId: TButton;
    LblStateCaption: TLabel;
    LblState: TLabel;
    PnlPeer: TPanel;
    LblPeer: TLabel;
    EdPeer: TEdit;
    BtnConnect: TButton;
    BtnCloseSession: TButton;
    LblMethodCaption: TLabel;
    LblMethod: TLabel;
    Pages: TPageControl;
    TabChat: TTabSheet;
    PnlChatInput: TPanel;
    EdChat: TEdit;
    BtnSendChat: TButton;
    MemoChat: TMemo;
    TabFiles: TTabSheet;
    PnlFilesTop: TPanel;
    BtnSendFile: TButton;
    LblDownloads: TLabel;
    EdDownloads: TEdit;
    BtnChooseDownloads: TButton;
    BtnOpenDownloads: TButton;
    LvFiles: TListView;
    TabTests: TTabSheet;
    PnlTestsTop: TPanel;
    BtnPing: TButton;
    LblBurst: TLabel;
    SpBurst: TSpinEdit;
    BtnUnrelBurst: TButton;
    BtnRelBurst: TButton;
    BtnResetCounters: TButton;
    MemoStats: TMemo;
    TabLog: TTabSheet;
    PnlLogTop: TPanel;
    CbVerbose: TCheckBox;
    BtnClearLog: TButton;
    MemoLog: TMemo;
    Status: TStatusBar;
    TmrPump: TTimer;
    TmrUnrel: TTimer;
    TmrStartup: TTimer;
    DlgOpen: TOpenDialog;
    DlgDir: TSelectDirectoryDialog;

    // --- designer-assigned event handlers
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure BtnRegisterClick(Sender: TObject);
    procedure BtnCopyIdClick(Sender: TObject);
    procedure BtnConnectClick(Sender: TObject);
    procedure BtnCloseSessionClick(Sender: TObject);
    procedure BtnSendChatClick(Sender: TObject);
    procedure EdChatKeyPress(Sender: TObject; var Key: Char);
    procedure EdPeerKeyPress(Sender: TObject; var Key: Char);
    procedure BtnSendFileClick(Sender: TObject);
    procedure BtnOpenDownloadsClick(Sender: TObject);
    procedure BtnChooseDownloadsClick(Sender: TObject);
    procedure BtnPingClick(Sender: TObject);
    procedure BtnUnrelBurstClick(Sender: TObject);
    procedure BtnRelBurstClick(Sender: TObject);
    procedure BtnResetCountersClick(Sender: TObject);
    procedure BtnClearLogClick(Sender: TObject);
    procedure TmrPumpTimer(Sender: TObject);
    procedure TmrUnrelTimer(Sender: TObject);
    procedure TmrStartupTimer(Sender: TObject);
  private
    // --- library objects
    FClient: TKorgClient;
    FSession: IKorgPeerSession;
    FBusy: Boolean;
    FCloseRequested: Boolean;
    FRegisterTimeoutMs: Integer;
    FAutoRegister: Boolean;
    FAutoConnectId: string;

    // --- cross-thread event queue
    FQueueLock: SyncObjs.TCriticalSection;
    FQueue: specialize TObjectList<TGuiEvent>;

    // --- test counters (main thread only)
    FUnrelSent, FUnrelRecv: Int64;
    FUnrelMaxSeq: Int64;
    FUnrelToSend: Integer;
    FRelSent, FRelDelivered, FRelFailed, FRelRecv: Int64;
    FRelOutOfOrder, FRelLastSeq: Int64;
    FPingCount: Integer;
    FPingSum, FPingMin, FPingMax: Int64;
    FSessionStart: QWord;

    procedure ParseCommandLine;

    // queue
    procedure Push(AEvent: TGuiEvent);
    function NewEvent(AKind: TGuiEventKind): TGuiEvent;
    procedure HandleGuiEvent(E: TGuiEvent);

    // UI helpers
    procedure AppendLog(const S: string);
    procedure AppendChat(const S: string);
    procedure UpdateControls;
    procedure UpdateStats;
    function FindFileItem(const ATransferId: string): TListItem;
    procedure AdoptSession(ASession: IKorgPeerSession);
    procedure DropSession(const AReason: string);
    procedure HookSession(ASession: IKorgPeerSession);
    procedure UnhookSession(ASession: IKorgPeerSession);
    procedure HandleTestData(AChannel: Word; AKind: TKorgDeliveryKind; const S: string);

    // worker bodies (run off the main thread)
    procedure WorkerRegister;
    procedure WorkerStop;

    // library events (WORKER THREADS - only Push() allowed here)
    procedure LibLog(Sender: TObject; const MessageText: string);
    procedure LibError(Sender: TObject; const AMessage: string);
    procedure LibState(Sender: TObject; AOldState, ANewState: TKorgClientState);
    procedure LibConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);
    procedure LibData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind; const AData: TBytes);
    procedure LibDisconnected(Sender: TObject; const AReason: string);
    procedure LibMsgDelivered(Sender: TObject; AMessageId: Int64; AChannel: Word);
    procedure LibMsgFailed(Sender: TObject; AMessageId: Int64; AChannel: Word);
    procedure LibFileStarted(Sender: TObject; const ATransferId, AFileName: string; ATotalBytes: Int64);
    procedure LibFileProgress(Sender: TObject; const AProgress: TKorgFileProgress);
    procedure LibFileCompleted(Sender: TObject; const ATransferId, AReason: string);
    procedure LibFileFailed(Sender: TObject; const ATransferId, AReason: string);
  end;

var
  KorgMainForm: TKorgMainForm;

implementation

{$R *.lfm}

const
  MethodNames: array[TKorgConnectionMethod] of string =
    ('sconosciuto', 'UDP diretto', 'TCP diretto', 'Relay');
  StateNames: array[TKorgClientState] of string =
    ('Disconnesso', 'Connessione...', 'Registrato', 'Negoziazione...', 'Connesso', 'Arresto...');
  KindNames: array[TKorgDeliveryKind] of string = ('unreliable', 'reliable', 'file');
  MaxLogLines = 3000;

{ ---- TGuiWorker ------------------------------------------------------------ }

constructor TGuiWorker.Create(AProc: TGuiWorkerProc);
begin
  FProc := AProc;
  FreeOnTerminate := True;
  inherited Create(False);
end;

procedure TGuiWorker.Execute;
begin
  FProc();
end;

{ ---- form lifecycle -------------------------------------------------------- }

procedure TKorgMainForm.FormCreate(Sender: TObject);
begin
  FQueueLock := SyncObjs.TCriticalSection.Create;
  FQueue := specialize TObjectList<TGuiEvent>.Create(False);
  FRegisterTimeoutMs := KORG_DEFAULT_NEGOTIATION_TIMEOUT_MS;

  // runtime-dependent defaults (everything static is in the .lfm)
  SpTcp.Value := KORG_DEFAULT_RENDEZVOUS_TCP_PORT;
  SpUdp.Value := KORG_DEFAULT_RENDEZVOUS_UDP_PORT;
  LblState.Caption := StateNames[kcsDisconnected];
  EdDownloads.Text := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'KorgDownloads';
  Pages.ActivePage := TabChat;

  BtnResetCountersClick(nil);
  ParseCommandLine;
  UpdateControls;
  UpdateStats;

  TmrStartup.Enabled := FAutoRegister;
end;

procedure TKorgMainForm.FormDestroy(Sender: TObject);
var
  I: Integer;
begin
  TmrPump.Enabled := False;
  TmrUnrel.Enabled := False;
  // Normally FormCloseQuery has already stopped everything via a worker;
  // this is the safety net (e.g. application terminated another way).
  if Assigned(FSession) then
  begin
    UnhookSession(FSession);
    FSession.Close;
    FSession := nil;
  end;
  if Assigned(FClient) then
  begin
    FClient.OnLog := nil;
    FClient.OnError := nil;
    FClient.OnConnectionStateChanged := nil;
    FClient.OnConnected := nil;
    FClient.Stop;
    FreeAndNil(FClient);
  end;
  for I := 0 to FQueue.Count - 1 do
    FQueue[I].Free;
  FreeAndNil(FQueue);
  FreeAndNil(FQueueLock);
end;

{ Command line:
    Korg.Client.GUI [host [tcpPort [udpPort]]] [options]
  options:
    --registra          register automatically at startup
    --connetti=ID       register, then connect to peer ID
    --no-udp            tick "Disabilita UDP"
    --no-tcp            tick "Disabilita TCP diretto"
    --relay             same as --no-udp --no-tcp (force the relay)
    --download=DIR      folder for received files }
procedure TKorgMainForm.ParseCommandLine;
var
  I, Positional: Integer;
  A: string;
begin
  Positional := 0;
  for I := 1 to ParamCount do
  begin
    A := ParamStr(I);
    if A = '--registra' then FAutoRegister := True
    else if Copy(A, 1, 11) = '--connetti=' then
    begin
      FAutoConnectId := UpperCase(Trim(Copy(A, 12, MaxInt)));
      FAutoRegister := True;
    end
    else if A = '--no-udp' then CbNoUdp.Checked := True
    else if A = '--no-tcp' then CbNoTcp.Checked := True
    else if A = '--relay' then
    begin
      CbNoUdp.Checked := True;
      CbNoTcp.Checked := True;
    end
    else if Copy(A, 1, 11) = '--download=' then EdDownloads.Text := Copy(A, 12, MaxInt)
    else if Copy(A, 1, 2) <> '--' then
    begin
      Inc(Positional);
      case Positional of
        1: EdHost.Text := A;
        2: SpTcp.Value := StrToIntDef(A, SpTcp.Value);
        3: SpUdp.Value := StrToIntDef(A, SpUdp.Value);
      end;
    end;
  end;
end;

procedure TKorgMainForm.TmrStartupTimer(Sender: TObject);
begin
  TmrStartup.Enabled := False;
  if not Assigned(FClient) and not FBusy then
    BtnRegisterClick(nil);
end;


{ ---- event queue ---------------------------------------------------------- }

function TKorgMainForm.NewEvent(AKind: TGuiEventKind): TGuiEvent;
begin
  Result := TGuiEvent.Create;
  Result.Kind := AKind;
end;

procedure TKorgMainForm.Push(AEvent: TGuiEvent);
begin
  FQueueLock.Enter;
  try
    FQueue.Add(AEvent);
  finally
    FQueueLock.Leave;
  end;
end;

procedure TKorgMainForm.TmrPumpTimer(Sender: TObject);
var
  Batch: specialize TObjectList<TGuiEvent>;
  I: Integer;
begin
  Batch := specialize TObjectList<TGuiEvent>.Create(True);
  try
    FQueueLock.Enter;
    try
      for I := 0 to FQueue.Count - 1 do
        Batch.Add(FQueue[I]);
      FQueue.Clear;
    finally
      FQueueLock.Leave;
    end;
    if Batch.Count = 0 then Exit;
    MemoLog.Lines.BeginUpdate;
    try
      for I := 0 to Batch.Count - 1 do
        try
          HandleGuiEvent(Batch[I]);
        except
          on E: Exception do
            AppendLog('[gui] eccezione gestendo evento: ' + E.Message);
        end;
    finally
      MemoLog.Lines.EndUpdate;
    end;
    UpdateStats;
  finally
    Batch.Free;
  end;
end;

{ ---- library callbacks (worker threads) ------------------------------------ }

procedure TKorgMainForm.LibLog(Sender: TObject; const MessageText: string);
var E: TGuiEvent;
begin
  E := NewEvent(geLog); E.Text := MessageText; Push(E);
end;

procedure TKorgMainForm.LibError(Sender: TObject; const AMessage: string);
var E: TGuiEvent;
begin
  E := NewEvent(geError); E.Text := AMessage; Push(E);
end;

procedure TKorgMainForm.LibState(Sender: TObject; AOldState, ANewState: TKorgClientState);
var E: TGuiEvent;
begin
  E := NewEvent(geState); E.OldState := AOldState; E.NewState := ANewState; Push(E);
end;

procedure TKorgMainForm.LibConnected(Sender: TObject; ASession: IKorgPeerSession; const APeerId: string);
var E: TGuiEvent;
begin
  // Hook immediately, on this thread, so no early frame is lost before the
  // main thread gets round to processing the event.
  HookSession(ASession);
  E := NewEvent(geConnected); E.Session := ASession; E.Text := APeerId; Push(E);
end;

procedure TKorgMainForm.LibData(Sender: TObject; AChannel: Word; AKind: TKorgDeliveryKind; const AData: TBytes);
var E: TGuiEvent;
begin
  E := NewEvent(geData); E.Channel := AChannel; E.DeliveryKind := AKind;
  E.Data := Copy(AData, 0, Length(AData)); Push(E);
end;

procedure TKorgMainForm.LibDisconnected(Sender: TObject; const AReason: string);
var E: TGuiEvent;
begin
  E := NewEvent(geDisconnected); E.Text := AReason; Push(E);
end;

procedure TKorgMainForm.LibMsgDelivered(Sender: TObject; AMessageId: Int64; AChannel: Word);
var E: TGuiEvent;
begin
  E := NewEvent(geMsgDelivered); E.Int1 := AMessageId; E.Channel := AChannel; Push(E);
end;

procedure TKorgMainForm.LibMsgFailed(Sender: TObject; AMessageId: Int64; AChannel: Word);
var E: TGuiEvent;
begin
  E := NewEvent(geMsgFailed); E.Int1 := AMessageId; E.Channel := AChannel; Push(E);
end;

procedure TKorgMainForm.LibFileStarted(Sender: TObject; const ATransferId, AFileName: string; ATotalBytes: Int64);
var E: TGuiEvent;
begin
  E := NewEvent(geFileStarted); E.Text := ATransferId; E.Text2 := AFileName; E.Int2 := ATotalBytes; Push(E);
end;

procedure TKorgMainForm.LibFileProgress(Sender: TObject; const AProgress: TKorgFileProgress);
var E: TGuiEvent;
begin
  E := NewEvent(geFileProgress); E.Text := AProgress.TransferId; E.Text2 := AProgress.FileName;
  E.Int1 := AProgress.BytesTransferred; E.Int2 := AProgress.TotalBytes; E.Pct := AProgress.Percentage;
  Push(E);
end;

procedure TKorgMainForm.LibFileCompleted(Sender: TObject; const ATransferId, AReason: string);
var E: TGuiEvent;
begin
  E := NewEvent(geFileCompleted); E.Text := ATransferId; E.Text2 := AReason; Push(E);
end;

procedure TKorgMainForm.LibFileFailed(Sender: TObject; const ATransferId, AReason: string);
var E: TGuiEvent;
begin
  E := NewEvent(geFileFailed); E.Text := ATransferId; E.Text2 := AReason; Push(E);
end;

procedure TKorgMainForm.HookSession(ASession: IKorgPeerSession);
begin
  ASession.SetOnData(@LibData);
  ASession.SetOnDisconnected(@LibDisconnected);
  ASession.SetOnMessageDelivered(@LibMsgDelivered);
  ASession.SetOnMessageFailed(@LibMsgFailed);
  ASession.SetOnFileTransferStarted(@LibFileStarted);
  ASession.SetOnFileTransferProgress(@LibFileProgress);
  ASession.SetOnFileTransferCompleted(@LibFileCompleted);
  ASession.SetOnFileTransferFailed(@LibFileFailed);
end;

procedure TKorgMainForm.UnhookSession(ASession: IKorgPeerSession);
begin
  ASession.SetOnData(nil);
  ASession.SetOnDisconnected(nil);
  ASession.SetOnMessageDelivered(nil);
  ASession.SetOnMessageFailed(nil);
  ASession.SetOnFileTransferStarted(nil);
  ASession.SetOnFileTransferProgress(nil);
  ASession.SetOnFileTransferCompleted(nil);
  ASession.SetOnFileTransferFailed(nil);
end;

{ ---- worker bodies --------------------------------------------------------- }

procedure TKorgMainForm.WorkerRegister;
var
  E: TGuiEvent;
  Ok: Boolean;
  Err: string;
begin
  Err := '';
  try
    Ok := FClient.Register(FRegisterTimeoutMs);
  except
    on Ex: Exception do
    begin
      Ok := False;
      Err := Ex.Message;
    end;
  end;
  E := NewEvent(geRegisterDone);
  E.Ok := Ok;
  E.Text := Err;
  if Ok then E.Text2 := FClient.ClientId;
  Push(E);
end;

procedure TKorgMainForm.WorkerStop;
var
  S: IKorgPeerSession;
begin
  // FSession is not touched by the main thread while FBusy is set.
  S := FSession;
  if Assigned(S) then
  begin
    UnhookSession(S);
    try S.Close; except end;
  end;
  S := nil;
  try
    if Assigned(FClient) then FClient.Stop;
  except
  end;
  Push(NewEvent(geStopDone));
end;

{ ---- main-thread event handling ------------------------------------------- }

procedure TKorgMainForm.HandleGuiEvent(E: TGuiEvent);
var
  Item: TListItem;
  S: string;
begin
  case E.Kind of
    geLog:
      if CbVerbose.Checked then AppendLog('[lib] ' + E.Text);

    geError:
      begin
        AppendLog('[ERRORE] ' + E.Text);
        Status.SimpleText := 'Errore: ' + E.Text;
      end;

    geState:
      begin
        AppendLog(Format('[stato] %s -> %s', [StateNames[E.OldState], StateNames[E.NewState]]));
        UpdateControls;
      end;

    geConnected:
      if FBusy or (Assigned(FSession) and FSession.Connected) then
      begin
        AppendLog('[sessione] rifiutata una seconda sessione da ' + E.Text +
          ' (questo client di test gestisce una sessione alla volta)');
        UnhookSession(E.Session);
        E.Session.Close;
      end
      else
        AdoptSession(E.Session);

    geData:
      if Assigned(FSession) then
      begin
        S := KorgBytesToStr(E.Data);
        if E.Channel = korgChannelChat then
          AppendChat(FormatDateTime('hh:nn:ss', Now) + '  ' + FSession.PeerId + ' > ' + S)
        else if E.Channel in [korgChannelTelemetry, korgChannelScreen, TestReliableChannel] then
          HandleTestData(E.Channel, E.DeliveryKind, S)
        else
          AppendLog(Format('[dati] canale=%d tipo=%s byte=%d',
            [E.Channel, KindNames[E.DeliveryKind], Length(E.Data)]));
      end;

    geDisconnected:
      DropSession(E.Text);

    geMsgDelivered:
      if E.Channel = TestReliableChannel then Inc(FRelDelivered);

    geMsgFailed:
      begin
        if E.Channel = TestReliableChannel then Inc(FRelFailed);
        AppendLog(Format('[reliable] messaggio %d sul canale %d FALLITO (tentativi esauriti)',
          [E.Int1, E.Channel]));
      end;

    geFileStarted:
      begin
        Item := FindFileItem(E.Text);
        if Item = nil then
        begin
          // not one of ours: it is an incoming transfer
          Item := LvFiles.Items.Add;
          Item.Caption := 'Ricevuto';
          Item.SubItems.Add(E.Text2);
          Item.SubItems.Add(Format('%.0n B', [E.Int2 * 1.0]));
          Item.SubItems.Add('0 %');
          Item.SubItems.Add('in ricezione...');
          Item.SubItems.Add(E.Text); // hidden column 6: transfer id
        end;
        AppendLog(Format('[file] avviato %s (%s, %d byte)', [E.Text, E.Text2, E.Int2]));
      end;

    geFileProgress:
      begin
        Item := FindFileItem(E.Text);
        if Assigned(Item) then
        begin
          Item.SubItems[2] := Format('%.1f %%', [E.Pct]);
          Item.SubItems[1] := Format('%.0n B', [E.Int2 * 1.0]);
        end;
      end;

    geFileCompleted:
      begin
        Item := FindFileItem(E.Text);
        if Assigned(Item) then
        begin
          Item.SubItems[2] := '100 %';
          Item.SubItems[3] := 'completato: ' + E.Text2;
        end;
        AppendLog('[file] completato ' + E.Text + ' -> ' + E.Text2);
      end;

    geFileFailed:
      begin
        Item := FindFileItem(E.Text);
        if Assigned(Item) then Item.SubItems[3] := 'FALLITO: ' + E.Text2;
        AppendLog('[file] FALLITO ' + E.Text + ': ' + E.Text2);
      end;

    geRegisterDone:
      begin
        FBusy := False;
        if E.Ok then
        begin
          LblMyId.Caption := E.Text2;
          Caption := 'Korg Client - ' + E.Text2;
          Status.SimpleText := 'Registrato come ' + E.Text2 +
            '. Comunica questo ID all''altro client, oppure inserisci il suo e premi Connetti.';
          AppendLog('[registrazione] OK, ID = ' + E.Text2);
          if FAutoConnectId <> '' then
          begin
            EdPeer.Text := FAutoConnectId;
            FAutoConnectId := '';
            UpdateControls;
            BtnConnectClick(nil);
          end;
        end
        else
        begin
          AppendLog('[registrazione] FALLITA ' + E.Text);
          Status.SimpleText := 'Registrazione fallita: il Rendezvous server è avviato e raggiungibile?';
          FreeAndNil(FClient);
        end;
        UpdateControls;
        if FCloseRequested then Close;
      end;

    geStopDone:
      begin
        FBusy := False;
        FSession := nil;
        FreeAndNil(FClient);
        LblMyId.Caption := '—';
        LblMethod.Caption := '—';
        Caption := 'Korg Client - test infrastruttura';
        Status.SimpleText := 'Disconnesso dal rendezvous.';
        AppendLog('[client] arrestato');
        UpdateControls;
        if FCloseRequested then Close;
      end;
  end;
end;

procedure TKorgMainForm.AdoptSession(ASession: IKorgPeerSession);
begin
  FSession := ASession;
  FSession.DownloadDirectory := EdDownloads.Text;
  FSessionStart := GetTickCount64;
  LblMethod.Caption := MethodNames[FSession.ConnectionMethod];
  case FSession.ConnectionMethod of
    kcmUdpDirect: LblMethod.Font.Color := clGreen;
    kcmTcpDirect: LblMethod.Font.Color := clTeal;
    kcmRelay:     LblMethod.Font.Color := $0060A0; // orange-ish
  else
    LblMethod.Font.Color := clDefault;
  end;
  EdPeer.Text := FSession.PeerId;
  AppendChat(Format('--- sessione aperta con %s via %s ---',
    [FSession.PeerId, MethodNames[FSession.ConnectionMethod]]));
  AppendLog(Format('[sessione] connesso a %s, metodo = %s',
    [FSession.PeerId, MethodNames[FSession.ConnectionMethod]]));
  Status.SimpleText := Format('Sessione attiva con %s via %s',
    [FSession.PeerId, MethodNames[FSession.ConnectionMethod]]);
  UpdateControls;
end;

procedure TKorgMainForm.DropSession(const AReason: string);
begin
  if not Assigned(FSession) then Exit;
  AppendChat('--- sessione chiusa: ' + AReason + ' ---');
  AppendLog('[sessione] disconnessa: ' + AReason);
  Status.SimpleText := 'Sessione chiusa: ' + AReason;
  UnhookSession(FSession);
  FSession := nil;
  LblMethod.Caption := '—';
  LblMethod.Font.Color := clDefault;
  UpdateControls;
end;

procedure TKorgMainForm.HandleTestData(AChannel: Word; AKind: TKorgDeliveryKind; const S: string);
var
  Rest: string;
  Seq, Rtt: Int64;
begin
  Rest := Copy(S, 3, MaxInt);
  if AChannel = korgChannelTelemetry then
  begin
    if Copy(S, 1, 5) = 'PING ' then
      FSession.SendReliable(korgChannelTelemetry, KorgBytes('PONG ' + Copy(S, 6, MaxInt)))
    else if Copy(S, 1, 5) = 'PONG ' then
    begin
      Rtt := Int64(GetTickCount64) - StrToInt64Def(Copy(S, 6, MaxInt), 0);
      Inc(FPingCount);
      Inc(FPingSum, Rtt);
      if Rtt < FPingMin then FPingMin := Rtt;
      if Rtt > FPingMax then FPingMax := Rtt;
      AppendLog(Format('[test] pong: RTT = %d ms', [Rtt]));
    end;
  end
  else if AChannel = korgChannelScreen then
  begin
    Inc(FUnrelRecv);
    Seq := StrToInt64Def(Rest, -1);
    if Seq > FUnrelMaxSeq then FUnrelMaxSeq := Seq;
  end
  else if AChannel = TestReliableChannel then
  begin
    Inc(FRelRecv);
    Seq := StrToInt64Def(Rest, -1);
    if (Seq <> FRelLastSeq + 1) and (Seq <> 0) then Inc(FRelOutOfOrder);
    FRelLastSeq := Seq;
  end;
end;

{ ---- UI helpers ------------------------------------------------------------ }

procedure TKorgMainForm.AppendLog(const S: string);
begin
  MemoLog.Lines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
  while MemoLog.Lines.Count > MaxLogLines do
    MemoLog.Lines.Delete(0);
  MemoLog.SelStart := Length(MemoLog.Text);
end;

procedure TKorgMainForm.AppendChat(const S: string);
begin
  MemoChat.Lines.Add(S);
  MemoChat.SelStart := Length(MemoChat.Text);
end;

function TKorgMainForm.FindFileItem(const ATransferId: string): TListItem;
var
  I: Integer;
begin
  for I := 0 to LvFiles.Items.Count - 1 do
    if (LvFiles.Items[I].SubItems.Count >= 5) and (LvFiles.Items[I].SubItems[4] = ATransferId) then
      Exit(LvFiles.Items[I]);
  Result := nil;
end;

procedure TKorgMainForm.UpdateControls;
var
  St: TKorgClientState;
  Registered, HasSession: Boolean;
begin
  if Assigned(FClient) then St := FClient.State else St := kcsDisconnected;
  Registered := Assigned(FClient) and (St in [kcsRegistered, kcsNegotiating, kcsConnected]);
  HasSession := Assigned(FSession) and FSession.Connected;

  LblState.Caption := StateNames[St];
  case St of
    kcsRegistered, kcsConnected: LblState.Font.Color := clGreen;
    kcsConnecting, kcsNegotiating, kcsStopping: LblState.Font.Color := clOlive;
  else
    LblState.Font.Color := clMaroon;
  end;

  EdHost.Enabled := not Assigned(FClient) and not FBusy;
  SpTcp.Enabled := EdHost.Enabled;
  SpUdp.Enabled := EdHost.Enabled;
  CbNoUdp.Enabled := EdHost.Enabled;
  CbNoTcp.Enabled := EdHost.Enabled;
  BtnRegister.Enabled := not FBusy;
  if Assigned(FClient) then BtnRegister.Caption := 'Disconnetti' else BtnRegister.Caption := 'Registra';
  BtnCopyId.Enabled := Registered;

  EdPeer.Enabled := Registered and not HasSession and not FBusy;
  BtnConnect.Enabled := EdPeer.Enabled;
  BtnCloseSession.Enabled := HasSession and not FBusy;

  EdChat.Enabled := HasSession;
  BtnSendChat.Enabled := HasSession;
  BtnSendFile.Enabled := HasSession;
  BtnPing.Enabled := HasSession;
  BtnUnrelBurst.Enabled := HasSession;
  BtnRelBurst.Enabled := HasSession;
end;

procedure TKorgMainForm.UpdateStats;
var
  L: TStringList;
  Up: Int64;
  Loss: Double;
begin
  L := TStringList.Create;
  try
    if Assigned(FSession) then
    begin
      Up := (GetTickCount64 - FSessionStart) div 1000;
      L.Add(Format('Sessione        : %s via %s, attiva da %d s',
        [FSession.PeerId, MethodNames[FSession.ConnectionMethod], Up]));
    end
    else
      L.Add('Sessione        : nessuna');
    L.Add('');
    L.Add('PING (reliable, canale 5 telemetry)');
    if FPingCount > 0 then
      L.Add(Format('  campioni %d   min %d ms   medio %d ms   max %d ms',
        [FPingCount, FPingMin, FPingSum div FPingCount, FPingMax]))
    else
      L.Add('  nessun campione: premi "Ping (RTT)"');
    L.Add('');
    L.Add('UNRELIABLE (canale 4 screen, 1 pacchetto ogni ~10 ms) - perdite ammesse');
    if FUnrelToSend > 0 then
      L.Add(Format('  inviati da qui      : %d   (ancora da inviare: %d)', [FUnrelSent, FUnrelToSend]))
    else
      L.Add(Format('  inviati da qui      : %d', [FUnrelSent]));
    L.Add(Format('  ricevuti dal peer   : %d', [FUnrelRecv]));
    if FUnrelMaxSeq >= 0 then
    begin
      Loss := 100.0 * (1.0 - FUnrelRecv / (FUnrelMaxSeq + 1));
      if Loss < 0 then Loss := 0;
      L.Add(Format('  seq. max ricevuta   : %d  (non ricevuti %.1f %%: perdite + coalescing)',
        [FUnrelMaxSeq, Loss]));
    end;
    L.Add('');
    L.Add('RELIABLE (canale 100) - nessuna perdita, ordine garantito');
    L.Add(Format('  inviati da qui      : %d', [FRelSent]));
    L.Add(Format('  confermati (ACK)    : %d', [FRelDelivered]));
    L.Add(Format('  falliti             : %d', [FRelFailed]));
    L.Add(Format('  ricevuti dal peer   : %d', [FRelRecv]));
    L.Add(Format('  fuori ordine        : %d   (deve restare 0)', [FRelOutOfOrder]));
    L.Add('');
    L.Add('Suggerimento: avvia il burst su un client e leggi i contatori "ricevuti" sull''altro.');
    if MemoStats.Text <> L.Text then
      MemoStats.Lines.Assign(L);
  finally
    L.Free;
  end;
end;

{ ---- UI event handlers ----------------------------------------------------- }

procedure TKorgMainForm.BtnRegisterClick(Sender: TObject);
begin
  if FBusy then Exit;
  if Assigned(FClient) then
  begin
    // disconnect (Stop can block for a while if negotiations are in flight)
    FBusy := True;
    Status.SimpleText := 'Arresto del client in corso...';
    UpdateControls;
    TGuiWorker.Create(@WorkerStop);
    Exit;
  end;

  FClient := TKorgClient.Create;
  FClient.OnLog := @LibLog;
  FClient.OnError := @LibError;
  FClient.OnConnectionStateChanged := @LibState;
  FClient.OnConnected := @LibConnected;
  FClient.DisableUdp := CbNoUdp.Checked;
  FClient.DisableTcpDirect := CbNoTcp.Checked;
  FClient.Configure(Trim(EdHost.Text), SpTcp.Value, SpUdp.Value);

  AppendLog(Format('[registrazione] verso %s TCP %d / UDP %d  (UDP %s, TCP diretto %s)',
    [EdHost.Text, SpTcp.Value, SpUdp.Value,
     BoolToStr(not CbNoUdp.Checked, 'attivo', 'DISABILITATO'),
     BoolToStr(not CbNoTcp.Checked, 'attivo', 'DISABILITATO')]));
  Status.SimpleText := 'Registrazione in corso...';
  FBusy := True;
  UpdateControls;
  TGuiWorker.Create(@WorkerRegister);
end;

procedure TKorgMainForm.BtnCopyIdClick(Sender: TObject);
begin
  if Assigned(FClient) then
  begin
    Clipboard.AsText := FClient.ClientId;
    Status.SimpleText := 'ID copiato negli appunti.';
  end;
end;

procedure TKorgMainForm.BtnConnectClick(Sender: TObject);
var
  PeerId: string;
begin
  PeerId := UpperCase(Trim(EdPeer.Text));
  if PeerId = '' then
  begin
    Status.SimpleText := 'Inserisci l''ID del peer (es. KORG-ABC123).';
    Exit;
  end;
  if Assigned(FClient) and (PeerId = FClient.ClientId) then
  begin
    Status.SimpleText := 'Quello è il tuo ID: inserisci l''ID dell''ALTRO client.';
    Exit;
  end;
  try
    FClient.ConnectToPeerAsync(PeerId);
    AppendLog('[connessione] negoziazione avviata verso ' + PeerId);
    Status.SimpleText := 'Negoziazione con ' + PeerId +
      ' in corso (UDP -> TCP diretto -> relay, max ~15 s)...';
  except
    on E: Exception do
    begin
      AppendLog('[connessione] errore: ' + E.Message);
      Status.SimpleText := 'Errore: ' + E.Message;
    end;
  end;
end;

procedure TKorgMainForm.BtnCloseSessionClick(Sender: TObject);
var
  S: IKorgPeerSession;
begin
  if not Assigned(FSession) then Exit;
  S := FSession;
  DropSession('chiusa localmente');
  S.Close;
end;

procedure TKorgMainForm.BtnSendChatClick(Sender: TObject);
var
  T: string;
begin
  T := EdChat.Text;
  if (T = '') or not Assigned(FSession) then Exit;
  FSession.SendReliable(korgChannelChat, KorgBytes(T));
  AppendChat(FormatDateTime('hh:nn:ss', Now) + '  io > ' + T);
  EdChat.Text := '';
end;

procedure TKorgMainForm.EdChatKeyPress(Sender: TObject; var Key: Char);
begin
  if Key = #13 then
  begin
    Key := #0;
    BtnSendChatClick(Sender);
  end;
end;

procedure TKorgMainForm.EdPeerKeyPress(Sender: TObject; var Key: Char);
begin
  if Key = #13 then
  begin
    Key := #0;
    if BtnConnect.Enabled then BtnConnectClick(Sender);
  end;
end;

procedure TKorgMainForm.BtnSendFileClick(Sender: TObject);
var
  Id: string;
  Item: TListItem;
  Size: Int64;
  F: TFileStream;
begin
  if not Assigned(FSession) then Exit;
  if not DlgOpen.Execute then Exit;
  Size := 0;
  try
    F := TFileStream.Create(DlgOpen.FileName, fmOpenRead or fmShareDenyNone);
    try Size := F.Size; finally F.Free; end;
  except
  end;
  try
    Id := FSession.SendFile(DlgOpen.FileName);
  except
    on E: Exception do
    begin
      MessageDlg('Impossibile inviare il file: ' + E.Message, mtError, [mbOK], 0);
      Exit;
    end;
  end;
  Item := LvFiles.Items.Add;
  Item.Caption := 'Inviato';
  Item.SubItems.Add(ExtractFileName(DlgOpen.FileName));
  Item.SubItems.Add(Format('%.0n B', [Size * 1.0]));
  Item.SubItems.Add('0 %');
  Item.SubItems.Add('in coda / invio...');
  Item.SubItems.Add(Id);
  AppendLog('[file] invio ' + DlgOpen.FileName + ' (id ' + Id + ')');
end;

procedure TKorgMainForm.BtnOpenDownloadsClick(Sender: TObject);
begin
  ForceDirectories(EdDownloads.Text);
  OpenDocument(EdDownloads.Text);
end;

procedure TKorgMainForm.BtnChooseDownloadsClick(Sender: TObject);
begin
  DlgDir.InitialDir := EdDownloads.Text;
  if DlgDir.Execute then
  begin
    EdDownloads.Text := DlgDir.FileName;
    if Assigned(FSession) then FSession.DownloadDirectory := EdDownloads.Text;
  end;
end;

procedure TKorgMainForm.BtnPingClick(Sender: TObject);
begin
  if Assigned(FSession) then
    FSession.SendReliable(korgChannelTelemetry, KorgBytes('PING ' + IntToStr(GetTickCount64)));
end;

{ Unreliable frames are paced (one every ~10 ms) instead of sent in a tight
  loop: the session coalesces unreliable traffic per channel (newest-wins,
  see ARCHITECTURE.md section 6), so a tight loop would mostly measure the
  coalescing, not the network. }
procedure TKorgMainForm.BtnUnrelBurstClick(Sender: TObject);
begin
  if not Assigned(FSession) then Exit;
  Inc(FUnrelToSend, SpBurst.Value);
  TmrUnrel.Enabled := True;
  AppendLog(Format('[test] invio cadenzato di %d pacchetti unreliable avviato', [SpBurst.Value]));
end;

procedure TKorgMainForm.TmrUnrelTimer(Sender: TObject);
begin
  if (FUnrelToSend <= 0) or not Assigned(FSession) then
  begin
    TmrUnrel.Enabled := False;
    if FUnrelToSend <= 0 then
      AppendLog(Format('[test] invio unreliable terminato: totale inviati %d', [FUnrelSent]));
    FUnrelToSend := 0;
    Exit;
  end;
  if FSession.SendUnreliable(korgChannelScreen, KorgBytes('U ' + IntToStr(FUnrelSent))) then
    Inc(FUnrelSent);
  Dec(FUnrelToSend);
end;

procedure TKorgMainForm.BtnRelBurstClick(Sender: TObject);
var
  I: Integer;
begin
  if not Assigned(FSession) then Exit;
  for I := 0 to SpBurst.Value - 1 do
  begin
    FSession.SendReliable(TestReliableChannel, KorgBytes('R ' + IntToStr(FRelSent)));
    Inc(FRelSent);
  end;
  AppendLog(Format('[test] burst reliable: totale inviati %d', [FRelSent]));
  UpdateStats;
end;

procedure TKorgMainForm.BtnResetCountersClick(Sender: TObject);
begin
  FUnrelSent := 0; FUnrelRecv := 0; FUnrelMaxSeq := -1; FUnrelToSend := 0;
  FRelSent := 0; FRelDelivered := 0; FRelFailed := 0; FRelRecv := 0;
  FRelOutOfOrder := 0; FRelLastSeq := -1;
  FPingCount := 0; FPingSum := 0; FPingMin := High(Int64); FPingMax := 0;
  UpdateStats;
end;

procedure TKorgMainForm.BtnClearLogClick(Sender: TObject);
begin
  MemoLog.Clear;
end;

procedure TKorgMainForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if FBusy then
  begin
    // a register/stop worker is running; close as soon as it finishes
    FCloseRequested := True;
    CanClose := False;
    Exit;
  end;
  if Assigned(FClient) then
  begin
    FCloseRequested := True;
    CanClose := False;
    FBusy := True;
    Status.SimpleText := 'Chiusura in corso...';
    UpdateControls;
    TGuiWorker.Create(@WorkerStop);
    Exit;
  end;
  CanClose := True;
end;

end.
