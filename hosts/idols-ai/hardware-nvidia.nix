{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  nixGL,
  ...
}:
{
  # ===============================================================================================
  # for Nvidia GPU
  # https://wiki.nixos.org/wiki/NVIDIA
  # https://wiki.hyprland.org/Nvidia/
  # ===============================================================================================

  # Hybrid graphics with PRIME[integrated GPU (iGPU) + dedicated GPU (dGPU)]
  hardware.nvidia.prime = {
    # puts dGPU(Nvidia) to sleep and lets the iGPU handle all tasks by default.
    offload = {
      enable = true;
      enableOffloadCmd = true; # generate a nvidia-offload command
    };

    # intelBusId = "PCI:0@0:2:0";
    # nvidiaBusId = "PCI:2@0:0:0";

    # Make sure to use the correct Bus ID values for your system!
    intelBusId = "PCI:0:2:0";
    nvidiaBusId = "PCI:1:0:0";
  };

  # Games launched through GameScope should use the dGPU. prime.offload keeps the
  # Intel iGPU as the default renderer so the dGPU stays free for LLM workloads,
  # so opt GameScope games into PRIME render offload here. Games launched outside
  # GameScope need `nvidia-offload %command%` in their Steam launch options.
  programs.gamescope.env = {
    __NV_PRIME_RENDER_OFFLOAD = "1";
    __NV_PRIME_RENDER_OFFLOAD_PROVIDER = "NVIDIA-G0";
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    __VK_LAYER_NV_optimus = "NVIDIA_only";
  };

  # nixpkgs enables nvidia-drm.fbdev together with modesetting for driver 545+,
  # but the internal panel and console are driven by the Intel iGPU here and the
  # dGPU has no display attached, so its console takeover makes nvidia-modeset
  # re-detect outputs at shutdown: the 2026-12-10 reboot hung there after
  # "Failed detecting connected display devices" (DS-028 in
  # WORKAROUNDS_downstream.md). modeset, which Wayland needs, stays on.
  hardware.nvidia.moduleParams."nvidia-drm".fbdev = lib.mkForce 0;
  services.xserver.videoDrivers = [ "nvidia" ]; # will install nvidia-vaapi-driver by default

  hardware.nvidia = {
    # Open-source kernel modules are preferred over and planned to steadily replace proprietary modules
    open = true;
    nvidiaSettings = true;

    # Optionally, you may need to select the appropriate driver version for your specific GPU.
    # https://github.com/NixOS/nixpkgs/blob/nixos-unstable/pkgs/os-specific/linux/nvidia-x11/default.nix
    package = config.boot.kernelPackages.nvidiaPackages.production;
    # package = config.boot.kernelPackages.nvidiaPackages.beta;

    # https://github.com/NixOS/nixpkgs/issues/489947
    # package = config.boot.kernelPackages.nvidiaPackages.latest;

    # required by most wayland compositors!
    modesetting.enable = true;
    # Nvidia power management. Experimental, and can cause sleep/suspend to fail.
    powerManagement.enable = true;
  };

  hardware.nvidia-container-toolkit.enable = true;

  hardware.graphics = {
    enable = true;
    # needed by nvidia-docker
    enable32Bit = true;
  };
  environment.systemPackages = [
    # nur-DataEraserC.packages.${pkgs.system}.cudatoolkit_dev_env_fhs
    pkgs.libva-vdpau-driver
    # nixGL
    # nixGL.packages.${pkgs.system}.nixGL
    # nixGL.packages.${pkgs.system}.nixGLDefault
    # nixGL.packages.${pkgs.system}.nixGLNvidia
    # nixGL.packages.${pkgs.system}.nixGLNvidiaBumblebee
    # nixGL.packages.${pkgs.system}.nixGLIntel
    # nixGL.packages.${pkgs.system}.nixVulkanNvidia
    # nixGL.packages.${pkgs.system}.nixVulkanIntel
  ]
  ++ [
    pkgs.nvtopPackages.full
  ];

  # GPU monitoring: CUDA btop (CAP_PERFMON also lets it read the Intel iGPU),
  # nvtop, and the community nvidia_gpu_exporter.
  modules.btop = {
    package = pkgs.btop-cuda;
    perfmon = true;
  };
  services.prometheus.exporters.nvidia-gpu.enable = true;

  services.sunshine.settings = {
    adapter_name = "/dev/dri/by-path/pci-0000:00:02.0-render"; # Intel iGPU
    encoder = "vaapi";
  };

  systemd.user.services.sunshine = {
    environment.LIBVA_DRIVER_NAME = "iHD";
  }
  // lib.mkIf config.modules.desktop.niri.enable {
    after = [ "niri.service" ];
    preStart = ''
      for _ in {1..20}; do
        if ${config.programs.niri.package}/bin/niri msg outputs | ${pkgs.gnugrep}/bin/grep -q '^Output '; then
          exit 0
        fi
        sleep 0.5
      done

      echo "Sunshine requires at least one Niri output" >&2
      exit 1
    '';
  };
}
