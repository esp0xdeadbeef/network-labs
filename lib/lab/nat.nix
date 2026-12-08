{ lib }:
{ mode ? "nat44" }:
let
  enabled = mode != "none";
in
{
  inherit enabled;

  uplinkEgress =
    uplink:
    if !enabled then
      { }
    else
      {
        egress.ipv4.translation.mode = "nat44";
      };

  inventory =
    { ... }:
    inventory:
    inventory;
}
