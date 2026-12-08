@echo off
setlocal
rem Builds the C# assembly, then starts Godot .NET on this project with the given arguments.
set "GODOT_NET=%LOCALAPPDATA%\Programs\GodotMono\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64.exe"
if not exist "%GODOT_NET%" goto missing
dotnet build "%~dp0..\Modern Drone RTS.csproj" -nologo -v q
if errorlevel 1 goto failed
start "" "%GODOT_NET%" --path "%~dp0.." %*
exit /b 0
:missing
echo Godot 4.7.2 .NET was not found at "%GODOT_NET%".
:failed
pause
exit /b 1
