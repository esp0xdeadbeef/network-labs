{ lib }:
{ routing, coreNames }:
let
  enabled = routing == "bgp";
  trafficType = {
    name = "bgp";
    match = [
      {
        dports = [ 179 ];
        family = "ipv4";
        proto = "tcp";
      }
      {
        dports = [ 179 ];
        family = "ipv6";
        proto = "tcp";
      }
    ];
  };
in
{
  inherit enabled;

  intent = {
    trafficTypes = if enabled then [ trafficType ] else [ ];
    accessBehaviors = if enabled then [ "bgp" ] else [ ];
    accessSelects = if enabled then coreNames else [ ];
  };

  inventory =
    {
      enterprise,
      site,
      uplinkNames,
      ...
    }:
    inventory:
    if !enabled then
      inventory
    else
      lib.recursiveUpdate inventory {
        controlPlane.sites.${enterprise}.${site} = {
          routing.bgp = {
            asn = 65000;
            topology = "policy-rr";
          };
          uplinks = builtins.listToAttrs (
            lib.imap0 (
              index: uplink:
              {
                name = uplink;
                value.egress = {
                  mode = "bgp";
                  bgp = {
                    peerAddr4 = "203.0.113.${toString (index + 1)}/32";
                    peerAddr6 = "2001:db8:${toString (index + 1)}::1/128";
                    peerAsn = 64512 + index;
                  };
                };
              }
            ) uplinkNames
          );
        };
      };
}
