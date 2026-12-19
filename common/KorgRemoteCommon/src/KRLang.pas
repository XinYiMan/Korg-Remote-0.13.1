{ KorgRemoteCommon - language of the interface.

    Caption := _('Connetti');

  The texts in the sources are Italian and are their own key; the
  translations are in KRLangData.inc. A few texts born in English (reasons
  that arrive from another computer or from the server) are in the second
  table. A text without translation is shown as it is, never an error.

  Audit and log files do not go through here: they stay in English, the
  same on every computer of the company.

  Chosen language: --lang=xx, KR_LANG, then what the user picked
  (KRSetLanguage by the interface), then the language of the system, then
  English. }
unit KRLang;

{$mode objfpc}{$H+}

interface

type
  TKRLanguage = (klEnglish, klItalian, klFrench, klSpanish, klChinese);

const
  KR_LANGUAGE_CODES: array[TKRLanguage] of string = ('en', 'it', 'fr', 'es', 'zh');
  { each in its own language }
  KR_LANGUAGE_NAMES: array[TKRLanguage] of string = ('English', 'Italiano', 'Français',
    'Español', '简体中文');

{ The text in the current language. }
function _(const AText: string): string;

procedure KRSetLanguage(ALanguage: TKRLanguage);
function KRLanguage: TKRLanguage;
{ 'it', 'it_IT.UTF-8', 'zh-Hans-CN'... False when not one of ours. }
function KRTryLanguage(const ACode: string; out ALanguage: TKRLanguage): Boolean;
function KRSystemLanguage: TKRLanguage;

{ For the tests: every entry as (key, en, it, fr, es, zh). }
function KRLangCount: Integer;
function KRLangText(AIndex: Integer; ALanguage: TKRLanguage): string;
function KRLangKey(AIndex: Integer): string;

implementation

uses
  SysUtils{$IFDEF WINDOWS}, Windows{$ENDIF};

type
  TEntry = record
    K, En, Fr, Es, Zh: string;       // K = Italian
  end;
  TEntryEn = record
    K, It, Fr, Es, Zh: string;       // K = English
  end;

{$I KRLangData.inc}

const
  BUCKETS = 4096;

var
  GLanguage: TKRLanguage = klItalian;
  GHead: array[0..BUCKETS - 1] of Integer;   // index + 1
  GNext: array of Integer;

function KRLangCount: Integer;
begin
  Result := Length(TEXTS) + Length(TEXTS_EN);
end;

function KRLangKey(AIndex: Integer): string;
begin
  if AIndex < Length(TEXTS) then Result := TEXTS[AIndex].K
  else Result := TEXTS_EN[AIndex - Length(TEXTS)].K;
end;

function KRLangText(AIndex: Integer; ALanguage: TKRLanguage): string;
begin
  if AIndex < Length(TEXTS) then
    case ALanguage of
      klEnglish: Result := TEXTS[AIndex].En;
      klFrench:  Result := TEXTS[AIndex].Fr;
      klSpanish: Result := TEXTS[AIndex].Es;
      klChinese: Result := TEXTS[AIndex].Zh;
    else
      Result := TEXTS[AIndex].K;
    end
  else
  begin
    Dec(AIndex, Length(TEXTS));
    case ALanguage of
      klItalian: Result := TEXTS_EN[AIndex].It;
      klFrench:  Result := TEXTS_EN[AIndex].Fr;
      klSpanish: Result := TEXTS_EN[AIndex].Es;
      klChinese: Result := TEXTS_EN[AIndex].Zh;
    else
      Result := TEXTS_EN[AIndex].K;
    end;
  end;
end;

{$PUSH}{$Q-}{$R-}
function HashOf(const S: string): Integer;
var
  H: LongWord;
  I: Integer;
begin
  H := 2166136261;
  for I := 1 to Length(S) do
    H := (H xor Ord(S[I])) * 16777619;
  Result := (H xor (H shr 16)) mod BUCKETS;
end;
{$POP}

procedure BuildIndex;
var
  I, H: Integer;
begin
  SetLength(GNext, KRLangCount);
  for I := 0 to KRLangCount - 1 do
  begin
    H := HashOf(KRLangKey(I));
    GNext[I] := GHead[H];
    GHead[H] := I + 1;
  end;
end;

function _(const AText: string): string;
var
  I: Integer;
begin
  Result := AText;
  I := GHead[HashOf(AText)];
  while I > 0 do
  begin
    if KRLangKey(I - 1) = AText then
    begin
      Result := KRLangText(I - 1, GLanguage);
      if Result = '' then Result := AText;
      Exit;
    end;
    I := GNext[I - 1];
  end;
end;

procedure KRSetLanguage(ALanguage: TKRLanguage);
begin
  GLanguage := ALanguage;
end;

function KRLanguage: TKRLanguage;
begin
  Result := GLanguage;
end;

function KRTryLanguage(const ACode: string; out ALanguage: TKRLanguage): Boolean;
var
  L: TKRLanguage;
  C: string;
begin
  C := LowerCase(Copy(Trim(ACode), 1, 2));
  for L := Low(TKRLanguage) to High(TKRLanguage) do
    if C = KR_LANGUAGE_CODES[L] then
    begin
      ALanguage := L;
      Exit(True);
    end;
  ALanguage := klEnglish;
  Result := False;
end;

{$IFDEF WINDOWS}
{ not declared by the Windows unit of FPC 3.2.2 }
function GetUserDefaultUILanguage: Word; stdcall; external 'kernel32.dll';
{$ENDIF}

function KRSystemLanguage: TKRLanguage;
{$IFDEF WINDOWS}
begin
  case GetUserDefaultUILanguage and $3FF of
    $10: Result := klItalian;
    $0C: Result := klFrench;
    $0A: Result := klSpanish;
    $04: Result := klChinese;
  else
    Result := klEnglish;
  end;
end;
{$ELSE}
var
  S, V: string;
begin
  // the first one that is set decides, as for the other programs
  for V in TStringArray.Create('LC_ALL', 'LC_MESSAGES', 'LANG') do
  begin
    S := GetEnvironmentVariable(V);
    if S <> '' then
    begin
      KRTryLanguage(S, Result);
      Exit;
    end;
  end;
  Result := klEnglish;
end;
{$ENDIF}

initialization
  BuildIndex;
end.
