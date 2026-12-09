{
  layer = "SMT";
  traceId = "FS-320-HDS-040-SDS-010-SMS-060";
  canonicalSms = "the platform GAMP/SMS/FS-320-HDS-040-SDS-010-SMS-060.md";
  titleSlug = "nixos-interface-role-classification";
  evidenceBoundary = "construction-only";
  source = null;
  status = "OK";
  evidence = {
    observedResult = "network-labs/tests/FS-320-HDS-040-SDS-010-SMS-060.sh proves canonical interface-role classification: a realized lab bundle resolves core WAN/transit and access local-adapter/transit roles from explicit role facts, the host render succeeds, and sourceKind-only interfaces fail closed with the missing-CPM-role diagnostic.";
  };
}
