# Downstream: make the editor environment reach every session and sudo.
# Upstream packages.nix sets EDITOR/VISUAL/SUDO_EDITOR through
# `environment.variables`, which only feeds shell initialisation
# (/etc/profile, /etc/set-environment). A terminal opened by the display
# manager is not a login shell, so `$EDITOR` is often unset there, and sudo's
# `env_reset` initializes HOME from the target user and drops the editor
# variables altogether. Root-launched tools then use their compiled-in
# default (`vi` for yazi and git) and fail with `sh: line 1: vi: command not
# found`; `sudo yazi /run/agenix/` additionally reads /root/.config/yazi,
# never the invoking user's Home Manager config. Put the variables in the PAM
# session as well so the display manager, sshd, and sudo obtain them, and keep
# them through env_reset so an explicit `$EDITOR` export still wins. Values
# mirror upstream packages.nix - keep both in sync.
{
  environment.sessionVariables = {
    EDITOR = "hx";
    VISUAL = "hx";
    SUDO_EDITOR = "hx";
  };

  security.sudo.extraConfig = ''
    Defaults env_keep += "EDITOR VISUAL SUDO_EDITOR"
  '';
}
