{ lib, compiler, forwardingModel }:
let
  relation = import ./relation.nix { inherit lib; };
  tenantModule = import ./tenant.nix { inherit lib; };
  bgpModule = import ./bgp.nix { inherit lib; };
  dnsModule = import ./dns.nix { inherit lib; };
  natModule = import ./nat.nix { inherit lib; };

  indexOf =
    needle: values:
    let
      walk = index: remaining:
        if remaining == [ ] then 0
        else if builtins.head remaining == needle then index
        else walk (index + 1) (builtins.tail remaining);
    in
    walk 0 values;

  hostIpv4 = cidr: offset:
    let
      address = builtins.head (lib.splitString "/" cidr);
      octets = lib.splitString "." address;
    in
    lib.concatStringsSep "." (lib.init octets ++ [ (toString (10 + offset)) ]);

  hostIpv6 = cidr: offset:
    let
      address = builtins.head (lib.splitString "/" cidr);
      suffix = toString (10 + offset);
    in
    if lib.hasSuffix ":" address then address + suffix else address + ":" + suffix;

  underlayEgress = uplink: {
    ipv4 = [ "0.0.0.0/0" ];
    ipv6 = [ "::/0" ];
  };

in
{
  mk =
    args:
    let
      enterprise = args.enterprise or "esp0xdeadbeef";
      site = args.site or "lab";
      wan = args.wan or "single";
      routing = args.routing or "static";
      nat = args.nat or "nat44";
      tenants = args.tenants or [ "clients" ];
      publicIngress = args.publicIngress or null;
      extraRelations = args.extraRelations or [ ];
      extraTrafficTypes = args.extraTrafficTypes or [ ];
      extraServices = args.extraServices or [ ];
      extraEndpoints = args.extraEndpoints or [ ];
      fs = args.fs or [ ];
      trace = args.trace or null;

      uplinkNames = if wan == "dual" then [ "isp-a" "isp-b" ] else [ "wan" ];
      coreNames = map (uplink: "s-router-core-${uplink}") uplinkNames;

      tenancy = tenantModule { inherit tenants; };
      bgp = bgpModule { inherit routing coreNames; };
      dns = dnsModule { inherit tenants; };
      natConfig = natModule { mode = nat; };

      publicFragment =
        if publicIngress == null then
          {
            services = [ ];
            endpoints = [ ];
            trafficTypes = [ ];
            relations = [ ];
          }
        else
          let
            publicTenant = publicIngress.tenant or (builtins.head tenants);
            publicService = publicIngress.service or "public-web";
            publicEndpoint = publicIngress.endpoint or "${publicService}-endpoint";
            publicProtocol = publicIngress.protocol or "tcp";
            publicPort = publicIngress.publicPort or 443;
            targetPort = publicIngress.targetPort or publicPort;
            includeAuthority = publicIngress.includeAuthority or true;
            coreName = builtins.head coreNames;
            uplinkName = builtins.head uplinkNames;
          in
          {
            services = [
              {
                name = publicService;
                providers = [ publicEndpoint ];
                trafficType = "web";
              }
            ];
            endpoints = [
              {
                kind = "host";
                name = publicEndpoint;
                tenant = publicTenant;
              }
            ];
            trafficTypes = [
              {
                name = "web";
                match = [
                  {
                    dports = [ publicPort targetPort ];
                    family = "any";
                    proto = "tcp";
                  }
                ];
              }
            ];
            relations = [
              (relation.mkPublicIngress {
                id = "allow-${coreName}-to-${publicService}";
                inherit
                  coreName
                  publicPort
                  targetPort
                  includeAuthority
                  ;
                publicSurface = uplinkName;
                tenantName = publicTenant;
                serviceName = publicService;
                endpointName = publicEndpoint;
                protocol = publicProtocol;
              })
            ];
          };

      coreNodes = builtins.listToAttrs (
        lib.imap0 (
          index: uplink:
          {
            name = "s-router-core-${uplink}";
            value = {
              role = "core";
              uplinks.${uplink} = underlayEgress uplink // natConfig.uplinkEgress uplink;
            };
          }
        ) uplinkNames
      );

      accessNodes = lib.mapAttrs (
        _name: node:
        node
        // (
          if bgp.intent.accessBehaviors == [ ] then
            { }
          else
            { behaviors = bgp.intent.accessBehaviors; }
        )
        // (
          if bgp.intent.accessSelects == [ ] then
            { }
          else
            { selects = bgp.intent.accessSelects; }
        )
      ) tenancy.accessNodes;

      fixedNodes = {
        s-router-upstream-selector.role = "upstream-selector";
        s-router-policy.role = "policy";
        s-router-downstream-selector.role = "downstream-selector";
      };

      links =
        builtins.concatMap (core: [ [ core "s-router-upstream-selector" ] ]) coreNames
        ++ [
          [ "s-router-upstream-selector" "s-router-policy" ]
          [ "s-router-policy" "s-router-downstream-selector" ]
        ]
        ++ map (access: [ "s-router-downstream-selector" access ]) tenancy.accessNames;

      intent = {
        ${enterprise}.${site} = {
          pools = {
            p2p = {
              ipv4 = "10.10.0.0/24";
              ipv6 = "fd42:dead:beef:1000::/118";
            };
            loopback = {
              ipv4 = "10.19.0.0/24";
              ipv6 = "fd42:dead:beef:1900::/118";
            };
          };

          ownership = {
            prefixes = tenancy.prefixes;
            endpoints = dns.endpoints ++ publicFragment.endpoints ++ extraEndpoints;
          };

          communicationContract = {
            relations =
              [
                (relation.allowTenantsToExternal {
                  inherit tenants;
                  scope = builtins.head uplinkNames;
                })
              ]
              ++ dns.relations
              ++ publicFragment.relations
              ++ extraRelations;
            services = dns.services ++ publicFragment.services ++ extraServices;
            trafficTypes =
              dns.trafficTypes
              ++ bgp.intent.trafficTypes
              ++ publicFragment.trafficTypes
              ++ extraTrafficTypes;
          };

          topology = {
            inherit links;
            nodes = fixedNodes // coreNodes // accessNodes;
          };
        };
      };

      compiled = compiler.compile intent;

      forwarding = forwardingModel.buildFromCompilerInputs {
        input = compiled;
      };

      forwardingSite = forwarding.enterprise.${enterprise}.site.${site};

      bridgeFor = link: "br-lab-${link}";
      uplinkBridge = uplink: "br-uplink-${uplink}";

      portsFor = nodeName: node:
        let
          p2p = lib.mapAttrs' (
            interfaceName: interface:
            lib.nameValuePair interfaceName {
              adapterName = "adp-${enterprise}-${site}-${nodeName}-${interfaceName}";
              attach = {
                bridge = bridgeFor interface.link;
                kind = "bridge";
              };
              link = interface.link;
            }
          ) (lib.filterAttrs (_name: interface: (interface.kind or null) == "p2p") node.interfaces);

          external = lib.mapAttrs' (
            uplink: _:
            lib.nameValuePair uplink {
              attach = {
                bridge = uplinkBridge uplink;
                kind = "bridge";
              };
              external = true;
              uplink = uplink;
            }
          ) (node.uplinks or { });

          all = p2p // external;
          names = lib.attrNames all;
        in
        lib.listToAttrs (
          lib.imap0 (
            index: interfaceName:
            lib.nameValuePair interfaceName (
              all.${interfaceName}
              // {
                interface.name = "eth${toString (index + 1)}";
              }
            )
          ) names
        );

      portsByNode = lib.mapAttrs portsFor forwardingSite.nodes;

      nodesFor = lib.mapAttrs' (
        nodeName: node:
        let
          tenantInterfaces = lib.filterAttrs (
            _name: interface: (interface.kind or null) == "tenant"
          ) node.interfaces;
        in
        lib.nameValuePair "${enterprise}-${site}-${nodeName}" {
          advertisements = {
            dhcp4 = lib.mapAttrs' (
              interfaceName: _:
              lib.nameValuePair interfaceName {
                dnsServers = [ "router-self" ];
                domain = "lan.";
              }
            ) tenantInterfaces;
            ipv6Ra = lib.mapAttrs' (
              interfaceName: _:
              lib.nameValuePair interfaceName {
                dnssl = [ "lan." ];
                rdnss = [ "router-self" ];
              }
            ) tenantInterfaces;
          };
          services.dns = { };
          host = "lab-host";
          logicalNode = {
            inherit enterprise site;
            name = nodeName;
          };
          platform = "linux";
          ports = portsByNode.${nodeName};
        }
      ) forwardingSite.nodes;

      allPorts = builtins.concatLists (map lib.attrValues (lib.attrValues portsByNode));
      bridgeNames = lib.unique (
        map (port: port.attach.bridge) (
          builtins.filter (port: !(port.external or false)) allPorts
        )
      );

      hostUplinks = builtins.listToAttrs (
        lib.imap0 (
          index: uplink:
          {
            name = "uplink${toString index}";
            value = lib.recursiveUpdate {
              bridge = uplinkBridge uplink;
              ipv4.method = "dhcp";
              ipv6.method = "slaac";
              parent = "eno${toString (index + 1)}";
              upstream = uplink;
            } (natConfig.hostUplink uplink);
          }
        ) uplinkNames
      );

      wanGroupToUplink = builtins.listToAttrs (
        map (
          coreName:
          let
            selected = forwardingSite.nodes.${coreName}.egressIntent.uplinks or [ ];
            uplink = if selected == [ ] then builtins.head uplinkNames else builtins.head selected;
          in
          {
            name = "${enterprise}::${site}::${coreName}";
            value = "uplink${toString (indexOf uplink uplinkNames)}";
          }
        ) coreNames
      );

      siteIntent = intent.${enterprise}.${site};

      endpointInventory = builtins.listToAttrs (
        lib.imap0 (
          index: endpoint:
          let
            # Endpoints in the same tenant share one prefix; the host part must
            # still be distinct or two services would receive the same address.
            tenantIndex = builtins.length (
              builtins.filter
                (previous: (previous.tenant or null) == (endpoint.tenant or null))
                (lib.take index siteIntent.ownership.endpoints)
            );
            prefix = lib.findFirst (
              item: (item.kind or null) == "tenant" && item.name == endpoint.tenant
            ) (builtins.head tenancy.prefixes) siteIntent.ownership.prefixes;
          in
          {
            name = endpoint.name;
            value = {
              ipv4 = [ (hostIpv4 prefix.ipv4 tenantIndex) ];
              ipv6 = [ (hostIpv6 prefix.ipv6 tenantIndex) ];
            };
          }
        ) siteIntent.ownership.endpoints
      );

      inventoryBase = {
        controlPlane.sites.${enterprise}.${site}.uplinks = builtins.listToAttrs (
          map (
            uplink:
            {
              name = uplink;
              value = {
                egress = {
                  mode = "static";
                  static.routes = {
                    ipv4 = [ ];
                    ipv6 = [ ];
                  };
                };
              };
            }
          ) uplinkNames
        );

        deployment.hosts.lab-host = {
          bridgeNetworks = builtins.listToAttrs (map (name: { inherit name; value = { }; }) bridgeNames);
          uplinks = hostUplinks;
          inherit wanGroupToUplink;
        };

        endpoints = endpointInventory;

        realization.nodes = nodesFor;
      };

      inventory = bgp.inventory {
        inherit enterprise site uplinkNames;
      } inventoryBase;
    in
    {
      inherit
        enterprise
        site
        tenants
        uplinkNames
        coreNames
        intent
        inventory
        compiled
        forwarding
        ;
      name = args.name or "lab";
      kind = "network-labs/lib/lab";
      inherit fs trace;
      references = { inherit fs trace; };
    };
}
