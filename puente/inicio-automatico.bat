@echo off
rem Hace que el puente arranque solo al encender la laptop (carpeta Inicio de Windows)
set "DEST=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\Puente DOZO.bat"
(echo @echo off& echo start "Puente DOZO" /min cmd /c "%~dp0iniciar.bat") > "%DEST%"
echo Listo: el puente arrancara solo cada vez que se encienda la laptop.
pause
