#!/usr/bin/env bash
# GAMP-ID: FS-210-HDS-010-SDS-010-SMS-020
# GAMP-FS: FS-210
# GAMP-TRACE: FS-210-HDS-010-SDS-010-SMS-020
# GAMP-SCOPE: software-module-test
#
# Behavior: a constructed public-ingress scenario exposes a dmz service as
# public-ingress and emits the post-DNAT forward rule from the modeled tuple
# authority. The negative control removes the public ingress delta; the same
# predicate must be false.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"

result="$(
  REPO_ROOT="$repo_root" nix eval --impure --json --no-write-lock-file --expr '
    let
      flake = builtins.getFlake ("path:" + builtins.getEnv "REPO_ROOT");
      system = builtins.currentSystem;
      lab = flake.libBySystem.${system}.lab;
      args = {
        name = "public-ingress";
        fs = [ "FS-210" ];
        trace = "FS-210-HDS-010-SDS-010-SMS-020";
        tenants = [ "clients" "dmz" ];
        publicIngress = {
          tenant = "dmz";
          service = "web";
          endpoint = "web01";
          protocol = "tcp";
          publicPort = 443;
          targetPort = 8443;
        };
      };
      positive = lab.build args;
      negative = lab.build (args // { publicIngress = null; });
      negativeAuthority = lab.build (
        args // { publicIngress = args.publicIngress // { includeAuthority = false; }; }
      );

      hasPublicIngress = site:
        let
          services = builtins.filter (entry: (entry.name or null) == "web") site.services;
          policy = builtins.head (
            builtins.filter
              (target: (target.logicalNode.name or null) == "s-router-policy")
              (builtins.attrValues site.runtimeTargets)
          );
          relationId = "allow-s-router-core-wan-to-web";
        in
        if services == [ ] then false
        else
          let service = builtins.head services; in
          service.exposureClass == "public-ingress"
          && builtins.any
            (record: record.relationId == relationId)
            service.exposure.records
          && builtins.any
            (rule:
              (rule.relationId or null) == relationId
              && (rule.intent.kind or null) == "public-ingress-post-dnat-forward"
              && (rule.intent.source or null) == "public-ingress-tuple-authority")
            (policy.forwardingIntent.rules or [ ]);
    in
    {
      positive = hasPublicIngress positive.site;
      negative = hasPublicIngress negative.site;
      negativeAuthority = hasPublicIngress negativeAuthority.site;
      bundleOk =
        builtins.isString positive.bundle.bundleIdentity
        && positive.bundle.kind == "network-realization-bundle";
      refsOk =
        positive.references.fs == [ "FS-210" ]
        && positive.references.trace == "FS-210-HDS-010-SDS-010-SMS-020"
        && negative.references == positive.references;
    }
  '
)"

jq -e '.positive == true and .negative == false and .negativeAuthority == false and .bundleOk == true and .refsOk == true' \
  <<<"$result" >/dev/null || {
  printf 'FAIL FS-210-HDS-010-SDS-010-SMS-020 lab-public-ingress\n' >&2
  jq . <<<"$result" >&2
  exit 1
}

echo "PASS FS-210-HDS-010-SDS-010-SMS-020 lab-public-ingress"
