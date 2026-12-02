{
  pkgs,
  outputs,
  ...
}:
let
  base = outputs.nixosConfigurations.ai-niri;
  cfg = base.config;
  off =
    (base.extendModules {
      modules = [
        {
          modules.multi-instance.hideInstanceStore = false;
        }
      ];
    }).config;
  wrapper = pkgs.lib.findFirst (
    p: (p.name or "") == "multi-instance"
  ) null cfg.environment.systemPackages;
  wrapperText = if wrapper == null then "" else builtins.readFile "${wrapper}/bin/multi-instance";
in
{
  defaultHides = cfg.modules.multi-instance.hideInstanceStore;
  overrideHides = !off.modules.multi-instance.hideInstanceStore;
  stateRootUnchanged = cfg.modules.multi-instance.stateRoot == off.modules.multi-instance.stateRoot;
  specUnchanged =
    builtins.readFile cfg.modules.multi-instance.specFile
    == builtins.readFile off.modules.multi-instance.specFile;
  # The wrapper must keep runtime overrides instead of overwriting them; this
  # pins the ${VAR:-default} escaping that makes nested launchers possible.
  rootOverrideKept = pkgs.lib.hasInfix "export MULTI_INSTANCE_ROOT=\"\${MULTI_INSTANCE_ROOT:-" wrapperText;
  hideOverrideKept = pkgs.lib.hasInfix "export MULTI_INSTANCE_HIDE_STORE=\"\${MULTI_INSTANCE_HIDE_STORE:-1" wrapperText;
}
