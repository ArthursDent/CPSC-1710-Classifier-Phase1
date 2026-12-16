"""Package the current working-tree runtime and its hashes for a separate EC2 project."""

from hashlib import sha256
from io import BytesIO
from pathlib import Path
from tarfile import TarInfo, open as tar_open
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[2]
RUNNERS = ("tools/fronts_match.gd", "tools/experiments/balance_parity.py", "tools/experiments/balance_parity_ec2.sh")
RUNTIME = ("assets", "addons", "balance", "campaign", "csharp", "prototype3d", "shared", "simulation", "world",
           "project.godot", "Modern Drone RTS.csproj", "Modern Drone RTS.sln")


def put(archive, path, data):
    member = TarInfo(path)
    member.size = len(data)
    member.mode = 0o644
    archive.addfile(member, BytesIO(data))


def main():
    destination = Path(sys.argv[1])
    supplement = sys.argv[2:] == ["--prototype-repair"]
    runtime = ("prototype3d",) if supplement else RUNTIME
    destination.parent.mkdir(parents=True, exist_ok=True)
    tracked = subprocess.check_output(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--",
                                       *runtime], cwd=ROOT).decode("utf-8").strip("\0").split("\0")
    files = sorted(set(tracked) | (set() if supplement else set(RUNNERS)))
    hashes = []
    with tar_open(destination, "w:gz", compresslevel=1) as archive:
        for name in files:
            path = ROOT / name
            if not path.is_file() or path.name.startswith((".", "~$")):
                continue
            if path.suffix.lower() in {".pem", ".key", ".pfx", ".p12"}:
                raise ValueError(f"Unexpected key file under runtime inputs: {name}")
            data = path.read_bytes()
            put(archive, name, data)
            hashes.append(f"{sha256(data).hexdigest()}  {name}\n")
        put(archive, "prototype.sha256" if supplement else "source.sha256", "".join(hashes).encode("utf-8"))
    print(f"{len(hashes)} files, {destination.stat().st_size / 2**20:.1f} MiB: {destination}")


if __name__ == "__main__":
    main()
