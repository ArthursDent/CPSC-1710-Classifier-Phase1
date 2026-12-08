@echo off
setlocal
pushd "%~dp0"
call "%~dp0tools\play.cmd" res://world/combat_playtest.tscn -- --test=maneuver --woods --paused
popd
