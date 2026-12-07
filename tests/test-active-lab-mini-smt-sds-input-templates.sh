#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-ACTIVE-LAB-MINI-SMT-SDS-INPUT-TEMPLATES-001
# GAMP-SCOPE: software-module-test (construction-only)
#
# The canonical row implementation lives under tests/lib/<trace-id>/ so the
# active-lab mini-SMT dispatcher can run it from the trace id. This historical
# entrypoint delegates to that same case instead of being an empty wrapper that
# exits 0 without testing anything.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec bash "${repo_root}/tests/lib/FS-705-HDS-010-SDS-010-SMS-020/FS-705-HDS-010-SDS-010-SMS-020-active-lab-mini-smt-sds-input-templates.sh"
