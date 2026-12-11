# Home-side downstream modules, the counterpart of modules/nixos/base/downstream:
# downstream-only behavior lives here instead of being patched into an upstream
# file, each module gated by its own `modules.<name>.enable`. A module that is
# the home half of a NixOS module reuses the same option path, so one host flag
# switches both sides.
{ mylib, ... }:
{
  imports = mylib.scanPaths ./.;
}
