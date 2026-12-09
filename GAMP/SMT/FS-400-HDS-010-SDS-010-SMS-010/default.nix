{
  layer = "SMT";
  traceId = "FS-400-HDS-010-SDS-010-SMS-010";
  canonicalSms = "the platform GAMP/SMS/FS-400-HDS-010-SDS-010-SMS-010.md";
  titleSlug = "ipv6-internet-mode-selection";
  evidenceBoundary = "construction-only";
  source = null;
  status = "OK";
  evidence = {
    observedResult = "network-labs/tests/FS-400-HDS-010-SDS-010-SMS-010.sh proves the explicit IPv6 mode gate: the unselected ULA scenario emits nat66-explicit-selection-required and no ULA NAT66 record, and the same scenario with an explicit NAT66 selection emits the ula-nat66 record.";
  };
}
