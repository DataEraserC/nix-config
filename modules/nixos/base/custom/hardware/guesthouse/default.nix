# ===============================================================================
#
# Guesthouse - share one GPU between the host and KVM guests (GPU-PV on KVM).
#
# The upstream flake provides the package and `programs.guesthouse`; this wrapper
# adds the project's option namespace and pins the NVIDIA driver branch the
# release was tested on. Guesthouse loads NVIDIA's open kernel modules and only
# supports branches 615 and 620: nixpkgs 26.11 ships 595, and on an untested
# branch Linux guests get no GPU at all. The pin is forced while this module is
# enabled, so the host setting cannot drift onto an untested branch.
#
# The flake input follows our nixpkgs, so its GTK/QEMU closure resolves to the
# same store paths as the rest of the system.
#
# Machines are managed with `guesthouse` (GUI) or `guesthouse-vm` (CLI); the
# module sets up /dev/kvm access, the bridge helper, and the OVMF descriptors.
#
# ===============================================================================
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.modules.guesthouse;
  system = pkgs.stdenv.hostPlatform.system;

  # From TESTED_VERSIONS in linux/app-core/src/linux/driver_versions.rs.
  # Hashes are the ones in the upstream docs/nixos.md for this release.
  testedDriver = config.boot.kernelPackages.nvidiaPackages.mkDriver {
    version = "615.78.08";
    sha256_64bit = "sha256-Pj9t3cLudnoIGFMAr3vjyyhuznZpjS3eNSRZl4LQf/4=";
    openSha256 = "sha256-HBINiOjL0ZJLIAJeNIBYHBnwgUXtNwPPtnFpAI1YwF4=";
    settingsSha256 = "sha256-inDRpG02sdDgHmlqgu/DsgK8OFdOt1fZIYyXdhlGC/c=";
    persistencedSha256 = "sha256-RzeR6Ldct6MUxjnXRyThdh5Y3jjMehTVg85MtwuWNX4=";
  };
in
{
  imports = [ inputs.guesthouse.nixosModules.default ];

  options.modules.guesthouse = {
    enable = lib.mkEnableOption "Guesthouse, sharing the host GPU with KVM guests via GPU-PV";

    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "alice" ];
      description = ''
        Users who may start machines without being logged in at the desktop,
        such as over SSH. They join the kvm group, which an AMD card needs for
        /dev/udmabuf.
      '';
    };

    bridges = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "br0" ];
      description = "Bridges that machines may attach to.";
    };
  };

  config = lib.mkIf cfg.enable {
    # The 615 pin forces a 32-bit steam rebuild, and i686 filelock's own test
    # fails (DS-026); skip that test only while GPU-PV is on.
    nixpkgs.overlays = lib.mkAfter [ (import ./i686-python-filelock-tests.nix) ];

    programs.guesthouse = {
      enable = true;
      package = inputs.guesthouse.packages.${system}.guesthouse;
      inherit (cfg) users bridges;
    };

    hardware.nvidia.open = lib.mkForce true;
    hardware.nvidia.package = lib.mkForce testedDriver;

    warnings = [
      "modules.guesthouse forces hardware.nvidia.package to ${testedDriver.version} with the open kernel modules, because Guesthouse only supports the 615 and 620 branches; any other hardware.nvidia.package or hardware.nvidia.open setting on this host has no effect."
    ];
  };
}
