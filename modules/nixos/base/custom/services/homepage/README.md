# Service overview page

A static HTML/CSS/JS page listing every enabled service of every registered host, with the access
route for each one (localhost, overlay, local forward, public tunnel). Generated at build time from
the port registry, served by Caddy, and bilingual. Tunnel-agnostic: cloudflared, frp, cpolar or a
LAN client all reach the same origin.

## What you get

```
/            overview page, one card per (service x host) row
app.js       rendering; no framework, no build step
style.css    styling
```

- One page lists all hosts in `myvars.networking.homepage.hosts`; the host the browser reached is
  detected at runtime and its services are shown first, with the port the page itself listens on.
- Each card carries the access modes that actually exist for that service and host: exposure URLs
  (overlay addresses, MagicDNS, and whatever a front door publishes at runtime), local forward, and
  localhost. Modes that cannot work from the current client are rendered disabled with the reason.
- The module knows no provider. Exposure URLs are data: a list of `{ provider, url }` entries per
  (host, service), where `provider` is only a label key (`exposure.<provider>`). Any tunnel, proxy
  or overlay can contribute entries, a service can have several, and a `https://` or any other
  scheme is passed through untouched.
- No second source of truth: ports, bind addresses, enable state, labels, tags and notes all come
  from the registry row that the service's own module consumes. There is no service list in this
  module.

## How services are selected

Every service in `vars/networking-downstream.nix` that carries a `catalog` block is a candidate.
Nothing else opts in.

```nix
my-service = {
  hosts.idols-ai = {
    enable = true;
    host = "127.0.0.1";
    port = 1111;
  };
  catalog = {
    tags = [ "llm" "gateway" ];
    note = "my-service";          # key in locales/<lang>.json
    portKey = "adminPort";        # optional: dotted path to the port to link
    label = "My Service";         # optional: defaults to the registry key
    protocol = "https";           # optional: default "http"
    path = "/dashboard";          # optional: default "/"
  };
}
```

A `{name}` token in `path` marks a value the registry must not carry — a panel opened as
`/admin?key={key}`. The page then renders that service's URLs as plain text with a hint
(`mode.keyPlaceholder`) instead of links, so the secret is never written into the page and a
placeholder link never looks clickable. The key itself stays in the service's own configuration.;

````

Rules:

1. The entry appears only when its `hosts.<key>` row exists and `enable` is true (an unset `enable`
   counts as enabled).
2. The port comes from that row, through `catalog.portKey` when the linked listener is not `port`
   (`adminPort`, `webPort`, `ports.console`, `frontendPort`, ...). This module never allocates
   ports; it throws at evaluation when the key is missing or not an integer.
3. Ordering is by port, matching the registry's ordering convention.
4. A host with no `device` in `homepage.hosts` has no overlay addresses, hence no overlay exposure
   entries. LAN addresses are deliberately not read: cross-host access is defined only by
   `myvars.networking.devices`.
5. Local forward links come from `myvars.networking.tunnels.<device>` on the page host; a remote
   endpoint with a matching forwarding row shows the local port instead of the remote one.
6. A service that binds to loopback on its host gets no overlay exposure entry — such an address can
   never leave the machine — but a runtime provider (a tunnel dialing out) may still publish it.

## Enabling on a host

The port stays in the registry (fleet rule: same port on every device), so the host only wires the
options:

```nix
modules.homepage = {
  enable = (svc "homepage").enable;
  host = (svc "homepage").host;
  port = (svc "homepage").port;
  hostKey = serviceHost; # registry key, e.g. `idols-ai`, not hostName `ai`
};
````

`hostKey` is required and is not always `config.networking.hostName`: `wsl-work` runs with hostName
`work`. It must also exist in `myvars.networking.homepage.hosts`, and that entry needs the
host-level facts this module cannot derive:

| Field      | Meaning                                                                     |
| ---------- | --------------------------------------------------------------------------- |
| `kind`     | `"nixos"` or `"wsl"`; the page uses it for the WSL localhost note.          |
| `device`   | Key in `myvars.networking.devices` whose overlay addresses this host owns.  |
| `magicDns` | Optional Tailscale MagicDNS name; `null` until the tailnet suffix is known. |

## Exposure URLs

An exposure entry says how a service is reached from outside its own machine. There are two sources,
merged by the page:

1. **Build time** — this module derives one entry per overlay address and, when registered, the
   MagicDNS name, for every listed host. Those appear in `pageData` and need no runtime file.
2. **Runtime** — every file listed in `exposures` (plus one cache per `peers` entry) is fetched
   after the first render. A provider whose address only exists after boot (a Cloudflare quick
   tunnel gets a random hostname) writes such a file; nothing in the page is provider-specific.

```nix
modules.homepage.exposures = [ "/var/lib/cloudflared/exposures.json" ];
```

File format — a flat JSON array, so several providers can each publish their own file and a service
can carry any number of entries:

```json
[
  {
    "host": "idols-ai",
    "service": "homepage",
    "provider": "cloudflare",
    "url": "https://x.trycloudflare.com"
  },
  {
    "host": "wsl-work",
    "service": "new-api",
    "provider": "cloudflare",
    "url": "https://y.trycloudflare.com"
  },
  {
    "host": "idols-ai",
    "service": "homepage",
    "provider": "frp",
    "url": "https://home.example.com"
  }
]
```

- `host` + `service` are the registry keys: that is how an entry lands on the right card. They are
  not restricted to the machine serving the page, so the idols-ai page shows wsl-work's exposure
  URLs as soon as something publishes them.
- `provider` selects the label (`exposure.<provider>` in the locales) and the availability rule:
  overlay and `magicdns` providers are conditional unless the client is on that network; anything
  else is treated as publicly reachable and always offered.
- `url` is a bare origin or a full URL. A bare origin (a quick tunnel to `127.0.0.1:<port>`,
  possibly with a trailing slash) gets the service's `catalog.path` appended, so its browser entry
  is the same page as the overlay URL. A URL that already carries a path belongs to the writer and
  is used verbatim.
- A `label` field overrides the localized provider label; unknown providers fall back to the raw
  provider string.

Each file is served on its own fixed path (`/exposures/<index>.json`, in list order) and rewritten
to that file's basename, so two providers may use the same filename in different directories. A
missing or unreadable file is ignored: the page keeps its build-time entries, and no provider is
required.

Some apps reject a foreign `Host` and answer 403 through a tunnel (pi-web: "Untrusted request"). Fix
that on the tunnel, not here: list the service in `modules.cloudflared.quickLocalHost`.

### Cross-host: pull another machine's URLs

A tunnel runs on the machine it exposes, so only that machine can read its provider file; a page on
another host cannot see it. Every homepage host therefore publishes an aggregate of its local files
at one stable URL, `/exposures.json` (a systemd timer merges the configured files with
`jq -s 'add // []'`, so a machine with no providers answers `[]`). Another page pulls what it needs:

```nix
modules.homepage.peers = [
  "http://${myvars.networking.devices.work.addrs.easytier.ip}:${toString myvars.networking.services.homepage.hosts.wsl-work.port}"
];
```

- The same timer pulls each peer into `/var/lib/homepage/peers/p<index>.json`, served at
  `/peer-exposures/<index>.json` and merged into the page like a local file. The index follows the
  order of `peers`, fixed at build time, so nothing is discovered at runtime and Caddy needs no
  globbing.
- A failed pull keeps the previous cache: the page shows the last known URLs instead of losing the
  card. A peer that has never answered simply has no file yet.
- The URL should come from the registry (`devices.<device>.addrs.<network>.ip` +
  `services.homepage.hosts.<key>.port`), not a literal, so a moved overlay address stays one edit.
- Reachability is the overlay's job: the page host must be able to `curl` the peer, which is why the
  URL above uses the easytier address. Peers are pulled server-side, so a browser outside the
  overlay still sees their URLs.

## Options

| Option                      | Type        | Default         | Meaning                                                                             |
| --------------------------- | ----------- | --------------- | ----------------------------------------------------------------------------------- |
| `enable`                    | bool        | `false`         | Build the page and the Caddy vhost.                                                 |
| `hostKey`                   | str         | —               | This machine's registry key in `services.*.hosts` and `homepage.hosts`.             |
| `port`                      | port        | —               | Caddy site port; set it from the registry row.                                      |
| `host`                      | str         | `"0.0.0.0"`     | Bind address from the registry row; `0.0.0.0`/`::` become a host-less site address. |
| `openFirewall`              | bool        | `false`         | Open `port` on every interface; Caddy may serve other vhosts on it.                 |
| `languages`                 | list of str | `[ "en" "zh" ]` | Locale catalogs from `./locales`; every value needs `<lang>.json`.                  |
| `defaultLanguage`           | str         | `"en"`          | Fallback locale; must be listed in `languages`.                                     |
| `exposures`                 | list of str | `[ ]`           | Runtime exposure files, merged into the page (see above).                           |
| `peers`                     | list of str | `[ ]`           | Base URLs of other homepage hosts whose `/exposures.json` is pulled and merged.     |
| `system.build.homepageSite` | derivation  | derived         | The page alone, buildable without a full system closure.                            |

Assertions fail evaluation when `languages` is empty, `defaultLanguage` is not listed, or `hostKey`
is absent from `myvars.networking.homepage.hosts`.

## Page behaviour

- Cards render client-side from `pageData` embedded in `index.html`; links are relative, so the page
  works behind any front door unchanged.
- Language: `?lang=zh` wins, then `localStorage`, then `defaultLanguage`. The toolbar selector
  persists the choice. Every user-facing string, including `note.<catalog.note>`, lives in
  `locales/<lang>.json` — add a service note once and both the overview and the aggregate directory
  use it.
- Host view: `?host=<key>` wins, then `localStorage`, then detection from the browser's hostname
  (localhost, overlay ranges, MagicDNS), then `hostKey`.
- Environment detection distinguishes local, WSL-via-Windows, and overlay clients; that decides
  whether a localhost, forwarded or overlay exposure link is offered or shown disabled.
- Exposure entries are rendered first, in list order (runtime entries before build-time overlays),
  because a public URL is the only route that works from an arbitrary client.
- File layout: `default.nix` (module, page data), `app.js` (rendering), `style.css` (styling),
  `locales/` (strings).

## Verifying

```bash
# page only, no switch
nix build .#nixosConfigurations.<host>.config.system.build.homepageSite
curl -s http://127.0.0.1:8090/ | head
curl -s http://127.0.0.1:8090/exposures/0.json | head -c 200   # only when exposures is set
curl -s http://127.0.0.1:8090/exposures.json | head -c 200     # the aggregate peers pull
cat /var/lib/homepage/exposures.json
ls -l /var/lib/homepage/peers/                               # one file per configured peer
systemctl status caddy homepage-exposures.timer
journalctl -u caddy -n 50
```

With cloudflared quick tunnels, confirm the collector and one public link:

```bash
systemctl list-units 'cloudflared-quick-*' --all
cat /var/lib/cloudflared/exposures.json
curl -s -o /dev/null -w '%{http_code}\n' <url-from-the-file>/
```

## Troubleshooting

- **`/exposures/0.json` returns 404**: the Caddy route is missing (that path is not in `exposures`,
  so nothing is wired) or its `rewrite` is gone. The route is `handle /exposures/<index>.json` plus
  `rewrite * /<basename>`; without the rewrite, `file_server` looks for a file literally named
  `<index>.json`.
- **No public link on a card**: the provider has not written its file yet (the cloudflared collector
  starts 30s after boot, then runs every minute), the entry's `host`/`service` does not match the
  registry keys, or that provider is not deployed. Direct links keep working either way.
- **A peer's URLs are missing**: check `systemctl status homepage-exposures` and
  `curl -s http://127.0.0.1:8090/exposures.json` on the peer itself, then the same URL from the page
  host over the overlay. A 404 means the peer does not run this module; a connection error is an
  overlay/firewall problem, not a page problem.
- **A public tunnel URL answers 403**: the backend checks `Host` and rejects the public hostname.
  Add the service to `modules.cloudflared.quickLocalHost`; this page is not involved.
- **Page is blank over `localhost` but fine over `127.0.0.1`**: the Caddy site address lost its
  host-less form (`:8090`) for a wildcard bind, so Caddy matched on `Host`. Check the generated
  vhost in `/etc/caddy/caddy_config`.
- **Eval: `no locale catalog at ...`**: `languages` names a language with no `locales/<lang>.json`.
- **Eval: `hostKey ... is not declared in myvars.networking.homepage.hosts`**: the host's registry
  key is missing from that set, or it is the hostName (`ai`) instead of the key (`idols-ai`).
