@echo off
setlocal
pushd "%~dp0"
where godot.exe >nul 2>&1
if not errorlevel 1 (
    start "" godot.exe --path . res://world/combat_playtest.tscn -- --test=maneuver --woods --paused
    goto done
)
for /d %%D in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_*") do (
    for %%G in ("%%D\Godot*_win64.exe") do if exist "%%~fG" (
        start "" "%%~fG" --path . res://world/combat_playtest.tscn -- --test=maneuver --woods --paused
        goto done
    )
)
echo Godot was not found. Open project.godot in Godot 4.7.2 to play.
pause
:done
popd
