# Azure CLI for hosts that talk to Azure / Azure DevOps from the shell.
# `az devops` subcommands need the azure-devops extension (`az extension add --name azure-devops`).
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.modules.azure-cli = {
    enable = lib.mkEnableOption "Azure CLI (`az`)";
  };

  config = lib.mkIf config.modules.azure-cli.enable {
    environment.systemPackages = [ pkgs.azure-cli ];
  };
}
