# Downstream private secrets: where to find them

Downstream's private secrets repository (`DataEraserC/nix-secrets`) is the nested git checkout at
the main nix-config checkout's `secrets/` directory, normally `/home/nixos/nix-config/secrets`. The
parent repository ignores its untracked files, so a task worktree's `secrets/` holds only this
repository's tracked declarations. Read the private files from the main path the flake input names;
`flake.nix`'s `mysecrets` input (`git+file:////home/nixos/nix-config/secrets?shallow=1`) is the
source of truth if the location is unclear.

- agenix ciphertext: `secrets/agenix/` in that checkout (the `${mysecrets}/agenix` prefix in
  `secrets/nixos*.nix`)
- public keys and publishable material: `secrets/public/`
- declarations (`nixos.nix`, `darwin.nix`, `README.md`, `Justfile`): tracked in this repository,
  sharing the same `secrets/` directory

Upstream docs and the `nix-config-secrets` skill mention `~/codes/nix-secrets`; that path does not
exist downstream. Do not look for it there. Never read a decrypted secret.
