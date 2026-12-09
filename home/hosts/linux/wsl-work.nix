{
  config,
  lib,
  pkgs,
  mylib,
  nur-DataEraserC,
  ...
}:
{
  # Work-specific opencode config, independent from idols-ai's shared
  # `home/base/gui/ai/opencode.json`. Kept as its own file so it can diverge.
  xdg.configFile."opencode/opencode.json" = {
    source = mylib.mklinkRelativeToRoot config "hosts/wsl-work/opencode.json";
  };

  # modules.desktop = {
  #   hyprland = {
  #     nvidia = true;
  #     settings = {
  #       # Configure your Display resolution, offset, scale and Monitors here, use `hyprctl monitors` to get the info.
  #       #   highres:      get the best possible resolution
  #       #   auto:         position automatically
  #       #   1.5:          scale to 1.5 times
  #       #   bitdepth,10:  enable 10 bit support
  #       monitor = "eDP-1,2560x1600@60,0x0,1";
  #     };
  #   };
  # };
  # modules.editors.emacs = {
  #   enable = true;
  # };

  # This machine's own SSH identity: wsl-work_id_ed25519. Same shape as
  # home/hosts/linux/idols-ai.nix; WSL forwards the agent (mkForce wins over the
  # shared `Host *` default) and pins every connection to its own identity.
  programs.ssh.settings = {
    "*" = {
      ForwardAgent = lib.mkForce true;
      IdentitiesOnly = true;
      IdentityFile = [ "${config.home.homeDirectory}/.ssh/wsl-work_id_ed25519" ];
    };
    "github.com".identityFile = "${config.home.homeDirectory}/.ssh/wsl-work_id_ed25519";
    "zerotier_devices" = {
      HostName = "10.147.20.*";
      MACs = "hmac-sha1,hmac-sha1-96,hmac-sha2-256,hmac-sha2-512,hmac-md5";
    };
  };
  home.stateVersion = "26.05";
  home.packages = [
    # nur-DataEraserC.packages.${pkgs.system}.llqqnt
    # nur-DataEraserC.packages.${pkgs.system}.bqqnt
  ];

  # Pi Coding Agent, configured independently from idols-ai (which uses the
  # shared `home/base/gui/ai/pi-coding-agent.nix`): same shape, but the gateway
  # is this host's own new-api, so the provider name says `work` instead of
  # `y9000p2025`. The `pi` binary comes from llm-agents
  # (home/base/tui/agents/packages.nix); `package = null` keeps this module to
  # its config files, see the shared module for the full rationale.
  programs.pi-coding-agent = {
    enable = true;

    package = null;

    # One provider for every upstream: new-api on port 1100 fronts AgentRouter,
    # CLIProxyAPI and the 2api gateways. `discoverModels` (provided by the
    # `pi-models-discovery` package below) fills in the model list from
    # GET http://localhost:1100/v1/models and caches it under
    # ~/.pi/agent/extensions/pi-models-discovery/cache.json.
    #
    # The API key is a new-api token, exported as $NEW_API_API_KEY from the
    # agenix secret by home/base/tui/agents/env.nix (secrets/nixos_agenix.nix
    # makes it readable at /etc/agenix/new-api-api-key).
    models.providers."new-api-work-openai-responses" = {
      name = "new-api (work, OpenAI Responses)";
      baseUrl = "http://localhost:1100/v1";
      api = "openai-responses";
      apiKey = "$NEW_API_API_KEY";
      discoverModels = true;
    };

    settings = {
      packages = [ "npm:pi-models-discovery@1.8.0" ];
    };

    keybindings = { };
  };
}
