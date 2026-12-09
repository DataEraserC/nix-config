{
  ...
}:
{
  # Pi Coding Agent configuration only. The `pi` binary comes from
  # llm-agents (home/base/tui/agents/packages.nix, currently 1.5.2) instead of
  # this module's `package`: nixpkgs still ships 0.80.x, too old for packages
  # such as pi-models-discovery, and two packages providing `bin/pi` would
  # collide in the home profile. `package = null` keeps the module to its
  # files (models.json, settings.json).
  programs.pi-coding-agent = {
    enable = true;

    package = null;

    # Every LLM endpoint of this flake (AgentRouter, CLIProxyAPI, the 2api
    # gateways, ...) is fronted by the local new-api on port 1100, so pi needs
    # exactly one provider instead of one entry per upstream. The model list is
    # not written down: `discoverModels` makes the `pi-models-discovery`
    # package fetch GET {baseUrl}/models on first start and cache the result
    # under ~/.pi/agent/extensions/pi-models-discovery/cache.json.
    #
    # The name is `<gateway>-<machine>-<API shape>` because the endpoint is
    # that machine's own new-api instance (`services.new-api` in
    # vars/networking-downstream.nix); idols-ai is the y9000p2025 laptop.
    #
    # The API key is a new-api token, exported as $NEW_API_API_KEY from the
    # agenix secret (`/etc/agenix/new-api-api-key`, declared in
    # secrets/nixos_agenix.nix) by home/base/tui/agents/env.nix. The `!command`
    # form of apiKey is not usable here: the discovery extension registers the
    # provider before pi's models.json layer resolves such a command.
    models.providers."new-api-y9000p2025-openai-responses" = {
      name = "new-api (y9000p2025, OpenAI Responses)";
      baseUrl = "http://localhost:1100/v1";
      api = "openai-responses";
      apiKey = "$NEW_API_API_KEY";
      discoverModels = true;
    };

    # The extension is the discovery implementation above; the exact version
    # is pinned because its cache layout and provider registration are part of
    # what this configuration relies on. Install this before enabling
    # discoverModels in models.json, or pi lists no models for the provider.
    settings = {
      packages = [ "npm:pi-models-discovery@1.8.0" ];
    };

    keybindings = { };
  };
}
