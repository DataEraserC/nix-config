# The downstream substituters override uses mkForce, which also discards
# nixpkgs' own mkAfter definition for https://cache.nixos.org. Guard against
# dropping the official cache (and its signing key) again.
{
  lib,
  outputs,
}:
let
  officialCache = "https://cache.nixos.org";
  officialKey = "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=";
in
lib.genAttrs (builtins.attrNames outputs.nixosConfigurations) (
  name:
  let
    settings = outputs.nixosConfigurations.${name}.config.nix.settings;
  in
  builtins.elem officialCache (map (lib.removeSuffix "/") settings.substituters)
  && builtins.elem officialKey settings.trusted-public-keys
)
