@echo off
setlocal
pushd "%~dp0"
call "%~dp0tools\play.cmd" res://world/effects_playtest.tscn
popd
