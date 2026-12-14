#!/usr/bin/env bash
# One-shot EC2 setup and launch script for the authorized $15 Pilot stage
# (32 runs @ 300 s, 4 matched groups across Original / Two-site / Fronts, 2 RAG OFF / 2 RAG ON).
#
# Usage on a fresh Ubuntu x86_64 EC2 instance (from the repo root):
#   export OPENROUTER_API_KEY="sk-or-..."
#   CONFIRM_PAID=1 bash tools/model_runner/ec2_pilot_launch.sh
#
# Optional overrides:
#   JOBS=4                       # Concurrent Godot matches (default: 4)
#   OUT_DIR=outputs/commander-comparison-v4-pilot-20261202
#   PLAN=experiments/commander-comparison-v4-multimap-v10/pilot-plan.json
#   STAGE=pilot
#   GODOT_VERSION=4.7.2-stable
#   TMUX_SESSION=pilot-v4
#   INSTALL_CLASSIFIER_DEPS=1    # Install numpy + pillow in .venv-pilot for post-pilot validation
#   SMOKE=0                      # Set SMOKE=1 to run a free 2-cell 20 s mock dry-run before paid launch
#   CONFIRM_PAID=1               # Required to start the paid Pilot (otherwise the script stops before spending)
#   SETUP_ONLY=0                 # Set SETUP_ONLY=1 to install deps/Godot without launching paid runs

set -euo pipefail

# The paid run spends real money: require an explicit opt-in (setup and SMOKE=1 stay free).
CONFIRM_PAID="${CONFIRM_PAID:-0}"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

GODOT_VERSION="${GODOT_VERSION:-4.7.2-stable}"
JOBS="${JOBS:-4}"
PLAN="${PLAN:-experiments/commander-comparison-v4-multimap-v10/pilot-plan.json}"
STAGE="${STAGE:-pilot}"
OUT_DIR="${OUT_DIR:-outputs/commander-comparison-v4-pilot-20261202}"
TMUX_SESSION="${TMUX_SESSION:-pilot-v4}"
INSTALL_CLASSIFIER_DEPS="${INSTALL_CLASSIFIER_DEPS:-1}"
SMOKE="${SMOKE:-0}"
SETUP_ONLY="${SETUP_ONLY:-0}"

echo "=== Modern Drone RTS — EC2 Pilot Setup & Launch ==="
echo "Repo:   $REPO_ROOT"
echo "Plan:   $PLAN (stage=$STAGE, jobs=$JOBS)"
echo "Output: $OUT_DIR"

# 1. OS packages (Ubuntu/Debian)
if command -v apt-get >/dev/null 2>&1; then
  MISSING_PKGS=()
  for pkg in curl unzip python3 python3-venv tmux libfontconfig1; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1; then
      MISSING_PKGS+=("$pkg")
    fi
  done
  if [ "${#MISSING_PKGS[@]}" -gt 0 ]; then
    echo "Installing missing OS packages: ${MISSING_PKGS[*]}"
    sudo apt-get update -qq
    sudo apt-get install -y -qq "${MISSING_PKGS[@]}"
  fi
fi

# 2. Install Godot Linux x86_64 if not already available
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"

if [ -z "${GODOT:-}" ]; then
  if command -v godot >/dev/null 2>&1; then
    GODOT="$(command -v godot)"
  elif [ -x "$HOME/.local/bin/godot" ]; then
    GODOT="$HOME/.local/bin/godot"
  else
    ZIP_NAME="Godot_v${GODOT_VERSION}_linux.x86_64.zip"
    BIN_NAME="Godot_v${GODOT_VERSION}_linux.x86_64"
    URL="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/${ZIP_NAME}"
    TMP_DIR="$(mktemp -d)"
    echo "Downloading Godot ${GODOT_VERSION} from ${URL} ..."
    curl -fsSL "$URL" -o "$TMP_DIR/$ZIP_NAME"
    curl -fsSL "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/SHA512-SUMS.txt" -o "$TMP_DIR/SHA512-SUMS.txt"
    (cd "$TMP_DIR" && grep " ${ZIP_NAME}\$" SHA512-SUMS.txt | sha512sum -c -)
    unzip -q "$TMP_DIR/$ZIP_NAME" -d "$TMP_DIR"
    mv "$TMP_DIR/$BIN_NAME" "$HOME/.local/bin/godot"
    chmod +x "$HOME/.local/bin/godot"
    rm -rf "$TMP_DIR"
    GODOT="$HOME/.local/bin/godot"
  fi
fi
export GODOT
echo "Godot:  $GODOT ($("$GODOT" --version))"

# 2b. Fresh tree has no .godot cache; without it Terrain3D never loads and Two-site/Fronts cells time out
"$GODOT" --headless --path "$REPO_ROOT" --import >/dev/null 2>&1 || true

# 3. Optional lightweight Python venv for post-pilot classifier export/validation
PYTHON_BIN="$(command -v python3)"
if [ "$INSTALL_CLASSIFIER_DEPS" = "1" ]; then
  if [ ! -d "$REPO_ROOT/.venv-pilot" ]; then
    "$PYTHON_BIN" -m venv "$REPO_ROOT/.venv-pilot"
  fi
  "$REPO_ROOT/.venv-pilot/bin/pip" install -q --upgrade pip numpy pillow
  PYTHON_BIN="$REPO_ROOT/.venv-pilot/bin/python"
fi
echo "Python: $PYTHON_BIN ($("$PYTHON_BIN" --version))"

# 4. Sanity checks (plan, cell count)
if [ ! -f "$PLAN" ]; then
  echo "ERROR: Plan file not found: $PLAN" >&2
  exit 1
fi
CELL_COUNT="$("$PYTHON_BIN" tools/model_runner/run.py "$PLAN" --stage "$STAGE" --list | tail -n 1)"
echo "Plan check: $CELL_COUNT"

# 5. Optional free 2-cell smoke test (uses isolated ec2-smoke match IDs)
if [ "$SMOKE" = "1" ]; then
  SMOKE_OUT="outputs/ec2-smoke-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$SMOKE_OUT"
  "$PYTHON_BIN" -c "import json, pathlib; p = json.loads(pathlib.Path('$PLAN').read_text()); p['name'] = 'ec2-smoke-' + pathlib.Path('$SMOKE_OUT').name; pathlib.Path('$SMOKE_OUT/smoke-plan.json').write_text(json.dumps(p, indent=2))"
  echo "Running free 2-cell mock smoke test (20 s, --jobs 2) -> $SMOKE_OUT ..."
  "$PYTHON_BIN" tools/model_runner/run.py "$SMOKE_OUT/smoke-plan.json" --dry-run --stage "$STAGE" --limit 2 --time-limit 20 --jobs 2 --out "$SMOKE_OUT"
  rm -rf data/matches/ec2-smoke-*
fi

if [ "$SETUP_ONLY" = "1" ]; then
  echo "SETUP_ONLY=1: setup complete; paid Pilot not launched."
  exit 0
fi

# 6. Verify OpenRouter key and launch detached tmux session
if [ "$CONFIRM_PAID" != "1" ]; then
  echo "ERROR: this launches the paid Pilot (up to the plan's budget). Re-run with CONFIRM_PAID=1 to proceed." >&2
  exit 1
fi
if [ -z "${OPENROUTER_API_KEY:-}" ]; then
  echo "ERROR: OPENROUTER_API_KEY is not set in the environment." >&2
  exit 1
fi

if tmux has-session -t "$TMUX_SESSION" 2>/dev/null; then
  echo "ERROR: tmux session '$TMUX_SESSION' already exists. Attach with: tmux attach -t $TMUX_SESSION" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
tmux start-server
# Key goes only into this session's environment, not tmux's global one.
LAUNCH_CMD="set -o pipefail; cd '$REPO_ROOT' && '$PYTHON_BIN' -u tools/model_runner/run.py '$PLAN' --paid --stage '$STAGE' --jobs '$JOBS' --out '$OUT_DIR' 2>&1 | tee -a '$OUT_DIR/runner.log'"

tmux new-session -d -s "$TMUX_SESSION" -e OPENROUTER_API_KEY="$OPENROUTER_API_KEY" -e GODOT="$GODOT" "bash -lc \"$LAUNCH_CMD; echo '=== PILOT EXITED (\$?) ==='; exec bash\""

echo ""
echo "Pilot launched in tmux session '$TMUX_SESSION' (--jobs $JOBS, \$15.00 hard cap)."
echo "Monitor:"
echo "  tmux attach -t $TMUX_SESSION"
echo "  tail -f $OUT_DIR/runner.log"
echo "  cat $OUT_DIR/budget-ledger.json"
echo ""
echo "Post-pilot validation (once all 32 runs complete):"
echo "  $PYTHON_BIN tools/classifier_data/prepare_comparison.py --out $OUT_DIR/export --review-only"
echo "  $PYTHON_BIN tools/classifier_data/validate_classifiers.py $OUT_DIR/export --out $OUT_DIR/validation"
