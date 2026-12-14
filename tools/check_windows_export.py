"""Check the exported game in a fresh player folder with no developer tools on PATH."""
from pathlib import Path
import argparse
import datetime
import json
import os
import shutil
import subprocess
from uuid import uuid4
from export_windows import ROOT, FATAL, audit_pack, remove_generated_tree

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('release', type=Path, help='exported windows directory')
    parser.add_argument('--render', action='store_true', help='also capture two frames from the normal exe startup')
    parser.add_argument('--keep-player', action='store_true', help='retain the copied player for diagnosis or manual play')
    args = parser.parse_args()
    source = args.release.resolve()
    audit_pack(source/'Modern Drone RTS.pck')
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ')
    smoke_root = (ROOT/'outputs/commercial-smoke').resolve()
    smoke_root.mkdir(parents=True, exist_ok=True)
    out = smoke_root/f'{stamp}-{uuid4().hex[:12]}'
    out.mkdir()
    player = out/'player'
    env = os.environ.copy()
    windows = env.get('SYSTEMROOT', r'C:\Windows')
    env['PATH'] = os.pathsep.join([str(Path(windows)/'System32'), windows])
    env['DOTNET_MULTILEVEL_LOOKUP'] = '0'
    env['DOTNET_ROOT'] = str(player/'no-installed-dotnet')
    env['DRONE_CLASSIFIER_PYTHON'] = str(player/'no-python.exe')
    env['APPDATA'] = str(player/'smoke-profile')
    exe = player/'Modern Drone RTS.exe'
    checks = {}
    def run(name, arguments, timeout=300):
        log = out/(name+'.log')
        with log.open('w', encoding='utf-8') as output:
            result = subprocess.run([str(exe), *arguments], cwd=player, env=env,
                stdout=output, stderr=subprocess.STDOUT, timeout=timeout)
        content = log.read_text(encoding='utf-8', errors='replace')
        checks[name] = {'exit_code':result.returncode, 'fatal_error':bool(FATAL.search(content)), 'log':str(log)}
        if result.returncode or FATAL.search(content) or 'FAIL:' in content:
            raise RuntimeError(f'Standalone check failed: {log}')
        return content
    try:
        shutil.copytree(source, player)
        run('normal-launch', ['--headless', '--fixed-fps', '30', '--quit-after', '180'])
        # Release templates disable external script/path overrides. Exercise the
        # shipped main scene directly: 1,800 frames at fixed 30 FPS = 60 s.
        run('skirmish', ['--headless', '--fixed-fps', '30', '--quit-after', '1800'])
        checks['skirmish']['simulated_seconds'] = 60
        if args.render:
            run('render', ['--fixed-fps', '30', '--quit-after', '2', '--write-movie', str(out/'skirmish.png')])
    finally:
        report = {'release': str(source), 'checks': checks}
        try:
            if not args.keep_player:
                remove_generated_tree(player, out)
        finally:
            report['player_retained'] = player.exists()
            (out/'checks.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(f'PASS: standalone checks; evidence: {out}')


if __name__ == '__main__':
    main()
