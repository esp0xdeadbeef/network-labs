# The canonical Hetz consumer still reads active-lab/intent.nix directly.
# Route that compatibility entrypoint through the host-specific selector so
# The current lab source resolves to the real testing intent for every host target.
import ../current-lab/intent-s-router-hetz.nix
