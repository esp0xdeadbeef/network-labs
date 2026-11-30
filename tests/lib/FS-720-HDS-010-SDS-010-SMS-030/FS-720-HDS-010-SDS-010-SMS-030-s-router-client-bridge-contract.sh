#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-FS-720-HDS-010-SDS-010-SMS-030-S-ROUTER-CLIENT-BRIDGE-CONTRACT-001
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
lab_dir="${repo_root}/GAMP/SAT"

nix eval --extra-experimental-features 'nix-command flakes' --impure --expr "
let
  inventory = import ${lab_dir}/getInventory.nix { renderer = \"nixos\"; };
  hosts = inventory.deployment.hosts or { };
  routerBridges = (hosts.s-router-test or { }).bridgeNetworks or { };
  clientBridges = (hosts.s-router-test-clients or { }).bridgeNetworks or { };
  allowedNonRouterBridges = [ ];
  invalidBridges =
    builtins.filter
      (bridgeName:
        !(builtins.hasAttr bridgeName routerBridges)
        && !(builtins.elem bridgeName allowedNonRouterBridges))
      (builtins.attrNames clientBridges);
  messages =
    map
      (bridgeName:
        \"s-router-test-clients bridge '\${bridgeName}' has no matching router-side access bridge in s-router-test. Remove stale local client fixtures or model the router/client placement explicitly before validating DNS; this error may only be removed after the lab owns endpoint placement through inventory, not local NixOS glue.\")
      invalidBridges;
in
  if messages != [ ] then
    throw (builtins.concatStringsSep \"\\n\" messages)
  else
    true
" >/dev/null

echo "PASS s-router-client-bridge-contract"
