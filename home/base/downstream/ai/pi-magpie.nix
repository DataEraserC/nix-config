# Second pi provider: the magpie gateway that runs next to new-api on a host
# (modules/nixos/base/downstream/ai/magpie.nix, API on port 1113).
#
# The provider name follows the same `<gateway>-<machine>-<API shape>` scheme
# as the new-api provider in home/base/downstream/ai/pi.nix, so a model reference
# says which gateway and which machine answer it. Discovery is the existing
# `pi-models-discovery` package: GET {baseUrl}/models, cached under
# ~/.pi/agent/extensions/pi-models-discovery/cache.json.
#
# Loopback requests need no magpie gateway key, but pi still sends a bearer
# token, so $MAGPIE_API_KEY_pi comes from the same agenix secret file that
# provides $NEW_API_API_KEY_pi (home/base/tui/agents/env.nix exports every line of
# /etc/agenix/ai-gateway-keys.env). A host that reaches magpie over the overlay
# needs a real gateway key there; on idols-ai any value is accepted.
{ config, lib, ... }:
let
  cfg = config.modules.pi-coding-agent.magpie;
in
{
  options.modules.pi-coding-agent.magpie = {
    enable = lib.mkEnableOption ''
      the local magpie gateway as a second provider for the pi coding agent.
      Turn it on only on a host that reaches a `modules.magpie` instance; pi
      would otherwise discover models from a port nothing listens on
    '';

    baseUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://localhost:1113/v1";
      description = ''
        magpie API base URL, including `/v1`. Defaults to the same machine;
        wsl-work points it at the y9000p2025 easytier address instead.
      '';
    };
  };

  config = lib.mkIf (config.modules.pi-coding-agent.enable && cfg.enable) {
    programs.pi-coding-agent.models.providers."magpie-y9000p2025-openai-completions" = {
      name = "magpie (y9000p2025, OpenAI Chat)";
      baseUrl = cfg.baseUrl;
      api = "openai-completions";
      apiKey = "$MAGPIE_API_KEY_pi";
      discoverModels = true;
    };
  };
}
