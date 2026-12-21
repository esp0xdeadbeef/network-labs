{
  description = "Network lab examples";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    network-compiler.url = "github:esp0xdeadbeef/network-compiler";
    network-compiler.inputs.nixpkgs.follows = "nixpkgs";
    network-compiler.inputs.network-labs.follows = "";
    network-compiler.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";

    network-forwarding-model.url = "github:esp0xdeadbeef/network-forwarding-model";
    network-forwarding-model.inputs.nixpkgs.follows = "nixpkgs";
    network-forwarding-model.inputs.network-compiler.follows = "network-compiler";
    network-forwarding-model.inputs.network-labs.follows = "";
    network-forwarding-model.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";

    network-control-plane-model.url = "github:esp0xdeadbeef/network-control-plane-model";
    network-control-plane-model.inputs.nixpkgs.follows = "nixpkgs";
    network-control-plane-model.inputs.network-forwarding-model.follows = "network-forwarding-model";
    network-control-plane-model.inputs.network-labs.follows = "";
    network-control-plane-model.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";

    network-realization-schema.url = "github:esp0xdeadbeef/network-realization-schema";
    network-realization-schema.inputs.nixpkgs.follows = "nixpkgs";
    # THE BACK EDGE. The schema pins this repository (for its producer audit
    # tests), so the two flakes form a cycle that a lock can only express by
    # FORKING a duplicate snapshot unless every edge of the cycle is followed.
    # Without these two lines the fork came back with its own -- stale --
    # network-labs, and therefore its own stale schema revision:
    #
    #   network-realization-schema@730ca4f  (no warm store path carried it)
    #   error: unable to download '.../archive/730ca4f....tar.gz':
    #     Could not resolve host: github.com
    #
    # measured in the renderer matrix on 48 shards once the store was closed.
    # One node per repository, or the pin is not the pin.
    network-realization-schema.inputs.network-labs.follows = "";
    network-realization-schema.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";
    network-realization-schema.inputs.network-control-plane-model.follows = "network-control-plane-model";

    network-realization-model.url = "github:esp0xdeadbeef/network-realization-model";
    network-realization-model.inputs.nixpkgs.follows = "nixpkgs";
    network-realization-model.inputs.network-realization-schema.follows = "network-realization-schema";
    # Same cycle, same fix: the model also pins this repository.
    network-realization-model.inputs.network-labs.follows = "";
    network-realization-model.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";
    network-realization-model.inputs.network-control-plane-model.follows = "network-control-plane-model";

    nixos-network-compiler.url = "github:esp0xdeadbeef/nixos-network-compiler";
    nixos-network-compiler.inputs.nixpkgs.follows = "nixpkgs";
    nixos-network-compiler.inputs.network-labs.follows = "";
    nixos-network-compiler.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";

    network-renderer-nixos.url = "github:esp0xdeadbeef/network-renderer-nixos";
    network-renderer-nixos.inputs.nixpkgs.follows = "nixpkgs";
    network-renderer-nixos.inputs.nixos-network-compiler.follows = "nixos-network-compiler";
    network-renderer-nixos.inputs.network-realization-model.follows = "network-realization-model";
    network-renderer-nixos.inputs.network-control-plane-model.follows = "network-control-plane-model";
    network-renderer-nixos.inputs.network-forwarding-model.follows = "network-forwarding-model";
    network-renderer-nixos.inputs.network-labs.follows = "";
    network-renderer-nixos.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";

    network-renderer-containerlab-linux-backend.url = "github:esp0xdeadbeef/network-renderer-containerlab-linux-backend";
    network-renderer-containerlab-linux-backend.inputs.nixpkgs.follows = "nixpkgs";
    network-renderer-containerlab-linux-backend.inputs.network-realization-model.follows = "network-realization-model";
    # NO overrides for inputs this flake does not declare. The renderer dropped
    # `network-compiler` and `network-forwarding-model` (it reaches both through
    # the control-plane model now), and the leftover overrides made every
    # evaluation print:
    #
    #   warning: input 'network-renderer-containerlab-linux-backend' has an
    #     override for a non-existent input 'network-compiler'
    #
    # A `follows` that names nothing is dead weight: it cannot unify a node it
    # does not point at, so it silently stopped doing its job while looking like
    # it still did.
    network-renderer-containerlab-linux-backend.inputs.network-control-plane-model.follows = "network-control-plane-model";
    network-renderer-containerlab-linux-backend.inputs.network-labs.follows = "";
    network-renderer-containerlab-linux-backend.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";

    network-renderer-access-endpoint-nixos.url = "github:esp0xdeadbeef/network-renderer-access-endpoint-nixos";
    network-renderer-access-endpoint-nixos.inputs.nixpkgs.follows = "nixpkgs";
    network-renderer-access-endpoint-nixos.inputs.network-realization-model.follows = "network-realization-model";
    network-renderer-access-endpoint-nixos.inputs.network-control-plane-model.follows = "network-control-plane-model";
    network-renderer-access-endpoint-nixos.inputs.network-labs.follows = "";
    network-renderer-access-endpoint-nixos.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";

    network-renderer-wireguard.url = "github:esp0xdeadbeef/network-renderer-wireguard";
    network-renderer-wireguard.inputs.nixpkgs.follows = "nixpkgs";
    network-renderer-wireguard.inputs.network-realization-model.follows = "network-realization-model";
    network-renderer-wireguard.inputs.network-control-plane-model.follows = "network-control-plane-model";

    network-renderer-nebula.url = "github:esp0xdeadbeef/network-renderer-nebula";
    network-renderer-nebula.inputs.nixpkgs.follows = "nixpkgs";
    network-renderer-nebula.inputs.network-realization-model.follows = "network-realization-model";
    network-renderer-nebula.inputs.network-control-plane-model.follows = "network-control-plane-model";
    network-renderer-nebula.inputs.network-labs.follows = "";
    network-renderer-nebula.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";

    network-renderer-openconfig.url = "github:esp0xdeadbeef/network-renderer-openconfig";
    network-renderer-openconfig.inputs.nixpkgs.follows = "nixpkgs";
    network-renderer-openconfig.inputs.network-realization-model.follows = "network-realization-model";
    network-renderer-openconfig.inputs.network-realization-schema.follows = "network-realization-schema";
    network-renderer-openconfig.inputs.network-control-plane-model.follows = "network-control-plane-model";
    network-renderer-openconfig.inputs.network-labs.follows = "";
    network-renderer-openconfig.inputs.network-labs.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      ...
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;

      examplesDir = ./examples;
      entries = builtins.readDir examplesDir;
      exampleNames = builtins.filter (name: entries.${name} == "directory") (builtins.attrNames entries);

      mkLab =
        name:
        let
          base = examplesDir + "/${name}";
        in
        {
          path = base;
          intent = base + "/intent.nix";
          inventory =
            if builtins.pathExists (base + "/inventory-nixos.nix") then
              base + "/inventory-nixos.nix"
            else if builtins.pathExists (base + "/inventory.nix") then
              base + "/inventory.nix"
            else
              null;
        };

      labs = builtins.listToAttrs (
        map (name: {
          name = name;
          value = mkLab name;
        }) exampleNames
      );

      rootLockIdentity = builtins.hashString "sha256" (builtins.readFile ./flake.lock);
      networkLabsRevision = self.rev or self.dirtyRev or "uncommitted";
    in
    {
      devShells = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            name = "network-tests";
            packages = [
              pkgs.git
              pkgs.jq
              pkgs.openssh
              pkgs.python3
              pkgs.ripgrep
              pkgs.zstd
              pkgs.sops
              pkgs.age
            ];
          };
        }
      );

      inherit labs;

      libBySystem = forAllSystems (system: {
        lab = import ./lib/lab {
          inherit
            inputs
            system
            rootLockIdentity
            networkLabsRevision
            ;
        };
      });

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
