#!/usr/bin/env bash
# GAMP-ID: FS-540-HDS-010-SDS-010-SMS-010
# GAMP-FS: FS-540
# GAMP-FS: FS-550
# GAMP-TRACE: FS-540-HDS-010-SDS-010-SMS-010
# GAMP-SCOPE: software-module-test
#
# Behavior: the constructed DNS scenario forwards only to the modeled provider
# endpoint and marks direct public DNS as blocked. The negative control mutates
# the scratch inventory endpoint to a public resolver; the same predicate must
# then be false.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"

result="$(
  REPO_ROOT="$repo_root" nix eval --impure --json --no-write-lock-file --expr '
    let
      flake = builtins.getFlake ("path:" + builtins.getEnv "REPO_ROOT");
      system = builtins.currentSystem;
      lib = flake.inputs.nixpkgs.lib;
      lab = flake.libBySystem.${system}.lab;
      args = {
        name = "dns-no-public-fallback";
        fs = [ "FS-540" "FS-550" ];
        trace = "FS-540-HDS-010-SDS-010-SMS-010";
        tenants = [ "clients" ];
      };
      publicResolvers = [
        "1.1.1.1"
        "8.8.8.8"
        "9.9.9.9"
        "2606:4700:4700::1111"
        "2001:4860:4860::8888"
      ];
      positive = lab.build args;
      positiveScenario = lab.scenario args;
      negative = lab.compile (
        positiveScenario
        // {
          inventory = lib.recursiveUpdate positiveScenario.inventory {
            endpoints.s-sigma = {
              ipv4 = [ "1.1.1.1" ];
              ipv6 = [ "2606:4700:4700::1111" ];
            };
          };
        }
      );
      dnsFor = (
        builtins.head (
          builtins.filter
            (target: (target.logicalNode.name or null) == "s-router-access-clients")
            (builtins.attrValues positive.site.runtimeTargets)
        )
      ).services.dns;
      dnsOf = site:
        (
          builtins.head (
            builtins.filter
              (target: (target.logicalNode.name or null) == "s-router-access-clients")
              (builtins.attrValues site.runtimeTargets)
          )
        ).services.dns;
      noPublicFallback = site:
        let dns = dnsOf site; in
        dns.strictEgress == true
        && dns.blockDirectEgress == true
        && dns.outgoingInterfaces == [ ]
        && dns.forwarders != [ ]
        && builtins.all
          (address: !(builtins.elem address publicResolvers))
          dns.forwarders
        && builtins.all
          (entry: entry.egressPolicy == "not-direct-public-dns")
          dns.publicDnsTrafficClassifications;
    in
    {
      positive = noPublicFallback positive.site;
      negative = noPublicFallback negative.site;
      positive_forwarders = dnsFor.forwarders;
      bundleOk =
        builtins.isString positive.bundle.bundleIdentity
        && positive.bundle.kind == "network-realization-bundle";
      refsOk =
        positive.references.fs == [ "FS-540" "FS-550" ]
        && positive.references.trace == "FS-540-HDS-010-SDS-010-SMS-010"
        && negative.references == positive.references;
    }
  '
)"

jq -e '.positive == true and .negative == false and .bundleOk == true and .refsOk == true' \
  <<<"$result" >/dev/null || {
  printf 'FAIL FS-540-HDS-010-SDS-010-SMS-010 lab-dns-no-public-fallback\n' >&2
  jq . <<<"$result" >&2
  exit 1
}

echo "PASS FS-540-HDS-010-SDS-010-SMS-010 lab-dns-no-public-fallback"
