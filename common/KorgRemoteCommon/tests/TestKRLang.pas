{ Languages: the table is complete, the marks (%d, %s) agree, every text of
  the sources written with _() is translated. }
unit TestKRLang;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, KRLang, KRTypes;

type
  TTestKRLang = class(TTestCase)
  protected
    procedure TearDown; override;
  published
    procedure TestComplete;
    procedure TestFormatMarks;
    procedure TestNoDuplicateKeys;
    procedure TestLookup;
    procedure TestCodes;
    procedure TestSourcesTranslated;
    procedure TestShortcutCaptions;
  end;

implementation

{ 'a %d b %1:s' -> '0d 1s' sorted by position }
function Marks(const S: string): string;
var
  I, N, P: Integer;
  L: TStringList;
  Num: string;
begin
  L := TStringList.Create;
  try
    N := 0;
    I := 1;
    while I < Length(S) do
    begin
      if S[I] <> '%' then
      begin
        Inc(I);
        Continue;
      end;
      Inc(I);
      if S[I] = '%' then
      begin
        L.Add('%');
        Inc(I);
        Continue;
      end;
      Num := '';
      while (I <= Length(S)) and (S[I] in ['0'..'9', '.', ':', '-']) do
      begin
        Num := Num + S[I];
        Inc(I);
      end;
      P := Pos(':', Num);
      if P > 0 then N := StrToInt(Copy(Num, 1, P - 1));
      if I <= Length(S) then L.Add(Format('%d%s', [N, S[I]]));
      Inc(N);
    end;
    L.Sort;
    Result := L.CommaText;
  finally
    L.Free;
  end;
end;

procedure TTestKRLang.TearDown;
begin
  KRSetLanguage(klItalian);
end;

procedure TTestKRLang.TestComplete;
var
  I: Integer;
  L: TKRLanguage;
  K, T: string;
begin
  AssertTrue('texts', KRLangCount > 500);
  for I := 0 to KRLangCount - 1 do
    for L := Low(TKRLanguage) to High(TKRLanguage) do
    begin
      K := KRLangKey(I);
      T := KRLangText(I, L);
      AssertTrue(KR_LANGUAGE_CODES[L] + ' missing: ' + K, T <> '');
      // a text glued to another keeps its space
      AssertEquals(KR_LANGUAGE_CODES[L] + ' space at the end: ' + K, K[Length(K)] = ' ', T[Length(T)] = ' ');
      AssertEquals(KR_LANGUAGE_CODES[L] + ' space at the beginning: ' + K, K[1] = ' ', T[1] = ' ');
    end;
end;

procedure TTestKRLang.TestFormatMarks;
var
  I: Integer;
  L: TKRLanguage;
begin
  AssertEquals('0d,1s', Marks('a %1:s b %0:d'));
  for I := 0 to KRLangCount - 1 do
    for L := Low(TKRLanguage) to High(TKRLanguage) do
      AssertEquals(KR_LANGUAGE_CODES[L] + ': ' + KRLangKey(I), Marks(KRLangKey(I)), Marks(KRLangText(I, L)));
end;

procedure TTestKRLang.TestNoDuplicateKeys;
var
  I: Integer;
  S: TStringList;
begin
  S := TStringList.Create;
  try
    S.CaseSensitive := True;
    S.Sorted := True;
    S.Duplicates := dupError;
    for I := 0 to KRLangCount - 1 do S.Add(KRLangKey(I));
  finally
    S.Free;
  end;
end;

procedure TTestKRLang.TestLookup;
begin
  AssertEquals('Connetti', _('Connetti'));
  KRSetLanguage(klEnglish);
  AssertEquals('Connect', _('Connetti'));
  AssertEquals('wrong access password', _('wrong access password'));
  KRSetLanguage(klFrench);
  AssertEquals('Se connecter', _('Connetti'));
  KRSetLanguage(klSpanish);
  AssertEquals('Conectar', _('Connetti'));
  KRSetLanguage(klChinese);
  AssertEquals('连接', _('Connetti'));
  AssertEquals('unknown text', _('unknown text'));
  AssertEquals('', _(''));
  KRSetLanguage(klItalian);
  AssertEquals('password di accesso errata', _('wrong access password'));
end;

procedure TTestKRLang.TestCodes;
var
  L: TKRLanguage;
begin
  AssertTrue(KRTryLanguage('it_IT.UTF-8', L) and (L = klItalian));
  AssertTrue(KRTryLanguage('zh-Hans-CN', L) and (L = klChinese));
  AssertTrue(KRTryLanguage('FR', L) and (L = klFrench));
  AssertFalse(KRTryLanguage('C', L));
  AssertTrue(L = klEnglish);
  AssertFalse(KRTryLanguage('', L));
  AssertFalse(KRTryLanguage('de_DE', L));
end;

procedure TTestKRLang.TestSourcesTranslated;
const
  DIRS: array[0..4] of string = ('common/KorgRemoteCommon/src/', 'remote/KorgRemoteUI/', 'remote/KorgRemote/',
    'remote/KorgRemoteAdmin/', 'server/KorgRemoteServerConfig/');
var
  Root, D, Text, Key: string;
  Keys: TStringList;
  R: TSearchRec;
  F: TStringList;
  P, I, Found: Integer;

  { reads 'abc' + 'def' from P; '' when it is not a constant }
  function ReadKey: string;
  begin
    Result := '';
    while P <= Length(Text) do
    begin
      while (P <= Length(Text)) and (Text[P] <= ' ') do Inc(P);
      if (P > Length(Text)) or (Text[P] <> '''') then Exit;
      Inc(P);
      while P <= Length(Text) do
      begin
        if Text[P] = '''' then
        begin
          if (P < Length(Text)) and (Text[P + 1] = '''') then Inc(P)
          else Break;
        end;
        Result := Result + Text[P];
        Inc(P);
      end;
      Inc(P);
      while (P <= Length(Text)) and (Text[P] <= ' ') do Inc(P);
      if (P > Length(Text)) or (Text[P] <> '+') then Exit;
      Inc(P);
    end;
  end;

begin
  Root := ExtractFilePath(ParamStr(0));
  for I := 1 to 8 do
    if DirectoryExists(Root + DIRS[0]) then Break
    else Root := ExtractFilePath(ExcludeTrailingPathDelimiter(Root));
  AssertTrue('sources found', DirectoryExists(Root + DIRS[0]));
  Keys := TStringList.Create;
  F := TStringList.Create;
  try
    Keys.CaseSensitive := True;
    Keys.Sorted := True;
    for I := 0 to KRLangCount - 1 do Keys.Add(KRLangKey(I));
    Found := 0;
    for D in DIRS do
    begin
      if FindFirst(Root + D + '*', faAnyFile, R) = 0 then
        repeat
          if not (LowerCase(ExtractFileExt(R.Name)) = '.pas') and not (LowerCase(ExtractFileExt(R.Name)) = '.lpr') then
            Continue;
          if R.Name = 'KRLang.pas' then Continue;
          F.LoadFromFile(Root + D + R.Name);
          Text := F.Text;
          P := Pos('_(''', Text);
          while P > 0 do
          begin
            I := P;
            P := P + 2;
            Key := ReadKey;
            // not the end of another identifier
            if (I = 1) or not (Text[I - 1] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
            begin
              AssertTrue(R.Name + ' not translated: ' + Key, Keys.IndexOf(Key) >= 0);
              Inc(Found);
            end;
            P := Pos('_(''', Text, P);
          end;
        until FindNext(R) <> 0;
      FindClose(R);
    end;
    AssertTrue('texts found', Found > 500);
  finally
    F.Free;
    Keys.Free;
  end;
end;

procedure TTestKRLang.TestShortcutCaptions;
var
  S: TKRShortcut;
begin
  KRSetLanguage(klItalian);
  AssertEquals('Ctrl+Alt+Canc', _(KRShortcutCaption(kscCtrlAltDel)));
  for S := Low(TKRShortcut) to High(TKRShortcut) do
  begin
    AssertTrue(KRShortcutsFromText(KRShortcutName(S)) = [S]);
    AssertTrue(KRShortcutsFromBits(KRShortcutsToBits([S])) = [S]);
  end;
  AssertTrue(KRShortcutsFromText('') = []);
  AssertTrue(KRShortcutsFromText('ctrl-alt-del, unknown ,win-r') = [kscCtrlAltDel, kscWinR]);
end;

initialization
  RegisterTest(TTestKRLang);
end.
