# HTTP path aggregator

One loopback Caddy vhost that fronts several local HTTP services behind path prefixes, with a
directory page at `/`. Tunnel-agnostic: cloudflared, frp, cpolar or a plain LAN client all point at
the same origin.

> **Currently disabled on idols-ai.** Path prefixes only work for backends that emit relative URLs,
> and most of the registry hardcodes root paths (`/assets/...`, `/static/...`), so the aggregator
> was retired in favour of one Cloudflare quick tunnel per service: see
> [cloudflared](../cloudflared.nix) and `cat /var/lib/cloudflared/exposures.json`. The registry
> `catalog.aggregate` markers and this module stay in place for a future host whose services can
> live under a prefix.

## What you get

```
/                 directory page (one card per aggregated service, en/zh)
/ofm              -> 308 to /ofm/
/ofm/*            -> reverse_proxy 127.0.0.1:1107, prefix stripped
/<other>/*        -> reverse_proxy 127.0.0.1:<registry port>
```

- The vhost listens on loopback only (`bind 127.0.0.1 ::1`) and uses a host-less site address
  (`:18090`), so `localhost` (often `::1`) and `127.0.0.1` both reach it.
- Exposure is the front door's job, not this module's. `modules.cloudflared` quick mode already
  dials `modules.http-aggregate.address`.
- HTTP only: sharing one port across backends needs application-layer routing. Non-HTTP services
  keep one port each through `modules.port-forwarding`.

## How services are selected

No service name appears in the module. Everything comes from the (service x host) registry in
`vars/networking-downstream.nix`:

1. **Opt in** with a `catalog.aggregate` block on the registry entry. `pathPrefix` is required;
   `label` is optional and falls back to `catalog.label` then the registry key.

   ```nix
   my-free-service = {
     hosts.idols-ai = {
       enable = true;
       host = "127.0.0.1";
       port = 1107;
     };
     catalog = {
       note = "my-free-service"; # key in the homepage locale catalogs
       aggregate = {
         pathPrefix = "mfs";
         label = "My Free Service";
       };
     };
   };
   ```

2. **Be enabled on this host.** The entry joins the page only when `hosts.<registryHost>.enable` is
   true (or unset, which counts as enabled). The port always comes from that row — through
   `catalog.portKey` when the browser target is not `port` (e.g. `adminPort`, `webPort`,
   `ports.console`, `frontendPort`). This module never allocates ports.

3. **Optionally narrow** per host with `enabledServices` (see below).

The directory card's description is the homepage catalog's `note.<catalog.note>` entry, so the
aggregate page and the service overview share one set of strings — add text once in
`modules/nixos/base/downstream/services/homepage/locales/{en,zh}.json`.

Every HTTP service in the registry currently opts in, so sub-path compatibility can be judged
service by service. An app that hardcodes absolute asset paths (`/assets/app.js`) renders blank
under `/<prefix>/`; once assessed, drop its `catalog.aggregate` block and give it its own origin or
tunnel instead of shipping a broken card.

## Enabling on a host

The port stays in the registry (fleet rule: same port on every device), so the host only wires the
options:

```nix
modules.http-aggregate = {
  enable = (svc "http-aggregate").enable;
  registryHost = serviceHost; # hostsAddr key, e.g. `idols-ai`, not hostName `ai`
  port = (svc "http-aggregate").port;
};
```

`registryHost` is required — it is the registry row key this machine reads. A minimal registry entry
for the aggregator itself:

```nix
http-aggregate = {
  hosts.idols-ai = {
    enable = true;
    host = "127.0.0.1";
    port = 18090;
  };
  catalog = {
    tags = [ "dashboard" "infra" "loopback" ];
    note = "http-aggregate";
  };
};
```

Do not add `catalog.aggregate` here — the aggregator does not proxy itself.

## Options

| Option                    | Type                | Default         | Meaning                                                                  |
| ------------------------- | ------------------- | --------------- | ------------------------------------------------------------------------ |
| `enable`                  | bool                | `false`         | Run the Caddy vhost and build the page.                                  |
| `registryHost`            | str                 | —               | This machine's row key in `myvars.networking.services`.                  |
| `port`                    | port                | —               | Loopback port; set it from the registry row, not ad hoc.                 |
| `languages`               | list of str         | `[ "en" "zh" ]` | Locale catalogs to embed, loaded from the homepage `locales/` directory. |
| `defaultLanguage`         | str                 | `"en"`          | Fallback locale; must be listed in `languages`.                          |
| `enabledServices`         | null or list of str | `null`          | `null` = every eligible service; a list narrows to those registry keys.  |
| `address` (read-only)     | str                 | derived         | `http://127.0.0.1:<port>`, the origin for tunnel front doors.            |
| `siteAddress` (read-only) | str                 | derived         | `:<port>`, the host-less Caddy site address.                             |

Assertions fail evaluation when no service is eligible, an aggregated service carries different
ports across hosts, two prefixes collide or contain `/`, or `defaultLanguage` is not in `languages`.

## Page behaviour

- Cards render client-side from data embedded in `index.html`; links are relative, so the page works
  behind any front door (trycloudflare URL, LAN address, port forward) unchanged.
- Language: `?lang=zh` wins, then `localStorage`, then the browser language, then `defaultLanguage`.
  The toolbar selector persists the choice.
- File layout: `default.nix` (module), `app.js` (rendering), `style.css` (styling).

## Verifying

```bash
# page only, no switch
nix build .#nixosConfigurations.<host>.config.system.build.httpAggregateSite
curl -s http://127.0.0.1:18090/ | head        # and http://localhost:18090/
curl -si http://127.0.0.1:18090/ofm | head -1 # 308
systemctl status caddy
journalctl -u caddy -n 50
```

Behind cloudflared, the current public URL is in the tunnel log:

```bash
journalctl -u cloudflared | grep trycloudflare | tail -1
```

## Troubleshooting

- **`/` is blank over `localhost` but fine over `127.0.0.1`**: the site address lost its host-less
  form or its `bind`, so Caddy matched on `Host` and answered the other name with an empty 200.
  Check `modules.http-aggregate.siteAddress` and the generated vhost (`/etc/caddy/caddy_config`).
- **Prefix returns 404 for assets**: the backend hardcodes absolute paths. Drop it from
  `catalog.aggregate` and front it directly.
- **`no service opted in ...` assertion**: no `catalog.aggregate` entry has an enabled row for
  `registryHost` — check the row's `enable` and the `registryHost` key spelling.
