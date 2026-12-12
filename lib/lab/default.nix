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
  # The contract IDs are the three-digit FS-NNN rows from
  # network-codex-agent/GAMP/FS/README.md; FS-4 is not an FS row.
  fsPattern = "FS-[0-9][0-9][0-9]";
  tracePattern = "FS-[0-9][0-9][0-9]-HDS-[0-9][0-9][0-9]-SDS-[0-9][0-9][0-9]-SMS-[0-9][0-9][0-9](-[0-9A-Za-z][0-9A-Za-z-]*)?";

  validateScenarioRefs =
    args:
    let
      name = args.name or "unnamed";
      fs = args.fs or [ ];
      trace = args.trace or null;
      validFs = builtins.all (ref: builtins.match fsPattern ref != null) fs;
      traceBelongsToFs =
        trace == null
        || builtins.any
          (ref: builtins.substring 0 (builtins.stringLength ref + 1) trace == "${ref}-")
          fs;
      validTrace =
        trace == null
        || (builtins.match tracePattern trace != null && traceBelongsToFs);
    in
    if fs == [ ] then
      throw "lab scenario '${name}' must declare fs = [ \"FS-NNN\" ]"
    else if !validFs then
      throw "lab scenario '${name}' has an invalid FS reference"
    else if !validTrace then
      throw "lab scenario '${name}' has an invalid trace reference"
    else
      true;

  mkScenario =
    args:
    if validateScenarioRefs args then
      base.mk (
        args
        // {
          fs = args.fs or [ ];
          trace = args.trace or null;
        }
      )
    else
      throw "unreachable";

in
rec {
  scenario = args: mkScenario args;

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
