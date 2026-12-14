# Downstream-only just recipes, imported at the end of Justfile.
# Keep Justfile byte-identical to upstream (two tiny downstream deltas
# excepted: the niri default-mode and the evalTests memory guard in `test`):
# upstream additions or edits merge cleanly, and downstream recipes live
# here instead of colliding with them.

############################################################################
#
#  NixOS WSL related commands
#
#  WARNING: current do not work bcs https://github.com/casey/just/pull/2798
#
############################################################################

[linux]
wsl-work mode="switch-notify" verbosity="normal":
  #!/usr/bin/env nu
  use {{utils_nu}} *;
  nixos-switch wsl-work {{mode}} {{verbosity}}

[linux]
wsl mode="switch-notify" verbosity="normal":
  #!/usr/bin/env nu
  use {{utils_nu}} *;
  nixos-switch wsl-y9000p2025 {{mode}} {{verbosity}}

# Deploy a host from this machine over SSH instead of switching the machine the
# command runs on (that stays `just <host>` on the host itself).
#
#   just deploy-remote wsl-work root@10.126.126.170 8022
[linux]
[group('nix')]
deploy-remote name target port="22" mode="switch":
  #!/usr/bin/env nu
  use {{utils_nu}} *;
  nixos-deploy {{name}} {{target}} {{port}} {{mode}}

############################################################################
#
#  Nix-On-Droid related commands
#
############################################################################

droid mode="default":
  #!/usr/bin/env nu
  use {{utils_nu}} *;
  nod-switch mondrian {{mode}}

############################################################################
#
#  nur-packages input sync
#
############################################################################

# Copy this flake's pinned input revisions (whatever `inputs.nur-DataEraserC`
# follows) into the nur-packages checkout, so the binary cache that repository's
# CI builds matches what this flake evaluates. Run it after bumping nixpkgs,
# then commit and push nur-packages. The reverse half lives in
# tools/nix-config-follows.txt there: its nightly update skips these inputs.
[linux]
[group('nix')]
nur-sync dir="~/Documents/code/nur-packages":
  #!/usr/bin/env nu
  let nur = ("{{dir}}" | path expand)
  python3 $"($nur)/tools/update-flake-inputs.py" --sync-only --from "{{justfile_directory()}}/flake.lock"

############################################################################
#
#  Nix build memory guard
#
############################################################################

# Build a derivation in a user systemd scope with the client-side memory
# limits from vars/nix-build-guard.nix. Pass derivation targets only;
# `--no-link --print-build-logs` are added by the wrapper.
[linux]
[group('nix')]
build-limited *args:
  #!/usr/bin/env nu
  use {{utils_nu}} *;
  nix-build-limited {{args}}

############################################################################
#
#  NixOS Desktop related commands (downstream variants)
#
############################################################################

[linux]
[group('desktop')]
gnome-wayland mode="switch-notify" verbosity="normal":
  #!/usr/bin/env nu
  use {{utils_nu}} *;
  nixos-switch "ai-gnome-wayland" {{mode}} {{verbosity}}
  # nixos-switch $"(hostname)-gnome-wayland" {{mode}} {{verbosity}}

[linux]
[group('desktop')]
kde-wayland mode="switch-notify" verbosity="normal":
  #!/usr/bin/env nu
  use {{utils_nu}} *;
  nixos-switch "ai-kde-wayland" {{mode}} {{verbosity}}
  # nixos-switch $"(hostname)-kde-wayland" {{mode}} {{verbosity}}
