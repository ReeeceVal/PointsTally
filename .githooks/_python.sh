# Sourced by the hooks: sets $PYTHON to a Python 3.9+ (python3 on Linux/macOS, py on Windows).
# Without one the hook is skipped with a warning; CI still runs every check.
PYTHON=
for candidate in python3 python "py -3"; do
    if $candidate -c "import sys; sys.exit(sys.version_info < (3, 9))" >/dev/null 2>&1; then
        PYTHON=$candidate
        break
    fi
done
if [ -z "$PYTHON" ]; then
    echo "$(basename "$0"): Python 3.9+ not found, skipping the checks (CI still runs them)." >&2
    exit 0
fi
