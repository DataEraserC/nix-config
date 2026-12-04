# ===============================================================================
#
# notify-me - best-effort push notification CLI for AI agents and interactive use.
#
# Moved from home/base/tui/custom/ai/notify-me.nix: the tool is host-wide (the
# ntfy topic comes from the agenix secret /etc/agenix/ntfy-topic.env), so it
# belongs to the system profile, not one user's home.
#
# The script is a plain shell file with no Nix interpolation; the topic is
# sourced at runtime, so no secret appears in agent prompts, logs, or the store.
# Best-effort: exits 0 even when the topic is unavailable or publish fails.
#
# Check (after switch)
#   notify-me --help
#   notify-me "test from $(hostname)"
# ===============================================================================
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.notify-me;
in
{
  options.modules.notify-me = {
    enable = lib.mkEnableOption "the notify-me best-effort ntfy push CLI for agents";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = "notify-me";
        runtimeInputs = [
          pkgs.ntfy-sh
          pkgs.coreutils
          pkgs.hostname
        ];
        text = builtins.readFile ./notify-me.sh;
      })
    ];

    # Register agent-facing tool documentation (fork-specific: downstream tree, tools/).
    modules.docs-trees.trees.downstream.entries."tools/notify-me.md" = {
      summary = "notify-me: best-effort ntfy push to the user's devices; never gate task success on it.";
      body = ''
        # notify-me

        Push a notification to the user's devices via ntfy. Installed system-wide
        by `modules.notify-me` (nix-config).

        ## Usage

        ```
        notify-me [--title TITLE] [--tags TAGS] [--priority min|low|default|high] MESSAGE...
        ```

        - The message body is markdown; default tags `robot`, default title is
          the local hostname.
        - The ntfy topic is read at runtime from the agenix secret
          `/etc/agenix/ntfy-topic.env`; never read, print, or copy that file —
          the CLI handles it.

        ## Contract

        Best-effort: the command exits 0 even when the topic is unavailable or
        publishing fails. Use it to inform the user (long task finished, input
        needed), but never gate task success or retry logic on its result.
      '';
    };
  };
}
