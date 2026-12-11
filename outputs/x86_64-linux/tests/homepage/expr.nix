# modules.homepage: exposure entries as data, independent of the provider.
#
# A service carries a list of exposures ({ provider, url }): overlay addresses
# and the MagicDNS name are computed at build time, runtime files add whatever a
# front door publishes after boot. Entries are per (host, service), so the page
# generated on one machine lists the exposure URLs of every host it knows.
{
  lib,
  outputs,
  ...
}:
let
  on = outputs.nixosConfigurations.ai-niri.config;
  data = on.modules.homepage.pageData;

  service =
    hostKey: name:
    lib.findFirst (candidate: candidate.name == name) null data.hosts.${hostKey}.services;
  providersOf = hostKey: name: map (entry: entry.provider) (service hostKey name).exposures;
in
{
  everyHostListed =
    builtins.attrNames data.hosts == [
      "idols-ai"
      "wsl-work"
      "wsl-y9000p2025"
    ];

  # Overlay addresses are exposure entries like any other provider, with the
  # service's own scheme, port and path.
  overlayExposures =
    builtins.elem "easytier" (providersOf "idols-ai" "homepage")
    && builtins.elem "tailscale" (providersOf "idols-ai" "homepage")
    && builtins.elem "zerotier" (providersOf "idols-ai" "homepage")
    && lib.all (entry: lib.hasPrefix "http://" entry.url) (service "idols-ai" "homepage").exposures;

  # The page is generated on idols-ai, yet the wsl-work card carries its
  # overlay URL: exposure entries are not restricted to the served host.
  crossHostExposures = builtins.any (
    entry: entry.provider == "easytier" && entry.url == "http://10.126.126.170:8090/"
  ) (service "wsl-work" "homepage").exposures;

  # A loopback bind never leaves its machine, so it gets no exposure entry.
  loopbackHasNoExposure = (service "idols-ai" "our-free-model-standalone").exposures == [ ];

  # The browser entry is the management panel, not the API root.
  panelPath = (service "idols-ai" "workbuddy2api").path == "/panel";

  # A keyed panel path stays a template: the page must render it as text so a
  # placeholder never becomes a working (or leaking) link.
  keyedPanelTemplate =
    (service "idols-ai" "xiaohuanxiong2api").pathTemplate
    && lib.hasInfix "{key}" (service "idols-ai" "xiaohuanxiong2api").path
    && (service "idols-ai" "xiaohuanxiong2api").exposures != [ ]
    &&
      lib.all (entry: lib.hasInfix "{key}" entry.url)
        (service "idols-ai" "xiaohuanxiong2api").exposures
    && !(service "idols-ai" "workbuddy2api").pathTemplate;

  # Runtime files are a list; each is served on its own fixed index path.
  exposureFilesAreAddressable =
    data.exposureFiles == [
      "/exposures/0.json"
      "/peer-exposures/0.json"
    ];

  # Every homepage host advertises its local files merged at one stable URL,
  # so a peer needs no knowledge of provider filenames.
  peerEndpointServed =
    lib.hasInfix "handle /exposures.json" on.services.caddy.virtualHosts.":8090".extraConfig
    && on.systemd.services.homepage-exposures.serviceConfig.StateDirectory == "homepage"
    && builtins.elem "timers.target" on.systemd.timers.homepage-exposures.wantedBy;

  # The pull is a timer, cached locally, served to the page as its own file.
  peerPullWired =
    lib.hasInfix "handle /peer-exposures/0.json" on.services.caddy.virtualHosts.":8090".extraConfig
    && lib.hasInfix "http://10.126.126.170:8090/exposures.json" (
      builtins.readFile (builtins.elemAt on.systemd.services.homepage-exposures.serviceConfig.ExecStart 1)
    );

  # The renderer knows providers only by their label key, never by name.
  noProviderInRenderer =
    !(lib.hasInfix "cloudflared" (
      builtins.readFile ../../../../modules/nixos/base/downstream/services/homepage/app.js
    ))
    && !(lib.hasInfix "trycloudflare" (
      builtins.readFile ../../../../modules/nixos/base/downstream/services/homepage/app.js
    ));
}
