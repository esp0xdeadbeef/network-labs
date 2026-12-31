# Shared non-layer-owned flake boilerplate for network-* repositories
# (FS-166/FS-981). Import through the pinned network-labs flake input:
#   fragment = import "${network-labs}/shared/flake-fragment.nix" { inherit (nixpkgs) lib; };
{ lib }:
let
  systems = [
    "x86_64-linux"
    "aarch64-linux"
  ];
  testPackages = pkgs: with pkgs; [
    git
    jq
    openssh
    python3
    ripgrep
    zstd
  ];
in
{
  inherit systems;
  forAllSystems = nixpkgs: f: lib.genAttrs systems (system: f system);
  forAllSystemsWithPkgs =
    nixpkgs: f:
    lib.genAttrs systems (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
      in
      f {
        inherit system pkgs;
        lib = pkgs.lib;
      }
    );
  mkTestShell =
    pkgs: extraPackages:
    pkgs.mkShell {
      name = "network-tests";
      packages = testPackages pkgs ++ extraPackages;
    };
}
