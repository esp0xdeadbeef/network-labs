{ lib }:
{ tenants, dnsDomain ? "lan." }:
let
  prefixFor = index: name: {
    kind = "tenant";
    inherit name dnsDomain;
    ipv4 = "10.20.${toString (10 + index)}.0/24";
    ipv6 = "fd42:dead:beef:${toString (10 + index)}::/64";
  };

  accessFor = _index: name: {
    name = "s-router-access-${name}";
    value = {
      role = "access";
      attachments = [
        {
          kind = "tenant";
          inherit name;
        }
      ];
    };
  };
in
{
  inherit tenants;
  prefixes = lib.imap0 prefixFor tenants;
  accessNames = map (name: "s-router-access-${name}") tenants;
  accessNodes = builtins.listToAttrs (lib.imap0 accessFor tenants);
  firstTenant = builtins.head tenants;
  prefixForTenant = name:
    let
      index = lib.lists.findFirstIndex (tenant: tenant == name) 0 tenants;
    in
    prefixFor index name;
}
