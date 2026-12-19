{ KorgRemoteRelay - relay service (docs/ARCHITECTURE.md §4.5): wraps
  TKorgRelayServer with a configuration file, the per-pairing bandwidth
  limit (KorgNetworkLibrary N6), status (relay.json) and periodic statistics
  in the log. It sees only encrypted Korg Remote records and holds no key. }
unit KRRelayService;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, IniFiles, Korg.Network.Types, Korg.Network.Relay;

type
  TKRRelayConfig = record
    TcpPort: Word;
    MaxPairings: Integer;
    MaxBytesPerSecondPerPairing: Int64;
    StatusDirectory: string;
    StatsIntervalSec: Integer;
  end;

  TKRRelayService = class
  private
    FConfig: TKRRelayConfig;
    FServer: TKorgRelayServer;
    FLastStats: QWord;
    FOnLog: TKorgLogEvent;
    procedure Log(const S: string);
  public
    constructor Create(const AConfig: TKRRelayConfig);
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    { periodic: statistics and status file }
    procedure Step;
    property Server: TKorgRelayServer read FServer;
    property OnLog: TKorgLogEvent read FOnLog write FOnLog;
  end;

function KRDefaultRelayConfig: TKRRelayConfig;
function KRLoadRelayConfig(const AFileName: string): TKRRelayConfig;

implementation

function KRDefaultRelayConfig: TKRRelayConfig;
begin
  Result := Default(TKRRelayConfig);
  Result.TcpPort := KORG_DEFAULT_RELAY_TCP_PORT;
  Result.MaxPairings := 4096;
  Result.MaxBytesPerSecondPerPairing := 0;
  Result.StatsIntervalSec := 60;
end;

function KRLoadRelayConfig(const AFileName: string): TKRRelayConfig;
var
  Ini: TIniFile;
begin
  Result := KRDefaultRelayConfig;
  if not FileExists(AFileName) then
    raise Exception.Create('configuration not found: ' + AFileName);
  Ini := TIniFile.Create(AFileName);
  try
    Result.TcpPort := Ini.ReadInteger('Relay', 'TcpPort', Result.TcpPort);
    Result.MaxPairings := Ini.ReadInteger('Limits', 'MaxPairings', Result.MaxPairings);
    Result.MaxBytesPerSecondPerPairing := Ini.ReadInt64('Limits', 'MaxBytesPerSecondPerPairing',
      Result.MaxBytesPerSecondPerPairing);
    Result.StatusDirectory := Ini.ReadString('Status', 'Directory', '');
    Result.StatsIntervalSec := Ini.ReadInteger('Status', 'StatsIntervalSec', Result.StatsIntervalSec);
  finally
    Ini.Free;
  end;
  if (Result.MaxPairings < 1) or (Result.MaxBytesPerSecondPerPairing < 0) or (Result.StatsIntervalSec < 1) then
    raise Exception.Create('invalid relay configuration');
end;

constructor TKRRelayService.Create(const AConfig: TKRRelayConfig);
begin
  inherited Create;
  FConfig := AConfig;
  FServer := TKorgRelayServer.Create(FConfig.TcpPort);
  FServer.MaxPairings := FConfig.MaxPairings;
  FServer.MaxBytesPerSecondPerPairing := FConfig.MaxBytesPerSecondPerPairing;
end;

destructor TKRRelayService.Destroy;
begin
  Stop;
  FServer.Free;
  inherited Destroy;
end;

procedure TKRRelayService.Log(const S: string);
begin
  if Assigned(FOnLog) then FOnLog(Self, S);
end;

procedure TKRRelayService.Start;
begin
  FServer.Start;
  FLastStats := GetTickCount64;
  Log(Format('relay listening on TCP %d (max %d pairings, limit %d B/s per pairing)',
    [FConfig.TcpPort, FConfig.MaxPairings, FConfig.MaxBytesPerSecondPerPairing]));
end;

procedure TKRRelayService.Stop;
begin
  if FServer.Active then FServer.Stop;
end;

procedure TKRRelayService.Step;
var
  St: TKorgRelayStatistics;
  SL: TStringList;
begin
  if GetTickCount64 - FLastStats < QWord(FConfig.StatsIntervalSec) * 1000 then Exit;
  FLastStats := GetTickCount64;
  St := FServer.GetStatistics;
  Log(Format('pairings active %d, total %d, forwarded %d bytes / %d frames, throttled %d ms',
    [St.ActivePairings, St.TotalPairings, St.BytesForwarded, St.FramesForwarded, St.ThrottledMs]));
  if FConfig.StatusDirectory = '' then Exit;
  SL := TStringList.Create;
  try
    SL.Add(Format('{"time": "%s", "activePairings": %d, "totalPairings": %d, "bytesForwarded": %d, ' +
      '"framesForwarded": %d, "throttledMs": %d}', [FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now),
      St.ActivePairings, St.TotalPairings, St.BytesForwarded, St.FramesForwarded, St.ThrottledMs]));
    ForceDirectories(FConfig.StatusDirectory);
    SL.SaveToFile(IncludeTrailingPathDelimiter(FConfig.StatusDirectory) + 'relay.json');
  finally
    SL.Free;
  end;
end;

end.
