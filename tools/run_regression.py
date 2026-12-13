"""Headless Godot test runner.

    python tools/run_regression.py                 # every tests/test_*.gd and tests/test_*.py
    python tools/run_regression.py --smoke         # quick set for shared-rule changes
    python tools/run_regression.py --soak          # only the multi-minute full-match suites (milestone runs)
    python tools/run_regression.py test_world_save test_forces

Logs and results.json go to outputs/regression/<full|smoke|soak|selected>/.
The default run skips SOAK suites; name one explicitly to run it alone.
Set the GODOT environment variable to use another Godot executable.
"""
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import argparse
import ctypes
import json
import os
import signal
import subprocess
import sys
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get('GODOT') or str(Path(os.environ.get('LOCALAPPDATA', ''))
    / 'Programs/GodotMono/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe')

SMOKE = '''
    balance_sheet commander_parity commander_replay
    defense drones economy forces fuel mining movement population trade
    world_economy world_orders world_save world_selection
    world_two_site_unlocks
'''.split()

# Multi-minute full-match play-outs (100-575 s each in the last full run). Milestone-only.
SOAK_TIMEOUT = 2400  # Full-match play-outs: policy_lift alone needs ~1,520 s; six in parallel run slower.
SOAK = '''
    commander_external commander_policy_lift commander_air commander_personalities
    two_site_commander_review hard_fieldcraft combat_playtest
    fronts_air fronts_strategies fronts_commander
    world_two_site_chains world_two_site_access world_two_site_pair world_two_site_trade
    world_two_site_center_loss world_two_site_services world_two_site_embassy
    cargo_truck strategy_maps export_hub export_rail experiment_starts rail
    world_two_site_map world_two_site_capture
    embassy_standing production terrain_seed commander_economy
    logistics_center logistics_step3 view_throttle_members world_combat
'''.split()


def is_soak(suite):
    return suite.removeprefix('test_') in SOAK or suite.startswith('test_helicopter_')


FATAL_MARKERS = (
    'SCRIPT ERROR:',
    'Parse Error:',
    'Compile Error:',
    'ERROR: Failed to load script',
    'FATAL:',
)
ERROR_FLUSH_SECONDS = 0.5
FAIL_FLUSH_SECONDS = 1.0

if os.name == 'nt':
    from ctypes import wintypes

    _CREATE_SUSPENDED = 0x00000004
    _CREATE_NEW_PROCESS_GROUP = 0x00000200
    _TH32CS_SNAPPROCESS = 0x00000002
    _TH32CS_SNAPTHREAD = 0x00000004
    _PROCESS_TERMINATE = 0x0001
    _PROCESS_SET_QUOTA = 0x0100
    _THREAD_SUSPEND_RESUME = 0x0002
    _JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x2000
    _JOB_OBJECT_EXTENDED_LIMIT_INFO = 9

    class _JOBOBJECT_BASIC_LIMIT_INFORMATION(ctypes.Structure):
        _fields_ = [
            ('PerProcessUserTimeLimit', ctypes.c_int64),
            ('PerJobUserTimeLimit', ctypes.c_int64),
            ('LimitFlags', wintypes.DWORD),
            ('MinimumWorkingSetSize', ctypes.c_size_t),
            ('MaximumWorkingSetSize', ctypes.c_size_t),
            ('ActiveProcessLimit', wintypes.DWORD),
            ('Affinity', ctypes.c_size_t),
            ('PriorityClass', wintypes.DWORD),
            ('SchedulingClass', wintypes.DWORD),
        ]

    class _IO_COUNTERS(ctypes.Structure):
        _fields_ = [(n, ctypes.c_uint64) for n in (
            'ReadOperationCount', 'WriteOperationCount', 'OtherOperationCount',
            'ReadTransferCount', 'WriteTransferCount', 'OtherTransferCount',
        )]

    class _JOBOBJECT_EXTENDED_LIMIT_INFORMATION(ctypes.Structure):
        _fields_ = [
            ('BasicLimitInformation', _JOBOBJECT_BASIC_LIMIT_INFORMATION),
            ('IoInfo', _IO_COUNTERS),
            ('ProcessMemoryLimit', ctypes.c_size_t),
            ('JobMemoryLimit', ctypes.c_size_t),
            ('PeakProcessMemoryUsed', ctypes.c_size_t),
            ('PeakJobMemoryUsed', ctypes.c_size_t),
        ]

    class _PROCESSENTRY32W(ctypes.Structure):
        _fields_ = [
            ('dwSize', wintypes.DWORD),
            ('cntUsage', wintypes.DWORD),
            ('th32ProcessID', wintypes.DWORD),
            ('th32DefaultHeapID', ctypes.c_size_t),
            ('th32ModuleID', wintypes.DWORD),
            ('cntThreads', wintypes.DWORD),
            ('th32ParentProcessID', wintypes.DWORD),
            ('pcPriClassBase', wintypes.LONG),
            ('dwFlags', wintypes.DWORD),
            ('szExeFile', wintypes.WCHAR * 260),
        ]

    class _THREADENTRY32(ctypes.Structure):
        _fields_ = [
            ('dwSize', wintypes.DWORD),
            ('cntUsage', wintypes.DWORD),
            ('th32ThreadID', wintypes.DWORD),
            ('th32OwnerProcessID', wintypes.DWORD),
            ('tpBasePri', wintypes.LONG),
            ('tpDeltaPri', wintypes.LONG),
            ('dwFlags', wintypes.DWORD),
        ]

    _k32 = ctypes.WinDLL('kernel32', use_last_error=True)
    _k32.CreateJobObjectW.argtypes = [ctypes.c_void_p, wintypes.LPCWSTR]
    _k32.CreateJobObjectW.restype = wintypes.HANDLE
    _k32.SetInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD]
    _k32.SetInformationJobObject.restype = wintypes.BOOL
    _k32.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
    _k32.AssignProcessToJobObject.restype = wintypes.BOOL
    _k32.TerminateJobObject.argtypes = [wintypes.HANDLE, wintypes.UINT]
    _k32.TerminateJobObject.restype = wintypes.BOOL
    _k32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    _k32.OpenProcess.restype = wintypes.HANDLE
    _k32.TerminateProcess.argtypes = [wintypes.HANDLE, wintypes.UINT]
    _k32.TerminateProcess.restype = wintypes.BOOL
    _k32.CreateToolhelp32Snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
    _k32.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    _k32.Process32FirstW.argtypes = [wintypes.HANDLE, ctypes.POINTER(_PROCESSENTRY32W)]
    _k32.Process32FirstW.restype = wintypes.BOOL
    _k32.Process32NextW.argtypes = [wintypes.HANDLE, ctypes.POINTER(_PROCESSENTRY32W)]
    _k32.Process32NextW.restype = wintypes.BOOL
    _k32.Thread32First.argtypes = [wintypes.HANDLE, ctypes.POINTER(_THREADENTRY32)]
    _k32.Thread32First.restype = wintypes.BOOL
    _k32.Thread32Next.argtypes = [wintypes.HANDLE, ctypes.POINTER(_THREADENTRY32)]
    _k32.Thread32Next.restype = wintypes.BOOL
    _k32.OpenThread.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    _k32.OpenThread.restype = wintypes.HANDLE
    _k32.ResumeThread.argtypes = [wintypes.HANDLE]
    _k32.ResumeThread.restype = wintypes.DWORD
    _k32.CloseHandle.argtypes = [wintypes.HANDLE]
    _k32.CloseHandle.restype = wintypes.BOOL


def _create_win_job():
    """Return a Win32 Job Object configured to kill all members on close, or None."""
    if os.name != 'nt':
        return None
    job = _k32.CreateJobObjectW(None, None)
    if not job:
        return None
    info = _JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
    info.BasicLimitInformation.LimitFlags = _JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    if not _k32.SetInformationJobObject(job, _JOB_OBJECT_EXTENDED_LIMIT_INFO, ctypes.byref(info), ctypes.sizeof(info)):
        _k32.CloseHandle(job)
        return None
    return job


def _resume_process_threads(pid):
    """Resume all threads belonging to a newly spawned suspended process."""
    snap = _k32.CreateToolhelp32Snapshot(_TH32CS_SNAPTHREAD, 0)
    if not snap or snap == wintypes.HANDLE(-1).value:
        return 0
    resumed = 0
    try:
        te = _THREADENTRY32()
        te.dwSize = ctypes.sizeof(_THREADENTRY32)
        if _k32.Thread32First(snap, ctypes.byref(te)):
            while True:
                if te.th32OwnerProcessID == pid:
                    thread = _k32.OpenThread(_THREAD_SUSPEND_RESUME, False, te.th32ThreadID)
                    if thread:
                        try:
                            if _k32.ResumeThread(thread) != 0xFFFFFFFF:
                                resumed += 1
                        finally:
                            _k32.CloseHandle(thread)
                if not _k32.Thread32Next(snap, ctypes.byref(te)):
                    break
    finally:
        _k32.CloseHandle(snap)
    return resumed


def _kill_process_tree_win(root_pid):
    """Terminate root_pid and any descendants directly via Win32 (avoids hanging taskkill)."""
    snap = _k32.CreateToolhelp32Snapshot(_TH32CS_SNAPPROCESS, 0)
    if not snap or snap == wintypes.HANDLE(-1).value:
        return
    by_parent = {}
    try:
        pe = _PROCESSENTRY32W()
        pe.dwSize = ctypes.sizeof(_PROCESSENTRY32W)
        if _k32.Process32FirstW(snap, ctypes.byref(pe)):
            while True:
                by_parent.setdefault(pe.th32ParentProcessID, []).append(pe.th32ProcessID)
                if not _k32.Process32NextW(snap, ctypes.byref(pe)):
                    break
    finally:
        _k32.CloseHandle(snap)
    order, queue = [], [root_pid]
    seen = set()
    while queue:
        pid = queue.pop(0)
        if pid in seen:
            continue
        seen.add(pid)
        order.append(pid)
        queue.extend(by_parent.get(pid, ()))
    for pid in reversed(order):
        handle = _k32.OpenProcess(_PROCESS_TERMINATE, False, pid)
        if handle:
            try:
                _k32.TerminateProcess(handle, 1)
            finally:
                _k32.CloseHandle(handle)


def _terminate_tree(process, job=None):
    """Terminate process and all descendants without spawning taskkill."""
    if os.name == 'nt':
        if job:
            _k32.TerminateJobObject(job, 1)
        _kill_process_tree_win(process.pid)
        if process.poll() is None:
            try:
                process.kill()
            except OSError:
                pass
        return
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except OSError:
        try:
            process.kill()
        except OSError:
            pass


def discover_suites(root=ROOT):
    return {p.stem: p for suffix in ('gd', 'py') for p in (root / 'tests').glob('test_*.' + suffix)}


def _load_known_durations(out_dir, root=ROOT):
    durations = {}
    for candidate in (out_dir / 'results.json', root / 'outputs/regression/full/results.json'):
        if not candidate.exists():
            continue
        try:
            data = json.loads(candidate.read_text(encoding='utf-8'))
            for row in data.get('results', ()):
                name = row.get('suite')
                secs = float(row.get('seconds', 0) or 0)
                if name and secs > durations.get(name, 0):
                    durations[name] = secs
        except (OSError, ValueError, TypeError):
            pass
    return durations


def _has_fatal_marker(content):
    return any(marker in content for marker in FATAL_MARKERS)


def build_csharp():
    """Godot does not compile C# when run with --path, so build before launching it."""
    subprocess.run(['dotnet', 'build', str(ROOT / 'Modern Drone RTS.csproj'), '-nologo', '-v', 'q'], check=True)


def _has_fail_marker(content):
    return 'FAIL:' in content


def run_suite(suite, path, out_dir, root=ROOT, timeout=900, godot=GODOT, fail_fast=False, active_jobs=None, jobs_lock=None):
    """Run one Godot or Python test suite in an isolated APPDATA profile."""
    profile = out_dir / 'profiles' / suite
    profile.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, APPDATA=str(profile), PYTHON=sys.executable)
    log = out_dir / (suite + '.log')
    begin = time.monotonic()
    timed_out = False
    aborted = False
    is_python = path.suffix == '.py'
    command = (
        [sys.executable, '-B', str(path)]
        if is_python
        else [godot, '--headless', '--path', str(root), '--script', f'res://tests/{suite}.gd']
    )

    job = _create_win_job()
    process = None
    code = -1
    try:
        with log.open('w', encoding='utf-8') as stream:
            kwargs = dict(cwd=root, env=env, stdout=stream, stderr=subprocess.STDOUT)
            if os.name == 'nt':
                kwargs['creationflags'] = _CREATE_NEW_PROCESS_GROUP | _CREATE_SUSPENDED
            else:
                kwargs['start_new_session'] = True
            process = subprocess.Popen(command, **kwargs)
            if os.name == 'nt':
                if job:
                    hproc = _k32.OpenProcess(_PROCESS_SET_QUOTA | _PROCESS_TERMINATE, False, process.pid)
                    if hproc:
                        try:
                            _k32.AssignProcessToJobObject(job, hproc)
                        finally:
                            _k32.CloseHandle(hproc)
                if jobs_lock is not None and active_jobs is not None:
                    with jobs_lock:
                        active_jobs[process.pid] = (process, job)
                _resume_process_threads(process.pid)
            elif jobs_lock is not None and active_jobs is not None:
                with jobs_lock:
                    active_jobs[process.pid] = (process, None)

            fatal_seen_at = None
            fail_seen_at = None
            while process.poll() is None:
                time.sleep(0.25)
                now = time.monotonic()
                content = log.read_text(encoding='utf-8', errors='replace')
                if now - begin > timeout:
                    timed_out = True
                    _terminate_tree(process, job)
                    break
                if _has_fatal_marker(content):
                    if fatal_seen_at is None:
                        fatal_seen_at = now
                    elif now - fatal_seen_at >= ERROR_FLUSH_SECONDS:
                        aborted = True
                        _terminate_tree(process, job)
                        break
                elif fail_fast and not is_python and _has_fail_marker(content):
                    if fail_seen_at is None:
                        fail_seen_at = now
                    elif now - fail_seen_at >= FAIL_FLUSH_SECONDS:
                        aborted = True
                        _terminate_tree(process, job)
                        break
            try:
                code = process.wait(timeout=15)
            except subprocess.TimeoutExpired:
                _terminate_tree(process, job)
                try:
                    code = process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    code = -1
    finally:
        if process is not None:
            if jobs_lock is not None and active_jobs is not None:
                with jobs_lock:
                    active_jobs.pop(process.pid, None)
            if process.poll() is None:
                _terminate_tree(process, job)
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    pass
        if os.name == 'nt' and job:
            _k32.CloseHandle(job)

    content = log.read_text(encoding='utf-8', errors='replace')
    # unittest reports through its exit code; Godot suites must also print PASS.
    passed = code == 0 and not timed_out and not aborted and (is_python or (
        any(line.startswith('PASS') for line in content.splitlines())
        and not _has_fatal_marker(content)
        and not _has_fail_marker(content)))
    return dict(
        suite=suite,
        passed=passed,
        exit_code=code,
        timed_out=timed_out,
        aborted=aborted,
        seconds=round(time.monotonic() - begin, 2),
        log=str(log.relative_to(root)) if log.is_relative_to(root) else str(log),
    )


def build_parser():
    parser = argparse.ArgumentParser()
    parser.add_argument('suites', nargs='*', help='suite names, e.g. test_world_save')
    parser.add_argument('--smoke', action='store_true')
    parser.add_argument('--soak', action='store_true', help='run only the long full-match suites')
    parser.add_argument('--workers', type=int, default=6,
        help='parallel suites')
    # The slowest passing suites took about 300 s with three running at once.
    parser.add_argument('--timeout', type=int, default=900, help='seconds per suite')
    parser.add_argument('--fail-fast', action='store_true',
        help='terminate a Godot suite shortly after its first FAIL: line')
    parser.add_argument('--list', action='store_true', help='show the selection and exit')
    return parser


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.smoke + args.soak + bool(args.suites) > 1:
        parser.error('use only one of --smoke, --soak or suite names')

    available = discover_suites(ROOT)
    if args.smoke:
        wanted = ['test_' + s for s in SMOKE]
    elif args.suites:
        wanted = [s if s in available else ('test_' + s if 'test_' + s in available else s) for s in args.suites]
    elif args.soak:
        wanted = sorted(s for s in available if is_soak(s))
    else:
        wanted = sorted(s for s in available if not is_soak(s))
    missing = [s for s in wanted if s not in available]
    if missing:
        parser.error('no such suite: ' + ', '.join(missing))
    if args.list:
        print('\n'.join(wanted))
        print(f'{len(wanted)} suites, {args.workers} workers, {args.timeout}s timeout')
        return 0

    build_csharp()
    out_dir = ROOT / 'outputs/regression' / ('smoke' if args.smoke else 'soak' if args.soak else 'selected' if args.suites else 'full')
    out_dir.mkdir(parents=True, exist_ok=True)
    durations = _load_known_durations(out_dir, ROOT)
    # Start the slowest suites first so heavy two-site runs do not pile up at the end.
    schedule = sorted(wanted, key=lambda name: (-durations.get(name, 0.0), name))
    started = time.monotonic()

    results = []
    active_jobs = {}
    jobs_lock = threading.Lock()
    print(f'Running {len(schedule)} suites, {args.workers} at a time', flush=True)
    try:
        with ThreadPoolExecutor(max_workers=args.workers) as pool:
            futures = [
                pool.submit(run_suite, s, available[s], out_dir, ROOT, max(args.timeout, SOAK_TIMEOUT) if is_soak(s) else args.timeout, GODOT, args.fail_fast, active_jobs, jobs_lock)
                for s in schedule
            ]
            for future in as_completed(futures):
                result = future.result()
                results.append(result)
                report = dict(
                    total=len(schedule),
                    completed=len(results),
                    passed=sum(r['passed'] for r in results),
                    elapsed_seconds=round(time.monotonic() - started, 1),
                    results=sorted(results, key=lambda r: r['suite']),
                )
                (out_dir / 'results.json').write_text(json.dumps(report, indent=2))
                status = 'PASS' if result['passed'] else 'TIMEOUT' if result['timed_out'] else 'FAIL'
                print(f"{status} {result['suite']} ({result['seconds']}s) [{len(results)}/{len(schedule)}]", flush=True)
    except KeyboardInterrupt:
        with jobs_lock:
            for proc, job in list(active_jobs.values()):
                _terminate_tree(proc, job)
        print('Interrupted; terminated active test processes.', flush=True)
        return 130

    failed = sorted(r['suite'] for r in results if not r['passed'])
    print(f'{len(results) - len(failed)}/{len(results)} passed in {time.monotonic() - started:.0f}s', flush=True)
    if failed:
        print('Failed: ' + ' '.join(failed), flush=True)
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
