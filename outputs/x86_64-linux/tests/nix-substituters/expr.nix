# nixpkgs appends https://cache.nixos.org via mkAfter; guard against a future
# substituter/trusted-key override dropping the official cache again.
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
  && !(lib.any (lib.hasPrefix "https://nix-cache.writefor.fun/") settings.substituters)
)
