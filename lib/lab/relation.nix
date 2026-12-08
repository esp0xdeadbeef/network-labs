{ lib }:
let
  tenant = name: { kind = "tenant"; inherit name; };
  service = name: { kind = "service"; inherit name; };
  external = scope: { kind = "external"; } // (if scope == null then { } else { inherit scope; });

  mkAllow =
    {
      id,
      from,
      to,
      trafficType ? "any",
      priority ? 100,
      returnBehavior ? "one-way",
      extra ? { },
    }:
    {
      inherit id from to trafficType priority returnBehavior;
      action = "allow";
    }
    // extra;

  # FS-210-HDS-010-SDS-010-SMS-020: a public-ingress relation carries the
  # complete tuple authority beside the ordinary relation target. The authority
  # is the intent record; the compiled model is what the tests assert.
  mkPublicIngress =
    {
      id,
      coreName,
      publicSurface,
      tenantName,
      serviceName,
      endpointName,
      protocol ? "tcp",
      publicPort,
      targetPort ? publicPort,
      sourceScope ? "internet",
      returnBehavior ? "stateful-return",
      sourcePreservation ? "rewritten",
      translationMode ? "napt",
      hairpin ? "not-modeled",
      asymmetricRouting ? "not-allowed",
      includeAuthority ? true,
    }:
    let
      authority = {
        inherit
          sourceScope
          publicSurface
          targetPort
          returnBehavior
          sourcePreservation
          translationMode
          hairpin
          asymmetricRouting
          ;
        targetService = serviceName;
        targetEndpoint = endpointName;
        tuples = [
          {
            inherit protocol publicPort;
          }
        ];
      };
    in
    mkAllow {
      inherit id returnBehavior;
      priority = 10;
      from = external coreName;
      to = service serviceName;
      trafficType = "web";
      extra = if includeAuthority then { publicIngressTupleAuthority = authority; } else { };
    };
in
{
  inherit tenant service external mkAllow mkPublicIngress;

  allowTenantsToExternal =
    {
      tenants,
      id ? "allow-tenants-to-external",
      priority ? 100,
      scope ? null,
    }:
    mkAllow {
      inherit id priority;
      from = {
        kind = "tenant-set";
        members = tenants;
      };
      to = external scope;
      trafficType = "any";
    };

  allowTenantToTenant =
    { fromTenant, toTenant, id, priority ? 200 }:
    mkAllow {
      inherit id priority;
      from = tenant fromTenant;
      to = tenant toTenant;
      trafficType = "any";
    };
}
