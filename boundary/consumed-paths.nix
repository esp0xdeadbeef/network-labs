# THE CONSUMED-PATH DECLARATION FOR network-labs.
#
# FS-172-HDS-020-SDS-010-SMS-010: "every canonical JSON pointer a repository reads
# is declared, and every declared pointer is actually read". The audit is
# `tests/FS-172-HDS-020-SDS-010-SMS-010-boundary-manifest.sh`.
#
# AUTHOR IT FROM THE FS ROWS THIS REPOSITORY IMPLEMENTS, NOT FROM WHAT THE CODE
# READS. A declaration copied out of the source describes the current
# implementation, which is what the audit exists to constrain; adding a path to
# silence the audit is a lie about the boundary
# (FS-172-HDS-020-SDS-010-SMS-010 §Module Responsibilities).
#
# network-labs is the construction evidence for the FS-540 OpenConfig recursive
# DNS peer posture row: `lib/validation-scheme.nix` realizes one schema-valid
# canonical bundle and mutates its canonical site projection so the FS-540
# seeded negatives reach the renderer that reads it. The validated bundle's
# canonical site collection is the only canonical collection the lab maps; the
# raw replacement artifact it also validates is upstream input to the
# realization stage, not a canonical renderer input.
#
# Entries are EXACT dotted pointers with the FS row that grants each one.
# A wildcard, a bracket, a prefix or a bare section name is not a declaration and
# fails as BOUNDARY_CONTRACT_WIDENED.
[
  {
    pointer = "canonicalSites.byEnterprise";
    fs = "FS-540-HDS-010-SDS-010-SMS-050";
    why = "the validated bundle's canonical site records, grouped by enterprise (FS-310-HDS-040-SDS-010-SMS-100 names the collection); the FS-540 OpenConfig DNS peer-posture construction mutates this projection so its seeded negatives reach the renderer, and the lab maps no other canonical collection";
  }
]
