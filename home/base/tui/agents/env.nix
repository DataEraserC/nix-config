{
  home.sessionVariables = {
    PI_TELEMETRY = "0";
    PI_SKIP_VERSION_CHECK = "1";

    OPENCODE_DISABLE_AUTOUPDATE = "1";
  };

  # home.sessionVariables wraps every value in double quotes without escaping
  # them (home-manager's lib.shell.export), which turns JSON like
  # {"share":"disabled"} into the shell word {share:disabled}. Emit the export
  # by hand so the quotes survive.
  home.sessionVariablesExtra = ''
    export OPENCODE_CONFIG_CONTENT='{"share":"disabled"}'

    # Gateway keys for the pi agents: models.json refers to $NEW_API_API_KEY
    # (new-api) and $MAGPIE_API_KEY (magpie), and secrets/nixos_agenix.nix keeps
    # /etc/agenix/ai-gateway-keys.env user-readable. One KEY=VALUE line per
    # gateway, so a key can be added without touching this file. The guard keeps
    # a host without desktop secrets (or macOS) from exporting empty variables.
    if [ -r /etc/agenix/ai-gateway-keys.env ]; then
      while IFS='=' read -r name value; do
        [ -n "$name" ] || continue
        case "$name" in \#*) continue ;; esac
        export "$name=$value"
      done < /etc/agenix/ai-gateway-keys.env
    fi
  '';
}
