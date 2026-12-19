{ KorgRemoteManager - files on the disk of this computer, for the file
  transfer: folder listings, the "places" a person knows (desktop,
  documents, drives), reading a file in blocks and writing a received one.

  A received file is written next to its destination as
  "<name>.<key>.krpart" and takes its real name only after the SHA-256 of
  the whole content matched: an interrupted copy never looks complete.

  Names that come from the other computer are never trusted: every component
  is checked, so a file cannot leave the chosen folder. }
unit KRFileStore;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, KRFileProtocol, KRCrypto;

const
  KR_PART_EXT = '.krpart';
  KR_MAX_FOLDER_ENTRIES = 20000;

type
  { A file being read and sent. }
  TKRFileSource = class
  private
    FHandle: THandle;
    FPath: string;
    FSize, FOffset: Int64;
    FMTime: Int64;
    FHash: IKRSha256;
  public
    constructor Create;
    destructor Destroy; override;
    function Open(const APath: string): TKRFileStatus;
    { Moves to AOffset; the skipped bytes are read for the hash. }
    function SkipTo(AOffset: Int64): TKRFileStatus;
    { Up to ACount bytes; ARead = 0 only at the end. }
    function Read(var ABuffer: TBytes; ACount: Integer; out ARead: Integer): TKRFileStatus;
    function Hash: TBytes;
    property Path: string read FPath;
    property Size: Int64 read FSize;
    property Offset: Int64 read FOffset;
    property MTime: Int64 read FMTime;
  end;

  { A file being received. }
  TKRFileSink = class
  private
    FHandle: THandle;
    FPartPath, FFinalPath: string;
    FSize, FReceived: Int64;
    FMTime: Int64;
    FConflict: TKRFileConflict;
    FHash: IKRSha256;
    procedure CloseHandle;
  public
    constructor Create;
    { Closes; the partial file is deleted unless KeepPart was called. }
    destructor Destroy; override;
    { ARelPath with '/' separators, see KRSafeRelPath. AResume: continues
      the partial file left by an interrupted copy with the same key. }
    function Open(const ADir, ARelPath: string; ASize, AMTime: Int64; AConflict: TKRFileConflict;
      const AKey: string; AResume: Boolean): TKRFileStatus;
    function Write(AOffset: Int64; const AData: TBytes): TKRFileStatus;
    { Verifies and gives the file its name. }
    function Finish(const AHash: TBytes): TKRFileStatus;
    { Interrupted by the network: leaves the partial file for the resume. }
    procedure KeepPart;
    { Forgets what was received (the original changed meanwhile). }
    function Restart(ASize, AMTime: Int64): TKRFileStatus;
    property Received: Int64 read FReceived;
    property Size: Int64 read FSize;
    property MTime: Int64 read FMTime;
    property FinalPath: string read FFinalPath;
    property PartPath: string read FPartPath;
  end;

  TKRFolder = record
    Status: TKRFileStatus;
    Path, Parent: string;
    Truncated: Boolean;
    Entries: TKRFileEntries;       // folders first, then by name
  end;

{ APath = '': the places. }
function KRListFolder(const APath: string): TKRFolder;
function KRDesktopFolder: string;
function KRDownloadsFolder: string;
{ Checks and converts a relative path received from the other computer
  ('folder/file.txt'): False with '..', absolute paths, drive letters,
  names the system reserves. Characters Windows does not accept become '_'. }
function KRSafeRelPath(const ARel: string; out ANative: string): Boolean;
{ The same for a single name. }
function KRSafeFileName(const AName: string; out ANative: string): Boolean;
function KRMakeFolder(const ADir, ARelPath: string; out APath: string): TKRFileStatus;
{ First free name: 'report (2).pdf'. }
function KRFreeName(const APath: string): string;
{ True for a normal file or a link to one (never a device or a pipe). }
function KRIsRegularFile(const APath: string): Boolean;
function KRFileMTime(const APath: string): Int64;
{ Partial files left by an interrupted copy are deleted after the time in
  which it can be resumed. KRForgetPart: the copy was resumed. }
procedure KRRememberPart(const APath: string; ASeconds: Integer);
procedure KRForgetPart(const APath: string);
{ AAll: without waiting (end of the program). }
procedure KRPurgeParts(AAll: Boolean = False);

implementation

uses
  SyncObjs, DateUtils
  {$IFDEF UNIX}, BaseUnix{$ENDIF}
  {$IFDEF WINDOWS}, Windows, WinDirs{$ENDIF};

const
  NO_HANDLE = THandle(-1);
  IO_BLOCK = 256 * 1024;

var
  GPartLock: SyncObjs.TCriticalSection;   // Windows has one too
  GParts: TStringList;        // path=deadline (GetTickCount64)

function LastStatus(ADefault: TKRFileStatus): TKRFileStatus;
var
  E: Integer;
begin
  E := GetLastOSError;
  Result := ADefault;
  {$IFDEF UNIX}
  case E of
    ESysENOENT, ESysENOTDIR: Result := kfsNotFound;
    ESysEACCES, ESysEPERM, ESysEROFS: Result := kfsAccessDenied;
    ESysENOSPC, 122 {EDQUOT}: Result := kfsDiskFull;
    ESysENAMETOOLONG, ESysEINVAL: Result := kfsBadName;
  end;
  {$ENDIF}
  {$IFDEF WINDOWS}
  case E of
    ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND, ERROR_INVALID_DRIVE, ERROR_NOT_READY:
      Result := kfsNotFound;
    ERROR_ACCESS_DENIED, ERROR_SHARING_VIOLATION, ERROR_WRITE_PROTECT, ERROR_LOCK_VIOLATION:
      Result := kfsAccessDenied;
    ERROR_DISK_FULL, ERROR_HANDLE_DISK_FULL: Result := kfsDiskFull;
    ERROR_INVALID_NAME, ERROR_FILENAME_EXCED_RANGE: Result := kfsBadName;
  end;
  {$ENDIF}
end;

function FileDateToUnix(ADate: Int64): Int64;
begin
  if ADate <= 0 then Exit(0);
  {$IFDEF UNIX}
  Result := ADate;             // already seconds since 1970, UTC
  {$ELSE}
  try
    Result := DateTimeToUnix(LocalTimeToUniversal(FileDateToDateTime(ADate)));
  except
    Result := 0;
  end;
  {$ENDIF}
end;

procedure SetMTime(const APath: string; AMTime: Int64);
begin
  if AMTime <= 0 then Exit;
  try
    {$IFDEF UNIX}
    FileSetDate(APath, AMTime);
    {$ELSE}
    FileSetDate(APath, DateTimeToFileDate(UniversalTimeToLocal(UnixToDateTime(AMTime))));
    {$ENDIF}
  except
    // a date the system cannot store: the file keeps the current one
  end;
end;

function KRFileMTime(const APath: string): Int64;
begin
  Result := FileDateToUnix(FileAge(APath));
end;

function KRIsRegularFile(const APath: string): Boolean;
{$IFDEF UNIX}
var
  St: stat;
begin
  Result := (fpStat(RawByteString(APath), St) = 0) and fpS_ISREG(St.st_mode);
end;
{$ELSE}
begin
  Result := (Copy(APath, 1, 4) <> '\\.\') and FileExists(APath) and not DirectoryExists(APath);
end;
{$ENDIF}

{ --- names --- }

function KRSafeFileName(const AName: string; out ANative: string): Boolean;
{$IFDEF WINDOWS}
var
  Base: string;
{$ENDIF}
var
  I: Integer;
begin
  ANative := '';
  Result := False;
  if (AName = '') or (AName = '.') or (AName = '..') or (Length(AName) > 255) then Exit;
  for I := 1 to Length(AName) do
    if AName[I] in [#0, '/'] then Exit;
  ANative := AName;
  {$IFDEF WINDOWS}
  if Pos('\', AName) > 0 then Exit;
  for I := 1 to Length(ANative) do
    if ANative[I] in [#1..#31, ':', '*', '?', '"', '<', '>', '|'] then ANative[I] := '_';
  while (ANative <> '') and (ANative[Length(ANative)] in ['.', ' ']) do
    SetLength(ANative, Length(ANative) - 1);
  if ANative = '' then Exit;
  Base := UpperCase(ANative);
  if Pos('.', Base) > 0 then Base := Copy(Base, 1, Pos('.', Base) - 1);
  Base := Trim(Base);
  if (Base = 'CON') or (Base = 'PRN') or (Base = 'AUX') or (Base = 'NUL') or
     (Base = 'CONIN$') or (Base = 'CONOUT$') or
     ((Length(Base) = 4) and ((Copy(Base, 1, 3) = 'COM') or (Copy(Base, 1, 3) = 'LPT')) and
      (Base[4] in ['0'..'9'])) then
    ANative := '_' + ANative;
  {$ENDIF}
  Result := True;
end;

function KRSafeRelPath(const ARel: string; out ANative: string): Boolean;
var
  Parts: TStringArray;
  P, N, R: string;
  I: Integer;
begin
  ANative := '';
  Result := False;
  R := ARel;
  if (R <> '') and (R[Length(R)] = '/') then SetLength(R, Length(R) - 1);
  if (R = '') or (R[1] = '/') then Exit;
  Parts := R.Split(['/']);
  if Length(Parts) > 128 then Exit;
  for I := 0 to High(Parts) do
  begin
    P := Parts[I];
    if not KRSafeFileName(P, N) then Exit;
    if ANative <> '' then ANative := ANative + PathDelim;
    ANative := ANative + N;
  end;
  Result := True;
end;

function KRFreeName(const APath: string): string;
var
  Dir, Name, Ext: string;
  I: Integer;
begin
  Result := APath;
  if not FileExists(APath) and not DirectoryExists(APath) then Exit;
  Dir := ExtractFilePath(APath);
  Name := ExtractFileName(APath);
  Ext := ExtractFileExt(Name);
  if Ext = Name then Ext := '';     // '.profile' has no extension
  Name := Copy(Name, 1, Length(Name) - Length(Ext));
  I := 2;
  repeat
    Result := Dir + Name + ' (' + IntToStr(I) + ')' + Ext;
    Inc(I);
  until not FileExists(Result) and not DirectoryExists(Result);
end;

{ ForceDirectories without surprises: False when a component is a file. }
function MakeDirs(const APath: string): TKRFileStatus;
begin
  if DirectoryExists(APath) then Exit(kfsOk);
  if ForceDirectories(APath) then Result := kfsOk else Result := LastStatus(kfsAccessDenied);
end;

function KRMakeFolder(const ADir, ARelPath: string; out APath: string): TKRFileStatus;
var
  N: string;
begin
  APath := '';
  if not KRSafeRelPath(ARelPath, N) then Exit(kfsBadName);
  if not DirectoryExists(ADir) then Exit(kfsNotFound);
  APath := IncludeTrailingPathDelimiter(ADir) + N;
  Result := MakeDirs(APath);
end;

{ --- places --- }

function ExistingOr(const APath, AOther: string): string;
begin
  if (APath <> '') and DirectoryExists(APath) then Result := ExcludeTrailingPathDelimiter(APath)
  else Result := AOther;
end;

function HomeFolder: string;
begin
  Result := ExcludeTrailingPathDelimiter(GetUserDir);
end;

{$IFDEF UNIX}
{ the folders of the desktop in the language of the user: the names are in
  ~/.config/user-dirs.dirs (XDG_DESKTOP_DIR="$HOME/Scrivania") }
function XdgFolder(const AKey, ADefault: string): string;
var
  SL: TStringList;
  F, V, L: string;
  I: Integer;
begin
  Result := HomeFolder + '/' + ADefault;
  F := GetEnvironmentVariable('XDG_CONFIG_HOME');
  if F = '' then F := HomeFolder + '/.config';
  F := F + '/user-dirs.dirs';
  if not FileExists(F) then F := HomeFolder + '/.config/user-dirs.dirs';
  if not FileExists(F) then Exit;
  SL := TStringList.Create;
  try
    try
      SL.LoadFromFile(F);
      for I := 0 to SL.Count - 1 do
      begin
        L := Trim(SL[I]);
        if Pos(AKey + '=', L) <> 1 then Continue;
        V := Copy(L, Length(AKey) + 2, MaxInt);
        if (Length(V) >= 2) and (V[1] = '"') then V := Copy(V, 2, Length(V) - 2);
        Result := StringReplace(V, '$HOME', HomeFolder, []);
      end;
    except
      // unreadable: the default name
    end;
  finally
    SL.Free;
  end;
end;
{$ENDIF}

function KRDesktopFolder: string;
begin
  {$IFDEF WINDOWS}
  Result := ExistingOr(GetWindowsSpecialDir(CSIDL_DESKTOPDIRECTORY), HomeFolder);
  {$ELSE}
  Result := ExistingOr(XdgFolder('XDG_DESKTOP_DIR', 'Desktop'), HomeFolder);
  {$ENDIF}
end;

function DocumentsFolder: string;
begin
  {$IFDEF WINDOWS}
  Result := ExistingOr(GetWindowsSpecialDir(CSIDL_PERSONAL), '');
  {$ELSE}
  Result := ExistingOr(XdgFolder('XDG_DOCUMENTS_DIR', 'Documents'), '');
  {$ENDIF}
end;

function KRDownloadsFolder: string;
begin
  {$IFDEF WINDOWS}
  Result := ExistingOr(HomeFolder + '\Downloads', KRDesktopFolder);
  {$ELSE}
  Result := ExistingOr(XdgFolder('XDG_DOWNLOAD_DIR', 'Downloads'), KRDesktopFolder);
  {$ENDIF}
end;

procedure AddEntry(var A: TKRFileEntries; AKind: TKRFileKind; const AName, APath: string);
var
  I, N: Integer;
begin
  if APath = '' then Exit;
  for I := 0 to High(A) do
    if A[I].Path = APath then Exit;
  N := Length(A);
  SetLength(A, N + 1);
  A[N] := Default(TKRFileEntry);
  A[N].Kind := AKind;
  A[N].Name := AName;
  A[N].Path := APath;
end;

function Places: TKRFileEntries;
var
  {$IFDEF WINDOWS}
  C: Char;
  Mask: DWORD;
  {$ELSE}
  Base: string;
  SR, SR2: TSearchRec;
  {$ENDIF}
begin
  Result := nil;
  if KRDesktopFolder <> HomeFolder then
    AddEntry(Result, kfkDesktop, ExtractFileName(KRDesktopFolder), KRDesktopFolder);
  if KRDownloadsFolder <> KRDesktopFolder then
    AddEntry(Result, kfkDownloads, ExtractFileName(KRDownloadsFolder), KRDownloadsFolder);
  if DocumentsFolder <> HomeFolder then
    AddEntry(Result, kfkDocuments, ExtractFileName(DocumentsFolder), DocumentsFolder);
  AddEntry(Result, kfkHome, ExtractFileName(HomeFolder), HomeFolder);
  {$IFDEF WINDOWS}
  Mask := GetLogicalDrives;
  for C := 'A' to 'Z' do
    if (Mask and (DWORD(1) shl (Ord(C) - Ord('A')))) <> 0 then
      AddEntry(Result, kfkDrive, C + ':', C + ':\');
  {$ELSE}
  AddEntry(Result, kfkDrive, '/', '/');
  // removable disks: /media/<user>/<name>, /run/media/<user>/<name>
  for Base in TStringArray.Create('/media/', '/run/media/') do
    if SysUtils.FindFirst(Base + '*', faDirectory, SR) = 0 then
    begin
      repeat
        if (SR.Name = '.') or (SR.Name = '..') or ((SR.Attr and faDirectory) = 0) then Continue;
        if SR.Name <> GetEnvironmentVariable('USER') then Continue;
        if SysUtils.FindFirst(Base + SR.Name + '/*', faDirectory, SR2) = 0 then
        begin
          repeat
            if (SR2.Name <> '.') and (SR2.Name <> '..') and ((SR2.Attr and faDirectory) <> 0) then
              AddEntry(Result, kfkDrive, SR2.Name, Base + SR.Name + '/' + SR2.Name);
          until SysUtils.FindNext(SR2) <> 0;
          SysUtils.FindClose(SR2);
        end;
      until SysUtils.FindNext(SR) <> 0;
      SysUtils.FindClose(SR);
    end;
  {$ENDIF}
end;

{ --- listing --- }

function CompareEntries(const A, B: TKRFileEntry): Integer;
begin
  if (A.Kind = kfkFolder) <> (B.Kind = kfkFolder) then
  begin
    if A.Kind = kfkFolder then Exit(-1) else Exit(1);
  end;
  Result := CompareText(A.Name, B.Name);
  if Result = 0 then Result := CompareStr(A.Name, B.Name);
end;

procedure SortEntries(var A: TKRFileEntries; L, R: Integer);
var
  I, J: Integer;
  P, T: TKRFileEntry;
begin
  while L < R do
  begin
    I := L;
    J := R;
    P := A[(L + R) div 2];
    repeat
      while CompareEntries(A[I], P) < 0 do Inc(I);
      while CompareEntries(A[J], P) > 0 do Dec(J);
      if I <= J then
      begin
        T := A[I];
        A[I] := A[J];
        A[J] := T;
        Inc(I);
        Dec(J);
      end;
    until I > J;
    if J - L < R - I then
    begin
      SortEntries(A, L, J);
      L := I;
    end
    else
    begin
      SortEntries(A, I, R);
      R := J;
    end;
  end;
end;

function IsAbsolute(const APath: string): Boolean;
begin
  {$IFDEF WINDOWS}
  Result := ((Length(APath) >= 3) and (APath[2] = ':') and (APath[3] in ['\', '/'])) or
    ((Length(APath) >= 3) and (Copy(APath, 1, 2) = '\\') and not (APath[3] in ['.', '?']));
  {$ELSE}
  Result := (APath <> '') and (APath[1] = '/');
  {$ENDIF}
end;

function KRListFolder(const APath: string): TKRFolder;
var
  SR: TSearchRec;
  N: Integer;
  Dir: string;
  E: TKRFileEntry;
  IsLink, IsDir: Boolean;
begin
  Result := Default(TKRFolder);
  if APath = '' then
  begin
    Result.Entries := Places;
    Exit;
  end;
  if not IsAbsolute(APath) then
  begin
    Result.Status := kfsNotFound;
    Exit;
  end;
  Result.Path := ExpandFileName(APath);
  Dir := IncludeTrailingPathDelimiter(Result.Path);
  if ExcludeTrailingPathDelimiter(Result.Path) <> '' then
  begin
    {$IFDEF WINDOWS}
    if Length(ExcludeTrailingPathDelimiter(Result.Path)) > 2 then
    {$ENDIF}
      Result.Path := ExcludeTrailingPathDelimiter(Result.Path);
    Result.Parent := ExtractFilePath(Result.Path);
    if Result.Parent = Dir then
      Result.Parent := ''            // the root of a drive
    else if Length(ExcludeTrailingPathDelimiter(Result.Parent)) > {$IFDEF WINDOWS}2{$ELSE}0{$ENDIF} then
      Result.Parent := ExcludeTrailingPathDelimiter(Result.Parent);
  end;
  if not DirectoryExists(Result.Path) then
  begin
    Result.Status := LastStatus(kfsNotFound);
    Exit;
  end;
  N := 0;
  if SysUtils.FindFirst(Dir + '*', faAnyFile or faSymLink{%H-}, SR) = 0 then
  begin
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if N >= KR_MAX_FOLDER_ENTRIES then
      begin
        Result.Truncated := True;
        Break;
      end;
      IsLink := (SR.Attr and faSymLink{%H-}) <> 0;
      IsDir := (SR.Attr and faDirectory) <> 0;
      if IsLink then IsDir := DirectoryExists(Dir + SR.Name);
      {$IFDEF UNIX}
      // devices, pipes and sockets cannot be copied: not shown
      if not IsDir and not KRIsRegularFile(Dir + SR.Name) then Continue;
      {$ENDIF}
      E := Default(TKRFileEntry);
      if IsDir then E.Kind := kfkFolder else E.Kind := kfkFile;
      E.Link := IsLink;
      {$IFDEF UNIX}
      E.Hidden := SR.Name[1] = '.';
      {$ELSE}
      E.Hidden := (SR.Attr and (faHidden{%H-} or faSysFile{%H-})) <> 0;
      {$ENDIF}
      E.Name := SR.Name;
      if not IsDir and (SR.Size > 0) then E.Size := SR.Size;
      E.MTime := FileDateToUnix(SR.Time);
      if N >= Length(Result.Entries) then SetLength(Result.Entries, N * 2 + 64);
      Result.Entries[N] := E;
      Inc(N);
    until SysUtils.FindNext(SR) <> 0;
    SysUtils.FindClose(SR);
  end
  else
    {$IFDEF UNIX}
    if fpAccess(RawByteString(Result.Path), R_OK or X_OK) <> 0 then
      Result.Status := kfsAccessDenied;
    {$ELSE}
    if GetLastOSError = ERROR_ACCESS_DENIED then Result.Status := kfsAccessDenied;
    {$ENDIF}
  SetLength(Result.Entries, N);
  SortEntries(Result.Entries, 0, N - 1);
end;

{ --- TKRFileSource --- }

constructor TKRFileSource.Create;
begin
  inherited Create;
  FHandle := NO_HANDLE;
end;

destructor TKRFileSource.Destroy;
begin
  if FHandle <> NO_HANDLE then FileClose(FHandle);
  inherited Destroy;
end;

function TKRFileSource.Open(const APath: string): TKRFileStatus;
begin
  if not IsAbsolute(APath) then Exit(kfsNotFound);
  if DirectoryExists(APath) then Exit(kfsNotRegular);
  if not KRIsRegularFile(APath) then
  begin
    if FileExists(APath) then Result := kfsNotRegular else Result := LastStatus(kfsNotFound);
    Exit;
  end;
  FHandle := FileOpen(APath, fmOpenRead or fmShareDenyNone);
  if FHandle = NO_HANDLE then Exit(LastStatus(kfsAccessDenied));
  FPath := APath;
  FSize := FileSeek(FHandle, Int64(0), fsFromEnd);
  if (FSize < 0) or (FileSeek(FHandle, Int64(0), fsFromBeginning) <> 0) then Exit(kfsIoError);
  FMTime := KRFileMTime(APath);
  FOffset := 0;
  FHash := KRNewSha256;
  Result := kfsOk;
end;

function TKRFileSource.SkipTo(AOffset: Int64): TKRFileStatus;
var
  Buf: TBytes;
  N, R: Integer;
begin
  Buf := nil;
  SetLength(Buf, IO_BLOCK);
  while FOffset < AOffset do
  begin
    N := IO_BLOCK;
    if AOffset - FOffset < N then N := AOffset - FOffset;
    Result := Read(Buf, N, R);
    if Result <> kfsOk then Exit;
    if R = 0 then Exit(kfsChanged);
  end;
  Result := kfsOk;
end;

function TKRFileSource.Read(var ABuffer: TBytes; ACount: Integer; out ARead: Integer): TKRFileStatus;
begin
  ARead := 0;
  if FSize - FOffset < ACount then ACount := FSize - FOffset;
  if ACount <= 0 then Exit(kfsOk);
  if Length(ABuffer) < ACount then SetLength(ABuffer, ACount);
  ARead := FileRead(FHandle, ABuffer[0], ACount);
  if ARead < 0 then
  begin
    ARead := 0;
    Exit(kfsIoError);
  end;
  if ARead = 0 then Exit(kfsChanged);   // shorter than when it was opened
  FHash.Update(ABuffer, ARead);
  Inc(FOffset, ARead);
  Result := kfsOk;
end;

function TKRFileSource.Hash: TBytes;
begin
  Result := FHash.Final;
end;

{ --- TKRFileSink --- }

constructor TKRFileSink.Create;
begin
  inherited Create;
  FHandle := NO_HANDLE;
end;

destructor TKRFileSink.Destroy;
begin
  CloseHandle;
  if FPartPath <> '' then SysUtils.DeleteFile(FPartPath);
  inherited Destroy;
end;

procedure TKRFileSink.CloseHandle;
begin
  if FHandle <> NO_HANDLE then FileClose(FHandle);
  FHandle := NO_HANDLE;
end;

procedure TKRFileSink.KeepPart;
begin
  CloseHandle;
  FPartPath := '';
end;

function TKRFileSink.Open(const ADir, ARelPath: string; ASize, AMTime: Int64;
  AConflict: TKRFileConflict; const AKey: string; AResume: Boolean): TKRFileStatus;
var
  Native, Part: string;
  Buf: TBytes;
  N: Integer;
begin
  if not KRSafeRelPath(ARelPath, Native) then Exit(kfsBadName);
  if not IsAbsolute(ADir) or not DirectoryExists(ADir) then Exit(kfsNotFound);
  FFinalPath := IncludeTrailingPathDelimiter(ADir) + Native;
  FConflict := AConflict;
  if (AConflict = kfcSkip) and (FileExists(FFinalPath) or DirectoryExists(FFinalPath)) then
    Exit(kfsExists);
  Result := MakeDirs(ExcludeTrailingPathDelimiter(ExtractFilePath(FFinalPath)));
  if Result <> kfsOk then Exit;
  FSize := ASize;
  FMTime := AMTime;
  FReceived := 0;
  FHash := KRNewSha256;
  Part := FFinalPath + '.' + AKey + KR_PART_EXT;
  if AResume and KRIsRegularFile(Part) then
  begin
    FHandle := FileOpen(Part, fmOpenReadWrite or fmShareDenyWrite);
    if FHandle <> NO_HANDLE then
    begin
      // what is already here counts only after it entered the hash
      Buf := nil;
      SetLength(Buf, IO_BLOCK);
      repeat
        N := FileRead(FHandle, Buf[0], IO_BLOCK);
        if N > 0 then
        begin
          FHash.Update(Buf, N);
          Inc(FReceived, N);
        end;
      until N <= 0;
      if (N < 0) or (FReceived > ASize) then
      begin
        CloseHandle;
        FReceived := 0;
        FHash := KRNewSha256;
      end;
    end;
  end;
  if FHandle = NO_HANDLE then
  begin
    FHandle := FileCreate(Part);
    if FHandle = NO_HANDLE then Exit(LastStatus(kfsAccessDenied));
  end;
  FPartPath := Part;
  KRForgetPart(Part);
  Result := kfsOk;
end;

function TKRFileSink.Restart(ASize, AMTime: Int64): TKRFileStatus;
begin
  FSize := ASize;
  FMTime := AMTime;
  if FReceived = 0 then Exit(kfsOk);
  FReceived := 0;
  FHash := KRNewSha256;
  if FileTruncate(FHandle, 0) and (FileSeek(FHandle, Int64(0), fsFromBeginning) = 0) then
    Result := kfsOk
  else
    Result := kfsIoError;
end;

function TKRFileSink.Write(AOffset: Int64; const AData: TBytes): TKRFileStatus;
var
  Done, N: Integer;
begin
  if (FHandle = NO_HANDLE) or (AOffset <> FReceived) or (FReceived + Length(AData) > FSize) then
    Exit(kfsProtocol);
  Done := 0;
  while Done < Length(AData) do
  begin
    N := FileWrite(FHandle, AData[Done], Length(AData) - Done);
    if N <= 0 then Exit(LastStatus(kfsIoError));
    Inc(Done, N);
  end;
  FHash.Update(AData, Length(AData));
  Inc(FReceived, Length(AData));
  Result := kfsOk;
end;

function TKRFileSink.Finish(const AHash: TBytes): TKRFileStatus;
begin
  if FReceived <> FSize then Exit(kfsProtocol);
  if not KRConstantTimeEqual(FHash.Final, AHash) then Exit(kfsChecksum);
  CloseHandle;
  if FileExists(FFinalPath) or DirectoryExists(FFinalPath) then
    case FConflict of
      kfcSkip: Exit(kfsExists);
      kfcOverwrite:
        if DirectoryExists(FFinalPath) then
          FFinalPath := KRFreeName(FFinalPath)
        {$IFDEF WINDOWS}
        else if not SysUtils.DeleteFile(FFinalPath) then
          Exit(LastStatus(kfsAccessDenied))
        {$ENDIF};
    else
      FFinalPath := KRFreeName(FFinalPath);
    end;
  SetMTime(FPartPath, FMTime);
  if not SysUtils.RenameFile(FPartPath, FFinalPath) then Exit(LastStatus(kfsIoError));
  FPartPath := '';
  Result := kfsOk;
end;

{ --- partial files --- }

procedure KRRememberPart(const APath: string; ASeconds: Integer);
begin
  if APath = '' then Exit;
  GPartLock.Enter;
  try
    GParts.Values[APath] := IntToStr(GetTickCount64 + QWord(ASeconds) * 1000);
  finally
    GPartLock.Leave;
  end;
end;

procedure KRForgetPart(const APath: string);
var
  I: Integer;
begin
  GPartLock.Enter;
  try
    I := GParts.IndexOfName(APath);
    if I >= 0 then GParts.Delete(I);
  finally
    GPartLock.Leave;
  end;
end;

procedure KRPurgeParts(AAll: Boolean);
var
  I: Integer;
begin
  GPartLock.Enter;
  try
    for I := GParts.Count - 1 downto 0 do
      if AAll or (StrToQWordDef(GParts.ValueFromIndex[I], 0) < GetTickCount64) then
      begin
        SysUtils.DeleteFile(GParts.Names[I]);
        GParts.Delete(I);
      end;
  finally
    GPartLock.Leave;
  end;
end;

initialization
  GPartLock := SyncObjs.TCriticalSection.Create;
  GParts := TStringList.Create;
  GParts.NameValueSeparator := #1;   // '=' may be in a path
  GParts.CaseSensitive := True;
finalization
  KRPurgeParts(True);
  GParts.Free;
  GPartLock.Free;
end.
