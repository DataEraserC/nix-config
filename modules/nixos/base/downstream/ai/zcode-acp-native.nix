# The zcode ACP stack module is now maintained in the zcode-acp-native repo.
# Host-specific wiring (enable flag, WebMux agent bindings, multi-instance
# account config) stays in nix-config.
{ inputs, ... }:
{
  imports = [ inputs.zcode-acp-native.nixosModules.default ];
}
