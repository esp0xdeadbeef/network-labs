#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-FS-705-HDS-010-SDS-010-SMS-020-ACTIVE-LAB-MINI-SMT-SDS-INPUT-TEMPLATES-001
# GAMP-SCOPE: software-module-test (construction-only)
#
# FS-705-HDS-010-SDS-010-SMS-020 owns the active-lab shim output boundary.
# This case validates the boundary, not the generated network: active-lab/ may
# contain only thin selectors over canonical source, provenance must remain
# visible through mkSource, and the generated/expanded payload shapes named by
# the SMT row must be rejected with their declared diagnostics.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel 2>/dev/null || (cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd))}"
active_lab="${repo_root}/active-lab"

python3 - "${active_lab}" "${repo_root}" <<'PY'
import os
import re
import sys
import tempfile
from pathlib import Path

lab = Path(sys.argv[1])
repo = Path(sys.argv[2])

DIAGNOSTICS = {
    "json": "diagnostic.active-lab-json-payload-in-nix",
    "generated": "diagnostic.active-lab-generated-output-as-source",
    "repeated": "diagnostic.active-lab-repeated-renderer-inventory",
    "profile": "diagnostic.active-lab-expanded-profile-default",
    "provenance": "diagnostic.active-lab-provenance-missing",
    "parallel": "diagnostic.parallel-active-lab-entrypoint",
}


def diagnostics_for(tree: Path) -> list[str]:
    found: list[str] = []
    nix_files = sorted(tree.glob("*.nix")) if tree.is_dir() else []
    if not tree.is_dir():
        return [DIAGNOSTICS["parallel"]]

    # One downstream-facing active-lab tree, not one per consumer.
    if not (repo / "active-lab").is_dir() or (repo / "labs").exists():
        found.append(DIAGNOSTICS["parallel"])

    default = tree / "default.nix"
    default_text = default.read_text(encoding="utf-8") if default.is_file() else ""
    if "mkSource" not in default_text or "sourcePaths" not in default_text:
        found.append(DIAGNOSTICS["provenance"])

    for path in nix_files:
        text = path.read_text(encoding="utf-8")
        code = "\n".join(
            line for line in text.splitlines()
            if line.strip() and not line.lstrip().startswith("#")
        )
        if path.name != "default.nix":
            # Every shim is a selector/import over canonical source, not a copy.
            if len(code.splitlines()) > 4 or "import " not in code:
                found.append(DIAGNOSTICS["profile"])
            if re.search(r"managementVlan2|vlan\s*=\s*2\b|bridgeNetworks\s*=\s*\{", code):
                found.append(DIAGNOSTICS["profile"])
            if re.search(r"inventory\s*=\s*\{|realization\s*=\s*\{", code):
                found.append(DIAGNOSTICS["repeated"])
        if re.search(r"builtins\.fromJSON|fromJSON\s+\"", text) or path.suffix == ".json":
            found.append(DIAGNOSTICS["json"])
        if re.search(r"forwardingOut|compilerOut|forwardingModel|realization\.nodes\s*=\s*\{", text):
            found.append(DIAGNOSTICS["generated"])

    for payload in tree.glob("*.json"):
        found.append(DIAGNOSTICS["json"])

    return sorted(set(found))


def require(condition: bool, label: str) -> None:
    if not condition:
        raise SystemExit(f"FAIL {label}")


# The real tree is the positive case.
real = diagnostics_for(lab)
require(real == [], f"active-lab shim boundary: {real}")

# Seeded negative 1: an embedded JSON payload in a .nix shim.
with tempfile.TemporaryDirectory() as tmp:
    tree = Path(tmp)
    (tree / "default.nix").write_text("let mkSource = _: { sourcePaths = {}; }; in mkSource { }\n", encoding="utf-8")
    (tree / "intent.nix").write_text(
        'let x = builtins.fromJSON "{\\"nodes\\":{}}"; in x\n', encoding="utf-8"
    )
    got = diagnostics_for(tree)
    require(DIAGNOSTICS["json"] in got, f"seeded embedded JSON payload was not rejected: {got}")

# Seeded negative 2: a generated forwarding/control-plane output used as source.
with tempfile.TemporaryDirectory() as tmp:
    tree = Path(tmp)
    (tree / "default.nix").write_text("let mkSource = _: { sourcePaths = {}; }; in mkSource { }\n", encoding="utf-8")
    (tree / "intent.nix").write_text("import ./generated.nix\n", encoding="utf-8")
    (tree / "generated.nix").write_text("{\n  forwardingOut = { };\n}\n", encoding="utf-8")
    got = diagnostics_for(tree)
    require(DIAGNOSTICS["generated"] in got, f"seeded generated output was not rejected: {got}")

# Seeded negative 3: a repeated renderer inventory.
with tempfile.TemporaryDirectory() as tmp:
    tree = Path(tmp)
    (tree / "default.nix").write_text("let mkSource = _: { sourcePaths = {}; }; in mkSource { }\n", encoding="utf-8")
    (tree / "inventory.nix").write_text("{\n  inventory = {\n    nodes = { };\n  };\n}\n", encoding="utf-8")
    got = diagnostics_for(tree)
    require(DIAGNOSTICS["repeated"] in got, f"seeded repeated inventory was not rejected: {got}")

# Seeded negative 4: an expanded profile default copied into a shim.
with tempfile.TemporaryDirectory() as tmp:
    tree = Path(tmp)
    (tree / "default.nix").write_text("let mkSource = _: { sourcePaths = {}; }; in mkSource { }\n", encoding="utf-8")
    (tree / "inventory.nix").write_text(
        "{\n  managementVlan2 = true;\n  bridgeNetworks = { };\n}\n", encoding="utf-8"
    )
    got = diagnostics_for(tree)
    require(DIAGNOSTICS["profile"] in got, f"seeded expanded profile default was not rejected: {got}")

# Seeded negative 5: provenance removed from the entrypoint.
with tempfile.TemporaryDirectory() as tmp:
    tree = Path(tmp)
    (tree / "default.nix").write_text("{ }\n", encoding="utf-8")
    (tree / "intent.nix").write_text("import ../current-lab/intent.nix\n", encoding="utf-8")
    got = diagnostics_for(tree)
    require(DIAGNOSTICS["provenance"] in got, f"seeded missing provenance was not rejected: {got}")

print("PASS FS-705-HDS-010-SDS-010-SMS-020: active-lab shim boundary and five seeded negatives")
PY
