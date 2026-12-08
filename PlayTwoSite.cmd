@echo off
setlocal
pushd "%~dp0"
call "%~dp0tools\play.cmd" -- --two-site-map-dev --site=blue_north --template=prepared_pair
popd
