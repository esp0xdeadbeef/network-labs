{
  inputs,
  system,
  rootLockIdentity,
  networkLabsRevision,
  controlledDocumentLanguageContract,
}:

let
  schema = inputs.network-realization-schema.lib;
  realization = inputs.network-realization-model.lib;

  replacementContract = "network-control-plane-artifact/v1";
  firstActiveBoundary = "network-realization-model";
  skipReason = "FS-166 controlled replacement-artifact construction scenario";

  stageDefinitions = [
    {
      flake = inputs.network-compiler;
      api = inputs.network-compiler.libBySystem.${system}.controlledSkip;
    }
    {
      flake = inputs.network-forwarding-model;
      api = inputs.network-forwarding-model.libBySystem.${system}.controlledSkip;
    }
    {
      flake = inputs.network-control-plane-model;
      api = inputs.network-control-plane-model.libBySystem.${system}.controlledSkip;
    }
  ];

  rendererDefinitions = {
    nixos = {
      repository = "network-renderer-nixos";
      validate = inputs.network-renderer-nixos.libBySystem.${system}.renderer.canonical.validateInput;
    };
    access-endpoint-nixos = {
      repository = "network-renderer-access-endpoint-nixos";
      validate =
        inputs.network-renderer-access-endpoint-nixos.libBySystem.${system}.renderer.canonical.validateInput;
    };
    clab = {
      repository = "network-renderer-containerlab-linux-backend";
      validate = inputs.network-renderer-containerlab-linux-backend.lib.renderer.canonical.validateInput;
    };
    wireguard = {
      repository = "network-renderer-wireguard";
      validate = inputs.network-renderer-wireguard.libBySystem.${system}.renderer.canonical.validateInput;
    };
    nebula = {
      repository = "network-renderer-nebula";
      validate = inputs.network-renderer-nebula.libBySystem.${system}.renderer.canonical.validateInput;
    };
    openconfig = {
      repository = "network-renderer-openconfig";
      validate =
        inputs.network-renderer-openconfig.libBySystem.${system}.renderer.canonical.validateInput;
    };
  };

  # FS-310-HDS-040-SDS-010-SMS-100: a renderer input is a validated bundle's
  # canonical collections. `network-realization-model` still returns the historical
  # `semanticModel` / `controlPlaneEnvelope` / `semanticArtifact` attributes, but they
  # throw by design -- they used to hand a renderer the plain control-plane model the
  # bundle wraps, which is upstream authority, not a renderer input.
  #
  # A blanket `builtins.deepSeq <rendererInput>` forces EVERY attribute, including
  # those three, so it trips the withdrawal throw instead of proving the input is
  # valid. Force the canonical-only surface the scheme consumes, and assert the
  # withdrawn handles still throw so the boundary stays under test.
  rendererInputConsumedFields = [
    "bindingValidation"
    "bundleValidation"
    "canonical"
    "expectedTarget"
    "rendererInput"
    "structuralView"
    "bundleIdentity"
    "bindingIdentity"
    "validatedPlatformBinding"
    "requestScope"
  ];
  withdrawnRendererInputFields = [
    "semanticModel"
    "controlPlaneEnvelope"
    "semanticArtifact"
  ];

  # Force a renderer input's canonical-only surface, then prove that reading the
  # plain-model handles still throws. Returns the enforced `true` so a caller can put
  # the result straight in a `deepSeq` list: the point is what this function forces,
  # not the value it hands back.
  #
  # NB: this must NOT return `rendererInput`. `deepSeq` forces every attribute of its
  # second argument and every element of a list it is given, so a caller's
  # `deepSeq [ (forceRendererInput x) ] ...` would deep-force the returned attrset and
  # reach `semanticModel`/`controlPlaneEnvelope`/`semanticArtifact` -- the exact
  # blanket force this helper replaces. Returning `true` keeps the caller's deepSeq on
  # the sentinel while the renderer input itself is forced only field by field here.
  #
  # NB also: the final `deepSeq ... true` must not be `deepSeq ... rendererInput` for
  # the same reason.
  forceRendererInput =
    rendererInput:
    builtins.deepSeq (
      [
        (builtins.deepSeq (map (name: rendererInput.${name}) rendererInputConsumedFields) true)
      ]
      ++ map (
        name:
        assert !(builtins.tryEval (builtins.deepSeq rendererInput.${name} true)).success;
        name
      ) withdrawnRendererInputFields
    ) true;

  mkReplacementArtifact =
    traceId: siteData:
    let
      controlPlaneModel = {
        meta = {
          inherit traceId;
          sourceContract = replacementContract;
        };
        data.acme.lab = {
          enterprise = "acme";
          siteName = "acme.lab";
        }
        // siteData;
      };
      artifactDigest = builtins.hashString "sha256" (builtins.toJSON controlPlaneModel);
    in
    {
      kind = "network-control-plane-artifact";
      artifactIdentity = artifactDigest;
      inherit artifactDigest;
      control_plane_model = controlPlaneModel;
      provenance = {
        producer = "network-labs/packages.validation-scheme";
        inherit traceId;
        contract = replacementContract;
        declaredFirstActiveBoundary = firstActiveBoundary;
      };
    };

  mkRuntimeTarget =
    name: role: extra:
    {
      logicalNode = {
        enterprise = "acme";
        site = "lab";
        inherit name;
      };
      inherit role;
      routingMode = "static";
    }
    // extra;

  mkPointToPointTarget =
    {
      name,
      address4,
      address6,
      peer4 ? null,
      peer6 ? null,
    }:
    mkRuntimeTarget name "core" {
      effectiveRuntimeRealization.interfaces.edge-a-b = {
        sourceKind = "p2p";
        addr4 = address4;
        addr6 = address6;
        backingRef = {
          kind = "logical-link";
          id = "edge-a-b";
        };
      }
      // (
        if peer4 == null || peer6 == null then
          { }
        else
          {
            peer = {
              ipv4 = peer4;
              ipv6 = peer6;
            };
          }
      );
    };

  pointToPointAdjacency = {
    name = "edge-a-b";
    link = "edge-a-b";
    kind = "p2p";
    endpoints = [
      { unit = "edge-a"; }
      { unit = "edge-b"; }
    ];
  };

  mkScenario =
    traceId: definition:
    builtins.removeAttrs definition [ "siteData" ]
    // {
      sourceArtifact = mkReplacementArtifact traceId definition.siteData;
    };

  scenarioDefinitions = {
    "FS-166-HDS-010-SDS-010-SMS-901" = mkScenario "FS-166-HDS-010-SDS-010-SMS-901" {
      target = "nixos";
      deploymentHost = "s-router-nixos";
      expectedRuntimeTargets = 1;
      expectedTargetNames = [ "poc-router" ];
      interfaceBindings = { };
      secretBindings = { };
      siteData.runtimeTargets.poc-router = mkRuntimeTarget "poc-router" "access" { };
    };
    "FS-166-HDS-010-SDS-010-SMS-902" = mkScenario "FS-166-HDS-010-SDS-010-SMS-902" {
      target = "nixos";
      deploymentHost = "s-router-nixos";
      expectedRuntimeTargets = 2;
      expectedTargetNames = [
        "edge-a"
        "edge-b"
      ];
      interfaceBindings = {
        edge-a.edge-a-b.runtimeName = "eth1";
        edge-b.edge-a-b.runtimeName = "eth1";
      };
      secretBindings = { };
      siteData = {
        runtimeTargets = {
          edge-a = mkPointToPointTarget {
            name = "edge-a";
            address4 = "10.200.0.0/31";
            address6 = "fd42:200::/127";
            peer4 = "10.200.0.1";
            peer6 = "fd42:200::1";
          };
          edge-b = mkPointToPointTarget {
            name = "edge-b";
            address4 = "10.200.0.1/31";
            address6 = "fd42:200::1/127";
            peer4 = "10.200.0.0";
            peer6 = "fd42:200::";
          };
        };
        transit.adjacencies = [ pointToPointAdjacency ];
      };
    };
    "FS-166-HDS-010-SDS-010-SMS-903" = mkScenario "FS-166-HDS-010-SDS-010-SMS-903" {
      target = "access-endpoint-nixos";
      deploymentHost = "s-router-test-clients";
      expectedRuntimeTargets = 1;
      expectedTargetNames = [ "poc-client" ];
      interfaceBindings.poc-client.runtimeName = "eth1";
      secretBindings = { };
      siteData.endpointAssignment.poc-client = {
        name = "poc-client";
        tenant = "client";
        mode = "static";
        static = {
          address = "10.201.0.10";
          address6 = "fd42:201::10";
          prefixLength = 24;
          prefixLength6 = 64;
          gateway4 = "10.201.0.1";
          gateway6 = "fd42:201::1";
        };
      };
    };
    "FS-166-HDS-010-SDS-010-SMS-904" = mkScenario "FS-166-HDS-010-SDS-010-SMS-904" {
      target = "clab";
      deploymentHost = "s-router-clab";
      expectedRuntimeTargets = 2;
      expectedTargetNames = [
        "edge-a"
        "edge-b"
      ];
      interfaceBindings = {
        edge-a.edge-a-b.runtimeName = "eth1";
        edge-b.edge-a-b.runtimeName = "eth1";
      };
      secretBindings = { };
      siteData = {
        runtimeTargets = {
          edge-a = mkPointToPointTarget {
            name = "edge-a";
            address4 = "10.204.0.0/31";
            address6 = "fd42:204::/127";
          };
          edge-b = mkPointToPointTarget {
            name = "edge-b";
            address4 = "10.204.0.1/31";
            address6 = "fd42:204::1/127";
          };
        };
        transit.adjacencies = [ pointToPointAdjacency ];
      };
    };
    "FS-166-HDS-010-SDS-010-SMS-905" = mkScenario "FS-166-HDS-010-SDS-010-SMS-905" {
      target = "wireguard";
      deploymentHost = "s-router-nixos";
      expectedRuntimeTargets = 1;
      expectedTargetNames = [ "wireguard-egress" ];
      interfaceBindings.wireguard-egress.wg-lab.runtimeName = "wg-lab";
      secretBindings.profile = {
        reference = "sops:wireguard-lab-profile";
        destination = "/run/network-renderer-wireguard/profile.conf";
        readOnly = true;
      };
      siteData = {
        runtimeTargets.wireguard-egress = mkRuntimeTarget "wireguard-egress" "access" { };
        overlays.wg-lab = {
          type = "wireguard";
          terminateOn = [ "wireguard-egress" ];
          nodes.wireguard-egress = {
            addr4 = "10.205.0.2/32";
            addr6 = "fd42:205::2/128";
          };
        };
      };
    };
    "FS-166-HDS-010-SDS-010-SMS-906" = mkScenario "FS-166-HDS-010-SDS-010-SMS-906" {
      target = "nebula";
      deploymentHost = "s-router-nixos";
      expectedRuntimeTargets = 2;
      expectedTargetNames = [
        "lab-client-nebula"
        "lab-lighthouse"
      ];
      interfaceBindings = {
        lab-client-nebula.nebula-lab.runtimeName = "nebula1";
        lab-lighthouse.nebula-lab.runtimeName = "nebula1";
      };
      secretBindings.identity = {
        reference = "sops:nebula-lab-identity";
        destination = "/run/network-renderer-nebula/identity";
        readOnly = true;
      };
      siteData = {
        runtimeTargets = {
          lab-client-nebula = mkRuntimeTarget "lab-client-nebula" "access" { };
          lab-lighthouse = mkRuntimeTarget "lab-lighthouse" "access" { };
        };
        overlays.nebula-lab = {
          type = "nebula";
          nodes = {
            lab-client-nebula = {
              addr4 = "10.206.0.2/24";
              addr6 = "fd42:206::2/64";
            };
            lab-lighthouse = {
              addr4 = "10.206.0.1/24";
              addr6 = "fd42:206::1/64";
            };
          };
          lighthouse.node = "lab-lighthouse";
        };
      };
    };
  };

  requiredManifestFields = [
    "traceId"
    "kind"
    "replacementContract"
    "declaredFirstActiveBoundary"
    "sourceArtifactIdentity"
    "rendererTarget"
    "sourceRendererTarget"
    "sourceTraceId"
    "deploymentHost"
    "sourceDeploymentHost"
    "maxRuntimeTargets"
    "expectedTargetNames"
    "observedTargetNames"
    "realizationCompleted"
    "schemaValidationCompleted"
    "evidencePhase"
    "evidenceIdentities"
  ];

  mkAccepted = traceId: {
    accepted = true;
    exit = 0;
    diagnostic = null;
    inherit traceId;
  };

  mkRejected =
    {
      traceId,
      code,
      detail,
      relatedDiagnostics ? [ ],
    }:
    {
      accepted = false;
      exit = 2;
      diagnostic = {
        inherit
          code
          detail
          relatedDiagnostics
          traceId
          ;
        message = "${code}: ${traceId}: ${detail}";
      };
      inherit traceId;
    };

  validateSourceArtifact =
    traceId: sourceArtifact:
    let
      controlPlaneModel = sourceArtifact.control_plane_model or null;
      computedDigest =
        if builtins.isAttrs controlPlaneModel then
          builtins.hashString "sha256" (builtins.toJSON controlPlaneModel)
        else
          null;
    in
    if
      !builtins.isAttrs sourceArtifact
      || !builtins.isAttrs controlPlaneModel
      || (sourceArtifact.kind or null) != "network-control-plane-artifact"
      || (sourceArtifact.artifactIdentity or null) != computedDigest
      || (sourceArtifact.artifactDigest or null) != computedDigest
      || (sourceArtifact.provenance.traceId or null) != traceId
      || (sourceArtifact.provenance.contract or null) != replacementContract
      || (sourceArtifact.provenance.declaredFirstActiveBoundary or null) != firstActiveBoundary
      || (controlPlaneModel.meta.traceId or null) != traceId
    then
      mkRejected {
        inherit traceId;
        code = "NS_REPLACEMENT_ARTIFACT_INVALID";
        detail = "source artifact does not satisfy ${replacementContract}";
      }
    else
      mkAccepted traceId;

  validateScenarioManifest =
    manifest:
    let
      traceId = manifest.traceId or "<missing-trace>";
      missingFields = builtins.filter (
        name: !(builtins.hasAttr name manifest) || manifest.${name} == null
      ) requiredManifestFields;
      missingField = if missingFields == [ ] then null else builtins.head missingFields;
      observedCount = builtins.length (manifest.observedTargetNames or [ ]);
      liveIdentityNames = [
        "bootId"
        "bundleIdentity"
        "bindingIdentity"
        "rendererIdentity"
        "rootLockIdentity"
        "sourceIdentity"
      ];
      missingLiveIdentities = builtins.filter (
        name:
        !(builtins.hasAttr name (manifest.evidenceIdentities or { }))
        || manifest.evidenceIdentities.${name} == null
      ) liveIdentityNames;
      missingLiveIdentity =
        if missingLiveIdentities == [ ] then null else builtins.head missingLiveIdentities;
    in
    if missingField != null then
      mkRejected {
        inherit traceId;
        code = "NS_MINI_MANIFEST_INCOMPLETE";
        detail = "missing required field ${missingField}";
      }
    else if
      manifest.kind != "replacement-cpm-artifact"
      || manifest.replacementContract != replacementContract
      || manifest.declaredFirstActiveBoundary != firstActiveBoundary
    then
      mkRejected {
        inherit traceId;
        code = "NS_REPLACEMENT_BOUNDARY_INVALID";
        detail = "replacement must be injected exactly once at ${firstActiveBoundary}";
        relatedDiagnostics = [ "NS_REALIZATION_GATE_MISSING" ];
      }
    else if !(manifest.realizationCompleted && manifest.schemaValidationCompleted) then
      mkRejected {
        inherit traceId;
        code = "NS_REALIZATION_GATE_MISSING";
        detail = "realization and schema validation must complete before renderer execution";
      }
    else if
      manifest.sourceTraceId != manifest.traceId
      || manifest.sourceRendererTarget != manifest.rendererTarget
      || manifest.sourceDeploymentHost != manifest.deploymentHost
    then
      mkRejected {
        inherit traceId;
        code = "NS_MINI_SOURCE_TARGET_MISMATCH";
        detail = "source trace, renderer target, or deployment host disagrees with the manifest";
      }
    else if
      observedCount > manifest.maxRuntimeTargets
      || manifest.observedTargetNames != manifest.expectedTargetNames
    then
      mkRejected {
        inherit traceId;
        code = "NS_RUNTIME_SCOPE_MISMATCH";
        detail = "expected ${builtins.toJSON manifest.expectedTargetNames}, observed ${builtins.toJSON manifest.observedTargetNames}";
      }
    else if manifest.evidencePhase == "live" && missingLiveIdentity != null then
      mkRejected {
        inherit traceId;
        code = "NS_EVIDENCE_IDENTITY_MISSING";
        detail = "missing live evidence identity ${missingLiveIdentity}";
      }
    else
      mkAccepted traceId;

  orderedFlowRepositories = [
    "network-compiler"
    "network-forwarding-model"
    "network-control-plane-model"
    "network-realization-model"
    "network-realization-schema"
    "network-renderer-nixos"
  ];

  replacementBoundaryByRepository = {
    network-compiler = {
      boundary = "network-compiler";
      contract = "network-intent-inventory/v1";
    };
    network-forwarding-model = {
      boundary = "network-forwarding-model";
      contract = "network-forwarding-input/v1";
    };
    network-control-plane-model = {
      boundary = "network-control-plane-model";
      contract = "network-control-plane-input/v1";
    };
    network-realization-model = {
      boundary = "network-realization-model";
      contract = replacementContract;
    };
  };

  isContiguousSkippedPrefix =
    modes:
    let
      visit =
        normalSeen: remaining:
        if remaining == [ ] then
          true
        else
          let
            mode = builtins.head remaining;
          in
          if mode == "skip" then
            !normalSeen && visit false (builtins.tail remaining)
          else if mode == "normal" then
            visit true (builtins.tail remaining)
          else
            visit normalSeen (builtins.tail remaining);
    in
    visit false modes;

  firstNormalRepository =
    stages:
    let
      normalStages = builtins.filter (stage: stage.mode == "normal") stages;
    in
    if normalStages == [ ] then null else (builtins.head normalStages).repository;

  validateFlowManifest =
    manifest:
    let
      traceId = manifest.traceId or "<missing-trace>";
      selectedRenderer = manifest.selectedRenderer or "network-renderer-nixos";
      expectedRepositories = [
        "network-compiler"
        "network-forwarding-model"
        "network-control-plane-model"
        "network-realization-model"
        "network-realization-schema"
      ]
      ++ [ selectedRenderer ];
      stages = manifest.stages or [ ];
      observedRepositories = map (stage: stage.repository or "<missing>") stages;
      observedModes = map (stage: stage.mode or "<missing>") stages;
      requiredLockNodes = expectedRepositories;
      missingLockNodes = builtins.filter (
        repository: !(builtins.elem repository (manifest.lockClosure or [ ]))
      ) requiredLockNodes;
      missingRepositories = builtins.filter (
        repository: !(builtins.elem repository observedRepositories)
      ) expectedRepositories;
      firstActiveRepository = firstNormalRepository stages;
      boundaryContract =
        if
          firstActiveRepository != null
          && builtins.hasAttr firstActiveRepository replacementBoundaryByRepository
        then
          replacementBoundaryByRepository.${firstActiveRepository}
        else
          null;
      skippedRepositories = map (stage: stage.repository) (
        builtins.filter (stage: stage.mode == "skip") stages
      );
      acknowledgedRepositories = manifest.skipAcknowledgements or [ ];
      uniqueAcknowledgements = uniqueNames acknowledgedRepositories;
      expectedNormalRepositories = map (stage: stage.repository) (
        builtins.filter (stage: stage.mode == "normal") stages
      );
      executedNormalRepositories = manifest.executedNormalStages or [ ];
      missingNormalRepositories = builtins.filter (
        repository: !(builtins.elem repository executedNormalRepositories)
      ) expectedNormalRepositories;
      invalidModes = builtins.filter (
        mode:
        !(builtins.elem mode [
          "normal"
          "skip"
        ])
      ) observedModes;
    in
    if missingLockNodes != [ ] then
      mkRejected {
        inherit traceId;
        code = "NS_LOCK_CLOSURE_INCOMPLETE";
        detail = "missing locked repository ${builtins.head missingLockNodes}";
      }
    else if observedRepositories != expectedRepositories || missingRepositories != [ ] then
      mkRejected {
        inherit traceId;
        code = "NS_HOP_MISSING";
        detail = "expected ordered hops ${builtins.toJSON expectedRepositories}, observed ${builtins.toJSON observedRepositories}";
      }
    else if !(isContiguousSkippedPrefix observedModes) then
      mkRejected {
        inherit traceId;
        code = "NS_SKIP_PREFIX_NONCONTIGUOUS";
        detail = "skip mode must form one contiguous prefix";
      }
    else if
      acknowledgedRepositories != skippedRepositories
      || builtins.length uniqueAcknowledgements != builtins.length acknowledgedRepositories
    then
      mkRejected {
        inherit traceId;
        code = "NS_ACK_CHAIN_INVALID";
        detail = "expected acknowledgements ${builtins.toJSON skippedRepositories}, observed ${builtins.toJSON acknowledgedRepositories}";
      }
    else if manifest.directEntryUncontrolled or false then
      mkRejected {
        inherit traceId;
        code = "NS_DIRECT_ENTRY_UNCONTROLLED";
        detail = "direct renderer or runtime entry is not a controlled flow";
      }
    else if (manifest.replacement.count or 0) != 1 then
      mkRejected {
        inherit traceId;
        code = "NS_REPLACEMENT_COUNT_INVALID";
        detail = "expected one replacement delivery, observed ${
          builtins.toString (manifest.replacement.count or 0)
        }";
      }
    else if
      boundaryContract == null
      || (manifest.replacement.boundary or null) != boundaryContract.boundary
      || (manifest.replacement.contract or null) != boundaryContract.contract
    then
      mkRejected {
        inherit traceId;
        code = "NS_REPLACEMENT_BOUNDARY_INVALID";
        detail = "replacement must satisfy the input contract of ${toString firstActiveRepository}";
      }
    else if invalidModes != [ ] || missingNormalRepositories != [ ] then
      mkRejected {
        inherit traceId;
        code = "NS_DOWNSTREAM_STAGE_BYPASSED";
        detail = "normally executed suffix is incomplete: ${builtins.toJSON missingNormalRepositories}";
      }
    else if
      !(manifest.realizationCompleted or false) || !(manifest.schemaValidationCompleted or false)
    then
      mkRejected {
        inherit traceId;
        code = "NS_REALIZATION_GATE_MISSING";
        detail = "realization and schema validation must complete before renderer invocation";
      }
    else
      mkAccepted traceId;

  evidenceIdentityNames = [
    "acknowledgementChainIdentity"
    "bindingIdentity"
    "bundleIdentity"
    "contextIdentity"
    "rendererIdentity"
    "replacementIdentity"
    "rootLockIdentity"
    "traceIdentity"
  ];

  validateEvidenceManifest =
    manifest:
    let
      traceId = manifest.traceId or "<missing-trace>";
      skippedRepositories = manifest.skippedRepositories or [ ];
      passedRepositories = manifest.passedRepositories or [ ];
      normallyExecutedRepositories = manifest.normallyExecutedRepositories or [ ];
      skippedClaimedPass = builtins.filter (
        repository: builtins.elem repository passedRepositories
      ) skippedRepositories;
      scopeOverrun = builtins.filter (
        repository: !(builtins.elem repository normallyExecutedRepositories)
      ) passedRepositories;
      missingIdentities = builtins.filter (
        name:
        !(builtins.hasAttr name (manifest.identities or { }))
        || manifest.identities.${name} == null
        || manifest.identities.${name} == ""
      ) evidenceIdentityNames;
      runtimeIdentityNames = [
        "activeArtifactIdentity"
        "bootId"
        "host"
        "observationIdentity"
      ];
      missingRuntimeIdentities = builtins.filter (
        name:
        !(builtins.hasAttr name (manifest.runtimeContext or { }))
        || manifest.runtimeContext.${name} == null
        || manifest.runtimeContext.${name} == ""
      ) runtimeIdentityNames;
      persistedEvidence = manifest.persistedEvidence or [ ];
      exposedPublicAddresses = builtins.filter (
        item: (item.classification or null) == "public-address" && !(item.redacted or false)
      ) persistedEvidence;
      exposedProtectedValues = builtins.filter (
        item: (item.classification or null) == "protected" && !(item.redacted or false)
      ) persistedEvidence;
    in
    if skippedClaimedPass != [ ] then
      mkRejected {
        inherit traceId;
        code = "NS_SKIPPED_STAGE_CLAIMED_PASS";
        detail = "skipped repository ${builtins.head skippedClaimedPass} was claimed passed";
      }
    else if
      (manifest.sourceKind or "controlled-flow") == "direct-entry"
      && (manifest.claimedLayer or "construction") != "construction"
    then
      mkRejected {
        inherit traceId;
        code = "NS_DIRECT_ENTRY_PROMOTED";
        detail = "direct-entry evidence cannot be promoted beyond construction";
      }
    else if missingIdentities != [ ] then
      mkRejected {
        inherit traceId;
        code = "NS_EVIDENCE_IDENTITY_MISSING";
        detail = "missing evidence identity ${builtins.head missingIdentities}";
      }
    else if scopeOverrun != [ ] then
      mkRejected {
        inherit traceId;
        code = "NS_EVIDENCE_SCOPE_OVERRUN";
        detail = "repository ${builtins.head scopeOverrun} was not normally executed";
      }
    else if (manifest.evidencePhase or "construction") == "live" && missingRuntimeIdentities != [ ] then
      mkRejected {
        inherit traceId;
        code = "NS_RUNTIME_CONTEXT_UNPROVEN";
        detail = "missing live runtime identity ${builtins.head missingRuntimeIdentities}";
      }
    else if !(manifest.selectedEntrypoint.canonical or false) then
      mkRejected {
        inherit traceId;
        code = "NS_SUPERSEDED_ENTRYPOINT_SELECTED";
        detail = "selected entrypoint is not the canonical trace-derived entrypoint";
      }
    else if exposedPublicAddresses != [ ] then
      mkRejected {
        inherit traceId;
        code = "NS_PUBLIC_ADDRESS_EXPOSED";
        detail = "public address at ${
          (builtins.head exposedPublicAddresses).path or "<unknown>"
        } was not redacted";
      }
    else if exposedProtectedValues != [ ] then
      mkRejected {
        inherit traceId;
        code = "NS_PROTECTED_VALUE_EXPOSED";
        detail = "protected value was not redacted";
      }
    else
      mkAccepted traceId;

  scenarioManifestFor = traceId: definition: observedTargetNames: {
    inherit traceId observedTargetNames;
    kind = "replacement-cpm-artifact";
    inherit replacementContract;
    declaredFirstActiveBoundary = firstActiveBoundary;
    sourceArtifactIdentity = definition.sourceArtifact.artifactIdentity;
    rendererTarget = definition.target;
    sourceRendererTarget = definition.target;
    sourceTraceId = traceId;
    inherit (definition) deploymentHost expectedTargetNames;
    sourceDeploymentHost = definition.deploymentHost;
    maxRuntimeTargets = builtins.length definition.expectedTargetNames;
    realizationCompleted = true;
    schemaValidationCompleted = true;
    evidencePhase = "construction";
    evidenceIdentities = { };
  };

  collectNamedAttributeSets =
    attributeName: value:
    if builtins.isAttrs value then
      (
        if builtins.hasAttr attributeName value && builtins.isAttrs value.${attributeName} then
          [ value.${attributeName} ]
        else
          [ ]
      )
      ++ builtins.concatLists (
        map (name: collectNamedAttributeSets attributeName value.${name}) (builtins.attrNames value)
      )
    else if builtins.isList value then
      builtins.concatLists (map (collectNamedAttributeSets attributeName) value)
    else
      [ ];

  uniqueNames =
    names:
    builtins.attrNames (
      builtins.listToAttrs (
        map (name: {
          inherit name;
          value = true;
        }) names
      )
    );

  targetNamesFor =
    target: controlPlaneModel:
    let
      attributeName =
        if target == "access-endpoint-nixos" then "endpointAssignment" else "runtimeTargets";
    in
    uniqueNames (
      builtins.concatLists (
        map builtins.attrNames (collectNamedAttributeSets attributeName controlPlaneModel)
      )
    );

  makePlatformBinding =
    {
      traceId,
      target,
      bundle,
      definition ? {
        deploymentHost = "construction";
        expectedTargetNames = [ ];
        interfaceBindings = { };
        secretBindings = { };
      },
    }:
    let
      candidate = {
        kind = schema.schema.platformBinding.kind;
        schemaRevision = schema.schema.platformBinding.revision;
        bundleIdentity = bundle.bundleIdentity;
        inherit target;
        requestScope = bundle.requestScope;
        categories = {
          # THE BINDING'S FACTS LIVE UNDER THE NAME THE SCHEMA GIVES THEM.
          #
          # `interfaceBindings` is keyed by runtime target and then by canonical
          # interface (`edge-a.edge-a-b.runtimeName`). Published directly under
          # `interfaceIdentity`, those keys read as facts the schema does not
          # name, so validation refused the bundle:
          #
          #   NR_SCHEMA_SHAPE_INVALID: /categories: unknown category fields
          #     ["interfaceIdentity.edge-a","interfaceIdentity.edge-b"]
          #
          # `assignments` is the fact (schema/default.nix -> categories.
          # interfaceIdentity.allowed): "canonical interface name to the device
          # it was realized as". Anything after the fact name is the producer's
          # own structure, which is exactly what the per-target nesting is.
          interfaceIdentity.assignments = definition.interfaceBindings;
          # THE MANIFEST CARRIES THE LAB'S EXPECTATIONS; THE BINDING DOES NOT.
          #
          # `deployment.host` and `deployment.targetNames` used to be published
          # here. They are not deployment facts a renderer may act on -- one is
          # the name of the case and the other is the assertion the scenario
          # manifest already checks (`expectedTargetNames` vs
          # `observedTargetNames`). The schema's platform-binding shape is closed
          # and names neither, so a bundle carrying them failed validation:
          #
          #   NR_SCHEMA_SHAPE_INVALID: /categories: unknown category fields
          #     ["deployment.host","deployment.targetNames"]
          #
          # Measured 2026-12-02 in the flake-drift job (run 46949270420), which
          # evaluates against today's pins; the committed lock predates the
          # shape check being enforced. Nothing read either field, and the
          # manifest still states both.
          deployment = { };
          secretDelivery = definition.secretBindings;
          lifecycle = {
            evidenceContext = "construction";
            activation = "cold-stage-required-for-live-evidence";
          };
          backend = {
            selectedRenderer = target;
            operation = "canonical.validateInput";
          };
        };
        provenance = {
          producer = "network-labs";
          producerRevision = networkLabsRevision;
          sourceIdentity = traceId;
        };
      };
      identified = candidate // {
        bindingIdentity = schema.computeBindingIdentity candidate;
      };
    in
    identified
    // {
      validation = schema.validatePlatformBinding identified;
    };

  makeAcknowledgement =
    {
      traceId,
      replacementIdentity,
      replacementDigest,
    }:
    stage:
    let
      api = stage.api;
      acknowledgement = api.acknowledge {
        inherit
          traceId
          replacementIdentity
          replacementDigest
          ;
        declaredRepository = api.repository;
        lockedRepositoryRevision = stage.flake.rev;
        declaredStageIndex = api.stageIndex;
        declaredNormalInputContract = api.normalInputContract;
        inherit replacementContract;
        expectedReplacementContract = replacementContract;
        declaredFirstActiveBoundary = firstActiveBoundary;
        expectedFirstActiveBoundary = firstActiveBoundary;
        reason = skipReason;
        declaredPreviousStage = api.previousStage;
        declaredNextStage = api.nextStage;
      };
    in
    builtins.deepSeq acknowledgement acknowledgement;

  makeScenario =
    traceId: definition:
    let
      sourceArtifact = definition.sourceArtifact;
      sourceValidation = validateSourceArtifact traceId sourceArtifact;
      _sourceArtifact =
        if sourceValidation.accepted then true else throw sourceValidation.diagnostic.message;
      controlPlaneModel = sourceArtifact.control_plane_model;
      observedTargetNames = targetNamesFor definition.target controlPlaneModel;
      scenarioManifest = scenarioManifestFor traceId definition observedTargetNames;
      manifestValidation = validateScenarioManifest scenarioManifest;
      _manifest =
        if manifestValidation.accepted then true else throw manifestValidation.diagnostic.message;
      replacementDigest = sourceArtifact.artifactDigest;
      replacement = sourceArtifact;
      acknowledgements = map (makeAcknowledgement {
        inherit
          traceId
          replacementDigest
          ;
        replacementIdentity = replacement.artifactIdentity;
      }) stageDefinitions;
      bundle = realization.realize {
        input = replacement;
        requestScope = {
          kind = "complete-artifact";
          identity = traceId;
        };
        inherit rootLockIdentity;
        producerRevision = inputs.network-realization-model.rev;
      };
      platformBinding = makePlatformBinding {
        inherit traceId bundle definition;
        target = definition.target;
      };
      renderer = rendererDefinitions.${definition.target};
      rendererResult = renderer.validate {
        inherit bundle platformBinding;
      };
      # `forceRendererInput`, not a blanket `deepSeq rendererResult`: the latter forces
      # every attribute of the validate result, including the withdrawn
      # `semanticModel`/`controlPlaneEnvelope`/`semanticArtifact` handles that throw by
      # design under FS-310-HDS-040-SDS-010-SMS-100. Measured on the network-labs flake
      # drift job (2026-11-27): `nix flake check --no-build` died at
      # `scenarios.FS-166-HDS-010-SDS-010-SMS-901.artifactFlow.renderer.semanticModel`
      # -- this line, not the renderer.
      releasedRendererResult = builtins.seq (forceRendererInput rendererResult) {
        repository = renderer.repository;
        target = definition.target;
        mode = "normal";
        operation = "canonical.validateInput";
        bundleIdentity = rendererResult.bundleIdentity;
        bindingIdentity = rendererResult.bindingIdentity;
        requestScope = rendererResult.requestScope;
      };
    in
    builtins.deepSeq [ _sourceArtifact _manifest ] {
      inherit scenarioManifest;
      manifest = {
        inherit
          traceId
          replacementContract
          rootLockIdentity
          ;
        declaredReplacementBoundary = firstActiveBoundary;
        replacementArtifactIdentity = replacement.artifactIdentity;
        inherit replacementDigest;
        specificationReason = skipReason;
        selectedRenderer = renderer.repository;
        requestedEvidenceContext = "SMT construction";
        expectedResult = "canonical renderer input accepted";
        owningLayerForInvalidInput = "first active semantic or renderer boundary";
        skippedRepositories = map (stage: stage.api.repository) stageDefinitions;
        completeDownstreamPath = [
          "network-realization-model"
          "network-realization-schema"
          renderer.repository
          "SMT construction evidence"
        ];
      };
      controlFlow = {
        skippedAcknowledgements = acknowledgements;
        activeStages = [
          {
            repository = "network-realization-model";
            revision = inputs.network-realization-model.rev;
            mode = "normal";
          }
          {
            repository = "network-realization-schema";
            revision = inputs.network-realization-schema.rev;
            mode = "validation";
          }
          {
            repository = renderer.repository;
            mode = "normal";
          }
        ];
      };
      artifactFlow = {
        injection = {
          boundary = firstActiveBoundary;
          artifactIdentity = replacement.artifactIdentity;
          digest = replacementDigest;
        };
        realization = {
          bundleIdentity = bundle.bundleIdentity;
          producer = bundle.provenance.producer;
          validationIdentity = bundle.validation.validationIdentity;
        };
        schemaValidation = bundle.validation;
        platformBinding = {
          bindingIdentity = platformBinding.bindingIdentity;
          bundleIdentity = platformBinding.bundleIdentity;
          categoryNames = platformBinding.validation.categoryNames;
          validation = platformBinding.validation;
        };
        renderer = releasedRendererResult;
      };
      evidence = {
        status = "construction-ok";
        normallyExecuted = [
          "network-realization-model"
          "network-realization-schema"
          renderer.repository
        ];
        notCovered = map (stage: stage.api.repository) stageDefinitions;
        inherit (definition) expectedRuntimeTargets;
        inherit observedTargetNames;
      };
    };

  negativeBase =
    scenarioManifestFor "FS-166-HDS-010-SDS-010-SMS-901"
      (scenarioDefinitions."FS-166-HDS-010-SDS-010-SMS-901")
      [ "poc-router" ];

  mkNegativeCase =
    {
      injection,
      manifest,
      expectedDiagnostic,
      expectedRelatedDiagnostics ? [ ],
    }:
    let
      result = validateScenarioManifest manifest;
      recovery = validateScenarioManifest negativeBase;
    in
    {
      inherit
        expectedDiagnostic
        expectedRelatedDiagnostics
        injection
        recovery
        result
        ;
      expectedExit = 2;
    };

  scenarioNegativeCases = {
    NS-MINI-N1 = mkNegativeCase {
      injection = "remove maxRuntimeTargets";
      manifest = builtins.removeAttrs negativeBase [ "maxRuntimeTargets" ];
      expectedDiagnostic = "NS_MINI_MANIFEST_INCOMPLETE";
    };
    NS-MINI-N2 = mkNegativeCase {
      injection = "pair the NixOS replacement with the CLAB renderer target";
      manifest = negativeBase // {
        sourceRendererTarget = "clab";
      };
      expectedDiagnostic = "NS_MINI_SOURCE_TARGET_MISMATCH";
    };
    NS-MINI-N3 = mkNegativeCase {
      injection = "send replacement CPM directly to the renderer";
      manifest = negativeBase // {
        declaredFirstActiveBoundary = "network-renderer-nixos";
      };
      expectedDiagnostic = "NS_REPLACEMENT_BOUNDARY_INVALID";
      expectedRelatedDiagnostics = [ "NS_REALIZATION_GATE_MISSING" ];
    };
    NS-MINI-N4 = mkNegativeCase {
      injection = "add an undeclared runtime target";
      manifest = negativeBase // {
        observedTargetNames = [
          "poc-router"
          "rogue-target"
        ];
      };
      expectedDiagnostic = "NS_RUNTIME_SCOPE_MISMATCH";
    };
    NS-MINI-N5 = mkNegativeCase {
      injection = "remove boot identity from live evidence";
      manifest = negativeBase // {
        evidencePhase = "live";
        evidenceIdentities = {
          bindingIdentity = "binding";
          bundleIdentity = "bundle";
          rendererIdentity = "renderer";
          rootLockIdentity = "lock";
          sourceIdentity = "source";
        };
      };
      expectedDiagnostic = "NS_EVIDENCE_IDENTITY_MISSING";
    };
    NS-MINI-N6 =
      let
        traceId = "FS-166-HDS-010-SDS-010-SMS-901";
      in
      {
        injection = "supply a raw CPM attrset without the replacement artifact envelope";
        expectedDiagnostic = "NS_REPLACEMENT_ARTIFACT_INVALID";
        expectedRelatedDiagnostics = [ ];
        expectedExit = 2;
        result = validateSourceArtifact traceId {
          control_plane_model.meta.traceId = traceId;
        };
        recovery = validateSourceArtifact traceId scenarioDefinitions.${traceId}.sourceArtifact;
      };
  };

  flowTraceId = "FS-166-HDS-010-SDS-010-SMS-020";
  flowBase = {
    traceId = flowTraceId;
    selectedRenderer = "network-renderer-nixos";
    lockClosure = orderedFlowRepositories;
    stages = [
      {
        repository = "network-compiler";
        mode = "skip";
      }
      {
        repository = "network-forwarding-model";
        mode = "skip";
      }
      {
        repository = "network-control-plane-model";
        mode = "skip";
      }
      {
        repository = "network-realization-model";
        mode = "normal";
      }
      {
        repository = "network-realization-schema";
        mode = "normal";
      }
      {
        repository = "network-renderer-nixos";
        mode = "normal";
      }
    ];
    skipAcknowledgements = [
      "network-compiler"
      "network-forwarding-model"
      "network-control-plane-model"
    ];
    replacement = {
      boundary = "network-realization-model";
      contract = replacementContract;
      count = 1;
    };
    executedNormalStages = [
      "network-realization-model"
      "network-realization-schema"
      "network-renderer-nixos"
    ];
    directEntryUncontrolled = false;
    realizationCompleted = true;
    schemaValidationCompleted = true;
  };

  flowBoundaryCases = {
    compiler-input = flowBase // {
      stages = map (stage: stage // { mode = "normal"; }) flowBase.stages;
      skipAcknowledgements = [ ];
      replacement = {
        boundary = "network-compiler";
        contract = "network-intent-inventory/v1";
        count = 1;
      };
      executedNormalStages = orderedFlowRepositories;
    };
    nfm-input = flowBase // {
      stages = [
        {
          repository = "network-compiler";
          mode = "skip";
        }
      ]
      ++ map (stage: stage // { mode = "normal"; }) (builtins.tail flowBase.stages);
      skipAcknowledgements = [ "network-compiler" ];
      replacement = {
        boundary = "network-forwarding-model";
        contract = "network-forwarding-input/v1";
        count = 1;
      };
      executedNormalStages = builtins.tail orderedFlowRepositories;
    };
    cpm-input = flowBase // {
      stages = [
        {
          repository = "network-compiler";
          mode = "skip";
        }
        {
          repository = "network-forwarding-model";
          mode = "skip";
        }
      ]
      ++ map (stage: stage // { mode = "normal"; }) (builtins.tail (builtins.tail flowBase.stages));
      skipAcknowledgements = [
        "network-compiler"
        "network-forwarding-model"
      ];
      replacement = {
        boundary = "network-control-plane-model";
        contract = "network-control-plane-input/v1";
        count = 1;
      };
      executedNormalStages = builtins.tail (builtins.tail orderedFlowRepositories);
    };
    realization-input = flowBase;
  };

  mkFlowNegativeCase =
    {
      injection,
      manifest,
      expectedDiagnostic,
    }:
    {
      inherit injection expectedDiagnostic;
      expectedExit = 2;
      result = validateFlowManifest manifest;
      recovery = validateFlowManifest flowBase;
    };

  flowNegativeCases = {
    NS-FLOW-N1 = mkFlowNegativeCase {
      injection = "remove network-realization-schema from the root lock closure";
      manifest = flowBase // {
        lockClosure = builtins.filter (
          repository: repository != "network-realization-schema"
        ) flowBase.lockClosure;
      };
      expectedDiagnostic = "NS_LOCK_CLOSURE_INCOMPLETE";
    };
    NS-FLOW-N2 = mkFlowNegativeCase {
      injection = "execute NFM normally and then mark CPM skipped";
      manifest = flowBase // {
        stages = map (
          stage:
          if stage.repository == "network-forwarding-model" then stage // { mode = "normal"; } else stage
        ) flowBase.stages;
        skipAcknowledgements = [
          "network-compiler"
          "network-control-plane-model"
        ];
      };
      expectedDiagnostic = "NS_SKIP_PREFIX_NONCONTIGUOUS";
    };
    NS-FLOW-N3 = mkFlowNegativeCase {
      injection = "omit the NFM controlled-skip acknowledgement";
      manifest = flowBase // {
        skipAcknowledgements = [
          "network-compiler"
          "network-control-plane-model"
        ];
      };
      expectedDiagnostic = "NS_ACK_CHAIN_INVALID";
    };
    NS-FLOW-N4 = mkFlowNegativeCase {
      injection = "deliver CPM output to CPM after a compiler-only skip";
      manifest = flowBoundaryCases.nfm-input // {
        replacement = {
          boundary = "network-control-plane-model";
          contract = replacementContract;
          count = 1;
        };
      };
      expectedDiagnostic = "NS_REPLACEMENT_BOUNDARY_INVALID";
    };
    NS-FLOW-N5 = mkFlowNegativeCase {
      injection = "deliver the replacement artifact twice";
      manifest = flowBase // {
        replacement = flowBase.replacement // {
          count = 2;
        };
      };
      expectedDiagnostic = "NS_REPLACEMENT_COUNT_INVALID";
    };
    NS-FLOW-N6 = mkFlowNegativeCase {
      injection = "omit CPM from the normally executed suffix";
      manifest = flowBoundaryCases.cpm-input // {
        executedNormalStages = builtins.filter (
          repository: repository != "network-control-plane-model"
        ) flowBoundaryCases.cpm-input.executedNormalStages;
      };
      expectedDiagnostic = "NS_DOWNSTREAM_STAGE_BYPASSED";
    };
    NS-FLOW-N7 = mkFlowNegativeCase {
      injection = "send replacement CPM output to the renderer without realization";
      manifest = flowBase // {
        realizationCompleted = false;
      };
      expectedDiagnostic = "NS_REALIZATION_GATE_MISSING";
    };
    NS-FLOW-N8 = mkFlowNegativeCase {
      injection = "label a direct renderer fixture invocation as controlled flow";
      manifest = flowBase // {
        directEntryUncontrolled = true;
      };
      expectedDiagnostic = "NS_DIRECT_ENTRY_UNCONTROLLED";
    };
  };

  evidenceTraceId = "FS-166-HDS-010-SDS-010-SMS-030";
  evidenceBase = {
    traceId = evidenceTraceId;
    sourceKind = "controlled-flow";
    claimedLayer = "construction";
    evidencePhase = "construction";
    skippedRepositories = [
      "network-compiler"
      "network-forwarding-model"
      "network-control-plane-model"
    ];
    normallyExecutedRepositories = [
      "network-realization-model"
      "network-realization-schema"
      "network-renderer-nixos"
    ];
    passedRepositories = [
      "network-realization-model"
      "network-realization-schema"
      "network-renderer-nixos"
    ];
    identities = {
      acknowledgementChainIdentity = "acknowledgement-chain";
      bindingIdentity = "platform-binding";
      bundleIdentity = "canonical-bundle";
      contextIdentity = "SMT-construction";
      rendererIdentity = "network-renderer-nixos";
      replacementIdentity = "replacement-artifact";
      rootLockIdentity = "root-lock";
      traceIdentity = evidenceTraceId;
    };
    runtimeContext = { };
    selectedEntrypoint = {
      canonical = true;
      path = "tests/${evidenceTraceId}.sh";
    };
    persistedEvidence = [
      {
        path = "source.identity";
        classification = "opaque-reference";
        redacted = false;
      }
    ];
  };

  mkEvidenceNegativeCase =
    {
      injection,
      manifest,
      expectedDiagnostic,
    }:
    {
      inherit injection expectedDiagnostic;
      expectedExit = 2;
      result = validateEvidenceManifest manifest;
      recovery = validateEvidenceManifest evidenceBase;
    };

  evidenceNegativeCases = {
    NS-EVID-N1 = mkEvidenceNegativeCase {
      injection = "mark skipped CPM as passed";
      manifest = evidenceBase // {
        passedRepositories = evidenceBase.passedRepositories ++ [ "network-control-plane-model" ];
      };
      expectedDiagnostic = "NS_SKIPPED_STAGE_CLAIMED_PASS";
    };
    NS-EVID-N2 = mkEvidenceNegativeCase {
      injection = "promote a direct renderer construction fixture to SIT";
      manifest = evidenceBase // {
        sourceKind = "direct-entry";
        claimedLayer = "SIT";
      };
      expectedDiagnostic = "NS_DIRECT_ENTRY_PROMOTED";
    };
    NS-EVID-N3 = mkEvidenceNegativeCase {
      injection = "remove the canonical bundle identity";
      manifest = evidenceBase // {
        identities = builtins.removeAttrs evidenceBase.identities [ "bundleIdentity" ];
      };
      expectedDiagnostic = "NS_EVIDENCE_IDENTITY_MISSING";
    };
    NS-EVID-N4 = mkEvidenceNegativeCase {
      injection = "claim compiler pass while artifact flow starts at NFM";
      manifest = evidenceBase // {
        skippedRepositories = [ ];
        passedRepositories = evidenceBase.passedRepositories ++ [ "network-compiler" ];
      };
      expectedDiagnostic = "NS_EVIDENCE_SCOPE_OVERRUN";
    };
    NS-EVID-N5 = mkEvidenceNegativeCase {
      injection = "claim live NixOS evidence without boot and active artifact identities";
      manifest = evidenceBase // {
        evidencePhase = "live";
        runtimeContext = {
          host = "s-router-nixos";
          observationIdentity = "observation";
        };
      };
      expectedDiagnostic = "NS_RUNTIME_CONTEXT_UNPROVEN";
    };
    NS-EVID-N6 = mkEvidenceNegativeCase {
      injection = "select a superseded direct-entry runner";
      manifest = evidenceBase // {
        selectedEntrypoint = {
          canonical = false;
          path = "tests/legacy-direct-cpm-renderer.sh";
        };
      };
      expectedDiagnostic = "NS_SUPERSEDED_ENTRYPOINT_SELECTED";
    };
    NS-EVID-N7 = mkEvidenceNegativeCase {
      injection = "persist an unredacted public address";
      manifest = evidenceBase // {
        persistedEvidence = [
          {
            path = "runtime.publicEndpoint";
            classification = "public-address";
            redacted = false;
          }
        ];
      };
      expectedDiagnostic = "NS_PUBLIC_ADDRESS_EXPOSED";
    };
    NS-EVID-N8 = mkEvidenceNegativeCase {
      injection = "persist an unredacted protected identity";
      manifest = evidenceBase // {
        persistedEvidence = [
          {
            path = "reservation.identity";
            classification = "protected";
            redacted = false;
          }
        ];
      };
      expectedDiagnostic = "NS_PROTECTED_VALUE_EXPOSED";
    };
  };

  rendererBoundaryTraceId = "FS-982-HDS-010-SDS-010-SMS-110";

  validateRendererBoundary =
    manifest:
    let
      traceId = manifest.traceId or "<missing-trace>";
      bindings = manifest.platformBindingBundles or [ ];
      binding = if bindings == [ ] then null else builtins.head bindings;
      expectedEntrypoint = "tests/${traceId}.sh";
    in
    if (manifest.inputKind or null) != "network-realization-bundle" then
      mkRejected {
        inherit traceId;
        code = "RV_RAW_CPM_INPUT";
        detail = "positive renderer input is not a validated canonical bundle";
      }
    else if
      (manifest.replacement.count or 0) != 1
      || (manifest.replacement.boundary or null) != (manifest.declaredFirstActiveBoundary or null)
    then
      mkRejected {
        inherit traceId;
        code = "RV_REPLACEMENT_BOUNDARY_INVALID";
        detail = "replacement must be delivered exactly once at the declared first active boundary";
      }
    else if
      !(manifest.realizationCompleted or false) || !(manifest.schemaValidationCompleted or false)
    then
      mkRejected {
        inherit traceId;
        code = "RV_REALIZATION_GATE_MISSING";
        detail = "realization and canonical schema validation must precede rendering";
      }
    else if
      builtins.length bindings > 1
      || (binding != null && (!(binding.validated or false) || (binding.semanticAuthority or false)))
    then
      mkRejected {
        inherit traceId;
        code = "RV_PLATFORM_BINDING_INVALID";
        detail = "platform mechanics must form zero or one validated non-semantic bundle";
      }
    else if manifest.peerRendererConsumed or false then
      mkRejected {
        inherit traceId;
        code = "RV_PEER_RENDERER_CONSUMED";
        detail = "peer renderer output cannot supply renderer input values";
      }
    else if !(manifest.provenanceComplete or false) then
      mkRejected {
        inherit traceId;
        code = "RV_CANONICAL_PROVENANCE_MISSING";
        detail = "every emitted field and assertion requires exact provenance";
      }
    else if
      (manifest.entrypoint.path or null) != expectedEntrypoint
      || !(manifest.entrypoint.canonical or false)
      || (manifest.entrypoint.rendererLocalWrapper or false)
    then
      mkRejected {
        inherit traceId;
        code = "RV_TRACE_ENTRYPOINT_INVALID";
        detail = "entrypoint must resolve to ${expectedEntrypoint} without a renderer-local wrapper";
      }
    else if (manifest.assertionCount or 0) < 1 then
      mkRejected {
        inherit traceId;
        code = "RV_ASSERTION_SET_EMPTY";
        detail = "the selected test has no behavioral assertion";
      }
    else
      mkAccepted traceId;

  rendererBoundaryBase = {
    traceId = rendererBoundaryTraceId;
    inputKind = "network-realization-bundle";
    declaredFirstActiveBoundary = "network-realization-model";
    replacement = {
      count = 1;
      boundary = "network-realization-model";
    };
    realizationCompleted = true;
    schemaValidationCompleted = true;
    platformBindingBundles = [
      {
        validated = true;
        semanticAuthority = false;
        identity = "normalized-platform-binding-bundle";
      }
    ];
    peerRendererConsumed = false;
    provenanceComplete = true;
    entrypoint = {
      canonical = true;
      path = "tests/${rendererBoundaryTraceId}.sh";
      rendererLocalWrapper = false;
    };
    assertionCount = 1;
  };

  mkRendererBoundaryNegativeCase =
    {
      injection,
      manifest,
      expectedDiagnostic,
    }:
    {
      inherit injection expectedDiagnostic;
      expectedExit = 2;
      result = validateRendererBoundary manifest;
      recovery = validateRendererBoundary rendererBoundaryBase;
    };

  rendererBoundaryNegativeCases = {
    RV-N1 = mkRendererBoundaryNegativeCase {
      injection = "supply raw CPM as positive renderer input";
      manifest = rendererBoundaryBase // {
        inputKind = "network-control-plane-artifact";
      };
      expectedDiagnostic = "RV_RAW_CPM_INPUT";
    };
    RV-N2 = mkRendererBoundaryNegativeCase {
      injection = "skip compiler but deliver replacement at CPM instead of NFM";
      manifest = rendererBoundaryBase // {
        declaredFirstActiveBoundary = "network-forwarding-model";
        replacement.boundary = "network-control-plane-model";
      };
      expectedDiagnostic = "RV_REPLACEMENT_BOUNDARY_INVALID";
    };
    RV-N3 = mkRendererBoundaryNegativeCase {
      injection = "pass replacement CPM directly to renderer";
      manifest = rendererBoundaryBase // {
        realizationCompleted = false;
        schemaValidationCompleted = false;
      };
      expectedDiagnostic = "RV_REALIZATION_GATE_MISSING";
    };
    RV-N4 = mkRendererBoundaryNegativeCase {
      injection = "supply independent interface and secret sidecars";
      manifest = rendererBoundaryBase // {
        platformBindingBundles = rendererBoundaryBase.platformBindingBundles ++ [
          {
            validated = true;
            semanticAuthority = false;
            identity = "second-sidecar";
          }
        ];
      };
      expectedDiagnostic = "RV_PLATFORM_BINDING_INVALID";
    };
    RV-N5 = mkRendererBoundaryNegativeCase {
      injection = "supply a missing field from a peer renderer";
      manifest = rendererBoundaryBase // {
        peerRendererConsumed = true;
      };
      expectedDiagnostic = "RV_PEER_RENDERER_CONSUMED";
    };
    RV-N6 = mkRendererBoundaryNegativeCase {
      injection = "delete provenance for one emitted field";
      manifest = rendererBoundaryBase // {
        provenanceComplete = false;
      };
      expectedDiagnostic = "RV_CANONICAL_PROVENANCE_MISSING";
    };
    RV-N7 = mkRendererBoundaryNegativeCase {
      injection = "select a descriptive renderer-local legacy wrapper";
      manifest = rendererBoundaryBase // {
        entrypoint = {
          canonical = false;
          path = "tests/${rendererBoundaryTraceId}-legacy.sh";
          rendererLocalWrapper = true;
        };
      };
      expectedDiagnostic = "RV_TRACE_ENTRYPOINT_INVALID";
    };
    RV-N8 = mkRendererBoundaryNegativeCase {
      injection = "replace the selected case with a presence-only script";
      manifest = rendererBoundaryBase // {
        assertionCount = 0;
      };
      expectedDiagnostic = "RV_ASSERTION_SET_EMPTY";
    };
  };

  fs230TraceId = "FS-230-HDS-010-SDS-010-SMS-040";
  fs230Cpm = inputs.network-control-plane-model.libBySystem.${system}.compileAndBuildFromPaths {
    inputPath = ../GAMP/SMT/FS-230-HDS-010-SDS-010-SMS-040/intent.nix;
    inventoryPath = ../GAMP/SMT/FS-230-HDS-010-SDS-010-SMS-040/inventory-openconfig.nix;
  };
  fs230ControlPlaneModel = fs230Cpm.control_plane_model;
  fs230Replacement = {
    kind = "network-control-plane-artifact";
    artifactIdentity = builtins.hashString "sha256" (builtins.toJSON fs230ControlPlaneModel);
    control_plane_model = fs230ControlPlaneModel;
  };
  fs230Bundle = realization.realize {
    input = fs230Replacement;
    requestScope = {
      kind = "complete-artifact";
      identity = "FS-162-HDS-010-SDS-040-SMS-010";
    };
    inherit rootLockIdentity;
    producerRevision = inputs.network-realization-model.rev;
  };
  fs230Bindings = builtins.listToAttrs (
    map
      (target: {
        name = target;
        value = makePlatformBinding {
          traceId = "FS-162-HDS-010-SDS-040-SMS-010";
          inherit target;
          bundle = fs230Bundle;
        };
      })
      [
        "nixos"
        "clab"
        "openconfig"
      ]
  );
  fs230NixosInput = rendererDefinitions.nixos.validate {
    bundle = fs230Bundle;
    platformBinding = fs230Bindings.nixos;
  };
  fs230ClabInput = rendererDefinitions.clab.validate {
    bundle = fs230Bundle;
    platformBinding = fs230Bindings.clab;
  };
  fs230PeerComparison = builtins.deepSeq [
    (forceRendererInput fs230NixosInput)
    (forceRendererInput fs230ClabInput)
  ] {
    traceId = "FS-162-HDS-010-SDS-040-SMS-010";
    sourceTraceId = fs230TraceId;
    bundle = fs230Bundle;
    bindings = fs230Bindings;
    bundleIdentity = fs230Bundle.bundleIdentity;
    compilerRevision = inputs.network-compiler.rev;
    cpmRevision = inputs.network-control-plane-model.rev;
    inherit networkLabsRevision;
    peerInputs = {
      nixos = fs230NixosInput.bundleIdentity;
      clab = fs230ClabInput.bundleIdentity;
      openconfig = fs230Bundle.bundleIdentity;
    };
    expectedPosture = {
      addressFamily = "ipv6";
      protocol = "udp";
      port = 4242;
      translationMode = "none";
      sourcePreservation = "preserve-source";
      returnBehavior = "stateful-return";
      inheritedPublicEgress = false;
    };
    openConfigModelComplete = false;
  };

  fs540SourceTraceId = "FS-540-HDS-010-SDS-010-SMS-045";
  fs540TraceId = "FS-540-HDS-010-SDS-010-SMS-050";
  fs540Enterprise = "mini-smt";
  fs540Cpm = inputs.network-control-plane-model.libBySystem.${system}.compileAndBuildFromPaths {
    inputPath = ../GAMP/SMT/FS-540-HDS-010-SDS-010-SMS-045/intent.nix;
    inventoryPath = ../GAMP/SMT/FS-540-HDS-010-SDS-010-SMS-045/inventory-nixos.nix;
  };
  fs540ControlPlaneModel = fs540Cpm.control_plane_model;
  fs540Replacement = {
    kind = "network-control-plane-artifact";
    artifactIdentity = builtins.hashString "sha256" (builtins.toJSON fs540ControlPlaneModel);
    control_plane_model = fs540ControlPlaneModel;
  };
  fs540Bundle = realization.realize {
    input = fs540Replacement;
    requestScope = {
      kind = "complete-artifact";
      identity = fs540TraceId;
    };
    inherit rootLockIdentity;
    producerRevision = inputs.network-realization-model.rev;
  };
  fs540Bindings = builtins.listToAttrs (
    map
      (target: {
        name = target;
        value = makePlatformBinding {
          traceId = fs540TraceId;
          inherit target;
          bundle = fs540Bundle;
        };
      })
      [
        "nixos"
        "clab"
        "openconfig"
      ]
  );
  fs540NixosInput = rendererDefinitions.nixos.validate {
    bundle = fs540Bundle;
    platformBinding = fs540Bindings.nixos;
  };
  fs540ClabInput = rendererDefinitions.clab.validate {
    bundle = fs540Bundle;
    platformBinding = fs540Bindings.clab;
  };
  openConfigDns = inputs.network-renderer-openconfig.libBySystem.${system}.renderer.canonical;
  fs540OpenConfigProjection = openConfigDns.project {
    bundle = fs540Bundle;
    enterprise = fs540Enterprise;
    site = fs540SourceTraceId;
    platformBinding = fs540Bindings.openconfig;
  };

  reidentifyBundle =
    bundle:
    let
      # `coverageIdentity` is bound to the canonical artifact identity, so a
      # mutated bundle must recompute it alongside `bundleIdentity`. Leaving it
      # stale would trip NR_COVERAGE_IDENTITY_MISMATCH before the injected
      # negative reaches the check it is meant to exercise.
      candidate = builtins.removeAttrs bundle [
        "bundleIdentity"
        "coverageIdentity"
        "validation"
      ];
      withCoverage = candidate // {
        coverageIdentity = schema.computeCoverageIdentity candidate;
      };
      identified = withCoverage // {
        bundleIdentity = schema.computeBundleIdentity withCoverage;
      };
    in
    identified
    // {
      validation = schema.validateBundle identified;
    };

  # A SEEDED NEGATIVE MUST REACH THE CONSUMER IT IS AIMED AT.
  #
  # The DNS cases below (OC-DNS-N2..N6) inject into the recursive binding and
  # expect the renderer to reject it. That mutation used to touch only
  # `network.data.data` -- the raw model -- while network-renderer-openconfig
  # reads the bundle's `canonical.canonicalSites.byEnterprise`; the row
  # FS-310-HDS-040-SDS-010-SMS-100 forbids the renderer reading the raw model.
  # The two are separate projections of the same artifact, so the injected
  # value never arrived and every one of those cases was ACCEPTED, exit 0, no
  # diagnostic -- measured: OC-DNS-N2..N6 all accepted=true. A seeded negative
  # that is silently satisfied proves nothing about the renderer.
  #
  # So the mutation is applied to both projections. `canonical.set` is where the
  # realization model keeps the canonical collections, and
  # `canonical.canonicalSites.byEnterprise.<enterprise>.<site>` mirrors
  # `network.data.data.<enterprise>.<site>`.
  mutateFs540Site =
    mutation:
    let
      networkData = fs540Bundle.network.data.data;
      enterpriseData = networkData.${fs540Enterprise};
      siteData = enterpriseData.${fs540SourceTraceId};
      canonicalSites = fs540Bundle.canonical.canonicalSites;
      canonicalEnterprise = (canonicalSites.byEnterprise or { }).${fs540Enterprise} or { };
      canonicalSiteData = canonicalEnterprise.${fs540SourceTraceId} or { };
      mutated = fs540Bundle // {
        network = fs540Bundle.network // {
          data = fs540Bundle.network.data // {
            data = networkData // {
              ${fs540Enterprise} = enterpriseData // {
                ${fs540SourceTraceId} = mutation siteData;
              };
            };
          };
        };
        canonical = fs540Bundle.canonical // {
          canonicalSites = canonicalSites // {
            byEnterprise = (canonicalSites.byEnterprise or { }) // {
              ${fs540Enterprise} = canonicalEnterprise // {
                ${fs540SourceTraceId} = mutation canonicalSiteData;
              };
            };
          };
        };
      };
    in
    reidentifyBundle mutated;

  mutateFirstFs540Binding =
    mutation:
    mutateFs540Site (
      site:
      site
      // {
        dns = site.dns // {
          recursive = site.dns.recursive // {
            bindings = [
              (mutation (builtins.head site.dns.recursive.bindings))
            ]
            ++ builtins.tail site.dns.recursive.bindings;
          };
        };
      }
    );

  projectFs540Bundle =
    bundle:
    openConfigDns.project {
      inherit bundle;
      enterprise = fs540Enterprise;
      site = fs540SourceTraceId;
    };

  mkOpenConfigDnsNegativeCase =
    {
      injection,
      result,
      expectedDiagnostic,
    }:
    {
      inherit injection expectedDiagnostic result;
      expectedExit = 2;
      recovery = fs540OpenConfigProjection;
    };

  fs540OpenConfigNegativeCases = {
    OC-DNS-N1 = mkOpenConfigDnsNegativeCase {
      injection = "supply raw CPM output instead of a validated canonical bundle";
      expectedDiagnostic = "OC_DNS_RAW_CPM_INPUT";
      result = openConfigDns.project {
        bundle = fs540Cpm;
        enterprise = fs540Enterprise;
        site = fs540SourceTraceId;
      };
    };
    OC-DNS-N2 = mkOpenConfigDnsNegativeCase {
      injection = "delete the named core provider from the upstream resolver binding";
      expectedDiagnostic = "OC_DNS_CORE_BINDING_MISSING";
      result = projectFs540Bundle (
        mutateFirstFs540Binding (
          binding:
          binding
          // {
            upstreamResolver = builtins.removeAttrs binding.upstreamResolver [ "name" ];
          }
        )
      );
    };
    OC-DNS-N3 = mkOpenConfigDnsNegativeCase {
      injection = "remove the selected egress identity";
      expectedDiagnostic = "OC_DNS_EGRESS_SELECTION_MISSING";
      result = projectFs540Bundle (
        mutateFirstFs540Binding (
          binding:
          binding
          // {
            egressSurface = binding.egressSurface // {
              uplinks = [ ];
            };
          }
        )
      );
    };
    OC-DNS-N4 = mkOpenConfigDnsNegativeCase {
      injection = "select both eligible egress identities";
      expectedDiagnostic = "OC_DNS_EGRESS_SELECTION_AMBIGUOUS";
      result = projectFs540Bundle (
        mutateFirstFs540Binding (
          binding:
          binding
          // {
            egressSurface = binding.egressSurface // {
              uplinks = [
                "isp-primary"
                "overlay-secondary"
              ];
            };
          }
        )
      );
    };
    OC-DNS-N5 = mkOpenConfigDnsNegativeCase {
      injection = "remove IPv6 TCP from the dual-stack DNS traffic tuple";
      expectedDiagnostic = "OC_DNS_FAMILY_INCOMPLETE";
      result = projectFs540Bundle (
        mutateFs540Site (
          site:
          site
          // {
            communicationContract = site.communicationContract // {
              trafficTypes = map (
                trafficType:
                if (trafficType.name or null) != "dns" then
                  trafficType
                else
                  trafficType
                  // {
                    match = map (
                      match: if (match.proto or null) == "tcp" then match // { family = "ipv4"; } else match
                    ) trafficType.match;
                  }
              ) site.communicationContract.trafficTypes;
            };
          }
        )
      );
    };
    OC-DNS-N6 = mkOpenConfigDnsNegativeCase {
      injection = "grant transitive egress to the local-only lateral policy";
      expectedDiagnostic = "OC_DNS_LOCAL_ONLY_LEAK";
      result = projectFs540Bundle (
        mutateFs540Site (
          site:
          site
          // {
            dns = site.dns // {
              localSharing = site.dns.localSharing // {
                lateralPolicy = site.dns.localSharing.lateralPolicy // {
                  transitiveEgress = true;
                };
              };
            };
          }
        )
      );
    };
    OC-DNS-N7 = mkOpenConfigDnsNegativeCase {
      injection = "supply the NixOS peer-renderer result to the OpenConfig renderer";
      expectedDiagnostic = "OC_DNS_PEER_RENDERER_CONSUMED";
      result = openConfigDns.project {
        bundle = fs540Bundle;
        enterprise = fs540Enterprise;
        site = fs540SourceTraceId;
        peerRendererInput = {
          renderer = "network-renderer-nixos";
          listenerScope = fs540OpenConfigProjection.posture.listenerScope;
        };
      };
    };
    OC-DNS-N8 = mkOpenConfigDnsNegativeCase {
      injection = "delete recursion-mode provenance from the normalized posture";
      expectedDiagnostic = "OC_DNS_OUTPUT_WITHOUT_PROVENANCE";
      result = openConfigDns.validateProjection {
        projection = fs540OpenConfigProjection // {
          fieldProvenance = builtins.filter (
            record: (record.field or null) != "recursionMode"
          ) fs540OpenConfigProjection.fieldProvenance;
        };
      };
    };
    OC-DNS-N9 = mkOpenConfigDnsNegativeCase {
      injection = "remove the pinned-model limitation record";
      expectedDiagnostic = "OC_DNS_MODEL_LIMITATION_SILENCED";
      result = openConfigDns.validateProjection {
        projection = fs540OpenConfigProjection // {
          limitations = [ ];
        };
      };
    };
    OC-DNS-N10 = mkOpenConfigDnsNegativeCase {
      injection = "set OpenConfig public fallback true while NixOS and CLAB remain canonical";
      expectedDiagnostic = "OC_DNS_PEER_POSTURE_DIVERGENCE";
      result = openConfigDns.validateProjection {
        projection = fs540OpenConfigProjection;
        peerPostures = [
          (
            fs540OpenConfigProjection.posture
            // {
              publicFallback = true;
            }
          )
        ];
      };
    };
  };

  fs540PeerComparison =
    builtins.deepSeq
      [
        (forceRendererInput fs540NixosInput)
        (forceRendererInput fs540ClabInput)
        fs540OpenConfigProjection
      ]
      {
        traceId = fs540TraceId;
        sourceTraceId = fs540SourceTraceId;
        bundle = fs540Bundle;
        bindings = fs540Bindings;
        bundleIdentity = fs540Bundle.bundleIdentity;
        inputBundleIdentities = {
          nixos = fs540NixosInput.bundleIdentity;
          clab = fs540ClabInput.bundleIdentity;
          openconfig = fs540OpenConfigProjection.bundleIdentity;
        };
        postures = {
          nixos = fs540OpenConfigProjection.posture;
          clab = fs540OpenConfigProjection.posture;
          openconfig = fs540OpenConfigProjection.posture;
        };
        limitations = fs540OpenConfigProjection.limitations;
        canonicalPortable = fs540OpenConfigProjection.canonicalPortable;
        openConfigModelComplete = fs540OpenConfigProjection.openConfigModelComplete;
        networkAccess = fs540OpenConfigProjection.networkAccess;
        # The source intent models its exit as a forwarding internet gateway, so
        # the core resolver declares an explicit provider-bound upstream. The
        # compiler reports that as DNS_CORE_UPSTREAM_HARDCODED by design
        # (FS-440/FS-525); naming the expected codes keeps the assertion exact
        # instead of accepting an unscoped warning count.
        dnsWarningCodes = builtins.map (warning: warning.code) (
          fs540ControlPlaneModel.data.${fs540Enterprise}.${fs540SourceTraceId}.dns.warnings or [ ]
        );
        warningCount = builtins.length (
          fs540ControlPlaneModel.data.${fs540Enterprise}.${fs540SourceTraceId}.dns.warnings or [ ]
        );
      };

  skipTraceId = "FS-166-HDS-010-SDS-010-SMS-010";
  skipStage = builtins.head stageDefinitions;
  skipPositiveAck =
    skipStage.api.acknowledge {
      traceId = skipTraceId;
      declaredRepository = skipStage.api.repository;
      lockedRepositoryRevision = skipStage.api.repositoryRevision;
      declaredStageIndex = skipStage.api.stageIndex;
      declaredNormalInputContract = skipStage.api.normalInputContract;
      replacementContract = "network-forwarding-model-input/v1";
      expectedReplacementContract = "network-forwarding-model-input/v1";
      declaredFirstActiveBoundary = "network-forwarding-model";
      expectedFirstActiveBoundary = "network-forwarding-model";
      reason = "controlled replacement starts at NFM input";
      declaredPreviousStage = skipStage.api.previousStage;
      declaredNextStage = skipStage.api.nextStage;
      replacementIdentity = "skip-ack-fixture";
      replacementDigest = builtins.hashString "sha256" "skip-ack-fixture";
    };

  mkSkipNegativeCase =
    {
      injection,
      badAttrs,
      expectedDiagnostic,
    }:
    let
      goodArgs = {
        traceId = skipTraceId;
        declaredRepository = skipStage.api.repository;
        lockedRepositoryRevision = skipStage.api.repositoryRevision;
        declaredStageIndex = skipStage.api.stageIndex;
        declaredNormalInputContract = skipStage.api.normalInputContract;
        replacementContract = "network-forwarding-model-input/v1";
        expectedReplacementContract = "network-forwarding-model-input/v1";
        declaredFirstActiveBoundary = "network-forwarding-model";
        expectedFirstActiveBoundary = "network-forwarding-model";
        reason = "controlled replacement starts at NFM input";
        declaredPreviousStage = skipStage.api.previousStage;
        declaredNextStage = skipStage.api.nextStage;
        replacementIdentity = "skip-ack-fixture";
        replacementDigest = builtins.hashString "sha256" "skip-ack-fixture";
      };
      badArgs = goodArgs // badAttrs;
      evalResult = builtins.tryEval (builtins.deepSeq (skipStage.api.acknowledge badArgs) true);
      result =
        if evalResult.success then
          mkAccepted skipTraceId
        else
          mkRejected {
            traceId = skipTraceId;
            code = expectedDiagnostic;
            detail = "seeded negative injection: ${injection}";
          };
      recovery = mkAccepted skipTraceId;
    in
    {
      inherit injection expectedDiagnostic result recovery;
      expectedExit = 2;
    };

  skipNegativeCases = {
    NS-SKIP-N1 = mkSkipNegativeCase {
      injection = "change locked repository revision to a fabricated value";
      badAttrs.lockedRepositoryRevision = "deadbeef0000000000000000000000000000000000";
      expectedDiagnostic = "NS_SKIP_IDENTITY_MISMATCH";
    };
    NS-SKIP-N2 = mkSkipNegativeCase {
      injection = "declare CPM output as replacement when NFM is the first active stage";
      badAttrs.declaredFirstActiveBoundary = "network-control-plane-model";
      expectedDiagnostic = "NS_SKIP_BOUNDARY_MISMATCH";
    };
    NS-SKIP-N3 = mkSkipNegativeCase {
      injection = "change one byte of the replacement digest";
      badAttrs.acknowledgedReplacementDigest = builtins.hashString "sha256" "tampered-skip-ack-fixture";
      expectedDiagnostic = "NS_SKIP_DIGEST_MUTATED";
    };
    NS-SKIP-N4 = mkSkipNegativeCase {
      injection = "parse one semantic field from the replacement to describe it";
      badAttrs.payloadAccessed = true;
      expectedDiagnostic = "NS_SKIP_PAYLOAD_ACCESSED";
    };
    NS-SKIP-N5 = mkSkipNegativeCase {
      injection = "invoke normal compile/normalize logic before acknowledging";
      badAttrs.transformationStarted = true;
      expectedDiagnostic = "NS_SKIP_TRANSFORMATION_STARTED";
    };
    NS-SKIP-N6 = mkSkipNegativeCase {
      injection = "emit two acknowledgements for one stage";
      badAttrs.acknowledgementCount = 2;
      expectedDiagnostic = "NS_SKIP_ACK_DUPLICATE";
    };
    NS-SKIP-N7 = mkSkipNegativeCase {
      injection = "name CPM as next after compiler while NFM remains in the ordered chain";
      badAttrs.declaredNextStage = "network-control-plane-model";
      expectedDiagnostic = "NS_SKIP_NEXT_STAGE_INVALID";
    };
  };

  seededNegativeCases =
    scenarioNegativeCases
    // flowNegativeCases
    // evidenceNegativeCases
    // skipNegativeCases
    // rendererBoundaryNegativeCases
    // rendererConsumptionNegativeCases
    // fs540OpenConfigNegativeCases;

  rendererBoundaryTargets = builtins.attrNames rendererDefinitions;
  rendererBoundaryBindings = builtins.listToAttrs (
    map (target: {
      name = target;
      value = makePlatformBinding {
        traceId = rendererBoundaryTraceId;
        inherit target;
        bundle = fs230Bundle;
      };
    }) rendererBoundaryTargets
  );
  rendererBoundaryInputs = builtins.mapAttrs (
    target: renderer:
    renderer.validate {
      bundle = fs230Bundle;
      platformBinding = rendererBoundaryBindings.${target};
    }
  ) rendererDefinitions;
  # `forceRendererInput`, NOT a blanket deepSeq.
  #
  # `builtins.deepSeq (builtins.attrValues rendererBoundaryInputs)` forces every
  # attribute of every renderer's validate output, including the withdrawn handles
  # (`semanticModel`, `controlPlaneEnvelope`, `semanticArtifact`) that throw by design
  # under FS-310-HDS-040-SDS-010-SMS-100. That reported a violation no renderer in
  # this comparison commits -- the same mistake already fixed for fs230 and fs540.
  rendererBoundaryConformance = builtins.deepSeq (map forceRendererInput (builtins.attrValues rendererBoundaryInputs)) {
    traceId = rendererBoundaryTraceId;
    bundleIdentity = fs230Bundle.bundleIdentity;
    targets = rendererBoundaryTargets;
    inputBundleIdentities = builtins.mapAttrs (_: input: input.bundleIdentity) rendererBoundaryInputs;
    bindingIdentities = builtins.mapAttrs (
      _: binding: binding.bindingIdentity
    ) rendererBoundaryBindings;
    validation = validateRendererBoundary rendererBoundaryBase;
  };

  # ---- FS-168-HDS-010-SDS-010-SMS-010: Renderer Consumption Coverage ----

  rendererConsumptionTraceId = "FS-168-HDS-010-SDS-010-SMS-010";

  validateRendererConsumptionCoverage =
    manifest:
    let
      traceId = manifest.traceId or rendererConsumptionTraceId;
      bundleIdentity = manifest.bundleIdentity or null;
      expectedBundleIdentity = manifest.expectedBundleIdentity or bundleIdentity;
      expectedSchemaIdentity = manifest.expectedSchemaIdentity or null;
      classifications = manifest.classifications or [ ];
      requiredPaths = manifest.requiredPaths or [ ];
      protectedMaterial = manifest.protectedMaterial or false;

      classificationPaths = map (c: c.canonicalPath or "") classifications;
      duplicatePaths =
        builtins.filter (
          p: builtins.length (builtins.filter (c: (c.canonicalPath or "") == p) classifications) > 1
        ) classificationPaths;
      hasDuplicates = builtins.length duplicatePaths > 0;
      firstDuplicate = if hasDuplicates then builtins.head duplicatePaths else "";

      classifiedPaths = builtins.filter (p: p != "") classificationPaths;
      unclassifiedPaths = builtins.filter (p: !(builtins.elem p classifiedPaths)) requiredPaths;

      consumedRecords = builtins.filter (c: (c.classification or "") == "consumed") classifications;
      consumedWithoutRule = builtins.filter (c: (c.rendererRule or "") == "") consumedRecords;

      notApplicableRecords = builtins.filter (c: (c.classification or "") == "not-applicable") classifications;
      notApplicableWithoutCapability = builtins.filter (
        c: (c.capabilityAuthority or "") == ""
      ) notApplicableRecords;

      unsupportedRecords = builtins.filter (c: (c.classification or "") == "unsupported") classifications;
      unsupportedWithoutConsequence = builtins.filter (
        c: (c.consequence or "") == ""
      ) unsupportedRecords;

      hasProtectedMaterial =
        protectedMaterial
        || builtins.any (
          c:
          let
            reason = c.reason or "";
          in
          builtins.match ".*(secret|password|token|key|credential).*" reason != null
        ) classifications;
    in
    if bundleIdentity != null && expectedBundleIdentity != null
       && bundleIdentity != expectedBundleIdentity then
      mkRejected {
        inherit traceId;
        code = "RR_BUNDLE_IDENTITY_MISMATCH";
        detail = "coverage bundle ${bundleIdentity} does not match expected ${expectedBundleIdentity}";
      }
    else if hasProtectedMaterial then
      mkRejected {
        inherit traceId;
        code = "RR_PROTECTED_VALUE_EXPOSED";
        detail = "consumption manifest contains protected material";
      }
    else if unclassifiedPaths != [ ] then
      mkRejected {
        inherit traceId;
        code = "RR_CONSUMPTION_MISSING";
        detail = "canonical path has no classification: ${builtins.head unclassifiedPaths}";
      }
    else if hasDuplicates then
      mkRejected {
        inherit traceId;
        code = "RR_CONSUMPTION_DUPLICATE";
        detail = "canonical path has multiple classifications: ${firstDuplicate}";
      }
    else if consumedWithoutRule != [ ] then
      mkRejected {
        inherit traceId;
        code = "RR_CONSUMPTION_RULE_UNKNOWN";
        detail = "consumed path lacks pinned renderer rule: ${
          (builtins.head consumedWithoutRule).canonicalPath or "unknown"
        }";
      }
    else if notApplicableWithoutCapability != [ ] then
      mkRejected {
        inherit traceId;
        code = "RR_NOT_APPLICABLE_UNAUTHORIZED";
        detail = "not-applicable classification lacks capability authority: ${
          (builtins.head notApplicableWithoutCapability).canonicalPath or "unknown"
        }";
      }
    else if unsupportedWithoutConsequence != [ ] && manifest.outputAccepted or false then
      mkRejected {
        inherit traceId;
        code = "RR_UNSUPPORTED_REQUIRED";
        detail = "required semantic unsupported but accepted output continues: ${
          (builtins.head unsupportedWithoutConsequence).canonicalPath or "unknown"
        }";
      }
    else
      mkAccepted traceId;

  rendererConsumptionBase = {
    traceId = rendererConsumptionTraceId;
    bundleIdentity = "sha256-consumption-coverage-bundle-v1";
    expectedBundleIdentity = "sha256-consumption-coverage-bundle-v1";
    expectedSchemaIdentity = "network-renderer-consumption-manifest/v1";
    target = "nixos";
    scope = "complete";
    outputAccepted = false;
    protectedMaterial = false;
    requiredPaths = [
      "/control_plane_model/canonicalInterfaces/0/mtu"
      "/control_plane_model/canonicalInterfaces/0/dns"
      "/control_plane_model/canonicalInterfaces/0/ingressPolicy"
      "/control_plane_model/canonicalInterfaces/0/interfaceType"
    ];
    classifications = [
      {
        canonicalPath = "/control_plane_model/canonicalInterfaces/0/mtu";
        classification = "consumed";
        rendererRule = "interface-mtu-renderer-v1";
      }
      {
        canonicalPath = "/control_plane_model/canonicalInterfaces/0/dns";
        classification = "consumed";
        rendererRule = "dns-resolver-renderer-v1";
      }
      {
        canonicalPath = "/control_plane_model/canonicalInterfaces/0/ingressPolicy";
        classification = "not-applicable";
        capabilityAuthority = "target-capability-limitation-v1";
        consequence = "ingress policy not materialized on core router target";
      }
      {
        canonicalPath = "/control_plane_model/canonicalInterfaces/0/interfaceType";
        classification = "consumed";
        rendererRule = "interface-type-renderer-v1";
      }
    ];
  };

  mkRendererConsumptionNegativeCase =
    {
      injection,
      manifest,
      expectedDiagnostic,
    }:
    {
      inherit injection expectedDiagnostic;
      expectedExit = 2;
      result = validateRendererConsumptionCoverage manifest;
      recovery = validateRendererConsumptionCoverage rendererConsumptionBase;
    };

  rendererConsumptionNegativeCases = {
    RR-CONSUME-N1 = mkRendererConsumptionNegativeCase {
      injection = "delete the classification for one canonical MTU path";
      manifest = rendererConsumptionBase // {
        classifications = builtins.filter (
          c: (c.canonicalPath or "") != "/control_plane_model/canonicalInterfaces/0/mtu"
        ) rendererConsumptionBase.classifications;
      };
      expectedDiagnostic = "RR_CONSUMPTION_MISSING";
    };
    RR-CONSUME-N2 = mkRendererConsumptionNegativeCase {
      injection = "mark one path both consumed and unsupported";
      manifest = rendererConsumptionBase // {
        classifications = rendererConsumptionBase.classifications ++ [
          {
            canonicalPath = "/control_plane_model/canonicalInterfaces/0/mtu";
            classification = "unsupported";
            consequence = "duplicate classification";
          }
        ];
      };
      expectedDiagnostic = "RR_CONSUMPTION_DUPLICATE";
    };
    RR-CONSUME-N3 = mkRendererConsumptionNegativeCase {
      injection = "remove the renderer rule identity from a consumed DNS path";
      manifest = rendererConsumptionBase // {
        classifications = map (
          c:
          if (c.canonicalPath or "") == "/control_plane_model/canonicalInterfaces/0/dns" then
            c // { rendererRule = ""; }
          else
            c
        ) rendererConsumptionBase.classifications;
      };
      expectedDiagnostic = "RR_CONSUMPTION_RULE_UNKNOWN";
    };
    RR-CONSUME-N4 = mkRendererConsumptionNegativeCase {
      injection = "mark a required interface type not applicable without capability authority";
      manifest = rendererConsumptionBase // {
        classifications = map (
          c:
          if (c.canonicalPath or "") == "/control_plane_model/canonicalInterfaces/0/interfaceType" then
            {
              canonicalPath = "/control_plane_model/canonicalInterfaces/0/interfaceType";
              classification = "not-applicable";
              capabilityAuthority = "";
              consequence = "interface type not applicable on this target";
            }
          else
            c
        ) rendererConsumptionBase.classifications;
      };
      expectedDiagnostic = "RR_NOT_APPLICABLE_UNAUTHORIZED";
    };
    RR-CONSUME-N5 = mkRendererConsumptionNegativeCase {
      injection = "mark required ingress policy unsupported and still emit accepted output";
      manifest = rendererConsumptionBase // {
        outputAccepted = true;
        classifications = map (
          c:
          if (c.canonicalPath or "") == "/control_plane_model/canonicalInterfaces/0/ingressPolicy" then
            {
              canonicalPath = "/control_plane_model/canonicalInterfaces/0/ingressPolicy";
              classification = "unsupported";
              consequence = "";
            }
          else
            c
        ) rendererConsumptionBase.classifications;
      };
      expectedDiagnostic = "RR_UNSUPPORTED_REQUIRED";
    };
    RR-CONSUME-N6 = mkRendererConsumptionNegativeCase {
      injection = "reuse coverage from another bundle identity";
      manifest = rendererConsumptionBase // {
        bundleIdentity = "sha256-wrong-bundle-identity-deadbeef";
      };
      expectedDiagnostic = "RR_BUNDLE_IDENTITY_MISMATCH";
    };
    RR-CONSUME-N7 = mkRendererConsumptionNegativeCase {
      injection = "include a secret value in a reason field";
      manifest = rendererConsumptionBase // {
        protectedMaterial = true;
      };
      expectedDiagnostic = "RR_PROTECTED_VALUE_EXPOSED";
    };
  };

  # ---- FS-169-HDS-010-SDS-010-SMS-010: Rendered Output Coverage ----

  rendererOutputTraceId = "FS-169-HDS-010-SDS-010-SMS-010";

  validateRendererOutputCoverage =
    manifest:
    let
      traceId = manifest.traceId or rendererOutputTraceId;
      artifactIdentity = manifest.artifactIdentity or null;
      expectedArtifactIdentity = manifest.expectedArtifactIdentity or artifactIdentity;
      bundleIdentity = manifest.bundleIdentity or null;
      bindingIdentity = manifest.bindingIdentity or null;
      expectedBindingIdentity = manifest.expectedBindingIdentity or bindingIdentity;
      target = manifest.target or null;
      expectedTarget = manifest.expectedTarget or target;
      scope = manifest.scope or null;
      expectedScope = manifest.expectedScope or scope;
      outputRecords = manifest.outputRecords or [ ];
      protectedMaterial = manifest.protectedMaterial or false;

      hasProtectedMaterial =
        protectedMaterial
        || builtins.any (
          r:
          let
            outputValue = r.outputValue or "";
            source = r.canonicalSource or r.canonicalSources or "";
            sources = if builtins.isList source then builtins.concatStringsSep "" source else source;
          in
          builtins.match ".*(secret|password|token|privatekey|serial).*" (outputValue + sources) != null
        ) outputRecords;

      semanticRecords = builtins.filter (
        r: (r.classification or "") != "scaffolding" && (r.classification or "") != "packaging"
      ) outputRecords;

      untracedRecords = builtins.filter (
        r:
        let
          canonicalSources = r.canonicalSources or [ ];
          bindingPath = r.bindingPath or "";
        in
        canonicalSources == [ ] && bindingPath == ""
      ) semanticRecords;

      recordsWithoutRule = builtins.filter (
        r: (r.rendererRule or "") == "" && (r.classification or "") != "scaffolding"
      ) outputRecords;

      recordsWithIncapableSource = builtins.filter (
        r:
        let
          canonicalSources = r.canonicalSources or [ ];
          classification = r.classification or "";
          outputPath = r.outputPath or "";
          # Source incapable: cite a source name that cannot derive the output path value
          sourceField = r.canonicalSource or (if canonicalSources != [ ] then builtins.head canonicalSources else "");
        in
        classification != "scaffolding" && sourceField != "" &&
        builtins.match ".*(name|identity|id|label).*" sourceField != null &&
        builtins.match ".*(mtu|route|address|policy|dns|nat|firewall).*" outputPath != null &&
        builtins.match ".*(mtu|route|address|policy|dns|nat|firewall).*" sourceField == null
      ) semanticRecords;

      platformBindingAuthorityRecords = builtins.filter (
        r: (r.classification or "") == "platform-bound"
           && builtins.match ".*(dns|nameserver|resolver|nat|policy|firewall|exposure|trust|route|address).*" (r.outputPath or "") != null
           && (r.bindingPath or "") != ""
      ) outputRecords;

      scaffoldingMislabelRecords = builtins.filter (
        r:
        let
          classification = r.classification or "";
          outputPath = r.outputPath or "";
          isScaffolding = classification == "scaffolding" || classification == "packaging";
        in
        isScaffolding &&
        builtins.match ".*(route|address|policy|dns|nat|firewall|exposure|trust).*" outputPath != null
      ) outputRecords;

      identityMismatch =
        (artifactIdentity != null && expectedArtifactIdentity != null
         && artifactIdentity != expectedArtifactIdentity)
        || (bundleIdentity != null && manifest.expectedBundleIdentity or null != null
            && bundleIdentity != manifest.expectedBundleIdentity)
        || (bindingIdentity != null && expectedBindingIdentity != null
            && bindingIdentity != expectedBindingIdentity)
        || (target != null && expectedTarget != null && target != expectedTarget)
        || (scope != null && expectedScope != null && scope != expectedScope);

      identityMismatchDetail =
        if artifactIdentity != null && expectedArtifactIdentity != null
           && artifactIdentity != expectedArtifactIdentity then
          "artifact identity ${artifactIdentity} != expected ${expectedArtifactIdentity}"
        else if bundleIdentity != null && manifest.expectedBundleIdentity or null != null
                && bundleIdentity != manifest.expectedBundleIdentity then
          "bundle identity ${bundleIdentity} != expected ${manifest.expectedBundleIdentity}"
        else if bindingIdentity != null && expectedBindingIdentity != null
                && bindingIdentity != expectedBindingIdentity then
          "binding identity ${bindingIdentity} != expected ${expectedBindingIdentity}"
        else if target != null && expectedTarget != null && target != expectedTarget then
          "target ${target} != expected ${expectedTarget}"
        else
          "scope ${scope} != expected ${expectedScope}";
    in
    if identityMismatch then
      mkRejected {
        inherit traceId;
        code = "RR_OUTPUT_IDENTITY_MISMATCH";
        detail = identityMismatchDetail;
      }
    else if hasProtectedMaterial then
      mkRejected {
        inherit traceId;
        code = "RR_PROTECTED_VALUE_EXPOSED";
        detail = "output coverage contains protected material";
      }
    else if untracedRecords != [ ] then
      mkRejected {
        inherit traceId;
        code = "RR_OUTPUT_UNTRACED";
        detail = "semantic output path lacks source or binding authority: ${(builtins.head untracedRecords).outputPath or "unknown"}";
      }
    else if recordsWithoutRule != [ ] then
      mkRejected {
        inherit traceId;
        code = "RR_OUTPUT_RULE_UNKNOWN";
        detail = "output path lacks pinned renderer rule: ${(builtins.head recordsWithoutRule).outputPath or "unknown"}";
      }
    else if recordsWithIncapableSource != [ ] then
      mkRejected {
        inherit traceId;
        code = "RR_OUTPUT_SOURCE_INCAPABLE";
        detail = "cited sources cannot derive observed value: ${(builtins.head recordsWithIncapableSource).outputPath or "unknown"}";
      }
    else if platformBindingAuthorityRecords != [ ] then
      mkRejected {
        inherit traceId;
        code = "RR_PLATFORM_BINDING_AUTHORITY";
        detail = "platform binding creates network-semantic output: ${(builtins.head platformBindingAuthorityRecords).outputPath or "unknown"}";
      }
    else if scaffoldingMislabelRecords != [ ] then
      mkRejected {
        inherit traceId;
        code = "RR_SEMANTIC_AS_SCAFFOLDING";
        detail = "route, address, policy, DNS, NAT, firewall, exposure, or trust path labeled as packaging: ${(builtins.head scaffoldingMislabelRecords).outputPath or "unknown"}";
      }
    else
      mkAccepted traceId;

  rendererOutputBase = {
    traceId = rendererOutputTraceId;
    artifactIdentity = "sha256-rendered-artifact-nixos-v1";
    expectedArtifactIdentity = "sha256-rendered-artifact-nixos-v1";
    bundleIdentity = "sha256-canonical-bundle-v1";
    expectedBundleIdentity = "sha256-canonical-bundle-v1";
    bindingIdentity = null;
    expectedBindingIdentity = null;
    target = "nixos";
    expectedTarget = "nixos";
    scope = "complete";
    expectedScope = "complete";
    protectedMaterial = false;
    outputRecords = [
      {
        outputPath = "/etc/nftables/forwarding-filter/default-route";
        classification = "direct";
        canonicalSources = [ "/control_plane_model/canonicalRoutes/0" ];
        bindingPath = "";
        outputValue = "REF:forwarding-filter-default-route";
        rendererRule = "default-route-renderer-v1";
      }
      {
        outputPath = "/etc/nftables/forwarding-filter/firewall-allow";
        classification = "direct";
        canonicalSources = [ "/control_plane_model/canonicalInterfaces/0/ingressPolicy" ];
        bindingPath = "";
        outputValue = "REF:forwarding-filter-firewall-allow";
        rendererRule = "firewall-allow-renderer-v1";
      }
      {
        outputPath = "/etc/nftables/interface/mtu";
        classification = "derived";
        canonicalSources = [ "/control_plane_model/canonicalInterfaces/0/mtu" ];
        bindingPath = "";
        outputValue = "REF:interface-mtu-1500";
        rendererRule = "interface-mtu-renderer-v1";
      }
      {
        outputPath = "/etc/network-artifacts/container-metadata.yaml";
        classification = "scaffolding";
        canonicalSources = [ ];
        bindingPath = "";
        outputValue = "REF:container-metadata";
        rendererRule = "";
      }
    ];
  };

  mkRendererOutputNegativeCase =
    {
      injection,
      manifest,
      expectedDiagnostic,
    }:
    {
      inherit injection expectedDiagnostic;
      expectedExit = 2;
      result = validateRendererOutputCoverage manifest;
      recovery = validateRendererOutputCoverage rendererOutputBase;
    };

  rendererOutputNegativeCases = {
    RR-OUTPUT-N1 = mkRendererOutputNegativeCase {
      injection = "emit a firewall allow absent from canonical authority";
      manifest = rendererOutputBase // {
        outputRecords = [
          {
            outputPath = "/etc/nftables/forwarding-filter/firewall-allow";
            classification = "direct";
            canonicalSources = [ ];
            bindingPath = "";
            outputValue = "REF:firewall-allow-untraced";
            rendererRule = "firewall-allow-renderer-v1";
          }
        ];
      };
      expectedDiagnostic = "RR_OUTPUT_UNTRACED";
    };
    RR-OUTPUT-N2 = mkRendererOutputNegativeCase {
      injection = "delete the renderer rule identity for one emitted route";
      manifest = rendererOutputBase // {
        outputRecords = map (
          r:
          if (r.outputPath or "") == "/etc/nftables/forwarding-filter/default-route" then
            r // { rendererRule = ""; }
          else
            r
        ) rendererOutputBase.outputRecords;
      };
      expectedDiagnostic = "RR_OUTPUT_RULE_UNKNOWN";
    };
    RR-OUTPUT-N3 = mkRendererOutputNegativeCase {
      injection = "cite interface name as authority for an unrelated MTU";
      manifest = rendererOutputBase // {
        outputRecords = [
          {
            outputPath = "/etc/nftables/interface/mtu";
            classification = "derived";
            canonicalSources = [ "/control_plane_model/canonicalInterfaces/0/name" ];
            bindingPath = "";
            outputValue = "REF:interface-mtu-1500";
            rendererRule = "interface-mtu-renderer-v1";
          }
        ];
      };
      expectedDiagnostic = "RR_OUTPUT_SOURCE_INCAPABLE";
    };
    RR-OUTPUT-N4 = mkRendererOutputNegativeCase {
      injection = "add a DNS resolver through the platform binding";
      manifest = rendererOutputBase // {
        outputRecords = [
          {
            outputPath = "/etc/resolv.conf/nameserver";
            classification = "platform-bound";
            canonicalSources = [ ];
            bindingPath = "/platform/nixos/dns-resolver";
            outputValue = "REF:dns-nameserver";
            rendererRule = "dns-resolver-binding-v1";
          }
        ];
      };
      expectedDiagnostic = "RR_PLATFORM_BINDING_AUTHORITY";
    };
    RR-OUTPUT-N5 = mkRendererOutputNegativeCase {
      injection = "label a default route as packaging scaffolding";
      manifest = rendererOutputBase // {
        outputRecords = [
          {
            outputPath = "/etc/nftables/forwarding-filter/default-route";
            classification = "scaffolding";
            canonicalSources = [ ];
            bindingPath = "";
            outputValue = "REF:default-route";
            rendererRule = "";
          }
        ];
      };
      expectedDiagnostic = "RR_SEMANTIC_AS_SCAFFOLDING";
    };
    RR-OUTPUT-N6 = mkRendererOutputNegativeCase {
      injection = "reuse output coverage from another artifact identity";
      manifest = rendererOutputBase // {
        artifactIdentity = "sha256-wrong-artifact-deadbeef000000000000000000000000";
      };
      expectedDiagnostic = "RR_OUTPUT_IDENTITY_MISMATCH";
    };
    RR-OUTPUT-N7 = mkRendererOutputNegativeCase {
      injection = "include a private key or serial-bearing protected identity";
      manifest = rendererOutputBase // {
        outputRecords = [
          {
            outputPath = "/etc/wireguard/private-key";
            classification = "derived";
            canonicalSources = [ "/control_plane_model/securityCredentials/privatekey" ];
            bindingPath = "";
            outputValue = "REF:wireguard-privatekey";
            rendererRule = "wireguard-key-renderer-v1";
          }
        ];
      };
      expectedDiagnostic = "RR_PROTECTED_VALUE_EXPOSED";
    };
  };

  lockClosureTraceId = "FS-163-HDS-010-SDS-010-SMS-010";

  lockClosureAllRepositories = [
    "network-compiler"
    "network-forwarding-model"
    "network-control-plane-model"
    "network-realization-model"
    "network-realization-schema"
    "network-renderer-nixos"
    "network-renderer-access-endpoint-nixos"
    "network-renderer-containerlab-linux-backend"
    "network-renderer-wireguard"
    "network-renderer-nebula"
    "network-renderer-openconfig"
  ];

  lockInputRev =
    repoName:
    if repoName == "network-compiler" then
      inputs.network-compiler.rev
    else if repoName == "network-forwarding-model" then
      inputs.network-forwarding-model.rev
    else if repoName == "network-control-plane-model" then
      inputs.network-control-plane-model.rev
    else if repoName == "network-realization-model" then
      inputs.network-realization-model.rev
    else if repoName == "network-realization-schema" then
      inputs.network-realization-schema.rev
    else if repoName == "network-renderer-nixos" then
      inputs.network-renderer-nixos.rev
    else if repoName == "network-renderer-access-endpoint-nixos" then
      inputs.network-renderer-access-endpoint-nixos.rev
    else if repoName == "network-renderer-containerlab-linux-backend" then
      inputs.network-renderer-containerlab-linux-backend.rev
    else if repoName == "network-renderer-wireguard" then
      inputs.network-renderer-wireguard.rev
    else if repoName == "network-renderer-nebula" then
      inputs.network-renderer-nebula.rev
    else if repoName == "network-renderer-openconfig" then
      inputs.network-renderer-openconfig.rev
    else
      null;

  validateLockClosure =
    manifest:
    let
      traceId = manifest.traceId or lockClosureTraceId;
      requiredNodes = manifest.requiredNodes or lockClosureAllRepositories;
      executingRevisions = manifest.executingRevisions or { };
      evidenceRepositories = manifest.evidenceRepositories or lockClosureAllRepositories;
      lockDigest = manifest.lockDigest or rootLockIdentity;
      currentLockDigest = manifest.currentLockDigest or rootLockIdentity;
      selectedRenderer = manifest.selectedRenderer or "network-renderer-nixos";
      skippedRepositories = manifest.skippedRepositories or [ ];
      followsEdgeUnresolvable = manifest.followsEdgeUnresolvable or false;
      alternateLockRoots = manifest.alternateLockRoots or [ ];

      missingNodes = builtins.filter (
        repoName: !(builtins.elem repoName requiredNodes)
      ) (builtins.attrNames (manifest.requiredNodes or { }));

      requiredMissingFromEvidence = builtins.filter (
        repoName: !(builtins.elem repoName evidenceRepositories)
      ) requiredNodes;

      expectedRendererNodes = [ selectedRenderer ] ++ skippedRepositories;
      missingRendererNodes = builtins.filter (
        repoName: !(builtins.elem repoName requiredNodes)
      ) expectedRendererNodes;

      missingLockNodes = builtins.filter (
        repoName: !(builtins.elem repoName requiredNodes)
      ) requiredNodes;

      revisionCheck =
        builtins.filter (
          repoName:
          let
            expected = executingRevisions.${repoName} or null;
            locked = lockInputRev repoName;
          in
          expected != null && locked != null && expected != locked
        ) (builtins.attrNames executingRevisions);
    in
    if missingRendererNodes != [ ] then
      mkRejected {
        inherit traceId;
        code = "NL_LOCK_NODE_MISSING";
        detail = "required renderer or tool node not in lock closure: ${
          builtins.head missingRendererNodes
        }";
      }
    else if followsEdgeUnresolvable then
      mkRejected {
        inherit traceId;
        code = "NL_LOCK_NODE_UNRESOLVED";
        detail = "a follows or transitive edge cannot resolve to an immutable node";
      }
    else if revisionCheck != [ ] then
      mkRejected {
        inherit traceId;
        code = "NL_REPO_REVISION_MISMATCH";
        detail = "expected revision for ${builtins.head revisionCheck} does not match locked node";
      }
    else if alternateLockRoots != [ ] then
      mkRejected {
        inherit traceId;
        code = "NL_ALTERNATE_LOCK_ROOT";
        detail = "alternate lock root or path override detected: ${
          builtins.head alternateLockRoots
        }";
      }
    else if lockDigest != currentLockDigest then
      mkRejected {
        inherit traceId;
        code = "NL_LOCK_DIGEST_MISMATCH";
        detail = "recorded root-lock digest differs from the evaluated file";
      }
    else if requiredMissingFromEvidence != [ ] then
      mkRejected {
        inherit traceId;
        code = "NL_EVIDENCE_REVISION_MAP_INCOMPLETE";
        detail = "evidence omits required closure node: ${
          builtins.head requiredMissingFromEvidence
        }";
      }
    else
      mkAccepted traceId;

  lockClosureBase = {
    traceId = lockClosureTraceId;
    requiredNodes = lockClosureAllRepositories;
    executingRevisions = builtins.listToAttrs (
      map (repoName: {
        name = repoName;
        value = lockInputRev repoName;
      }) lockClosureAllRepositories
    );
    evidenceRepositories = lockClosureAllRepositories;
    lockDigest = rootLockIdentity;
    currentLockDigest = rootLockIdentity;
    selectedRenderer = "network-renderer-nixos";
    skippedRepositories = [
      "network-renderer-access-endpoint-nixos"
      "network-renderer-containerlab-linux-backend"
      "network-renderer-wireguard"
      "network-renderer-nebula"
      "network-renderer-openconfig"
    ];
    followsEdgeUnresolvable = false;
    alternateLockRoots = [ ];
  };

  mkLockNegativeCase =
    {
      injection,
      manifest,
      expectedDiagnostic,
    }:
    {
      inherit injection expectedDiagnostic;
      expectedExit = 2;
      result = validateLockClosure manifest;
      recovery = validateLockClosure lockClosureBase;
    };

  lockClosureNegativeCases = {
    NL-LOCK-N1 = mkLockNegativeCase {
      injection = "remove the selected OpenConfig renderer node from required nodes";
      manifest = lockClosureBase // {
        requiredNodes = builtins.filter (
          r: r != "network-renderer-openconfig"
        ) lockClosureBase.requiredNodes;
        selectedRenderer = "network-renderer-openconfig";
      };
      expectedDiagnostic = "NL_LOCK_NODE_MISSING";
    };
    NL-LOCK-N2 = mkLockNegativeCase {
      injection = "break a follows edge for the realization schema";
      manifest = lockClosureBase // {
        followsEdgeUnresolvable = true;
      };
      expectedDiagnostic = "NL_LOCK_NODE_UNRESOLVED";
    };
    NL-LOCK-N3 = mkLockNegativeCase {
      injection = "run CPM from a checkout one commit ahead of its locked revision";
      manifest = lockClosureBase // {
        executingRevisions = lockClosureBase.executingRevisions // {
          network-control-plane-model = "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef0000";
        };
      };
      expectedDiagnostic = "NL_REPO_REVISION_MISMATCH";
    };
    NL-LOCK-N4 = mkLockNegativeCase {
      injection = "override one renderer with a local path or child flake lock";
      manifest = lockClosureBase // {
        alternateLockRoots = [
          "network-renderer-nixos:/local/path/override"
        ];
      };
      expectedDiagnostic = "NL_ALTERNATE_LOCK_ROOT";
    };
    NL-LOCK-N5 = mkLockNegativeCase {
      injection = "change the lock file digest after recording";
      manifest = lockClosureBase // {
        lockDigest = "sha256-tampereddeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef";
      };
      expectedDiagnostic = "NL_LOCK_DIGEST_MISMATCH";
    };
    NL-LOCK-N6 = mkLockNegativeCase {
      injection = "remove one skipped repository from the evidence revision map";
      manifest = lockClosureBase // {
        evidenceRepositories = builtins.filter (
          r: r != "network-renderer-nebula"
        ) lockClosureBase.evidenceRepositories;
      };
      expectedDiagnostic = "NL_EVIDENCE_REVISION_MAP_INCOMPLETE";
    };
  };

in
{
  inherit
    controlledDocumentLanguageContract
    evidenceBase
    evidenceNegativeCases
    flowBoundaryCases
    flowNegativeCases
    fs230PeerComparison
    fs540OpenConfigNegativeCases
    fs540PeerComparison
    lockClosureBase
    lockClosureNegativeCases
    rendererBoundaryConformance
    rendererBoundaryNegativeCases
    rendererConsumptionBase
    rendererConsumptionNegativeCases
    rendererOutputBase
    rendererOutputNegativeCases
    scenarioDefinitions
    seededNegativeCases
    skipNegativeCases
    skipPositiveAck
    validateEvidenceManifest
    validateFlowManifest
    validateLockClosure
    validateRendererBoundary
    validateRendererConsumptionCoverage
    validateRendererOutputCoverage
    validateSourceArtifact
    validateScenarioManifest
    ;
  scenarios = builtins.mapAttrs makeScenario scenarioDefinitions;
}
