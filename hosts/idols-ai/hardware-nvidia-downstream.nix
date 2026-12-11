# Downstream hardware deltas for idols-ai, kept out of hardware-nvidia.nix so
# that file stays close to upstream.
#
# Guesthouse GPU-PV pins the 615 driver (see
# modules/nixos/base/downstream/hardware/guesthouse.nix), which moves the host off
# 595 and forces a 32-bit steam rebuild. Off while GPU-PV is re-evaluated.
{
  # modules.guesthouse.enable = true;
}
