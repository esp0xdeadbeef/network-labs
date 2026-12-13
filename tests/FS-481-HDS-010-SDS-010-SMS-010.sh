#!/usr/bin/env bash
# GAMP-ID: FS-481-HDS-010-SDS-010-SMS-010
# GAMP-FS: FS-481
# GAMP-TRACE: FS-481-HDS-010-SDS-010-SMS-010
# GAMP-SCOPE: software-module-test
#
# Behavior: a dual-WAN scenario that selects BGP realizes BGP on both exits,
# with the BGP control-plane traffic type and a satisfiable ASN/topology. The
# negative control evaluates the same scenario with routing = static and the
# BGP predicate must be false.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"

result="$(
  REPO_ROOT="$repo_root" nix eval --impure --json --no-write-lock-file --expr '
    let
      flake = builtins.getFlake ("path:" + builtins.getEnv "REPO_ROOT");
      system = builtins.currentSystem;
      lab = flake.libBySystem.${system}.lab;
      args = {
        name = "bgp-dual-wan";
        fs = [ "FS-481" ];
        trace = "FS-481-HDS-010-SDS-010-SMS-010";
        wan = "dual";
        routing = "bgp";
        tenants = [ "clients" "dmz" ];
      };
      positive = lab.build args;
      negative = lab.build (args // { routing = "static"; });

      bgpOk = site:
        site.routing.mode == "bgp"
        && site.routing.bgp.asn == 65000
        && site.routing.bgp.topology == "policy-rr"
        && builtins.length (builtins.attrNames site.routing.uplinks) == 2
        && builtins.all
          (uplink:
            uplink.mode == "bgp"
            && (uplink.bgp.peerAsn or null) != null
            && (uplink.bgp.peerAddr4 or null) != null)
          (builtins.attrValues site.routing.uplinks);

      bgpTrafficOk = site:
        builtins.any
          (trafficType:
            (trafficType.name or null) == "bgp"
            && builtins.length
              (builtins.filter
                (match:
                  (match.proto or null) == "tcp"
                  && (match.dports or [ ]) == [ 179 ]
                  && (
                    (match.family or null) == "ipv4"
                    || (match.family or null) == "ipv6"
                  ))
                (trafficType.match or [ ])) == 2)
          site.communicationContract.trafficTypes;
    in
    {
      positive = bgpOk positive.site && bgpTrafficOk positive.site;
      negative = bgpOk negative.site && bgpTrafficOk negative.site;
      negative_static = negative.site.routing.mode == "static";
      negative_bgp_traffic = !(bgpTrafficOk negative.site);
      bundleOk =
        builtins.isString positive.bundle.bundleIdentity
        && positive.bundle.kind == "network-realization-bundle";
      refsOk =
        positive.references.fs == [ "FS-481" ]
        && positive.references.trace == "FS-481-HDS-010-SDS-010-SMS-010"
        && negative.references == positive.references;
      missingRefsFail =
        !(builtins.tryEval (lab.scenario { name = "missing-refs"; })).success;
      invalidFsFail =
        !(builtins.tryEval (
          lab.scenario { name = "invalid-fs"; fs = [ "FS-4" ]; }
        )).success;
      traceMismatchFail =
        !(builtins.tryEval (
          lab.scenario {
            name = "trace-mismatch";
            fs = [ "FS-481" ];
            trace = "FS-310-HDS-040-SDS-010-SMS-100";
          }
        )).success;
      invalidTraceFail =
        !(builtins.tryEval (
          lab.scenario {
            name = "invalid-trace";
            fs = [ "FS-481" ];
            trace = "FS-481-HDS-010-SDS-010-SMS-01";
          }
        )).success;
    }
  '
)"

jq -e '.positive == true and .negative == false and .negative_static == true and .negative_bgp_traffic == true and .bundleOk == true and .refsOk == true and .missingRefsFail == true and .invalidFsFail == true and .traceMismatchFail == true and .invalidTraceFail == true' \
  <<<"$result" >/dev/null || {
  printf 'FAIL FS-481-HDS-010-SDS-010-SMS-010 lab-bgp-dual-wan\n' >&2
  jq . <<<"$result" >&2
  exit 1
}

echo "PASS FS-481-HDS-010-SDS-010-SMS-010 lab-bgp-dual-wan"
