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

  # Runtime files are a list; each is served on its own fixed index path.
  exposureFilesAreAddressable = data.exposureFiles == [ "/exposures/0.json" ];

  # The renderer knows providers only by their label key, never by name.
  noProviderInRenderer =
    !(lib.hasInfix "cloudflared" (
      builtins.readFile ../../../../modules/nixos/base/custom/services/homepage/app.js
    ))
    && !(lib.hasInfix "trycloudflare" (
      builtins.readFile ../../../../modules/nixos/base/custom/services/homepage/app.js
    ));
}
