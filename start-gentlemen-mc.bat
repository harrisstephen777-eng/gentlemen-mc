@echo off
title Gentlemen-MC - Server Console

echo Starting MariaDB in the background...
start /B "" "C:\Program Files\MariaDB 12.3\bin\mysqld.exe" --datadir="C:\fivem-server\mysql-data" --port=3306 --gssapi=OFF

echo Waiting for MariaDB to initialize...
timeout /t 6 /nobreak >nul

echo Starting FXServer (Gentlemen-MC) - this window is now the live game log...
echo (also continuously saved to server-live.log for diagnostics)
echo.
cd /d "C:\fivem-server\txData\ESX_Legacy.base"
del /q server-live.log 2>nul
powershell -NoProfile -Command "& 'C:\fivem-server\server-data\FXServer.exe' +exec server.cfg | Tee-Object -FilePath 'C:\fivem-server\txData\ESX_Legacy.base\server-live.log'"

echo.
echo FXServer has stopped. Closing this window will also stop MariaDB.
pause
