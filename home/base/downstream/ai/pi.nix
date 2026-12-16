# Pi Coding Agent configuration (downstream, in the home downstream tree so every
# part of it is opt-in per host instead of coming along with base/gui).
#
# The `pi` binary comes from llm-agents (home/base/tui/agents/packages.nix,
# currently 1.5.2) instead of this module's `package`: nixpkgs still ships
# 0.80.x, too old for packages such as pi-models-discovery, and two packages
# providing `bin/pi` would collide in the home profile. `package = null` keeps
# the module to its files (models.json, settings.json).
#
# The new-api provider is one entry for every upstream endpoint of this flake
# (AgentRouter, CLIProxyAPI, the 2api gateways, ...), which new-api fronts on
# port 1100. `<gateway>-<machine>-<API shape>` names the endpoint;
# `modules.pi-coding-agent.gateway` is the per-host difference, so a host that
# runs its own new-api only changes the machine part.
#
# magpie is a second, separate module: home/base/downstream/ai/pi-magpie.nix
# (`modules.pi-coding-agent.magpie.enable`).
#
# The model list is not written down: `discoverModels` makes the
# `pi-models-discovery` package fetch GET {baseUrl}/models on first start and
# cache the result under ~/.pi/agent/extensions/pi-models-discovery/cache.json.
#
# The API key is the pi new-api token, exported as $NEW_API_API_KEY_pi from the
# agenix secret (`/etc/agenix/ai-gateway-keys.env`, declared in
# secrets/nixos_agenix.nix) by home/base/tui/agents/env.nix. The `!command`
# form of apiKey is not usable here: the discovery extension registers the
# provider before pi's models.json layer resolves such a command.
{ config, lib, ... }:
let
  cfg = config.modules.pi-coding-agent;
in
{
  options.modules.pi-coding-agent = {
    enable = lib.mkEnableOption ''
      the pi coding agent configuration: the local new-api provider and the
      model-discovery extension. The `pi` binary itself is installed for every
      host by home/base/tui/agents/packages.nix; this flag only writes
      ~/.pi/agent/models.json and settings.json
    '';

    gateway = {
      name = lib.mkOption {
        type = lib.types.str;
        default = "y9000p2025";
        description = ''
          Machine part of the new-api provider id and label. Use the machine
          whose new-api this host dials (`work` on wsl-work, which runs its own
          instance); idols-ai and wsl-y9000p2025 keep the default.
        '';
      };

      baseUrl = lib.mkOption {
        type = lib.types.str;
        default = "http://localhost:1100/v1";
        description = "new-api base URL, including `/v1`.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    programs.pi-coding-agent = {
      enable = true;

      package = null;

      models.providers."new-api-${cfg.gateway.name}-openai-responses" = {
        name = "new-api (${cfg.gateway.name}, OpenAI Responses)";
        baseUrl = cfg.gateway.baseUrl;
        api = "openai-responses";
        apiKey = "$NEW_API_API_KEY_pi";
        discoverModels = true;
      };

      # The extension is the discovery implementation above; the exact version
      # is pinned because its cache layout and provider registration are part
      # of what this configuration relies on. Install this before enabling
      # discoverModels in models.json, or pi lists no models for the provider.
      settings = {
        packages = [ "npm:pi-models-discovery@1.8.0" ];
      };

      keybindings = { };
    };
  };
}
