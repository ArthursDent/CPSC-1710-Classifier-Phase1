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
call "%~dp0tools\play.cmd" -- --two-site-map-dev --site=blue_north --template=fronts --start=combined_arms --red=%RED% %BLUEARG%
popd
