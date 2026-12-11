# Downstream pinentry selection, kept out of the upstream
# `modules/nixos/desktop/security.nix` so upstream edits there merge cleanly.
#
# Upstream installs `pkgs.pinentry-qt`, a dialog that only works where the
# agent can reach a display.  Over SSH - and in any terminal whose gpg-agent
# has no display to draw on - Qt neither draws nor reports an error, so gpg
# waits forever and the user sees nothing to type into.
#
# The frontend is chosen from two environment variables, first match wins:
#
#   PINENTRY_FRONTEND=gui|tui        forced; must sit in gpg-agent's own
#                                    environment, because the agent - not the
#                                    calling shell - starts pinentry:
#                                      systemctl --user set-environment PINENTRY_FRONTEND=tui
#                                      systemctl --user restart gpg-agent
#   PINENTRY_USER_DATA=gui           one-call override.  gpg forwards this
#   PINENTRY_USER_DATA=tui           variable from the invoking shell to the
#   PINENTRY_USER_DATA=tui:<tty>     agent, which puts it in pinentry's
#                                    environment, so it needs no restart.
#   PINENTRY_USER_DATA=ssh:<tty>     the older spelling of tui:<tty>.
#
# Without either, it falls back to the heuristics that made this wrapper
# necessary:
#
#   * `ssh:<tty>`/`tui:<tty>` from a remote shell -> curses bound to that tty;
#   * no `DISPLAY`/`WAYLAND_DISPLAY` in the agent -> curses, with the caller's
#     tty forwarded by gpg-agent over the Assuan `OPTION ttyname` channel;
#   * otherwise -> the themed Qt dialog, as upstream.
#
# Every run logs what it saw and what it chose to stderr, which gpg-agent's
# journald unit captures:
#   journalctl --user -u gpg-agent | grep pinentry | tail
{
  config,
  lib,
  pkgs,
  ...
}:
{
  programs.gnupg.agent.pinentryPackage = lib.mkIf config.programs.gnupg.agent.enable (
    lib.mkForce (
      pkgs.writeShellApplication {
        name = "pinentry";
        runtimeInputs = [
          pkgs.pinentry-curses
          pkgs.pinentry-qt
        ];
        text = ''
          frontend="''${PINENTRY_FRONTEND:-auto}"
          case "$frontend" in
            gui | tui | auto) ;;
            *)
              printf 'pinentry: ignoring PINENTRY_FRONTEND=%s (expected auto, gui or tui)\n' "$frontend" >&2
              frontend=auto
              ;;
          esac

          user_data="''${PINENTRY_USER_DATA:-}"
          requested="$frontend"
          case "$user_data" in
            gui | tui) [ "$frontend" = auto ] && requested="$user_data" ;;
            tui:* | ssh:*) [ "$frontend" = auto ] && requested=tui ;;
          esac

          tty=""
          case "$user_data" in
            tui:* | ssh:*)
              candidate="''${user_data#*:}"
              if [ -c "$candidate" ]; then tty="$candidate"; fi
              ;;
          esac

          chosen=""
          if [ "$requested" = gui ]; then
            chosen=qt
          elif [ "$requested" = tui ]; then
            chosen=curses
          elif [ -z "''${DISPLAY:-}" ] && [ -z "''${WAYLAND_DISPLAY:-}" ]; then
            chosen=curses
          else
            chosen=qt
          fi

          printf 'pinentry: chosen=%s requested=%s PINENTRY_FRONTEND=%s PINENTRY_USER_DATA=%s GPG_TTY=%s tty=%s DISPLAY=%s WAYLAND_DISPLAY=%s argv=%s\n' \
            "$chosen" "$requested" "$frontend" "''${user_data:-none}" "''${GPG_TTY:-none}" \
            "''${tty:-none}" "''${DISPLAY:-none}" "''${WAYLAND_DISPLAY:-none}" "$*" >&2

          if [ "$chosen" = curses ]; then
            if [ -n "$tty" ]; then
              exec ${pkgs.pinentry-curses}/bin/pinentry --ttyname="$tty" "$@"
            fi
            exec ${pkgs.pinentry-curses}/bin/pinentry "$@"
          fi
          exec ${pkgs.pinentry-qt}/bin/pinentry "$@"
        '';
      }
    )
  );
}
