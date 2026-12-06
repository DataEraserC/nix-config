{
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
}
