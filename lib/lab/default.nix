{ inputs, system, rootLockIdentity, networkLabsRevision }:
let
  lib = inputs.nixpkgs.lib;
  compiler = inputs.network-compiler.libBySystem.${system};
  forwardingModel = inputs.network-forwarding-model.libBySystem.${system};
  cpmLib = inputs.network-control-plane-model.libBySystem.${system};
  realization = inputs.network-realization-model.lib;

  base = import ./base.nix {
    inherit
      lib
      compiler
      forwardingModel
      ;
  };
in
rec {
  scenario = args: base.mk args;

  compile =
    scenario:
    let
      compiled = compiler.compile scenario.intent;
      forwarding = forwardingModel.buildFromCompilerInputs {
        input = compiled;
      };
      cpm = cpmLib.compileAndBuild {
        input = scenario.intent;
        inventory = scenario.inventory;
      };
      cpmModel = cpm.control_plane_model;
      digest = builtins.hashString "sha256" (builtins.toJSON cpmModel);
      bundle = realization.realize {
        input = {
          kind = "network-control-plane-artifact";
          artifactIdentity = digest;
          artifactDigest = digest;
          control_plane_model = cpmModel;
          provenance = {
            producer = "network-labs/lib/lab";
            source = "network-control-plane-model";
          };
        };
        requestScope = {
          kind = "complete-artifact";
          identity = scenario.name or "${scenario.enterprise}.${scenario.site}";
        };
        inherit rootLockIdentity;
        producerRevision = networkLabsRevision;
      };
    in
    scenario
    // {
      inherit
        compiled
        forwarding
        cpm
        bundle
        ;
      site = cpmModel.data.${scenario.enterprise}.${scenario.site};
    };

  build = args: compile (scenario args);
}
