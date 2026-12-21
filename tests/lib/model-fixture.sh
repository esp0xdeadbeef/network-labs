#!/usr/bin/env bash
# Shared local model fixture helper for network-* contract tests.
# Builds a real canonical bundle from a network-labs example through the local
# sibling compiler/NFM/CPM/realization checkouts, and prints flake override flags
# so renderers consume those same local checkouts.
set -euo pipefail

network_labs_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
network_workspace_root="$(cd "${network_labs_root}/.." && pwd)"

network_local_override_flags() {
  local dep
  for dep in network-labs network-compiler network-forwarding-model network-control-plane-model network-realization-model network-realization-schema; do
    if [[ -d "${network_workspace_root}/${dep}" ]]; then
      printf '%s\n' --override-input "${dep}" "path:${network_workspace_root}/${dep}"
    fi
  done
  if [[ -d "${network_workspace_root}/network-realization-schema" && -d "${network_workspace_root}/network-realization-model" ]]; then
    printf '%s\n' --override-input network-realization-model/network-realization-schema "path:${network_workspace_root}/network-realization-schema"
  fi
}

build_example_bundle() {
  local example_dir="$1"
  local out_bundle="$2"
  local scope="${3:-lab-host}"
  local intent="$example_dir/intent.nix"
  local inventory="$example_dir/inventory-nixos.nix"
  local tmp
  tmp="$(mktemp -d "${TMPDIR:-/var/tmp}/model-fixture.XXXXXX")"
  trap 'rm -rf "$tmp"' RETURN

  nix eval --extra-experimental-features 'nix-command flakes' --impure --json --no-write-lock-file \
    --override-input network-labs "path:${network_workspace_root}/network-labs" \
    --override-input network-forwarding-model "path:${network_workspace_root}/network-forwarding-model" \
    --override-input network-compiler "path:${network_workspace_root}/network-compiler" \
    "path:${network_workspace_root}/network-control-plane-model#lib.x86_64-linux" --apply "
      lib: lib.compileAndBuildFromPaths {
        inputPath = \"${intent}\";
        inventoryPath = \"${inventory}\";
      }
    " > "${tmp}/cpm.json" 2>"${tmp}/cpm.err" || { cat "${tmp}/cpm.err" >&2; return 1; }

  CPM_FILE="${tmp}/cpm.json" SCOPE="${scope}" nix eval --extra-experimental-features 'nix-command flakes' --impure --json --no-write-lock-file \
    --override-input network-realization-schema "path:${network_workspace_root}/network-realization-schema" \
    --override-input network-control-plane-model "path:${network_workspace_root}/network-control-plane-model" \
    --override-input network-labs "path:${network_workspace_root}/network-labs" \
    "path:${network_workspace_root}/network-realization-model#lib" --apply '
      model: let
        cpm = builtins.fromJSON (builtins.readFile (builtins.getEnv "CPM_FILE"));
        scope = builtins.getEnv "SCOPE";
        digest = builtins.hashString "sha256" (builtins.toJSON cpm.control_plane_model);
      in model.realize {
        input = {
          kind = "network-control-plane-artifact";
          artifactIdentity = "${scope}-cpm";
          artifactDigest = digest;
          inherit (cpm) control_plane_model;
          authorityConflicts = [ ];
          provenance = { producer = "contract-test-fixture"; source = "network-labs-example"; };
        };
        requestScope = { kind = "complete-artifact"; identity = scope; };
        rootLockIdentity = "contract-test-fixture-lock";
        producerRevision = "fixture";
      }
    ' > "${out_bundle}" 2>"${tmp}/bundle.err" || { cat "${tmp}/bundle.err" >&2; return 1; }
  rm -rf "$tmp"
  trap - RETURN
}
