unit TestKRProtocol;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, fpcunit, testregistry,
  KRTypes, KRBinary, KRProtocol;

type
  TTestKRProtocol = class(TTestCase)
  private
    function Filled(ASize: Integer; ASeed: Byte): TBytes;
    function AllSamples: TList; // of PBytesItem, one encoded sample per message type
    { Runs every decoder on Data: none may raise. Returns how many accepted it. }
    function DecodeWithAll(const Data: TBytes): Integer;
  published
    procedure TestHelloRoundTrip;
    procedure TestAuthRoundTrip;
    procedure TestAcceptRejectRoundTrip;
    procedure TestSessionMessagesRoundTrip;
    procedure TestCursorRoundTripAndValidation;
    procedure TestGoldenHeartbeat;
    procedure TestGoldenReject;
    procedure TestWrongTypeRejected;
    procedure TestTrailingBytesTolerated;
    procedure TestEveryTruncationRejected;
    procedure TestRandomFuzzNeverRaises;
    procedure TestInvalidFieldValues;
    procedure TestLibraryBlob;
    procedure TestVersionNegotiation;
    procedure TestScreenScaleAndChat;
    procedure TestShortcuts;
  end;

implementation

type
  PBytesItem = ^TBytesItem;
  TBytesItem = record
    Data: TBytes;
  end;

function TTestKRProtocol.Filled(ASize: Integer; ASeed: Byte): TBytes;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, ASize);
  for I := 0 to ASize - 1 do
    Result[I] := Byte(ASeed + I * 7);
end;

function SampleClientHello: TKRClientHello;
begin
  Result := Default(TKRClientHello);
  Result.VersionMin := KRProtocolVersion(1, 0);
  Result.VersionMax := KRProtocolVersion(1, 3);
  Result.Suites := TBytes.Create(KR_SUITE_X25519_ED25519_AES256CTR_HMACSHA256);
  SetLength(Result.EphemeralKey, KR_X25519_KEY_SIZE);
  SetLength(Result.Nonce, KR_NONCE_SIZE);
  FillChar(Result.EphemeralKey[0], KR_X25519_KEY_SIZE, $11);
  FillChar(Result.Nonce[0], KR_NONCE_SIZE, $22);
  Result.Product := 'KorgRemoteClient test';
end;

function SampleProof: TKRIdentityProof;
begin
  Result := Default(TKRIdentityProof);
  SetLength(Result.Certificate, 300);
  FillChar(Result.Certificate[0], 300, $33);
  SetLength(Result.Signature, KR_ED25519_SIGNATURE_SIZE);
  FillChar(Result.Signature[0], KR_ED25519_SIGNATURE_SIZE, $44);
end;

function SampleAccept: TKRAccept;
var
  I: Integer;
begin
  Result := Default(TKRAccept);
  for I := 0 to High(Result.SessionId) do Result.SessionId[I] := I + 1;
  Result.Granted := [krpViewScreen, krpControlMouse];
  Result.HostCapabilities := [kcapScreen, kcapInput, kcapCursor];
  SetLength(Result.ResumeToken, KR_RESUME_TOKEN_SIZE);
  FillChar(Result.ResumeToken[0], KR_RESUME_TOKEN_SIZE, $55);
  Result.ResumeWindowSec := 60;
end;

function SampleCursor: TKRCursorUpdate;
begin
  Result := Default(TKRCursorUpdate);
  Result.X := -10;
  Result.Y := 20;
  Result.Visible := True;
  Result.ShapeId := 7;
  Result.HasShape := True;
  Result.HotX := 1;
  Result.HotY := 2;
  Result.Width := 4;
  Result.Height := 3;
  SetLength(Result.Pixels, 4 * 3 * 4);
  FillChar(Result.Pixels[0], Length(Result.Pixels), $66);
end;

function TTestKRProtocol.AllSamples: TList;

  procedure Add(const B: TBytes);
  var
    P: PBytesItem;
  begin
    New(P);
    P^.Data := B;
    Result.Add(P);
  end;

var
  HH: TKRHostHello;
  HA: TKRHostAuth;
  CA: TKRClientAuth;
  RJ: TKRReject;
  WA: TKRWaitingApproval;
  CP: TKRCapabilitiesMsg;
  PC: TKRPermissionsChanged;
  SC: TKRSessionControl;
  MS: TKRMonitorSelect;
  QR: TKRQualityRequest;
  SA: TKRScreenAck;
  HB: TKRHeartbeat;
  DC: TKRDisconnect;
  ER: TKRErrorMsg;
  ST: TKRStats;
begin
  Result := TList.Create;
  Add(KREncodeClientHello(SampleClientHello));
  HH := Default(TKRHostHello);
  HH.Version := KRProtocolVersion(1, 0);
  HH.Suite := 1;
  HH.EphemeralKey := Filled(32, 1);
  HH.Nonce := Filled(32, 2);
  HH.Product := 'host';
  Add(KREncodeHostHello(HH));
  HA.Proof := SampleProof;
  Add(KREncodeHostAuth(HA));
  CA := Default(TKRClientAuth);
  CA.Proof := SampleProof;
  CA.Mode := ksmUnattended;
  CA.RequestedPermissions := [krpViewScreen, krpUnattended];
  CA.ResumeToken := Filled(32, 9);
  Add(KREncodeClientAuth(CA));
  Add(KREncodeAccept(SampleAccept));
  RJ.Reason := kcrPolicyDenied;
  RJ.Detail := 'outside working hours';
  Add(KREncodeReject(RJ));
  WA.TimeoutSec := 45;
  Add(KREncodeWaitingApproval(WA));
  CP := Default(TKRCapabilitiesMsg);
  CP.Capabilities := [kcapScreen, kcapMultiMonitor];
  CP.ScreenCodecs := TBytes.Create(0, 1, 2, 4);
  CP.MaxFps := 60;
  Add(KREncodeCapabilities(CP));
  PC.Permissions := [krpViewScreen];
  PC.Reason := kcrAdminRevoked;
  PC.Detail := 'revoked';
  Add(KREncodePermissionsChanged(PC));
  SC.Command := kccDisableInput;
  SC.Arg := 3;
  Add(KREncodeSessionControl(SC));
  MS := Default(TKRMonitorSelect);
  SetLength(MS.MonitorIds, 2);
  MS.MonitorIds[0] := 100;
  MS.MonitorIds[1] := 200;
  Add(KREncodeMonitorSelect(MS));
  QR.Profile := 1;
  QR.MaxFps := 15;
  QR.PreferredCodec := KR_CODEC_NONE;
  Add(KREncodeQualityRequest(QR));
  Add(KREncodeKeyFrameRequest);
  SA.FrameId := 12345;
  SA.BytesReceived := 999999;
  Add(KREncodeScreenAck(SA));
  Add(KREncodeCursorUpdate(SampleCursor));
  HB.SendTimeUs := 1000;
  HB.EchoTimeUs := 900;
  Add(KREncodeHeartbeat(HB));
  DC.Reason := kcrUserInterrupted;
  DC.Detail := 'stop';
  Add(KREncodeDisconnect(DC));
  ER.Code := 42;
  ER.Detail := 'oops';
  Add(KREncodeError(ER));
  ST := Default(TKRStats);
  ST.FpsX100 := 2997;
  ST.RttMs := 23;
  Add(KREncodeStats(ST));
  Add(KREncodeLibraryBlob(Filled(100, 3)));
end;

function TTestKRProtocol.DecodeWithAll(const Data: TBytes): Integer;
var
  a: TKRClientHello; b: TKRHostHello; c: TKRHostAuth; d: TKRClientAuth;
  e: TKRAccept; f: TKRReject; g: TKRWaitingApproval; h: TKRCapabilitiesMsg;
  i: TKRPermissionsChanged; j: TKRSessionControl; k: TKRMonitorSelect;
  l: TKRQualityRequest; m: TKRScreenAck; n: TKRCursorUpdate; o: TKRHeartbeat;
  p: TKRDisconnect; q: TKRErrorMsg; r: TKRStats; s: TBytes;
  t: TKRScreenScale; u: TKRChatMsg;
begin
  Result := 0;
  if KRDecodeScreenScale(Data, t) then Inc(Result);
  if KRDecodeChat(Data, u) then Inc(Result);
  if KRDecodeClientHello(Data, a) then Inc(Result);
  if KRDecodeHostHello(Data, b) then Inc(Result);
  if KRDecodeHostAuth(Data, c) then Inc(Result);
  if KRDecodeClientAuth(Data, d) then Inc(Result);
  if KRDecodeAccept(Data, e) then Inc(Result);
  if KRDecodeReject(Data, f) then Inc(Result);
  if KRDecodeWaitingApproval(Data, g) then Inc(Result);
  if KRDecodeCapabilities(Data, h) then Inc(Result);
  if KRDecodePermissionsChanged(Data, i) then Inc(Result);
  if KRDecodeSessionControl(Data, j) then Inc(Result);
  if KRDecodeMonitorSelect(Data, k) then Inc(Result);
  if KRDecodeQualityRequest(Data, l) then Inc(Result);
  if KRDecodeKeyFrameRequest(Data) then Inc(Result);
  if KRDecodeScreenAck(Data, m) then Inc(Result);
  if KRDecodeCursorUpdate(Data, n) then Inc(Result);
  if KRDecodeHeartbeat(Data, o) then Inc(Result);
  if KRDecodeDisconnect(Data, p) then Inc(Result);
  if KRDecodeError(Data, q) then Inc(Result);
  if KRDecodeStats(Data, r) then Inc(Result);
  if KRDecodeLibraryBlob(Data, s) then Inc(Result);
end;

procedure FreeSamples(L: TList);
var
  I: Integer;
begin
  for I := 0 to L.Count - 1 do
    Dispose(PBytesItem(L[I]));
  L.Free;
end;

procedure TTestKRProtocol.TestHelloRoundTrip;
var
  M, D: TKRClientHello;
  H, HD: TKRHostHello;
begin
  M := SampleClientHello;
  AssertTrue(KRDecodeClientHello(KREncodeClientHello(M), D));
  AssertEquals(M.VersionMin, D.VersionMin);
  AssertEquals(M.VersionMax, D.VersionMax);
  AssertEquals(1, Length(D.Suites));
  AssertEquals($11, D.EphemeralKey[31]);
  AssertEquals($22, D.Nonce[0]);
  AssertEquals(M.Product, D.Product);
  H := Default(TKRHostHello);
  H.Version := $0102;
  H.Suite := 1;
  H.EphemeralKey := Filled(32, 5);
  H.Nonce := Filled(32, 6);
  AssertTrue(KRDecodeHostHello(KREncodeHostHello(H), HD));
  AssertEquals($0102, HD.Version);
  AssertEquals(H.EphemeralKey[7], HD.EphemeralKey[7]);
end;

procedure TTestKRProtocol.TestAuthRoundTrip;
var
  C, CD: TKRClientAuth;
  H, HD: TKRHostAuth;
  B: TBytes;
begin
  C := Default(TKRClientAuth);
  C.Proof := SampleProof;
  C.Mode := ksmUnattended;
  C.RequestedPermissions := [krpViewScreen, krpControlMouse, krpUnattended];
  AssertTrue(KRDecodeClientAuth(KREncodeClientAuth(C), CD));
  AssertEquals(300, Length(CD.Proof.Certificate));
  AssertEquals(64, Length(CD.Proof.Signature));
  AssertTrue(CD.Mode = ksmUnattended);
  AssertTrue(CD.RequestedPermissions = C.RequestedPermissions);
  AssertEquals('no resume token', 0, Length(CD.ResumeToken));
  AssertEquals('no access password', '', CD.AccessPassword);
  // 1.1: access password of the attended sessions
  C.Mode := ksmAttended;
  C.AccessPassword := 'k7m2x9qa';
  AssertTrue(KRDecodeClientAuth(KREncodeClientAuth(C), CD));
  AssertEquals('k7m2x9qa', CD.AccessPassword);
  // a 1.0 ClientAuth (no trailing field) is still accepted, without password
  C.AccessPassword := '';
  B := KREncodeClientAuth(C);
  SetLength(B, Length(B) - 2);
  AssertTrue('1.0 message', KRDecodeClientAuth(B, CD));
  AssertEquals('', CD.AccessPassword);
  // too long
  C.AccessPassword := StringOfChar('x', KR_MAX_PASSWORD_LENGTH + 1);
  AssertFalse('password too long', KRDecodeClientAuth(KREncodeClientAuth(C), CD));
  H.Proof := SampleProof;
  AssertTrue(KRDecodeHostAuth(KREncodeHostAuth(H), HD));
  AssertEquals($33, HD.Proof.Certificate[299]);
end;

procedure TTestKRProtocol.TestAcceptRejectRoundTrip;
var
  A, AD: TKRAccept;
  R, RD: TKRReject;
begin
  A := SampleAccept;
  AssertTrue(KRDecodeAccept(KREncodeAccept(A), AD));
  AssertTrue(KRSameSessionId(A.SessionId, AD.SessionId));
  AssertTrue(AD.Granted = A.Granted);
  AssertTrue(AD.HostCapabilities = A.HostCapabilities);
  AssertEquals(60, Integer(AD.ResumeWindowSec));
  R.Reason := kcrCertificateRevoked;
  R.Detail := 'serial 42';
  AssertTrue(KRDecodeReject(KREncodeReject(R), RD));
  AssertTrue(RD.Reason = kcrCertificateRevoked);
  AssertEquals('serial 42', RD.Detail);
end;

procedure TTestKRProtocol.TestSessionMessagesRoundTrip;
var
  SC, SCD: TKRSessionControl;
  MS, MSD: TKRMonitorSelect;
  SA, SAD: TKRScreenAck;
  PC, PCD: TKRPermissionsChanged;
  ST, STD: TKRStats;
  CP, CPD: TKRCapabilitiesMsg;
begin
  SC.Command := kccPause;
  SC.Arg := 0;
  AssertTrue(KRDecodeSessionControl(KREncodeSessionControl(SC), SCD));
  AssertTrue(SCD.Command = kccPause);
  MS := Default(TKRMonitorSelect);
  AssertTrue('empty selection = all monitors', KRDecodeMonitorSelect(KREncodeMonitorSelect(MS), MSD));
  AssertEquals(0, Length(MSD.MonitorIds));
  SA.FrameId := High(QWord);
  SA.BytesReceived := 1;
  AssertTrue(KRDecodeScreenAck(KREncodeScreenAck(SA), SAD));
  AssertTrue(SAD.FrameId = High(QWord));
  PC.Permissions := [];
  PC.Reason := kcrUserInterrupted;
  PC.Detail := '';
  AssertTrue(KRDecodePermissionsChanged(KREncodePermissionsChanged(PC), PCD));
  AssertTrue(PCD.Permissions = []);
  ST := Default(TKRStats);
  ST.QueueDepth := 77;
  AssertTrue(KRDecodeStats(KREncodeStats(ST), STD));
  AssertEquals(77, Integer(STD.QueueDepth));
  CP := Default(TKRCapabilitiesMsg);
  CP.Capabilities := [kcapFileTransfer];
  AssertTrue(KRDecodeCapabilities(KREncodeCapabilities(CP), CPD));
  AssertTrue(CPD.Capabilities = [kcapFileTransfer]);
end;

procedure TTestKRProtocol.TestCursorRoundTripAndValidation;
var
  C, D: TKRCursorUpdate;
  Raised: Boolean;
  B: TBytes;
begin
  C := SampleCursor;
  AssertTrue(KRDecodeCursorUpdate(KREncodeCursorUpdate(C), D));
  AssertEquals(-10, D.X);
  AssertEquals(48, Length(D.Pixels));
  // position-only update
  C.HasShape := False;
  AssertTrue(KRDecodeCursorUpdate(KREncodeCursorUpdate(C), D));
  AssertFalse(D.HasShape);
  // encoder refuses an inconsistent shape
  C := SampleCursor;
  SetLength(C.Pixels, 10);
  Raised := False;
  try
    KREncodeCursorUpdate(C);
  except
    on EKRProtocolError do Raised := True;
  end;
  AssertTrue(Raised);
  // decoder refuses a hot spot outside the shape
  C := SampleCursor;
  B := KREncodeCursorUpdate(C);
  // HotX is at offset 4 (header) + 4 + 4 + 1 + 4 + 1 = 18
  B[18] := 9;
  AssertFalse(KRDecodeCursorUpdate(B, D));
end;

procedure TTestKRProtocol.TestGoldenHeartbeat;
var
  H: TKRHeartbeat;
  B: TBytes;
  Expected: array[0..19] of Byte = (
    15, 0, 0, 0,                         // type, flags, reserved
    $08, $07, $06, $05, $04, $03, $02, $01, // SendTimeUs
    $10, 0, 0, 0, 0, 0, 0, 0);          // EchoTimeUs = 16
  I: Integer;
begin
  H.SendTimeUs := QWord($0102030405060708);
  H.EchoTimeUs := 16;
  B := KREncodeHeartbeat(H);
  AssertEquals(20, Length(B));
  for I := 0 to High(Expected) do
    AssertEquals('byte ' + IntToStr(I), Expected[I], B[I]);
end;

procedure TTestKRProtocol.TestGoldenReject;
var
  R: TKRReject;
  B: TBytes;
begin
  R.Reason := kcrBusy;
  R.Detail := 'AB';
  B := KREncodeReject(R);
  AssertEquals(9, Length(B));
  AssertEquals(KR_MSG_REJECT, B[0]);
  AssertEquals(Ord(kcrBusy), B[4]);
  AssertEquals(2, B[5]);
  AssertEquals(0, B[6]);
  AssertEquals(Ord('A'), B[7]);
end;

procedure TTestKRProtocol.TestWrongTypeRejected;
var
  L: TList;
  I: Integer;
begin
  // every sample is accepted by exactly ONE decoder: its own
  L := AllSamples;
  try
    for I := 0 to L.Count - 1 do
      AssertEquals('sample ' + IntToStr(I), 1, DecodeWithAll(PBytesItem(L[I])^.Data));
  finally
    FreeSamples(L);
  end;
end;

procedure TTestKRProtocol.TestTrailingBytesTolerated;
var
  H: TKRHeartbeat;
  D: TKRHeartbeat;
  B: TBytes;
begin
  H.SendTimeUs := 5;
  H.EchoTimeUs := 6;
  B := KREncodeHeartbeat(H);
  SetLength(B, Length(B) + 9); // fields of a future minor version
  AssertTrue(KRDecodeHeartbeat(B, D));
  AssertTrue(D.EchoTimeUs = 6);
end;

procedure TTestKRProtocol.TestEveryTruncationRejected;
var
  L: TList;
  I, Len: Integer;
  Full, T: TBytes;
begin
  L := AllSamples;
  try
    for I := 0 to L.Count - 1 do
    begin
      Full := PBytesItem(L[I])^.Data;
      if Full[0] = KR_MSG_KEYFRAME_REQUEST then Continue; // header only: nothing to truncate
      for Len := 0 to Length(Full) - 1 do
      begin
        T := Copy(Full, 0, Len);
        if (Full[0] = KR_MSG_LIBRARY_BLOB) and (Len > KR_MSG_HEADER_SIZE) then
          Continue; // a shorter blob is still a valid (shorter) blob
        if (Full[0] = KR_MSG_CLIENT_AUTH) and (Len = Length(Full) - 2) then
          Continue; // = a 1.0 ClientAuth: the access password (1.1) is optional
        AssertEquals(Format('type %d truncated to %d', [Full[0], Len]), 0, DecodeWithAll(T));
      end;
    end;
  finally
    FreeSamples(L);
  end;
end;

procedure TTestKRProtocol.TestRandomFuzzNeverRaises;
var
  L: TList;
  I, N, K: Integer;
  B: TBytes;
begin
  RandSeed := 20261121;
  L := AllSamples;
  try
    // random mutations of valid messages
    for N := 1 to 3000 do
    begin
      B := Copy(PBytesItem(L[Random(L.Count)])^.Data);
      for K := 1 to 1 + Random(4) do
        B[Random(Length(B))] := Random(256);
      DecodeWithAll(B); // must not raise
    end;
    // pure garbage with a plausible header
    for N := 1 to 2000 do
    begin
      SetLength(B, Random(200));
      for I := 0 to High(B) do B[I] := Random(256);
      if Length(B) > 0 then B[0] := 1 + Random(19);
      DecodeWithAll(B);
    end;
  finally
    FreeSamples(L);
  end;
  AssertTrue(True);
end;

procedure TTestKRProtocol.TestInvalidFieldValues;
var
  B: TBytes;
  SC, SCD: TKRSessionControl;
  QR, QRD: TKRQualityRequest;
  CH, CHD: TKRClientHello;
  A, AD: TKRAccept;
  MS, MSD: TKRMonitorSelect;
begin
  // NB: never pass the same variable as encoder input and decoder "out"
  // parameter: FPC may clear the out parameter before evaluating the input.
  SC.Command := kccPause;
  SC.Arg := 0;
  B := KREncodeSessionControl(SC);
  B[4] := 99;
  AssertFalse('unknown control command', KRDecodeSessionControl(B, SCD));
  QR.Profile := 0;
  QR.MaxFps := 30;
  QR.PreferredCodec := 0;
  B := KREncodeQualityRequest(QR);
  B[5] := 0;
  AssertFalse('quality with 0 fps', KRDecodeQualityRequest(B, QRD));
  B[5] := 30;
  B[4] := 3;
  AssertFalse('unknown quality profile', KRDecodeQualityRequest(B, QRD));
  CH := SampleClientHello;
  CH.VersionMin := $0105;
  CH.VersionMax := $0100;
  B := KREncodeClientHello(CH);
  AssertFalse('hello with min > max', KRDecodeClientHello(B, CHD));
  CH := SampleClientHello;
  SetLength(CH.EphemeralKey, 31);
  B := KREncodeClientHello(CH);
  AssertFalse('hello with a 31-byte key', KRDecodeClientHello(B, CHD));
  CH := SampleClientHello;
  CH.Suites := nil;
  B := KREncodeClientHello(CH);
  AssertFalse('hello without suites', KRDecodeClientHello(B, CHD));
  A := SampleAccept;
  FillChar(A.SessionId, SizeOf(A.SessionId), 0);
  B := KREncodeAccept(A);
  AssertFalse('accept with a null session id', KRDecodeAccept(B, AD));
  MS := Default(TKRMonitorSelect);
  SetLength(MS.MonitorIds, 1);
  MS.MonitorIds[0] := 0;
  B := KREncodeMonitorSelect(MS);
  AssertFalse('monitor id 0', KRDecodeMonitorSelect(B, MSD));
end;

procedure TTestKRProtocol.TestLibraryBlob;
var
  Src, Out1: TBytes;
  Raised: Boolean;
begin
  Src := Filled(1000, 8);
  AssertTrue(KRDecodeLibraryBlob(KREncodeLibraryBlob(Src), Out1));
  AssertEquals(1000, Length(Out1));
  AssertTrue(CompareByte(Src[0], Out1[0], 1000) = 0);
  Raised := False;
  try
    KREncodeLibraryBlob(nil);
  except
    on EKRProtocolError do Raised := True;
  end;
  AssertTrue('empty blob refused', Raised);
  AssertFalse('header only', KRDecodeLibraryBlob(TBytes.Create($80, 0, 0, 0), Out1));
end;

procedure TTestKRProtocol.TestScreenScaleAndChat;
var
  SS, SSD: TKRScreenScale;
  C, CD: TKRChatMsg;
  B: TBytes;
  Long: string;
  I: Integer;
begin
  SS.Percent := 60;
  AssertTrue(KRDecodeScreenScale(KREncodeScreenScale(SS), SSD));
  AssertEquals(60, SSD.Percent);
  SS.Percent := 5;
  AssertFalse('below 10 %', KRDecodeScreenScale(KREncodeScreenScale(SS), SSD));
  SS.Percent := 101;
  AssertFalse('above 100 %', KRDecodeScreenScale(KREncodeScreenScale(SS), SSD));
  C.From := 'Mario Rossi';
  C.Text := 'ciao, è tutto a posto?'#13#10'seconda riga';
  B := KREncodeChat(C);
  AssertEquals(KR_MSG_CHAT, B[0]);
  AssertTrue(KRDecodeChat(B, CD));
  AssertEquals('Mario Rossi', CD.From);
  AssertEquals('ciao, è tutto a posto?'#10'seconda riga', CD.Text);
  // control characters removed, empty text refused
  C.Text := #1#2#27'  ';
  AssertFalse('empty after cleaning', KRDecodeChat(KREncodeChat(C), CD));
  C.Text := 'a'#7'b';
  AssertTrue(KRDecodeChat(KREncodeChat(C), CD));
  AssertEquals('ab', CD.Text);
  // at most KR_MAX_CHAT_TEXT characters, UTF-8 never cut
  Long := '';
  for I := 1 to KR_MAX_CHAT_TEXT + 50 do Long := Long + #$C3#$A8; // è in UTF-8
  C.Text := Long;
  AssertTrue(KRDecodeChat(KREncodeChat(C), CD));
  AssertEquals(KR_MAX_CHAT_TEXT * 2, Length(CD.Text));
  // a long sender name is cut on a character boundary
  C.From := '';
  for I := 1 to 200 do C.From := C.From + #$C3#$A9; // é
  C.Text := 'x';
  AssertTrue(KRDecodeChat(KREncodeChat(C), CD));
  AssertTrue(Length(CD.From) <= KR_MAX_NAME_LENGTH);
  AssertEquals(0, Length(CD.From) mod 2);
end;

procedure TTestKRProtocol.TestVersionNegotiation;
var
  V: Word;
begin
  AssertTrue(KRNegotiateVersion($0100, $0103, $0100, $0101, V));
  AssertEquals($0101, V);
  AssertTrue(KRNegotiateVersion($0100, $0200, $0105, $0302, V));
  AssertEquals($0200, V);
  AssertFalse('disjoint', KRNegotiateVersion($0100, $0101, $0200, $0201, V));
  AssertFalse('inverted range', KRNegotiateVersion($0103, $0100, $0100, $0105, V));
end;

procedure TTestKRProtocol.TestShortcuts;
var
  S, S2: TKRShortcut;
  R, R2: TKRShortcutMsg;
  L, L2: TKRShortcutList;
  B: TBytes;
  I: Integer;
begin
  for S := Low(TKRShortcut) to High(TKRShortcut) do
  begin
    B := KREncodeShortcut(S);
    AssertTrue(KRDecodeShortcut(B, S2) and (S2 = S));
    for I := 0 to Length(B) - 1 do
      AssertFalse('truncated at ' + IntToStr(I), KRDecodeShortcut(Copy(B, 0, I), S2));
    R.Shortcut := S;
    R.Outcome := ksrUnavailable;
    B := KREncodeShortcutResult(R);
    AssertTrue(KRDecodeShortcutResult(B, R2) and (R2.Shortcut = S) and (R2.Outcome = ksrUnavailable));
    for I := 0 to Length(B) - 1 do
      AssertFalse(KRDecodeShortcutResult(Copy(B, 0, I), R2));
  end;
  // a combination this version does not know
  B := KREncodeShortcut(kscCtrlAltDel);
  B[High(B)] := 250;
  AssertFalse(KRDecodeShortcut(B, S2));
  L.Enabled := [kscCtrlAltDel, kscAltPrintScreen];
  L.SecureDesktop := True;
  B := KREncodeShortcutList(L);
  AssertTrue(KRDecodeShortcutList(B, L2) and (L2.Enabled = L.Enabled) and L2.SecureDesktop);
  for I := 0 to Length(B) - 1 do
    AssertFalse(KRDecodeShortcutList(Copy(B, 0, I), L2));
end;

initialization
  RegisterTest(TTestKRProtocol);
end.
