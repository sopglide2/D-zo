@echo off
rem Hace que el puente arranque solo y escondido (sin ventana) al encender la laptop
set "DEST=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\Puente DOZO.vbs"
del "%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\Puente DOZO.bat" 2>nul
(
echo Set sh = CreateObject^("WScript.Shell"^)
echo sh.CurrentDirectory = "%~dp0"
echo sh.Run "cmd /c iniciar.bat", 0, False
) > "%DEST%"
wscript "%DEST%"
echo Listo: el puente ya esta trabajando en segundo plano y arrancara solo al encender la laptop.
echo Para apagarlo: taskkill /im node.exe /f
pause
