{ inputs, system, rootLockIdentity, networkLabsRevision }:
let
  lib = inputs.nixpkgs.lib;
  compiler = inputs.network-compiler.libBySystem.${system};
  forwardingModel = inputs.network-forwarding-model.libBySystem.${system};
  cpmLib = inputs.network-control-plane-model.libBySystem.${system};
  realization = inputs.network-realization-model.lib;

  base = import ./base.nix {
    inherit lib compiler forwardingModel;
  };

  fsPattern = "FS-[0-9][0-9][0-9]";

  validateScenarioRefs =
    args:
    let
      name = args.name or "unnamed";
      fs = args.fs or [ ];
      validFs = fs != [ ] && builtins.all (ref: builtins.match fsPattern ref != null) fs;
    in
    if fs == [ ] then
      throw "lab scenario '${name}' must declare fs = [ \"FS-NNN\" ]"
    else if !validFs then
      throw "lab scenario '${name}' has an invalid FS reference"
    else
      true;

  mkScenario =
    args:
    if validateScenarioRefs args then
      base.mk (args // { fs = args.fs or [ ]; })
    else
      throw "unreachable";
in
rec {
  scenario = args: mkScenario args;

  compile =
    scenario:
    let
      compiled = compiler.compile scenario.intent;
      forwarding = forwardingModel.buildFromCompilerInputs { input = compiled; };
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
      inherit compiled forwarding cpm bundle;
      site = cpmModel.data.${scenario.enterprise}.${scenario.site};
    };

  build = args: compile (scenario args);
}
