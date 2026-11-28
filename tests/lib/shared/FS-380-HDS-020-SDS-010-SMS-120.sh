#!/usr/bin/env bash
# GAMP-ID: FS-380-HDS-020-SDS-010-SMS-120
# GAMP-SCOPE: active-lab mini SMT; prod-like IPv4 client egress over VLAN4; not HAT/SAT evidence
set -euo pipefail

# Resolve through a symlink: a shared case is reached from a sibling
# repository, and the symlink target owns the GAMP fixtures.
qw_resolved_self="$(readlink -f "${BASH_SOURCE[0]}")"
repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${qw_resolved_self}")" rev-parse --show-toplevel)}"
trace_id="FS-380-HDS-020-SDS-010-SMS-120"
client_dns_relation_id="${trace_id}__prod-like-client-to-access-dns"
dns_vlan4_relation_id="${trace_id}__prod-like-access-dns-to-vlan4"
internet_relation_id="${trace_id}__prod-like-client-to-vlan4-internet"
row_root="${repo_root}/GAMP/SMT/${trace_id}"
manifest_file="${repo_root}/GAMP/SMT/mini-smt/tests.nix"
mini_file="${repo_root}/GAMP/SMT/mini-smt/default.nix"

fail() {
  echo "FAIL ${trace_id} prod-like-vlan4-client-egress: $*" >&2
  exit 1
}

[[ -f "${row_root}/intent.nix" ]] || fail "missing row intent"
[[ -f "${row_root}/intent-test-clients.nix" ]] || fail "missing row test-client endpoint CPM source"

nix eval --impure --expr "
let
  manifest = import ${manifest_file};
  mini = import ${mini_file};
  row = manifest.tests.\"${trace_id}\";
  lab = mini.labs.\"${trace_id}\";
  rowDefault = import ${row_root}/default.nix;
  smsDefault = import ${repo_root}/GAMP/SMS/${trace_id}/default.nix;
  intent = import ${row_root}/intent.nix;
  inventoryNixos = import ${row_root}/inventory-nixos.nix;
  inventoryClab = import ${row_root}/inventory-clab.nix;
  inventoryClients = import ${row_root}/inventory-test-clients.nix;
  intentClients = import ${row_root}/intent-test-clients.nix;
  site = intent.\"mini-smt\".\"${trace_id}\";
  require = cond: msg: if cond then true else throw msg;
  expectedTargets = [
    \"access-vlan2\"
    \"core\"
    \"downstream-selector\"
    \"policy\"
    \"upstream-selector\"
  ];
  expectedPath = [
    \"access-vlan2\"
    \"downstream-selector\"
    \"policy\"
    \"upstream-selector\"
    \"core\"
  ];
  expectedRelationIds = [
    \"${client_dns_relation_id}\"
    \"${dns_vlan4_relation_id}\"
    \"${internet_relation_id}\"
  ];
  findOne = what: pred: values:
    let matches = builtins.filter pred values;
    in if builtins.length matches == 1 then builtins.head matches else throw (\"expected exactly one \" + what);
  trafficTypeByName = name:
    findOne (\"traffic type \" + name) (trafficType: trafficType.name == name) site.communicationContract.trafficTypes;
  relationById = id:
    findOne (\"relation \" + id) (relation: relation.id == id) site.communicationContract.relations;
  serviceByName = name:
    findOne (\"service \" + name) (service: service.name == name) site.communicationContract.services;
  ipv4Traffic = trafficTypeByName \"ipv4-any\";
  dnsTraffic = trafficTypeByName \"dns\";
  clientDnsRelation = relationById \"${client_dns_relation_id}\";
  dnsVlan4Relation = relationById \"${dns_vlan4_relation_id}\";
  internetRelation = relationById \"${internet_relation_id}\";
  accessDnsService = serviceByName \"access-dns\";
  accessDnsEndpoint = findOne \"ownership service endpoint access-dns\" (endpoint: endpoint.name == \"access-dns\") (site.ownership.endpoints or [ ]);
  clientEndpoint =
    intentClients.control_plane_model.data.\"mini-smt\".\"${trace_id}\".endpointAssignment.\"prod-like-vlan4-client01\";
  clabClientEndpoint =
    intentClients.control_plane_model.data.\"mini-smt\".\"${trace_id}\".endpointAssignment.\"prod-like-vlan4-clab-client01\";
  vlan4Ok = uplink:
    uplink.mode == \"vlan\"
    && uplink.parent == \"eth0\"
    && uplink.vlan == 4
    && uplink.bridge == \"internet-vlan4\"
    && uplink.ipv4.enable == true
    && uplink.ipv4.dhcp == true
    && uplink.ipv4.method == \"dhcp\";
  clientBridgeOk = host:
    host.bridgeNetworks.client.mode == \"vlan\"
    && host.bridgeNetworks.client.parent == \"eth0\"
    && host.bridgeNetworks.client.vlan == 302;
  clabClientBridgeOk = host:
    host.bridgeNetworks.\"client-clab\".mode == \"vlan\"
    && host.bridgeNetworks.\"client-clab\".parent == \"eth0\"
    && host.bridgeNetworks.\"client-clab\".vlan == 303;
  managementUplinkOk = host:
    host.uplinks.management.mode == \"vlan\"
    && host.uplinks.management.parent == \"eth0\"
    && host.uplinks.management.vlan == 2
    && host.uplinks.management.bridge == \"vlan2\"
    && host.uplinks.management.ipv4.enable == true
    && host.uplinks.management.ipv4.dhcp == true
    && host.uplinks.management.ipv4.method == \"dhcp\"
    && host.uplinks.management.ipv6.enable == false
    && host.uplinks.management.ipv6.acceptRA == false;
  accessPortOk = expectedBridge: inventory:
    let port = inventory.realization.nodes.\"mini-smt-${trace_id}-access-vlan2\".ports.tenant-client;
    in port.attach.kind == \"bridge\" && port.attach.bridge == expectedBridge && port.interface.name == \"lan2\";
  accessDnsOk = inventory:
    let
      node = inventory.realization.nodes.\"mini-smt-${trace_id}-access-vlan2\";
      dns = node.services.dns;
    in
    inventory.endpoints.access-dns.ipv4 == [ \"10.38.120.1\" ]
    && dns.forwarders == [ \"1.1.1.1\" \"9.9.9.9\" ]
    && dns.outgoingInterfaces == [ \"10.38.120.1\" ]
    && dns.roles.recursion.outgoingInterfaces == [ \"10.38.120.1\" ];
in
  require (row.traceId == \"${trace_id}\" && rowDefault.traceId == \"${trace_id}\")
    \"manifest and row default must carry the full SMS trace\"
  && require (!(row ? script) && !(row ? liveScript))
    \"manifest must derive the canonical entrypoint from trace and evidence boundary\"
  && require (row.maxRuntimeTargets == 5 && lab.maxRuntimeTargets == 5)
    \"prod-like VLAN4 row must keep the five-node router runtime cap\"
  && require (builtins.attrNames lab.runtimeTargets == expectedTargets)
    \"prod-like VLAN4 row must declare access-vlan2/downstream/policy/upstream/core targets\"
  && require (row.source.expectedRelationIds == expectedRelationIds && rowDefault.source.expectedRelationIds == expectedRelationIds && lab.source.expectedRelationIds == expectedRelationIds)
    \"manifest, row default, and mini row must carry the exact prod-like relation ids\"
  && require (builtins.map (relation: relation.id) site.communicationContract.relations == expectedRelationIds)
    \"row relations must keep full-trace ids in declared order\"
  && require (clientDnsRelation.from == { kind = \"tenant\"; name = \"client\"; } && clientDnsRelation.to == { kind = \"service\"; name = \"access-dns\"; } && clientDnsRelation.trafficType == \"dns\")
    \"row must model client access to the access DNS service\"
  && require (dnsVlan4Relation.from == { kind = \"service\"; name = \"access-dns\"; } && dnsVlan4Relation.to.kind == \"external\" && dnsVlan4Relation.to.scope == \"core\" && !(dnsVlan4Relation.to ? uplinks) && dnsVlan4Relation.trafficType == \"dns\")
    \"row must model access DNS service egress to VLAN4 through the core exit\"
  && require (internetRelation.id == \"${internet_relation_id}\" && internetRelation.trafficType == \"ipv4-any\")
    \"row relation must be IPv4-only and full-trace identified\"
  && require (internetRelation.to.kind == \"external\" && !(internetRelation.to ? uplinks) && builtins.elem \"internet-vlan4\" site.topology.nodes.\"access-vlan2\".selects)
    \"row internet relation must target the VLAN4 upstream only\"
  && require (accessDnsService == { name = \"access-dns\"; providers = [ \"access-dns\" ]; trafficType = \"dns\"; })
    \"row must declare the access DNS service provider explicitly\"
  && require (accessDnsEndpoint == { kind = \"host\"; name = \"access-dns\"; tenant = \"client\"; ipv4 = [ \"10.38.120.1\" ]; ipv6 = [ \"fd42:380:120::1\" ]; })
    \"row must bind the access DNS service provider to an explicit host/listener ownership endpoint\"
  && require (dnsTraffic.match == [
    { family = \"ipv4\"; proto = \"udp\"; dports = [ 53 ]; }
    { family = \"ipv4\"; proto = \"tcp\"; dports = [ 53 ]; }
  ])
    \"row DNS traffic type must be IPv4 UDP/TCP 53 only\"
  && require (ipv4Traffic.match == [ { family = \"ipv4\"; proto = \"any\"; } ])
    \"row traffic type must be IPv4-only\"
  && require (builtins.length site.ownership.prefixes == 1
    && (let prefix = builtins.head site.ownership.prefixes;
        in prefix.kind == \"tenant\"
           && prefix.name == \"client\"
           && prefix.ipv4 == \"10.38.120.0/24\"
           && prefix.ipv6 == \"fd42:380:120::/64\"))
    \"row must use lab-only client tenant prefixes, not the prod LAN CIDR\"
  && require ((builtins.attrNames site.topology.nodes) == expectedTargets)
    \"row topology nodes must match the prod-like five-node chain\"
  && require (site.topology.links == [
    [ \"access-vlan2\" \"downstream-selector\" ]
    [ \"downstream-selector\" \"policy\" ]
    [ \"policy\" \"upstream-selector\" ]
    [ \"upstream-selector\" \"core\" ]
  ])
    \"row topology links must match the prod-like routed chain\"
  && require (lab.clientEndpoint.name == \"prod-like-vlan4-client01\")
    \"mini row must name the real s-router-test-clients endpoint\"
  && require (lab.clientEndpoint.address4 == \"10.38.120.10\" && lab.clientEndpoint.gateway4 == \"10.38.120.1\")
    \"mini row endpoint must be static behind access-vlan2\"
  && require (lab.clientEndpoint.host == \"s-router-test-clients\" && lab.clientEndpoint.bridge == \"client\")
    \"mini row endpoint must run on s-router-test-clients and attach to client bridge\"
  && require (clientBridgeOk inventoryNixos.deploymentHosts.s-router-nixos)
    \"NixOS router host must expose shared VLAN302 client bridge\"
  && require (clabClientBridgeOk inventoryClab.deploymentHosts.s-router-clab)
    \"CLAB host must expose isolated VLAN303 client-clab bridge\"
  && require (clientBridgeOk inventoryClients.deploymentHosts.s-router-test-clients)
    \"test-client host must expose shared VLAN302 client bridge\"
  && require (clabClientBridgeOk inventoryClients.deploymentHosts.s-router-test-clients)
    \"test-client host must expose isolated VLAN303 client-clab bridge for CLAB\"
  && require (managementUplinkOk inventoryClients.deploymentHosts.s-router-test-clients)
    \"test-client inventory must expose management VLAN2 as CPM host uplink source\"
  && require (managementUplinkOk intentClients.control_plane_model.deployment.hosts.s-router-test-clients)
    \"test-client endpoint CPM source must carry management VLAN2 host uplink\"
  && require (vlan4Ok inventoryNixos.deploymentHosts.s-router-nixos.uplinks.internet-vlan4)
    \"NixOS router host must expose VLAN4 DHCP upstream\"
  && require (vlan4Ok inventoryClab.deploymentHosts.s-router-clab.uplinks.internet-vlan4)
    \"CLAB host must expose VLAN4 DHCP upstream\"
  && require (accessPortOk \"client\" inventoryNixos)
    \"NixOS access-vlan2 tenant port must attach to the shared client bridge\"
  && require (accessPortOk \"client-clab\" inventoryClab)
    \"CLAB access-vlan2 tenant port must attach to the isolated client-clab bridge\"
  && require (accessDnsOk inventoryNixos)
    \"NixOS access-vlan2 must carry explicit IPv4 DNS forwarder/source authority\"
  && require (accessDnsOk inventoryClab)
    \"CLAB access-vlan2 must carry explicit IPv4 DNS forwarder/source authority\"
  && require (clientEndpoint.bridge == \"client\" && clientEndpoint.mode == \"static\")
    \"test-client endpoint must attach to the shared client bridge as a static endpoint\"
  && require (clientEndpoint.static.address == \"10.38.120.10\" && clientEndpoint.static.gateway4 == \"10.38.120.1\" && clientEndpoint.static.prefixLength == 24)
    \"test-client endpoint must carry explicit IPv4 address, prefix, and gateway\"
  && require (clabClientEndpoint.bridge == \"client-clab\" && clabClientEndpoint.mode == \"static\")
    \"CLAB test-client endpoint must attach to the isolated client-clab bridge as a static endpoint\"
  && require (clabClientEndpoint.static.address == \"10.38.120.10\" && clabClientEndpoint.static.gateway4 == \"10.38.120.1\" && clabClientEndpoint.static.prefixLength == 24)
    \"CLAB test-client endpoint must carry explicit IPv4 address, prefix, and gateway\"
  && require (smsDefault.titleSlug == \"prod-like-vlan4-client-egress\")
    \"SMS template must identify the prod-like VLAN4 egress row\"
  && require (lab.expectedPath == expectedPath)
    \"mini row must preserve the expected prod-like path\"
" >/dev/null || fail "source contract failed"

tmp_dir="$(mktemp -d "${TMPDIR:-/var/tmp}/${trace_id}.XXXXXX")"
trap 'rm -rf "${tmp_dir}"' EXIT
ln -s "${repo_root}/GAMP" "${tmp_dir}/GAMP"

NETWORK_LABS_CURRENT_LAB_DIR="${tmp_dir}/current-lab" \
  bash "${repo_root}/scripts/select-current-lab.sh" SMT "${trace_id}" >/dev/null

# CPM nix run + jq validation removed per FS-985-HDS-010-SDS-010-SMS-020 (repo-local test boundary).
# CPM output validation belongs in network-control-plane-model/tests/.

nix eval --json --impure --expr "
let
  intentClients = import ${tmp_dir}/current-lab/intent-s-router-test-clients.nix;
  inventoryClients = import ${tmp_dir}/current-lab/inventory-test-clients.nix;
in
{
  endpoint = intentClients.control_plane_model.data.\"mini-smt\".\"${trace_id}\".endpointAssignment.\"prod-like-vlan4-client01\";
  clabEndpoint = intentClients.control_plane_model.data.\"mini-smt\".\"${trace_id}\".endpointAssignment.\"prod-like-vlan4-clab-client01\";
  host = intentClients.control_plane_model.deployment.hosts.s-router-test-clients;
  inventoryHost = inventoryClients.deploymentHosts.s-router-test-clients;
}
" | jq -e '
  .endpoint.bridge == "client"
  and .endpoint.mode == "static"
  and .endpoint.static.address == "10.38.120.10"
  and .endpoint.static.gateway4 == "10.38.120.1"
  and .endpoint.static.prefixLength == 24
  and .clabEndpoint.bridge == "client-clab"
  and .clabEndpoint.mode == "static"
  and .clabEndpoint.static.address == "10.38.120.10"
  and .clabEndpoint.static.gateway4 == "10.38.120.1"
  and .clabEndpoint.static.prefixLength == 24
  and .host.bridgeNetworks.client.mode == "vlan"
  and .host.bridgeNetworks.client.vlan == 302
  and .host.bridgeNetworks."client-clab".mode == "vlan"
  and .host.bridgeNetworks."client-clab".vlan == 303
  and .inventoryHost.uplinks.management.vlan == 2
' >/dev/null || fail "test-client endpoint current-lab artifact failed"

echo "PASS ${trace_id} prod-like-vlan4-client-egress"
