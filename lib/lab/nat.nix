{ lib }:
{ mode ? "nat44" }:
let
  modes = {
    none = {
      ipv4 = false;
      ipv6 = false;
    };
    nat44 = {
      ipv4 = true;
      ipv6 = false;
    };
    nat66 = {
      ipv4 = false;
      ipv6 = true;
    };
    "nat44+nat66" = {
      ipv4 = true;
      ipv6 = true;
    };
  };
  selected =
    modes.${mode}
      or (throw "lab: unsupported NAT mode '${mode}' (expected none, nat44, nat66, nat44+nat66)");
in
{
  enabled = selected.ipv4 || selected.ipv6;

  uplinkEgress =
    _uplink:
    lib.recursiveUpdate
      (lib.optionalAttrs selected.ipv4 {
        egress.ipv4.translation.mode = "nat44";
      })
      (lib.optionalAttrs selected.ipv6 {
        egress.ipv6.translation.mode = "nat66";
      });

  hostUplink =
    _uplink:
    lib.optionalAttrs selected.ipv6 {
      ipv6.egressAuthority = true;
    };

  inventory =
    { ... }:
    inventory:
    inventory;
}
