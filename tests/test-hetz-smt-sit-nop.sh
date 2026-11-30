#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-HETZ-SMT-SIT-NOP-001
set -euo pipefail

exec "$(dirname "${BASH_SOURCE[0]}")/lib/shared/test-hetz-smt-sit-nop.sh"
