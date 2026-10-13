#!/bin/bash
# Cloud sessions only (ROADMAP #041, COMMANDS.md): starts Docker, so tools/ci/monkeyc.sh and the
# simulator run here as in CI, turns on the repo's Git hooks, and installs ruff at CI's version.
# Idempotent: a resumed session finds everything already running.
set -euo pipefail

if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ]; then
    exit 0
fi
cd "$CLAUDE_PROJECT_DIR"

# Commits made here are checked as on the PC (CONTRIBUTING.md, Git hooks).
git config core.hooksPath .githooks

# The same ruff as ci.yml's RUFF_VERSION, run as "python3 -m ruff check tools" (a container may
# have another ruff earlier on PATH).
ruff_version=$(sed -n 's/^ *RUFF_VERSION: "\(.*\)"/\1/p' .github/workflows/ci.yml)
if [ "$(python3 -m ruff --version 2>/dev/null)" != "ruff $ruff_version" ]; then
    python3 -m pip install --quiet --root-user-action=ignore "ruff==$ruff_version" \
        || echo "session-start: couldn't install ruff $ruff_version" >&2
fi

# The daemon isn't running when a cloud container starts.
if command -v dockerd >/dev/null && ! docker info >/dev/null 2>&1; then
    nohup dockerd >/tmp/dockerd.log 2>&1 &
    for _ in $(seq 1 30); do
        docker info >/dev/null 2>&1 && break
        sleep 1
    done
    docker info >/dev/null 2>&1 || echo "session-start: Docker didn't start; see /tmp/dockerd.log" >&2
fi
