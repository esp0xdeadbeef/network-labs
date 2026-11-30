#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-FS-380-HDS-020-SDS-010-SMS-060-HETZ-SMT-SIT-NOP-001
set -euo pipefail

exec "$(dirname "${BASH_SOURCE[0]}")/lib/shared/test-hetz-smt-sit-nop.sh"
