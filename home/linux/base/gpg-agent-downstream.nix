# Downstream gpg-agent terminal wiring, kept out of upstream files
# (`home/linux/base/shell.nix` and `home/base/tui/shell`) so they merge cleanly.
#
# gpg-agent can only learn a caller's terminal from `GPG_TTY`, which gpg
# forwards to the agent (it ends up in the pinentry process as
# `PINENTRY_USER_DATA` when it carries a `tui:<tty>` value).  The agent itself
# lives in a systemd user unit, so it knows nothing about the shell that ran gpg:
#
#   1. A login shell exports both variables for remote sessions; everything
#      else keeps the Qt dialog.
#   2. Home Manager's session-vars capture runs once per login, and nested
#      shells inherit its result - a tuios pane, a tmux window or a terminal
#      tab started later would hand gpg an outer tty that the user is not
#      looking at.  Recompute it in every remote nushell, which is the login
#      shell on these hosts and what tuios panes run.
{
  programs.nushell.extraConfig = ''
    # Keep gpg's pinentry on this shell's own tty for remote sessions.
    if ("SSH_CONNECTION" in $env) or ("SSH_TTY" in $env) {
      let probe = (^tty | complete)
      if $probe.exit_code == 0 {
        let tty = ($probe.stdout | str trim)
        if ($tty | is-not-empty) {
          $env.GPG_TTY = $tty
          $env.PINENTRY_USER_DATA = $"tui:($tty)"
        }
      }
    }
  '';

  home.sessionVariablesExtra = ''
    if [ -n "''${SSH_TTY:-}" ] || [ -n "''${SSH_CONNECTION:-}" ]; then
      if [ -t 0 ] || [ -t 1 ]; then
        _gpg_tty=$(tty 2>/dev/null) || _gpg_tty=
        if [ -c "''${_gpg_tty:-}" ]; then
          export GPG_TTY="$_gpg_tty"
          export PINENTRY_USER_DATA="tui:$_gpg_tty"
        else
          unset GPG_TTY
          unset PINENTRY_USER_DATA
        fi
        unset _gpg_tty
      fi
    fi
  '';
}
