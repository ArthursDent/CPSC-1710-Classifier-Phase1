@echo off
setlocal
pushd "%~dp0"
echo Start tools/commander_helper/helper.py separately with your configured provider.
echo This launcher selects the EXTERNAL commander. It never substitutes a script.
call "%~dp0tools\play.cmd" -- --commander-test --external-commander
popd
