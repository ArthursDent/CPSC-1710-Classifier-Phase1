@echo off
setlocal
rem Usage: PlayCombinedArms.cmd [red] [blue]  (defaults: armor vs balanced; use "none" for human Blue)
set RED=%~1
if "%RED%"=="" set RED=armor
set BLUE=%~2
if "%BLUE%"=="" set BLUE=balanced
set BLUEARG=--blue=%BLUE% --spectate
if /i "%BLUE%"=="none" set BLUEARG=
pushd "%~dp0"
where godot.exe >nul 2>&1
if not errorlevel 1 (
    start "" godot.exe --path . -- --two-site-map-dev --site=blue_north --template=fronts --start=combined_arms --red=%RED% %BLUEARG%
    goto done
)
for /d %%D in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_*") do (
    for %%G in ("%%D\Godot*_win64.exe") do if exist "%%~fG" (
        start "" "%%~fG" --path . -- --two-site-map-dev --site=blue_north --template=fronts --start=combined_arms --red=%RED% %BLUEARG%
        goto done
    )
)
echo Godot was not found. Open project.godot in Godot 4.7.2 to play.
pause
:done
popd
