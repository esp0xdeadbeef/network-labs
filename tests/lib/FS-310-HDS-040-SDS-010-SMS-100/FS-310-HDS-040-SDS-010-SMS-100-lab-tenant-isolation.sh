#!/usr/bin/env bash
# GAMP-ID: FS-310-HDS-040-SDS-010-SMS-100
# GAMP-FS: FS-310
# GAMP-TRACE: FS-310-HDS-040-SDS-010-SMS-100
# GAMP-SCOPE: software-module-test
#
# Behavior: two access tenants stay isolated in the compiled policy and each
# access target receives only its own tenant interface. The negative control
# adds an explicit clients -> dmz allow relation to a scratch scenario; the
# isolation predicate must then be false.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"

result="$(
  REPO_ROOT="$repo_root" nix eval --impure --json --no-write-lock-file --expr '
    let
      flake = builtins.getFlake ("path:" + builtins.getEnv "REPO_ROOT");
      system = builtins.currentSystem;
      lab = flake.libBySystem.${system}.lab;
      args = {
        name = "tenant-isolation";
        fs = [ "FS-310" ];
        trace = "FS-310-HDS-040-SDS-010-SMS-100";
        tenants = [ "clients" "dmz" ];
      };
      positive = lab.build args;
      negative = lab.build (
        args
        // {
          extraRelations = [
            {
              id = "negative-cross-tenant-allow";
              priority = 200;
              action = "allow";
              from = { kind = "tenant"; name = "clients"; };
              to = { kind = "tenant"; name = "dmz"; };
              trafficType = "any";
              returnBehavior = "one-way";
            }
          ];
        }
      );

      crossTenantAllow = site:
        builtins.any
          (relation:
            (relation.action or null) == "allow"
            && (
              ((relation.from.name or null) == "clients" && (relation.to.name or null) == "dmz")
              || ((relation.from.name or null) == "dmz" && (relation.to.name or null) == "clients")
            ))
          site.communicationContract.allowedRelations;

      accessLocalInterfaces = site:
        builtins.map
          (target: {
            name = target.logicalNode.name;
            local = target.forwardingIntent.localInterfaces or [ ];
          })
          (builtins.filter
            (target: (target.role or null) == "access")
            (builtins.attrValues site.runtimeTargets));

      isolated = site:
        !(crossTenantAllow site)
        && builtins.all
          (target:
            if target.name == "s-router-access-clients" then target.local == [ "tenant-clients" ]
            else if target.name == "s-router-access-dmz" then target.local == [ "tenant-dmz" ]
            else true)
          (accessLocalInterfaces site);
    in
    {
      positive = isolated positive.site;
      negative = isolated negative.site;
      positive_relations =
        builtins.map (relation: relation.id) positive.site.communicationContract.allowedRelations;
      bundleOk =
        builtins.isString positive.bundle.bundleIdentity
        && positive.bundle.kind == "network-realization-bundle";
      refsOk =
        positive.references.fs == [ "FS-310" ]
        && positive.references.trace == "FS-310-HDS-040-SDS-010-SMS-100"
        && negative.references == positive.references;
    }
  '
)"

jq -e '.positive == true and .negative == false and .bundleOk == true and .refsOk == true' \
  <<<"$result" >/dev/null || {
  printf 'FAIL FS-310-HDS-040-SDS-010-SMS-100 lab-tenant-isolation\n' >&2
  jq . <<<"$result" >&2
  exit 1
}

echo "PASS FS-310-HDS-040-SDS-010-SMS-100 lab-tenant-isolation"
