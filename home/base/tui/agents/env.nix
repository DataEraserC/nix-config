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
  #
  # Gateway keys for the coding agents: pi's models.json refers to
  # $NEW_API_API_KEY_pi (new-api) and $MAGPIE_API_KEY_pi (magpie), and
  # secrets/nixos_agenix.nix keeps /etc/agenix/ai-gateway-keys.env
  # user-readable. One KEY=VALUE line per gateway and client, so a key can be
  # added without touching these files. The file is
  # read per shell instead of in home.sessionVariablesExtra because home-manager
  # translates the shared session file for fish with babelfish, which cannot
  # translate the dynamic `export "$name=$value"` that a generic KEY=VALUE
  # loader needs, and the build fails. The guard keeps a host without desktop
  # secrets (or macOS) from exporting empty variables.
  home.sessionVariablesExtra = ''
    export OPENCODE_CONFIG_CONTENT='{"share":"disabled"}'
  '';

  programs.bash.bashrcExtra = ''
    if [ -r /etc/agenix/ai-gateway-keys.env ]; then
      while IFS='=' read -r name value; do
        [ -n "$name" ] || continue
        case "$name" in \#*) continue ;; esac
        export "$name=$value"
      done < /etc/agenix/ai-gateway-keys.env
      unset name value
    fi
  '';

  programs.nushell.extraConfig = ''
    # Gateway keys for the pi agents, see the comment in home/base/tui/agents/env.nix.
    let gateway_env = "/etc/agenix/ai-gateway-keys.env"
    if ($gateway_env | path exists) {
      open $gateway_env
      | lines
      | where { |line| ($line | str trim) != "" and not ($line | str starts-with "#") }
      | parse "{name}={value}"
      | reduce -f {} { |it, acc| $acc | upsert $it.name $it.value }
      | load-env
    }
  '';

  programs.fish.shellInit = ''
    # Gateway keys for the pi agents, see the comment in home/base/tui/agents/env.nix.
    if test -r /etc/agenix/ai-gateway-keys.env
        for line in (string match -v '#*' < /etc/agenix/ai-gateway-keys.env)
            set -l kv (string split -m1 '=' -- $line)
            if test (count $kv) -eq 2; and test -n "$kv[1]"
                set -gx $kv[1] $kv[2]
            end
        end
    end
  '';
}
