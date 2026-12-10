# ===============================================================================
#
# Oray PgyVisitor software-defined networking client daemon (pgyvpn_svr)
#
# Check Service Status
#   systemctl status pgyvpn
# Check logs
#   journalctl -u pgyvpn --since "2 minutes ago"
{
  config,
  lib,
  nur-DataEraserC,
  pkgs,
  ...
}:
let
  cfg = config.modules.pgy;

  # `pgyvpn_svr` builds its machine code from the first hardware identifier it
  # can read and binds the login token to it. In WSL there is no SMBIOS UUID
  # (/sys/class/dmi/id is absent, so `dmidecode -s system-uuid` prints nothing)
  # and the fallback is the eth0 MAC, which Hyper-V re-randomizes on every boot;
  # the token then no longer matches and the client is logged out. A UUID
  # derived from the host name keeps that identity stable without hardcoding a
  # per-host literal.
  machineCodeHash = builtins.hashString "sha256" config.networking.hostName;
  hashChars =
    start: len:
    lib.concatMapStrings (n: builtins.substring n 1 machineCodeHash) (
      lib.range start (start + len - 1)
    );
  derivedMachineCode = "${hashChars 0 8}-${hashChars 8 4}-${hashChars 12 4}-${hashChars 16 4}-${hashChars 20 12}";

  # The upstream module serves a fixed value through a `dmidecode` shim, and a
  # null value keeps the daemon's own detection.
  machineCode =
    if cfg.machineCode.fixedValue != null then
      cfg.machineCode.fixedValue
    else if cfg.machineCode.pinToHostName then
      derivedMachineCode
    else
      null;
in
{
  imports = [
    nur-DataEraserC.nixosModules.pgy
  ];

  options.modules.pgy = {
    enable = lib.mkEnableOption "Oray PgyVisitor SDN client";

    machineCode = {
      fixedValue = lib.mkOption {
        type = lib.types.nullOr lib.types.nonEmptyStr;
        default = null;
        example = "3f2504e0-4f89-41d3-9a0c-0305e82c3301";
        description = ''
          Machine code reported to the pgy server, served through a `dmidecode`
          shim so the daemon derives a deterministic device identity instead of
          reading the real SMBIOS UUID or the NIC MAC. Takes precedence over
          `pinToHostName`.

          Changing it invalidates the stored login token, so the host needs one
          fresh login afterwards. Hosts sharing a value look like one device to
          the pgy server.
        '';
      };

      pinToHostName = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Derive the machine code from `config.networking.hostName` instead of
          hardcoding `fixedValue`. Use it where the hardware fingerprint is
          unstable across reboots - notably WSL, whose eth0 MAC is
          re-randomized by Hyper-V and invalidates the login token on every
          start. Ignored when `fixedValue` is set.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    services.dataEraserc.pgy = {
      enable = true;
      package = nur-DataEraserC.packages.${pkgs.system}.pgy;
      stateDir = "/var/lib/pgyvpn";
      configFile = "/var/lib/pgyvpn/config.ini";
      logDir = "/var/log/oray";
      machineCode.fixedValue = machineCode;
    };
  };
}
