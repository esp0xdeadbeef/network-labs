{ ... }:

{
  sops.secrets."clients/client-01/identity/mac" = { sopsFile = ../fixtures/protected-test-secrets/emulated-testnet/secrets/sops-s-router-nixos.yaml; };
  sops.secrets."clients/client-01/credentials/pppoePassword" = { sopsFile = ../fixtures/protected-test-secrets/emulated-testnet/secrets/sops-s-router-nixos.yaml; };
}
