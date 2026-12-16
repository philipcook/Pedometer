#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONFIGURATION=Debug exec "$SCRIPT_DIR/install-release-testing.sh" -purchase-poc "$@"
