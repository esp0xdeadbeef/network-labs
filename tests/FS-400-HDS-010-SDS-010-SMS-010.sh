#!/usr/bin/env bash
# GAMP-ID: FS-400-HDS-010-SDS-010-SMS-010
# GAMP-FS: FS-400
# GAMP-TRACE: FS-400-HDS-010-SDS-010-SMS-010
# GAMP-SCOPE: software-module-test
#
# Behavior: IPv6 internet reachability is emitted only after an explicit mode
# selection. A ULA tenant that has no selected NAT66 egress fails closed with
# the explicit-selection diagnostic and no ULA NAT66 mode record. The same
# scenario with NAT66 selected emits exactly one ula-nat66 record.
#
# The negative control is the same scenario with nat = "none"; the positive
# recovery selects nat = "nat66" through the lab constructor. The combined
# nat44+nat66 mode and an unsupported mode are checked in the same expression.
# No renderer or lab default is consulted, so the mode record can only appear
# when the selection is explicit.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"

result="$(
  REPO_ROOT="$repo_root" nix eval --impure --json --no-write-lock-file --expr '
    let
      flake = builtins.getFlake ("path:" + builtins.getEnv "REPO_ROOT");
      system = builtins.currentSystem;
      lab = flake.libBySystem.${system}.lab;

      args = {
        name = "fs400-ipv6-mode-selection";
        fs = [ "FS-400" ];
        trace = "FS-400-HDS-010-SDS-010-SMS-010";
        tenants = [ "client" ];
        nat = "none";
      };
      base = lab.build args;
      selected = lab.build (args // { nat = "nat66"; });
      both = lab.build (args // { nat = "nat44+nat66"; });
      invalidNatFails =
        !(builtins.tryEval
          (builtins.deepSeq (lab.scenario (args // { nat = "nat99"; })).intent true)).success;

      coreUplink = builtins.head (
        builtins.attrValues (
          base.intent.esp0xdeadbeef.lab.topology.nodes.s-router-core-wan.uplinks
        )
      );
      selectedCoreUplink = builtins.head (
        builtins.attrValues (
          selected.intent.esp0xdeadbeef.lab.topology.nodes.s-router-core-wan.uplinks
        )
      );
      bothCoreUplink = builtins.head (
        builtins.attrValues (
          both.intent.esp0xdeadbeef.lab.topology.nodes.s-router-core-wan.uplinks
        )
      );
      selectedHostUplink = builtins.head (
        builtins.attrValues selected.inventory.deployment.hosts.lab-host.uplinks
      );
      bothHostUplink = builtins.head (
        builtins.attrValues both.inventory.deployment.hosts.lab-host.uplinks
      );

      baseModes = base.site.ipv6.internetModes.ulaNat66 or [ ];
      baseDiagnostics = base.site.ipv6.diagnostics.ulaNat66 or [ ];
      explicitSelectionDiagnostics = builtins.filter
        (diagnostic: (diagnostic.code or null) == "nat66-explicit-selection-required")
        baseDiagnostics;
      selectedModes = selected.site.ipv6.internetModes.ulaNat66 or [ ];
      selectedDiagnostics = selected.site.ipv6.diagnostics.ulaNat66 or [ ];
      record = if selectedModes == [ ] then { } else builtins.head selectedModes;
      baseTranslation =
        ((coreUplink.egress.ipv4 or { }).translation or null) != null
        || ((coreUplink.egress.ipv6 or { }).translation or null) != null;
    in {
      baseModeCount = builtins.length baseModes;
      baseHasExplicitSelectionDiagnostic = explicitSelectionDiagnostics != [ ];
      baseDiagnosticsFailClosed = builtins.all
        (diagnostic: (diagnostic.failClosed or false) == true)
        explicitSelectionDiagnostics;
      baseHasNoTranslation = !baseTranslation;
      selectedNat66 =
        (selectedCoreUplink.egress.ipv6.translation.mode or null) == "nat66"
        && !((selectedCoreUplink.egress.ipv4 or { }) ? translation)
        && selectedHostUplink.ipv6.egressAuthority == true;
      bothNat =
        (bothCoreUplink.egress.ipv4.translation.mode or null) == "nat44"
        && (bothCoreUplink.egress.ipv6.translation.mode or null) == "nat66"
        && bothHostUplink.ipv6.egressAuthority == true;
      invalidNatFails = invalidNatFails;
      selectedModeCount = builtins.length selectedModes;
      selectedDiagnosticsEmpty = selectedDiagnostics == [ ];
      selectedRecordOk =
        (record.mode or null) == "ula-nat66"
        && (record.prefix or null) == "fd42:dead:beef:10:0:0:0:0/64"
        && (record.tenant or null) == "client"
        && (record.owner or null) == "s-router-access-client"
        && (record.runtimeTarget or null) == "esp0xdeadbeef-lab-s-router-core-wan"
        && (record.uplinks or [ ]) == [ "wan" ]
        && (record.outputInterfaces or [ ]) != [ ];
    }
  '
)"

jq -e '
  .baseModeCount == 0
  and .baseHasExplicitSelectionDiagnostic == true
  and .baseDiagnosticsFailClosed == true
  and .baseHasNoTranslation == true
  and .selectedNat66 == true
  and .bothNat == true
  and .invalidNatFails == true
  and .selectedModeCount == 1
  and .selectedDiagnosticsEmpty == true
  and .selectedRecordOk == true
' <<<"$result" >/dev/null || {
  printf 'FAIL FS-400-HDS-010-SDS-010-SMS-010 lab-ipv6-mode-selection\n' >&2
  jq . <<<"$result" >&2
  exit 1
}


echo "PASS FS-400-HDS-010-SDS-010-SMS-010 lab-ipv6-mode-selection"
