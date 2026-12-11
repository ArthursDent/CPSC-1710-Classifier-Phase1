@echo off
setlocal
pushd "%~dp0"
echo Start tools/commander_helper/helper.py separately: --backend mock, or --model, --pricing-file and --max-cost for a paid run.
echo This launcher selects the EXTERNAL commander. It never substitutes a script.
call "%~dp0tools\play.cmd" -- --commander-test --external-commander
popd
