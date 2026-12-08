@echo off
setlocal
pushd "%~dp0"
call "%~dp0tools\play.cmd" -- --commander-test
popd
