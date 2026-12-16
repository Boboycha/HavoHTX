@echo off
rem Сборка havo_audio.dll (miniaudio + прослойка) компилятором RAD Studio.
rem Результат кладётся в Audio\Win64; при сборке проекта он копируется к exe.
setlocal
set BCC="D:\Progs\Embarcadero\Studio\37.0\bin64\bcc64x.exe"
if not exist "%~dp0Win64" mkdir "%~dp0Win64"
%BCC% -O2 -shared -static -s -o "%~dp0Win64\havo_audio.dll" "%~dp0havo_audio.c" -lole32
