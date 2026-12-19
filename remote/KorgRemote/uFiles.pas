{ Korg Remote - window of the file copies of one session (operator).

  Two folders side by side, this computer and the assisted one, and under
  them the list of the copies. The copies run in the session (TKRFileClient):
  closing this window does not stop them.

  The same copies can be started without this window: files dropped on the
  image of the remote computer go to its desktop (uClientPanel). }
unit uFiles;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Graphics, Grids, Dialogs,
  LCLType, LCLIntf,
  KRLang, KRFileProtocol, KRFileStore, KRFileTransfer;

type
  TFilePane = class;
  TPaneOpen = procedure(APane: TFilePane; const APath: string) of object;

  { One side of the window. }
  TFilePane = class(TPanel)
  private
    FFolder: TKRFolder;
    FShown: array of Integer;       // index in FFolder.Entries of each row
    FSort: Integer;                 // column; -1-column = descending
    FShowHidden: Boolean;
    FOnOpen: TPaneOpen;
    FOnChoose: TNotifyEvent;
    LblTitle, LblState: TLabel;
    PnlTop: TPanel;
    BtnUp, BtnPlaces, BtnNew, BtnRefresh: TButton;
    EdPath: TEdit;
    Grid: TDrawGrid;
    function EntryName(const E: TKRFileEntry): string;
    function Compare(A, B: Integer): Integer;
    procedure Fill;
    procedure DrawCell(Sender: TObject; ACol, ARow: Integer; ARect: TRect; AState: TGridDrawState);
    procedure GridDblClick(Sender: TObject);
    procedure GridKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure HeaderClick(Sender: TObject; IsColumn: Boolean; Index: Integer);
    procedure GridResize(Sender: TObject);
    procedure UpClick(Sender: TObject);
    procedure PlacesClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure PathKeyPress(Sender: TObject; var Key: Char);
  public
    constructor CreatePane(AOwner: TComponent; const ATitle: string);
    { A folder read (new or again). An error keeps the folder shown. }
    procedure ShowFolder(const AFolder: TKRFolder);
    procedure ShowReading;
    procedure Open(const APath: string);
    function Selected: TKRFileEntries;
    function FullPath(const E: TKRFileEntry): string;
    function HasName(const AName: string): Boolean;
    procedure SetShowHidden(AValue: Boolean);
    { '' while the places are shown: nothing can be written there }
    property Folder: TKRFolder read FFolder;
    property OnOpen: TPaneOpen read FOnOpen write FOnOpen;
    property OnChoose: TNotifyEvent read FOnChoose write FOnChoose;
  end;

  TFormFiles = class(TForm)
  private
    FClient: TKRFileClient;          // nil after the end of the session
    FRemoteSerial, FOpSerial: QWord;
    FFinished: QWord;
    FRemoteShown: Boolean;           // the first folder was opened
    FItems: TKRFileItems;
    Local, Remote: TFilePane;
    PnlPanes, PnlMiddle, PnlBottom, PnlQueue: TPanel;
    BtnSend, BtnReceive: TButton;
    BtnCancel, BtnClear, BtnOpenFolder: TButton;
    ChkHidden: TCheckBox;
    LblHint: TLabel;
    Queue: TDrawGrid;
    FTimer: TTimer;
    procedure LocalOpen(APane: TFilePane; const APath: string);
    procedure RemoteOpen(APane: TFilePane; const APath: string);
    procedure LocalNew(Sender: TObject);
    procedure RemoteNew(Sender: TObject);
    procedure SendClick(Sender: TObject);
    procedure ReceiveClick(Sender: TObject);
    procedure CancelClick(Sender: TObject);
    procedure ClearClick(Sender: TObject);
    procedure OpenFolderClick(Sender: TObject);
    procedure HiddenClick(Sender: TObject);
    procedure PanesResize(Sender: TObject);
    procedure QueueResize(Sender: TObject);
    procedure QueueDraw(Sender: TObject; ACol, ARow: Integer; ARect: TRect; AState: TGridDrawState);
    procedure DropFiles(Sender: TObject; const FileNames: array of string);
    procedure Tick(Sender: TObject);
    function AskConflict(const ANames: string; ACount: Integer; out AConflict: TKRFileConflict): Boolean;
    procedure SendPaths(const APaths: array of string);
  public
    constructor CreateFor(AOwner: TComponent; AClient: TKRFileClient; const AComputer: string);
    { The session ended: the list stays readable. }
    procedure SessionGone;
  end;

function KRFileStatusText(S: TKRFileStatus): string;
function KRFileSizeText(ASize: Int64): string;
{ 'Invio di relazione.pdf: 45 %' }
function KRFileItemText(const I: TKRFileItem): string;

implementation

uses
  DateUtils, Math, LazUTF8;

const
  ROW_HEIGHT = 22;

function KRFileStatusText(S: TKRFileStatus): string;
begin
  case S of
    kfsOk:           Result := '';
    kfsNotAllowed:   Result := _('il computer remoto non permette la copia di file');
    kfsNotFound:     Result := _('file o cartella non trovati');
    kfsAccessDenied: Result := _('accesso negato');
    kfsExists:       Result := _('esiste già');
    kfsDiskFull:     Result := _('spazio su disco esaurito');
    kfsIoError:      Result := _('errore di lettura o scrittura');
    kfsBadName:      Result := _('nome non valido');
    kfsChecksum:     Result := _('il file arrivato è danneggiato');
    kfsCancelled:    Result := _('annullato');
    kfsBusy:         Result := _('troppe copie insieme');
    kfsNotRegular:   Result := _('non è un file normale');
    kfsChanged:      Result := _('il file è cambiato durante la copia');
    kfsProtocol:     Result := _('errore di protocollo');
  else
    Result := '?';
  end;
end;

function KRFileSizeText(ASize: Int64): string;
const
  U: array[0..4] of string = ('B', 'kB', 'MB', 'GB', 'TB');
var
  V: Double;
  I: Integer;
begin
  V := ASize;
  I := 0;
  while (V >= 1000) and (I < High(U)) do
  begin
    V := V / 1000;
    Inc(I);
  end;
  if (I = 0) or (V >= 100) then Result := Format('%.0f %s', [V, U[I]])
  else Result := Format('%.1f %s', [V, U[I]]);
end;

function Percent(const I: TKRFileItem): Integer;
begin
  if I.BytesTotal <= 0 then
    if KRFileItemFinished(I.State) then Exit(100) else Exit(0);
  Result := EnsureRange(Round(I.BytesDone / I.BytesTotal * 100), 0, 100);
  // 100 only when it has really ended (the hash is still to be checked)
  if (Result = 100) and not KRFileItemFinished(I.State) then Result := 99;
end;

function StateText(const I: TKRFileItem): string;
var
  Eta: Int64;
begin
  case I.State of
    kfiWaiting:   Result := _('in attesa');
    kfiPreparing: Result := _('lettura delle cartelle...');
    kfiCopying:
      begin
        Result := Format('%d%%', [Percent(I)]);
        if I.Speed > 0 then
        begin
          Result := Result + '   ' + KRFileSizeText(I.Speed) + '/s';
          Eta := (I.BytesTotal - I.BytesDone) div I.Speed;
          if Eta >= 60 then Result := Result + '   ' + Format(_('ancora %d min'), [(Eta + 59) div 60])
          else if Eta > 0 then Result := Result + '   ' + Format(_('ancora %d s'), [Eta]);
        end;
      end;
    kfiDone:      Result := _('completato');
    kfiPartial:   Result := Format(_('completato in parte: %d file non copiati'), [I.FilesFailed + I.FilesSkipped]);
    kfiSkipped:   Result := _('saltato: esiste già');
    kfiFailed:    Result := _('non riuscito');
    kfiCancelled: Result := _('annullato');
  else
    Result := '?';
  end;
  if (I.State in [kfiFailed, kfiPartial]) and (I.Status <> kfsOk) then
    Result := Result + ' (' + KRFileStatusText(I.Status) + ')';
end;

function KRFileItemText(const I: TKRFileItem): string;
begin
  if I.Upload then Result := Format(_('Invio di %s'), [I.Name])
  else Result := Format(_('Ricezione di %s'), [I.Name]);
  Result := Result + ': ' + StateText(I);
end;

{ --- TFilePane --- }

constructor TFilePane.CreatePane(AOwner: TComponent; const ATitle: string);
const
  W: array[0..2] of Integer = (240, 95, 150);
var
  I: Integer;
  P: TPanel;

  function Btn(const ACaption, AHint: string; H: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := PnlTop;
    Result.Left := 1000 + 10 * PnlTop.ControlCount;   // after the ones already there
    Result.Align := alLeft;
    Result.AutoSize := True;
    Result.Caption := ACaption;
    Result.Hint := AHint;
    Result.ShowHint := AHint <> '';
    Result.BorderSpacing.Right := 4;
    Result.TabStop := False;
    Result.OnClick := H;
  end;

begin
  inherited Create(AOwner);
  BevelOuter := bvNone;
  LblTitle := TLabel.Create(Self);
  LblTitle.Parent := Self;
  LblTitle.Align := alTop;
  LblTitle.Caption := ATitle;
  LblTitle.Font.Style := [fsBold];
  LblTitle.BorderSpacing.Around := 4;
  PnlTop := TPanel.Create(Self);
  PnlTop.Parent := Self;
  PnlTop.Align := alTop;
  PnlTop.Top := 100;
  PnlTop.Height := 30;
  PnlTop.BevelOuter := bvNone;
  BtnUp := Btn('↑', _('Cartella superiore'), @UpClick);
  BtnPlaces := Btn(_('Risorse'), _('Desktop, documenti, dischi...'), @PlacesClick);
  BtnNew := Btn(_('Nuova cartella'), '', nil);
  BtnRefresh := Btn(_('Aggiorna'), '', @RefreshClick);
  P := TPanel.Create(Self);
  P.Parent := Self;
  P.Align := alTop;
  P.Top := 200;
  P.Height := 34;
  P.BevelOuter := bvNone;
  EdPath := TEdit.Create(Self);
  EdPath.Parent := P;
  EdPath.Align := alClient;
  EdPath.BorderSpacing.Top := 3;
  EdPath.BorderSpacing.Bottom := 3;
  EdPath.OnKeyPress := @PathKeyPress;
  LblState := TLabel.Create(Self);
  LblState.Parent := Self;
  LblState.Align := alBottom;
  LblState.BorderSpacing.Around := 4;
  Grid := TDrawGrid.Create(Self);
  Grid.Parent := Self;
  Grid.Align := alClient;
  Grid.FixedCols := 0;
  Grid.ColCount := 3;
  Grid.RowCount := 1;
  Grid.FixedRows := 1;
  Grid.DefaultRowHeight := Scale96ToFont(ROW_HEIGHT);
  Grid.Options := [goFixedHorzLine, goRowSelect, goRangeSelect, goColSizing, goThumbTracking,
    goSmoothScroll, goHeaderPushedLook];
  Grid.RangeSelectMode := rsmMulti;
  Grid.ScrollBars := ssAutoVertical;
  for I := 0 to 2 do Grid.ColWidths[I] := Scale96ToFont(W[I]);
  Grid.OnDrawCell := @DrawCell;
  Grid.OnDblClick := @GridDblClick;
  Grid.OnKeyDown := @GridKeyDown;
  Grid.OnHeaderClick := @HeaderClick;
  Grid.OnResize := @GridResize;
end;

procedure TFilePane.GridResize(Sender: TObject);
begin
  Grid.ColWidths[0] := Max(Scale96ToFont(100), Grid.ClientWidth - Grid.ColWidths[1] - Grid.ColWidths[2] - 2);
end;

{ The places have the name of the system of that computer; the known ones
  are shown in the language of who looks. }
function TFilePane.EntryName(const E: TKRFileEntry): string;
begin
  case E.Kind of
    kfkHome:      Result := _('Cartella personale');
    kfkDesktop:   Result := _('Desktop');
    kfkDocuments: Result := _('Documenti');
    kfkDownloads: Result := _('Scaricati');
  else
    Result := E.Name;
  end;
end;

function TFilePane.Compare(A, B: Integer): Integer;
var
  X, Y: TKRFileEntry;
  C: Integer;
begin
  X := FFolder.Entries[A];
  Y := FFolder.Entries[B];
  // the folders always first, in any order
  Result := Ord(X.Kind = kfkFile) - Ord(Y.Kind = kfkFile);
  if Result <> 0 then Exit;
  C := FSort;
  if C < 0 then C := -1 - C;
  case C of
    1: Result := CompareValue(X.Size, Y.Size);
    2: Result := CompareValue(X.MTime, Y.MTime);
  end;
  if Result = 0 then Result := CompareValue(A, B);      // already by name
  if FSort < 0 then Result := -Result;
end;

procedure TFilePane.Fill;
var
  I, N: Integer;

  procedure Sort(L, R: Integer);
  var
    A, B, T, M: Integer;
  begin
    while L < R do
    begin
      A := L; B := R;
      M := FShown[(L + R) div 2];
      repeat
        while Compare(FShown[A], M) < 0 do Inc(A);
        while Compare(FShown[B], M) > 0 do Dec(B);
        if A <= B then
        begin
          T := FShown[A]; FShown[A] := FShown[B]; FShown[B] := T;
          Inc(A); Dec(B);
        end;
      until A > B;
      if L < B then Sort(L, B);
      L := A;
    end;
  end;

begin
  SetLength(FShown, Length(FFolder.Entries));
  N := 0;
  for I := 0 to High(FFolder.Entries) do
    if FShowHidden or not FFolder.Entries[I].Hidden then
    begin
      FShown[N] := I;
      Inc(N);
    end;
  SetLength(FShown, N);
  if (FSort <> 0) and (FFolder.Path <> '') then Sort(0, N - 1);
  Grid.ClearSelections;
  Grid.RowCount := 1 + N;
  if N > 0 then Grid.Row := 1;
  Grid.Invalidate;
  LblState.Caption := Format(_('%d elementi'), [N]);
  if FFolder.Truncated then LblState.Caption := LblState.Caption + ' ' + _('(cartella troppo grande: elenco incompleto)');
end;

procedure TFilePane.ShowFolder(const AFolder: TKRFolder);
var
  Same: Boolean;
  First: Integer;
begin
  Grid.Cursor := crDefault;
  if AFolder.Status <> kfsOk then
  begin
    LblState.Caption := KRFileStatusText(AFolder.Status);
    LblState.Font.Color := clRed;
    if FFolder.Path <> '' then EdPath.Text := FFolder.Path;
    Exit;
  end;
  LblState.Font.Color := clDefault;
  Same := AFolder.Path = FFolder.Path;
  First := Grid.TopRow;
  FFolder := AFolder;
  EdPath.Text := FFolder.Path;
  EdPath.SelStart := Length(EdPath.Text);
  BtnUp.Enabled := FFolder.Path <> '';
  BtnNew.Enabled := FFolder.Path <> '';
  Fill;
  if Same and (First >= 1) and (First < Grid.RowCount) then Grid.TopRow := First;
end;

procedure TFilePane.ShowReading;
begin
  LblState.Font.Color := clDefault;
  LblState.Caption := _('lettura...');
end;

procedure TFilePane.Open(const APath: string);
begin
  if Assigned(FOnOpen) then FOnOpen(Self, APath);
end;

function TFilePane.FullPath(const E: TKRFileEntry): string;
begin
  if E.Path <> '' then Result := E.Path
  else Result := KRJoinRemote(FFolder.Path, E.Name);
end;

function TFilePane.HasName(const AName: string): Boolean;
var
  I: Integer;
  N: string;
begin
  N := UTF8LowerCase(AName);
  // without upper / lower case: so is Windows
  for I := 0 to High(FFolder.Entries) do
    if UTF8LowerCase(FFolder.Entries[I].Name) = N then Exit(True);
  Result := False;
end;

function TFilePane.Selected: TKRFileEntries;
var
  I, N: Integer;
begin
  Result := nil;
  N := 0;
  SetLength(Result, Length(FShown));
  for I := 0 to High(FShown) do
    if Grid.IsCellSelected[0, I + 1] or (Grid.Row = I + 1) and not Grid.HasMultiSelection then
    begin
      Result[N] := FFolder.Entries[FShown[I]];
      Inc(N);
    end;
  SetLength(Result, N);
end;

procedure TFilePane.SetShowHidden(AValue: Boolean);
begin
  if FShowHidden = AValue then Exit;
  FShowHidden := AValue;
  Fill;
end;

procedure DrawIcon(C: TCanvas; const R: TRect; AKind: TKRFileKind);
var
  X, Y, S: Integer;
begin
  S := Max(10, (R.Bottom - R.Top) * 6 div 10);
  X := R.Left + 4;
  Y := (R.Top + R.Bottom - S) div 2;
  C.Pen.Width := 1;
  case AKind of
    kfkFile:
      begin
        C.Brush.Color := clWhite;
        C.Pen.Color := TColor($808080);
        C.Rectangle(X + 2, Y, X + S - 1, Y + S);
        C.Line(X + 4, Y + S div 3, X + S - 3, Y + S div 3);
        C.Line(X + 4, Y + S * 2 div 3, X + S - 3, Y + S * 2 div 3);
      end;
    kfkDrive:
      begin
        C.Brush.Color := TColor($C0C0C0);
        C.Pen.Color := TColor($606060);
        C.Rectangle(X, Y + S div 4, X + S + 2, Y + S - S div 6);
        C.Pen.Color := TColor($30A030);
        C.Line(X + S - 4, Y + S - S div 3, X + S, Y + S - S div 3);
      end;
  else
    C.Brush.Color := TColor($60C8F8);    // BGR: yellow
    C.Pen.Color := TColor($3090C0);
    C.Rectangle(X, Y, X + S div 2 + 1, Y + S div 3);
    C.Rectangle(X, Y + S div 6, X + S + 2, Y + S);
  end;
end;

procedure TFilePane.DrawCell(Sender: TObject; ACol, ARow: Integer; ARect: TRect; AState: TGridDrawState);
const
  TITLES: array[0..2] of string = ('Nome', 'Dimensione', 'Modificato');
var
  S: string;
  E: TKRFileEntry;
  C: TCanvas;
  St: TTextStyle;
  R: TRect;
begin
  C := Grid.Canvas;
  St := C.TextStyle;
  St.Layout := tlCenter;
  St.EndEllipsis := True;
  St.SingleLine := True;
  St.Alignment := taLeftJustify;
  R := ARect;
  InflateRect(R, -4, 0);
  if ARow = 0 then
  begin
    S := _(TITLES[ACol]);
    if FSort = ACol then S := S + ' ▴'
    else if FSort = -1 - ACol then S := S + ' ▾';
    C.TextRect(R, R.Left, R.Top, S, St);
    Exit;
  end;
  if ARow - 1 > High(FShown) then Exit;
  E := FFolder.Entries[FShown[ARow - 1]];
  case ACol of
    0:
      begin
        DrawIcon(C, ARect, E.Kind);
        // the icon changed pen and brush
        if gdSelected in AState then C.Brush.Color := Grid.SelectedColor else C.Brush.Color := Grid.Color;
        Inc(R.Left, (ARect.Bottom - ARect.Top) * 6 div 10 + 8);
        S := EntryName(E);
      end;
    1:
      begin
        if E.Kind = kfkFile then S := KRFileSizeText(E.Size) else S := '';
        St.Alignment := taRightJustify;
      end;
  else
    if (E.MTime > 0) and (FFolder.Path <> '') then
      S := FormatDateTime('dd/mm/yyyy hh:nn', UniversalTimeToLocal(UnixToDateTime(E.MTime)))
    else
      S := '';
  end;
  St.Opaque := False;
  C.TextRect(R, R.Left, R.Top, S, St);
end;

procedure TFilePane.GridDblClick(Sender: TObject);
var
  P: TPoint;
  E: TKRFileEntry;
begin
  P := Grid.MouseToCell(Grid.ScreenToClient(Mouse.CursorPos));
  if (P.Y < 1) or (P.Y - 1 > High(FShown)) then Exit;
  E := FFolder.Entries[FShown[P.Y - 1]];
  if E.Kind <> kfkFile then Open(FullPath(E))
  else if Assigned(FOnChoose) then FOnChoose(Self);
end;

procedure TFilePane.GridKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  E: TKRFileEntry;
begin
  case Key of
    VK_RETURN:
      if (Grid.Row >= 1) and (Grid.Row - 1 <= High(FShown)) then
      begin
        Key := 0;
        E := FFolder.Entries[FShown[Grid.Row - 1]];
        if E.Kind <> kfkFile then Open(FullPath(E))
        else if Assigned(FOnChoose) then FOnChoose(Self);
      end;
    VK_BACK:
      begin
        Key := 0;
        if FFolder.Path <> '' then UpClick(nil);
      end;
    VK_F5:
      begin
        Key := 0;
        RefreshClick(nil);
      end;
  end;
end;

procedure TFilePane.HeaderClick(Sender: TObject; IsColumn: Boolean; Index: Integer);
begin
  if not IsColumn then Exit;
  if FSort = Index then FSort := -1 - Index else FSort := Index;
  Fill;
end;

procedure TFilePane.UpClick(Sender: TObject);
begin
  Open(FFolder.Parent);
end;

procedure TFilePane.PlacesClick(Sender: TObject);
begin
  Open('');
end;

procedure TFilePane.RefreshClick(Sender: TObject);
begin
  Open(FFolder.Path);
end;

procedure TFilePane.PathKeyPress(Sender: TObject; var Key: Char);
begin
  if Key <> #13 then Exit;
  Key := #0;
  Open(Trim(EdPath.Text));
end;

{ --- TFormFiles --- }

constructor TFormFiles.CreateFor(AOwner: TComponent; AClient: TKRFileClient; const AComputer: string);
var
  Sp: TSplitter;
  I: Integer;

  function Btn(const ACaption: string; H: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := PnlBottom;
    Result.Left := 1000 + 10 * PnlBottom.ControlCount;
    Result.Align := alLeft;
    Result.AutoSize := True;
    Result.Caption := ACaption;
    Result.BorderSpacing.Around := 4;
    Result.OnClick := H;
  end;

  function Arrow(const ACaption, AHint: string; ATop: Integer; H: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := PnlMiddle;
    Result.SetBounds(6, ATop, 118, 40);
    Result.Anchors := [akLeft, akRight, akTop];
    Result.Caption := ACaption;
    Result.Hint := AHint;
    Result.ShowHint := True;
    Result.OnClick := H;
  end;

begin
  inherited CreateNew(AOwner);
  FClient := AClient;
  Caption := Format(_('File - %s'), [AComputer]);
  Width := 1000;
  Height := 640;
  Position := poMainFormCenter;
  // above the window of the session, also in full screen
  PopupMode := pmAuto;
  AllowDropFiles := True;
  OnDropFiles := @DropFiles;

  PnlQueue := TPanel.Create(Self);
  PnlQueue.Parent := Self;
  PnlQueue.Align := alBottom;
  PnlQueue.Height := 210;
  PnlQueue.BevelOuter := bvNone;
  PnlBottom := TPanel.Create(Self);
  PnlBottom.Parent := PnlQueue;
  PnlBottom.Align := alBottom;
  PnlBottom.Height := 40;
  PnlBottom.BevelOuter := bvNone;
  BtnCancel := Btn(_('Annulla la copia'), @CancelClick);
  BtnOpenFolder := Btn(_('Apri la cartella'), @OpenFolderClick);
  BtnClear := Btn(_('Togli le copie finite'), @ClearClick);
  ChkHidden := TCheckBox.Create(Self);
  ChkHidden.Parent := PnlBottom;
  ChkHidden.Align := alRight;
  ChkHidden.Caption := _('Mostra i file nascosti');
  ChkHidden.BorderSpacing.Around := 6;
  ChkHidden.OnChange := @HiddenClick;
  LblHint := TLabel.Create(Self);
  LblHint.Parent := PnlQueue;
  LblHint.Align := alTop;
  LblHint.BorderSpacing.Around := 4;
  LblHint.Caption := _('Le copie continuano anche se chiudi questa finestra. Puoi trascinare qui i file da inviare.');
  Queue := TDrawGrid.Create(Self);
  Queue.Parent := PnlQueue;
  Queue.Align := alClient;
  Queue.FixedCols := 0;
  Queue.ColCount := 4;
  Queue.RowCount := 1;
  Queue.FixedRows := 1;
  Queue.DefaultRowHeight := Scale96ToFont(ROW_HEIGHT);
  Queue.Options := [goFixedHorzLine, goRowSelect, goColSizing, goThumbTracking, goSmoothScroll];
  Queue.ScrollBars := ssAutoVertical;
  for I := 0 to 3 do Queue.ColWidths[I] := Scale96ToFont(200);
  Queue.OnDrawCell := @QueueDraw;
  Queue.OnResize := @QueueResize;
  Queue.OnDblClick := @OpenFolderClick;

  Sp := TSplitter.Create(Self);
  Sp.Parent := Self;
  Sp.Align := alBottom;
  Sp.Top := 0;

  PnlPanes := TPanel.Create(Self);
  PnlPanes.Parent := Self;
  PnlPanes.Align := alClient;
  PnlPanes.BevelOuter := bvNone;
  PnlPanes.OnResize := @PanesResize;
  Local := TFilePane.CreatePane(Self, _('Questo computer'));
  Local.Parent := PnlPanes;
  Local.Align := alLeft;
  Local.BorderSpacing.Left := 4;
  Local.OnOpen := @LocalOpen;
  Local.OnChoose := @SendClick;
  Local.BtnNew.OnClick := @LocalNew;
  PnlMiddle := TPanel.Create(Self);
  PnlMiddle.Parent := PnlPanes;
  PnlMiddle.Align := alLeft;
  PnlMiddle.Left := 5000;
  PnlMiddle.Width := 130;
  PnlMiddle.BevelOuter := bvNone;
  BtnSend := Arrow(_('Invia') + ' →', _('Copia i file scelti a sinistra nella cartella del computer remoto'),
    130, @SendClick);
  BtnReceive := Arrow('← ' + _('Ricevi'), _('Copia i file scelti a destra nella cartella di questo computer'),
    180, @ReceiveClick);
  Remote := TFilePane.CreatePane(Self, Format(_('Computer remoto: %s'), [AComputer]));
  Remote.Parent := PnlPanes;
  Remote.Align := alClient;
  Remote.BorderSpacing.Right := 4;
  Remote.OnOpen := @RemoteOpen;
  Remote.OnChoose := @ReceiveClick;
  Remote.BtnNew.OnClick := @RemoteNew;

  // each side starts where files usually are
  LocalOpen(Local, KRDesktopFolder);
  FRemoteSerial := FClient.RemoteSerial;
  RemoteOpen(Remote, '');
  FFinished := FClient.FinishedCount;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 250;
  FTimer.OnTimer := @Tick;
  Tick(nil);
end;

procedure TFormFiles.SessionGone;
begin
  if not Assigned(FClient) then Exit;
  FItems := FClient.Items;
  FClient := nil;
  LblHint.Caption := _('La sessione è finita.');
  LblHint.Font.Color := clMaroon;
  Remote.Enabled := False;
  Tick(nil);
end;

procedure TFormFiles.PanesResize(Sender: TObject);
begin
  Local.Width := Max(150, (PnlPanes.ClientWidth - PnlMiddle.Width - 8) div 2);
end;

procedure TFormFiles.QueueResize(Sender: TObject);
var
  W: Integer;
begin
  W := Queue.ClientWidth - 2;
  Queue.ColWidths[0] := W * 34 div 100;
  Queue.ColWidths[1] := W * 24 div 100;
  Queue.ColWidths[2] := W * 12 div 100;
  Queue.ColWidths[3] := W - W * 34 div 100 - W * 24 div 100 - W * 12 div 100;
end;

procedure TFormFiles.LocalOpen(APane: TFilePane; const APath: string);
begin
  Local.ShowFolder(KRListFolder(APath));
end;

procedure TFormFiles.RemoteOpen(APane: TFilePane; const APath: string);
begin
  if not Assigned(FClient) then Exit;
  Remote.ShowReading;
  FClient.RequestFolder(APath);
end;

procedure TFormFiles.LocalNew(Sender: TObject);
var
  N, P, Made: string;
  S: TKRFileStatus;
begin
  N := '';
  if not InputQuery(_('Nuova cartella'), _('Nome:'), N) or (Trim(N) = '') then Exit;
  if KRSafeFileName(Trim(N), P) then S := KRMakeFolder(Local.Folder.Path, P, Made)
  else S := kfsBadName;
  if S <> kfsOk then MessageDlg(KRFileStatusText(S), mtWarning, [mbOK], 0);
  LocalOpen(Local, Local.Folder.Path);
end;

procedure TFormFiles.RemoteNew(Sender: TObject);
var
  N: string;
begin
  N := '';
  if not InputQuery(_('Nuova cartella'), _('Nome:'), N) or (Trim(N) = '') then Exit;
  if Assigned(FClient) then FClient.RequestMakeFolder(Remote.Folder.Path, Trim(N));
end;

function TFormFiles.AskConflict(const ANames: string; ACount: Integer;
  out AConflict: TKRFileConflict): Boolean;
var
  Q: string;
begin
  AConflict := kfcKeepBoth;
  if ACount = 0 then Exit(True);
  if ACount = 1 then Q := Format(_('"%s" esiste già nella cartella di destinazione.'), [ANames])
  else Q := Format(_('%d elementi esistono già nella cartella di destinazione:'), [ACount]) + LineEnding + ANames;
  Result := True;
  case QuestionDlg(_('Esiste già'), Q, mtConfirmation, [mrYes, _('Sostituisci'), mrNo, _('Mantieni entrambi'),
    'IsDefault', mrIgnore, _('Salta'), mrCancel, _('Annulla'), 'IsCancel'], 0) of
    mrYes:    AConflict := kfcOverwrite;
    mrNo:     AConflict := kfcKeepBoth;
    mrIgnore: AConflict := kfcSkip;
  else
    Result := False;
  end;
end;

{ Sends to the folder shown on the right; the desktop when none is. }
procedure TFormFiles.SendPaths(const APaths: array of string);
var
  I, N: Integer;
  Names: string;
  C: TKRFileConflict;
begin
  if not Assigned(FClient) then Exit;
  N := 0;
  Names := '';
  for I := 0 to High(APaths) do
    if Remote.HasName(KRAnyFileName(APaths[I])) and (Remote.Folder.Path <> '') then
    begin
      Inc(N);
      if N <= 8 then
      begin
        if Names <> '' then Names := Names + LineEnding;
        Names := Names + KRAnyFileName(APaths[I]);
      end;
    end;
  if not AskConflict(Names, N, C) or not Assigned(FClient) then Exit;
  for I := 0 to High(APaths) do
    FClient.Upload(APaths[I], Remote.Folder.Path, C);
  Tick(nil);
end;

procedure TFormFiles.SendClick(Sender: TObject);
var
  E: TKRFileEntries;
  P: array of string;
  I: Integer;
begin
  E := Local.Selected;
  if (Length(E) = 0) or (Local.Folder.Path = '') then
  begin
    MessageDlg(_('Scegli a sinistra i file o le cartelle da inviare.'), mtInformation, [mbOK], 0);
    Exit;
  end;
  P := nil;
  SetLength(P, Length(E));
  for I := 0 to High(E) do P[I] := Local.FullPath(E[I]);
  SendPaths(P);
end;

procedure TFormFiles.ReceiveClick(Sender: TObject);
var
  E: TKRFileEntries;
  I, N: Integer;
  Names, Dest: string;
  C: TKRFileConflict;
begin
  if not Assigned(FClient) then Exit;
  E := Remote.Selected;
  if (Length(E) = 0) or (Remote.Folder.Path = '') then
  begin
    MessageDlg(_('Scegli a destra i file o le cartelle da ricevere.'), mtInformation, [mbOK], 0);
    Exit;
  end;
  Dest := Local.Folder.Path;
  if Dest = '' then Dest := KRDownloadsFolder;
  N := 0;
  Names := '';
  for I := 0 to High(E) do
    if (Local.Folder.Path <> '') and Local.HasName(E[I].Name) then
    begin
      Inc(N);
      if N <= 8 then
      begin
        if Names <> '' then Names := Names + LineEnding;
        Names := Names + E[I].Name;
      end;
    end;
  if not AskConflict(Names, N, C) or not Assigned(FClient) then Exit;
  for I := 0 to High(E) do
    FClient.Download(Remote.FullPath(E[I]), E[I].Kind <> kfkFile, Dest, C);
  Tick(nil);
end;

procedure TFormFiles.DropFiles(Sender: TObject; const FileNames: array of string);
begin
  SendPaths(FileNames);
end;

procedure TFormFiles.CancelClick(Sender: TObject);
begin
  if Assigned(FClient) and (Queue.Row >= 1) and (Queue.Row - 1 <= High(FItems)) then
    FClient.Cancel(FItems[Queue.Row - 1].Id);
end;

procedure TFormFiles.ClearClick(Sender: TObject);
begin
  if Assigned(FClient) then FClient.ClearFinished
  else FItems := nil;
  Tick(nil);
end;

procedure TFormFiles.OpenFolderClick(Sender: TObject);
var
  I: TKRFileItem;
begin
  if (Queue.Row < 1) or (Queue.Row - 1 > High(FItems)) then Exit;
  I := FItems[Queue.Row - 1];
  if I.Upload then
  begin
    if Assigned(FClient) and (I.DestDir <> '') then RemoteOpen(Remote, I.DestDir);
  end
  else if DirectoryExists(I.DestDir) then
    OpenDocument(I.DestDir);
end;

procedure TFormFiles.HiddenClick(Sender: TObject);
begin
  Local.SetShowHidden(ChkHidden.Checked);
  Remote.SetShowHidden(ChkHidden.Checked);
end;

procedure TFormFiles.Tick(Sender: TObject);
var
  S: TKRFileStatus;
  N: QWord;
  Cur: TKRFileItem;
  E: TKRFileEntry;
begin
  if Assigned(FClient) then
  begin
    N := FClient.RemoteSerial;
    if N <> FRemoteSerial then
    begin
      FRemoteSerial := N;
      Remote.ShowFolder(FClient.RemoteFolder);
      if not FRemoteShown and (Remote.Folder.Status = kfsOk) then
      begin
        // the first answer are the places: go on to the desktop
        FRemoteShown := True;
        for E in Remote.Folder.Entries do
          if E.Kind = kfkDesktop then RemoteOpen(Remote, E.Path);
      end;
    end;
    N := FClient.OperationResult(S);
    if N <> FOpSerial then
    begin
      FOpSerial := N;
      RemoteOpen(Remote, Remote.Folder.Path);
      if S <> kfsOk then MessageDlg(KRFileStatusText(S), mtWarning, [mbOK], 0);
      if not Assigned(FClient) then Exit;
    end;
    N := FClient.FinishedCount;
    if N <> FFinished then
    begin
      // what arrived is seen at once, on the side where it arrived
      FFinished := N;
      if Local.Folder.Path <> '' then LocalOpen(Local, Local.Folder.Path);
      if Remote.Folder.Path <> '' then FClient.RequestFolder(Remote.Folder.Path);
    end;
    FItems := FClient.Items;
  end;
  if Queue.RowCount <> 1 + Length(FItems) then Queue.RowCount := 1 + Length(FItems);
  Queue.Invalidate;
  BtnSend.Enabled := Assigned(FClient);
  BtnReceive.Enabled := Assigned(FClient);
  Cur := Default(TKRFileItem);
  Cur.State := kfiDone;
  if (Queue.Row >= 1) and (Queue.Row - 1 <= High(FItems)) then Cur := FItems[Queue.Row - 1];
  BtnCancel.Enabled := Assigned(FClient) and (Cur.Id <> 0) and not KRFileItemFinished(Cur.State);
  BtnOpenFolder.Enabled := (Cur.Id <> 0) and (Cur.DestDir <> '');
  BtnClear.Enabled := Length(FItems) > 0;
end;

procedure TFormFiles.QueueDraw(Sender: TObject; ACol, ARow: Integer; ARect: TRect; AState: TGridDrawState);
const
  TITLES: array[0..3] of string = ('Copia', 'Destinazione', 'Dimensione', 'Stato');
var
  I: TKRFileItem;
  C: TCanvas;
  St: TTextStyle;
  R, B: TRect;
  S: string;
begin
  C := Queue.Canvas;
  St := C.TextStyle;
  St.Layout := tlCenter;
  St.EndEllipsis := True;
  St.SingleLine := True;
  St.Opaque := False;
  R := ARect;
  InflateRect(R, -4, 0);
  if ARow = 0 then
  begin
    C.TextRect(R, R.Left, R.Top, _(TITLES[ACol]), St);
    Exit;
  end;
  if ARow - 1 > High(FItems) then Exit;
  I := FItems[ARow - 1];
  case ACol of
    0:
      begin
        if I.Upload then S := '→  ' + I.Name else S := '←  ' + I.Name;
        if I.IsFolder and (I.FilesTotal > 0) then
          S := S + Format('  (%d / %d)', [I.FilesDone, I.FilesTotal]);
      end;
    1: if I.DestDir = '' then S := _('Desktop') else S := I.DestDir;
    2:
      begin
        S := KRFileSizeText(I.BytesTotal);
        St.Alignment := taRightJustify;
      end;
  else
    S := StateText(I);
    if I.State = kfiCopying then
    begin
      // progress bar under the text
      B := ARect;
      InflateRect(B, -2, -3);
      B.Right := B.Left + Int64(B.Right - B.Left) * Percent(I) div 100;
      C.Brush.Color := TColor($90D8A0);
      C.FillRect(B);
      C.Font.Color := clBlack;
    end
    else if not (gdSelected in AState) then
      case I.State of
        kfiDone:               C.Font.Color := clGreen;
        kfiFailed, kfiPartial: C.Font.Color := clRed;
      end;
  end;
  C.TextRect(R, R.Left, R.Top, S, St);
end;

end.
