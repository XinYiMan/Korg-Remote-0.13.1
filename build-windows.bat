@echo off
rem Korg Remote - compila tutto su Windows (vedere docs\PROVA_WINDOWS.md).
rem   build-windows.bat           compila i test, i server e le applicazioni
rem   build-windows.bat test      compila e poi esegue i test automatici
rem Percorso di lazbuild: variabile LAZBUILD, altrimenti C:\lazarus\lazbuild.exe
rem I log di ogni progetto vanno in build-windows-log\
setlocal EnableExtensions

if "%LAZBUILD%"=="" set "LAZBUILD=C:\lazarus\lazbuild.exe"
if not exist "%LAZBUILD%" (
  echo ERRORE: lazbuild non trovato in "%LAZBUILD%".
  echo Impostare il percorso, per esempio:  set LAZBUILD=D:\lazarus\lazbuild.exe
  exit /b 1
)

set "ROOT=%~dp0"
cd /d "%ROOT%"
set "LOGDIR=%ROOT%build-windows-log"
if not exist "%LOGDIR%" mkdir "%LOGDIR%"

echo Lazbuild: %LAZBUILD%
"%LAZBUILD%" --version
echo.

call :build network\KorgNetworkLibrary\tests\Korg.UnitTests.lpi || goto :failed
call :build remote\KorgRemoteManager\tests\KRManagerUnitTests.lpi || goto :failed
call :build remote\KorgRemoteManager\tests\KRIntegrationTest.lpi || goto :failed
call :build tests\provisioning\KRProvisioningTest.lpi || goto :failed
call :build server\KorgRemoteRendezvous\KorgRemoteRendezvous.lpi || goto :failed
call :build server\KorgRemoteRelay\KorgRemoteRelay.lpi || goto :failed
call :build server\KorgRemoteServerConfig\KorgRemoteServerConfig.lpi || goto :failed
call :build remote\KorgRemote\KorgRemote.lpi || goto :failed
call :build remote\KorgRemoteAdmin\KorgRemoteAdmin.lpi || goto :failed
call :build remote\KorgRemoteSAS\KorgRemoteSAS.lpi || goto :failed

echo.
echo === Compilazione completata. Eseguibili:
dir /b server\build\*.exe remote\build\*.exe 2>nul
echo.

if /i not "%~1"=="test" goto :end

echo === Test automatici (log in %LOGDIR%)
set "FAILS=0"
call :runtest rete network\KorgNetworkLibrary\tests\Korg.UnitTests.exe --all --format=plain
call :runtest manager-unit remote\KorgRemoteManager\build\KRManagerUnitTests.exe --all --format=plain
call :runtest provisioning tests\provisioning\KRProvisioningTest.exe
for %%M in (udp notcp relay) do (
  call :runtest integrazione-%%M remote\KorgRemoteManager\build\KRIntegrationTest.exe %%M
  call :runtest integrazione-%%M-secure remote\KorgRemoteManager\build\KRIntegrationTest.exe %%M secure
)
echo.
if "%FAILS%"=="0" (echo === Tutti i test superati.) else (echo === Test falliti: %FAILS%  - vedere i log.)
goto :end

:build
echo --- %~1
"%LAZBUILD%" "%~1" > "%LOGDIR%\%~n1.log" 2>&1
if errorlevel 1 (
  echo     ERRORE - ultime righe di %LOGDIR%\%~n1.log :
  powershell -NoProfile -Command "Get-Content -LiteralPath '%LOGDIR%\%~n1.log' -Tail 25"
  exit /b 1
)
echo     ok
exit /b 0

:runtest
set "NAME=%~1"
shift
set "EXE=%~1"
set "ARGS="
:collect
shift
if "%~1"=="" goto :run
set "ARGS=%ARGS% %~1"
goto :collect
:run
"%EXE%"%ARGS% > "%LOGDIR%\test-%NAME%.log" 2>&1
if errorlevel 1 (
  echo     %NAME%: FALLITO
  set /a FAILS+=1
) else (
  echo     %NAME%: ok
)
findstr /i /l /c:"Number of" /c:"passed " /c:"[FAIL]" "%LOGDIR%\test-%NAME%.log"
exit /b 0

:failed
echo.
echo === Compilazione interrotta. Riportare il log indicato sopra.
exit /b 1

:end
endlocal
exit /b 0
