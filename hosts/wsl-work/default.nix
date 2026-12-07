{
  config,
  pkgs,
  lib,
  myvars,
  nur-DataEraserC,
  nixGL,
  ...
}@args:
#############################################################
#
#  WSL distro on the y9000p2025 laptop (Intel CPU + RTX 5070 Laptop GPU).
#
#############################################################
let
  hostName = "work"; # Define your hostname.
  macAddress = "random";
  inherit (myvars.networking) mainGateway mainGateway6 nameservers;
  inherit (myvars.networking.hostsAddr.${hostName}) iface ipv4 ipv6;
  ipv4WithMask = "${ipv4}/24";
  ipv6WithMask = "${ipv6}/64";

  # This machine's key in the port registry (myvars.networking.services.*.hosts).
  # It is the flake host name, which is not `hostName`: the registry keys the
  # WSL distro as `wsl-work`, while hostsAddr knows the same machine as `work`.
  serviceHost = "wsl-work";
  # One service's row on this machine - `svc "new-api"` is
  # myvars.networking.services.new-api.hosts.wsl-work - so the key above is the
  # only place it is spelled out.
  svc = service: myvars.networking.services.${service}.hosts.${serviceHost};

in
rec {
  imports = [
    ./netdev-mount.nix
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./packages.nix
    ./ai

    ./preservation.nix
    ./preservation-downstream.nix
    ./downstream.nix # downstream module wiring (purely additive)
    ../service-user-ids.nix
    # ./dae.nix

    # wsl related
  ];

  networking = {
    inherit hostName;

    # we use networkd instead
    # networkmanager.enable = false; # provides nmcli/nmtui for wifi adjustment
    # useDHCP = false;

    # desktop need its cli for status bar
    networkmanager.enable = true;
    networkmanager.wifi.macAddress = macAddress;
    networkmanager.ethernet.macAddress = macAddress;
    enableIPv6 = true; # flipped on at some point; the old comment said "disable ipv6"
    extraHosts = myvars.networking.genericHosts;
  };

  # sshd listens on 8022 instead of the stock 22 - taken from the port
  # registry (this machine's `ssh` row). No client alias is generated: the
  # `work` hostsAddr row is `homeOnly` (its LAN address is never configured),
  # so dial this host through myvars.networking.endpoints.work.easytier.
  services.openssh.ports = [ (svc "ssh").port ];

  # networking.useNetworkd = true;
  # systemd.network.enable = true;

  # systemd.network.networks."10-${iface}" = {
  #   matchConfig.Name = [iface];
  #   networkConfig = {
  #     Address = [ipv4WithMask ipv6WithMask];
  #     DNS = nameservers;
  #     DHCP = "ipv6"; # enable DHCPv6 only, so we can get a GUA.
  #     IPv6AcceptRA = true; # for Stateless IPv6 Autoconfiguraton (SLAAC)
  #     LinkLocalAddressing = "ipv6";
  #   };
  #   routes = [
  #     {
  #       Destination = "0.0.0.0/0";
  #       Gateway = mainGateway;
  #     }
  #     {
  #       Destination = "::/0";
  #       Gateway = mainGateway6;
  #       GatewayOnLink = true; # it's a gateway on local link.
  #     }
  #   ];
  #   linkConfig.RequiredForOnline = "routable";
  # };

  # conflict with feature: containerd-snapshotter
  # virtualisation.docker.storageDriver = "btrfs";

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "24.11"; # Did you read the comment?
}
