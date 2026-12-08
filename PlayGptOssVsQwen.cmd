@echo off
setlocal
pushd "%~dp0"
echo GPT-OSS-20B (Blue) vs Qwen3.6-35B (Red), Combined Arms, 300 s, $1 total guard, backup OpenRouter key.
set "OPENROUTER_API_KEY=%OPENROUTER_API_KEY_BACKUP%"
python tools\commander_helper\launch_duel.py --real --budget 1 --fronts --start combined_arms --time-limit 300 --blue-model openai/gpt-oss-20b --red-model qwen/qwen3.6-35b-a3b --effort medium --max-tokens 16000
if errorlevel 1 pause
popd
