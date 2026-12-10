# Downstream loopback port registry - the fork's sibling of upstream's
# vars/ports.nix (which stays untouched to minimize merge conflicts; same
# split as networking.nix / networking-downstream.nix, merged in default.nix).
#
# Loopback-only listeners aggregated or fronted locally. Allocate
# sequentially from 18090 (upstream's Caddy backends occupy 18080 onwards);
# keep this list sorted by port. Fleet rule for shared front doors: a port
# consumed by a fleet-wide module (http-aggregate) is identical on every
# device - the single flat entry here is what guarantees that.
{
  # modules.http-aggregate: loopback Caddy vhost aggregating the registered
  # HTTP services under path prefixes, with the directory page at /.
  # modules.cloudflared's quick tunnel points at it.
  httpAggregate = 18090;
}
