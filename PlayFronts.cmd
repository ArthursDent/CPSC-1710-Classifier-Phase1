@echo off
setlocal
rem Red: infantry_rush, armor, air, helicopter_flank, turtle, drone_raid (also balanced, infantry_technical); "none" leaves Red standing.
rem An optional second name hands Blue to a scripted commander too (e.g. PlayFronts.cmd armor balanced) to watch them fight.
set RED=%~1
if "%RED%"=="" set RED=balanced
set REDARG=--red=%RED%
if /i "%RED%"=="none" set REDARG=
if not "%~2"=="" set REDARG=%REDARG% --blue=%~2
pushd "%~dp0"
call "%~dp0tools\play.cmd" -- --two-site-map-dev --site=blue_north --template=fronts %REDARG%
popd
