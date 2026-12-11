# wsl-work's public surface: `localOrigins.wsl-work` carries every enabled
# catalog service, but the host publishes only the opt-in subset through
# Cloudflare quick tunnels, and its page pulls idols-ai's runtime entries.
{
  outputs,
  ...
}:
let
  on = outputs.nixosConfigurations.wsl-work.config;
in
{
  onlyOptInServicesExposed =
    builtins.attrNames on.modules.cloudflared.quickTunnels == [
      "pi-web"
      "webmux"
    ];
  originsFromRegistry =
    on.modules.cloudflared.quickTunnels.pi-web == "http://127.0.0.1:1115"
    && on.modules.cloudflared.quickTunnels.webmux == "http://127.0.0.1:1109";
  exposureEntriesFiledUnderThisHost = on.modules.cloudflared.exposureHost == "wsl-work";
  hostValidatingAppGetsLoopbackHeader = on.modules.cloudflared.quickLocalHost == [ "pi-web" ];
  homepageMergesTunnelUrls =
    on.modules.homepage.exposures == [ "/var/lib/cloudflared/exposures.json" ];
  homepagePullsIdolsAi = on.modules.homepage.peers == [ "http://10.126.126.150:8090" ];
}
