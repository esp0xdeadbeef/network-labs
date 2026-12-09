#!/usr/bin/env bash
# GAMP-ID: FS-320-HDS-040-SDS-010-SMS-060
# GAMP-FS: FS-320
# GAMP-TRACE: FS-320-HDS-040-SDS-010-SMS-060
# GAMP-SCOPE: software-module-test
#
# Behavior: a compiled lab scenario is realized into a validated canonical
# bundle, and the NixOS renderer classifies its interfaces from the bundle's
# explicit role facts. The core keeps its WAN and transit interfaces, the
# access space keeps its local-adapter and transit interfaces, and the full
# host render succeeds without reinterpreting the layout.
#
# The negative control supplies sourceKind tokens with no explicit role
# contract. The renderer must fail with the missing-CPM-role diagnostic and
# must not derive WAN/transit/LAN roles from the taxonomy tokens.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

positive_expr="${tmp_dir}/positive.nix"
negative_expr="${tmp_dir}/negative.nix"

cat >"${positive_expr}" <<'NIX'
let
  flake = builtins.getFlake ("path:" + builtins.getEnv "REPO_ROOT");
  system = builtins.currentSystem;
  lib = flake.inputs.nixpkgs.lib;
  lab = flake.libBySystem.${system}.lab;
  realization = flake.inputs.network-realization-model;
  rendererFlake = flake.inputs.network-renderer-nixos;
  rendererRoot = rendererFlake.outPath;

  scenario = lab.build {
    name = "fs320-interface-role-classification";
    fs = [ "FS-320" ];
    trace = "FS-320-HDS-040-SDS-010-SMS-060";
    tenants = [ "client" "mgmt" ];
  };

  validated = realization.lib.validateRendererInput {
    bundle = scenario.bundle;
    expectedTarget = "nixos";
  };
  targets = validated.canonical.canonicalRuntimeTargets.targets or [ ];
  targetByName = name: lib.findFirst (entry: (entry.target or null) == name) null targets;
  core = targetByName "esp0xdeadbeef-lab-s-router-core-wan";
  access = targetByName "esp0xdeadbeef-lab-s-router-access-client";

  common = import (rendererRoot + "/s88/ControlModule/firewall/lookup/forwarding-intent/common.nix") {
    inherit lib;
  };

  rolesFor =
    target:
    let
      interfaceView = import (rendererRoot + "/s88/ControlModule/firewall/lookup/forwarding-intent/interfaces.nix") {
        inherit lib common;
        interfaces = target.interfaces or { };
      };
      nodeForwarding = target.forwardingIntent or { };
      nodeEgress = nodeForwarding.egress or { };
      nodeNat = target.natIntent or { };
    in
    import (rendererRoot + "/s88/ControlModule/firewall/lookup/forwarding-intent/roles.nix") {
      inherit lib common nodeForwarding nodeEgress nodeNat;
      runtimeTarget = target;
      entries = interfaceView.interfaceEntries;
      inherit (interfaceView) resolveInterfaceTokens;
      wanIfs = [ ];
      lanIfs = [ ];
    };

  explicitNames =
    target: field:
    lib.sort builtins.lessThan (
      lib.filter (value: value != null) (
        lib.mapAttrsToList (
          key: interface:
          if (interface.explicit or { }).${field} or false then
            interface.renderedIfName or interface.runtimeIfName or key
          else
            null
        ) (target.interfaces or { })
      )
    );

  explicitComplete = builtins.all (
    target:
    builtins.all (
      interface:
      builtins.all
        (field: builtins.isBool (interface.explicit.${field} or null))
        [ "explicitWan" "explicitTransit" "explicitLocalAdapter" "explicitUplink" ]
    ) (builtins.attrValues (target.interfaces or { }))
  ) targets;

  coreRoles = rolesFor core;
  accessRoles = rolesFor access;

  rendered = rendererFlake.libBySystem.${system}.renderer.canonical.buildHost {
    bundle = scenario.bundle;
    hostname = "lab-host";
  };
in
{
  coreFound = core != null;
  accessFound = access != null;
  coreWanExpected = explicitNames core "explicitWan";
  coreWanResolved = coreRoles.resolvedWanNames;
  coreTransitExpected = explicitNames core "explicitTransit";
  coreTransitResolved = coreRoles.resolvedTransitNames;
  accessLocalExpected = explicitNames access "explicitLocalAdapter";
  accessLocalResolved = accessRoles.resolvedLocalAdapterNames;
  accessTransitExpected = explicitNames access "explicitTransit";
  accessTransitResolved = accessRoles.resolvedTransitNames;
  coreContractPresent = coreRoles.explicitRoleContractPresent;
  accessContractPresent = accessRoles.explicitRoleContractPresent;
  explicitComplete = explicitComplete;
  renderedHostOk =
    builtins.isAttrs rendered.renderedHost
    && builtins.isAttrs (rendered.renderedHost.networks or null)
    && builtins.attrNames (rendered.renderedHost.networks or { }) != [ ];
}
NIX

cat >"${negative_expr}" <<'NIX'
let
  flake = builtins.getFlake ("path:" + builtins.getEnv "REPO_ROOT");
  lib = flake.inputs.nixpkgs.lib;
  rendererRoot = flake.inputs.network-renderer-nixos.outPath;
  common = import (rendererRoot + "/s88/ControlModule/firewall/lookup/forwarding-intent/common.nix") {
    inherit lib;
  };
  interfaces = {
    wan = { interfaceName = "wan-from-sourceKind"; sourceKind = "wan"; };
    p2p = { interfaceName = "p2p-from-sourceKind"; sourceKind = "p2p"; };
    tenant = { interfaceName = "tenant-from-sourceKind"; sourceKind = "tenant"; };
  };
  interfaceView = import (rendererRoot + "/s88/ControlModule/firewall/lookup/forwarding-intent/interfaces.nix") {
    inherit lib common interfaces;
  };
in
(import (rendererRoot + "/s88/ControlModule/firewall/lookup/assumptions.nix") {
  inherit lib;
  assumptionFamily = "egress";
  roleName = "core";
  forwardingIntent = { };
  interfaceView = interfaceView;
}).warnings
NIX

result="$(
  env REPO_ROOT="${repo_root}" nix eval \
    --impure --json --no-write-lock-file \
    --file "${positive_expr}"
)"

jq -e '
  .coreFound == true
  and .accessFound == true
  and (.coreWanExpected | length) > 0
  and .coreWanResolved == .coreWanExpected
  and (.coreTransitExpected | length) > 0
  and .coreTransitResolved == .coreTransitExpected
  and (.accessLocalExpected | length) > 0
  and .accessLocalResolved == .accessLocalExpected
  and (.accessTransitExpected | length) > 0
  and .accessTransitResolved == .accessTransitExpected
  and .coreContractPresent == true
  and .accessContractPresent == true
  and .explicitComplete == true
  and .renderedHostOk == true
' <<<"${result}" >/dev/null || {
  printf 'FAIL FS-320-HDS-040-SDS-010-SMS-060 lab-interface-role-classification\n' >&2
  jq . <<<"${result}" >&2
  exit 1
}

negative_out="${tmp_dir}/negative.out"
negative_err="${tmp_dir}/negative.err"

if env REPO_ROOT="${repo_root}" nix eval \
  --impure --no-write-lock-file \
  --file "${negative_expr}" >"${negative_out}" 2>"${negative_err}"; then
  printf 'FAIL FS-320-HDS-040-SDS-010-SMS-060: sourceKind-only interfaces were accepted without an explicit role contract\n' >&2
  cat "${negative_out}" >&2
  exit 1
fi

grep -Fq 'FS-320-HDS-040-SDS-010-SMS-060' "${negative_err}" \
  && grep -Fq 'missing CPM explicit role contract' "${negative_err}" \
  && grep -Fq 'sourceKind' "${negative_err}" || {
  printf 'FAIL FS-320-HDS-040-SDS-010-SMS-060: missing-role diagnostic did not name the role contract and sourceKind fallback\n' >&2
  cat "${negative_err}" >&2
  exit 1
}

echo "PASS FS-320-HDS-040-SDS-010-SMS-060 lab-interface-role-classification"
