#!/usr/bin/env bash
set -euo pipefail
plugin_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec python3 "$plugin_dir/tools/setup.py" "$@"
