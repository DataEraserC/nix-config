{
  lib,
  outputs,
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  env = cfg.systemd.services.sub-store.environment;
in
{
  # Sub-Store >= 2.44 answers 403 to every write whose Origin is not listed
  # exactly: the panel's loopback origins, then this machine's overlay addresses.
  corsAllowedOrigins = env.SUB_STORE_CORS_ALLOWED_ORIGINS or null;
  # Script Operators stay refused by the Node backend until this is set.
  frontendBackendPath = env.SUB_STORE_FRONTEND_BACKEND_PATH or null;

  # The passwordless loopback shortcut also requires the loopback Host, so a
  # tunnel that dials Caddy from 127.0.0.1 still meets Basic Auth.
  loopbackAuthNeedsHost =
    lib.hasInfix "host localhost 127.0.0.1 ::1" cfg.services.caddy.virtualHosts.":24501".extraConfig
    && lib.hasInfix "host localhost 127.0.0.1 ::1" cfg.services.caddy.virtualHosts.":24500".extraConfig;
}
