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
# The negative control is the unmodified scenario; the positive recovery is the
# same intent and inventory with the model's NAT66 selection added. No renderer
# or lab default is consulted, so the mode record can only appear when the
# selection is explicit.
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
        nat = "nat44";
      };
      base = lab.build args;

      enterprise = "esp0xdeadbeef";
      siteName = "lab";
      site = base.intent.${enterprise}.${siteName};
      core = site.topology.nodes.s-router-core-wan;

      selectedCore = core // {
        uplinks = core.uplinks // {
          wan = core.uplinks.wan // {
            egress = (core.uplinks.wan.egress or { }) // {
              ipv6 = (core.uplinks.wan.egress.ipv6 or { }) // {
                translation = { mode = "nat66"; };
              };
            };
          };
        };
      };

      selectedIntent = base.intent // {
        ${enterprise} = base.intent.${enterprise} // {
          ${siteName} = site // {
            topology = site.topology // {
              nodes = site.topology.nodes // { s-router-core-wan = selectedCore; };
            };
          };
        };
      };

      host = base.inventory.deployment.hosts.lab-host;
      selectedHost = host // {
        uplinks = host.uplinks // {
          uplink0 = host.uplinks.uplink0 // {
            ipv6 = (host.uplinks.uplink0.ipv6 or { }) // { egressAuthority = true; };
          };
        };
      };
      selectedInventory = base.inventory // {
        deployment = base.inventory.deployment // {
          hosts = base.inventory.deployment.hosts // { lab-host = selectedHost; };
        };
      };

      selected = lab.compile (base // {
        site = siteName;
        intent = selectedIntent;
        inventory = selectedInventory;
      });

      constructor = lab.build (args // { nat = "nat66"; });
      unsupportedNatFails =
        !(builtins.tryEval (lab.build (args // { nat = "nat99"; })).site).success;

      baseModes = base.site.ipv6.internetModes.ulaNat66 or [ ];
      baseDiagnostics = base.site.ipv6.diagnostics.ulaNat66 or [ ];
      explicitSelectionDiagnostics = builtins.filter
        (diagnostic: (diagnostic.code or null) == "nat66-explicit-selection-required")
        baseDiagnostics;
      selectedModes = selected.site.ipv6.internetModes.ulaNat66 or [ ];
      selectedDiagnostics = selected.site.ipv6.diagnostics.ulaNat66 or [ ];
      constructorModes = constructor.site.ipv6.internetModes.ulaNat66 or [ ];
      constructorDiagnostics = constructor.site.ipv6.diagnostics.ulaNat66 or [ ];
      constructorMatchesSelected =
        constructorModes == selectedModes
        && constructorDiagnostics == selectedDiagnostics;
      record = if selectedModes == [ ] then { } else builtins.head selectedModes;
    in {
      inherit unsupportedNatFails constructorMatchesSelected;
      baseModeCount = builtins.length baseModes;
      baseHasExplicitSelectionDiagnostic = explicitSelectionDiagnostics != [ ];
      baseDiagnosticsFailClosed = builtins.all
        (diagnostic: (diagnostic.failClosed or false) == true)
        explicitSelectionDiagnostics;
      selectedModeCount = builtins.length selectedModes;
      constructorModeCount = builtins.length constructorModes;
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
  and .selectedModeCount == 1
  and .selectedDiagnosticsEmpty == true
  and .selectedRecordOk == true
  and .constructorModeCount == 1
  and .constructorMatchesSelected == true
  and .unsupportedNatFails == true
' <<<"$result" >/dev/null || {
  printf 'FAIL FS-400-HDS-010-SDS-010-SMS-010 lab-ipv6-mode-selection\n' >&2
  jq . <<<"$result" >&2
  exit 1
}

echo "PASS FS-400-HDS-010-SDS-010-SMS-010 lab-ipv6-mode-selection"
