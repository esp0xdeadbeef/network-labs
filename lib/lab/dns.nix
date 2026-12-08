{ lib }:
{
  tenants,
  provider ? "s-sigma",
  mode ? "site-only",
}:
let
  relation = import ./relation.nix { inherit lib; };
  serviceName = "site-dns";
  providerTenant = builtins.head tenants;
in
{
  services = [
    {
      name = serviceName;
      providers = [ provider ];
      trafficType = "dns";
    }
  ];

  endpoints = [
    {
      kind = "host";
      name = provider;
      tenant = providerTenant;
    }
  ];

  trafficTypes = [
    {
      name = "dns";
      match = [
        {
          dports = [ 53 ];
          family = "any";
          proto = "udp";
        }
        {
          dports = [ 53 ];
          family = "any";
          proto = "tcp";
        }
      ];
    }
  ];

  relations = map (
    tenantName:
    relation.mkAllow {
      id = "allow-${tenantName}-to-${serviceName}";
      priority = 5;
      from = relation.tenant tenantName;
      to = relation.service serviceName;
      trafficType = "dns";
      returnBehavior = "one-way";
    }
  ) tenants;

  # `mode` is intentionally not used to invent a public resolver fallback. A
  # caller that wants to prove the fallback prohibition uses its own scratch
  # inventory mutation; the constructor never turns it on silently.
  inherit mode;
}
