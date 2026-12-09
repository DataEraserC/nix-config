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

    # new-api token for the pi agents: models.json refers to it as
    # $NEW_API_API_KEY, and secrets/nixos_agenix.nix keeps the decrypted value
    # user-readable at /etc/agenix/new-api-api-key. The guard keeps a host
    # without desktop secrets (or macOS) from exporting an empty variable.
    if [ -r /etc/agenix/new-api-api-key ]; then
      export NEW_API_API_KEY="$(cat /etc/agenix/new-api-api-key)"
    fi
  '';
}
