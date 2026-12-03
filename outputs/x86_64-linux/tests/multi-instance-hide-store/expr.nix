{
  lib,
  pkgs,
  outputs,
  ...
}:
let
  base = outputs.nixosConfigurations.ai-niri;
  cfg = base.config;
  # The module default must stay true even though idols-ai opts out; force it
  # back so a host-level false cannot mask a changed default.
  defaulted =
    (base.extendModules {
      modules = [
        {
          modules.multi-instance.hideInstanceStore = lib.mkForce true;
        }
      ];
    }).config;
  wrapperOf =
    config:
    let
      wrapper = pkgs.lib.findFirst (
        p: (p.name or "") == "multi-instance"
      ) null config.environment.systemPackages;
    in
    if wrapper == null then "" else builtins.readFile "${wrapper}/bin/multi-instance";
  hostWrapperText = wrapperOf cfg;
  defaultWrapperText = wrapperOf defaulted;
in
{
  defaultHides = defaulted.modules.multi-instance.hideInstanceStore;
  hostOptsOut = !cfg.modules.multi-instance.hideInstanceStore;
  stateRootUnchanged =
    cfg.modules.multi-instance.stateRoot == defaulted.modules.multi-instance.stateRoot;
  specUnchanged =
    builtins.readFile cfg.modules.multi-instance.specFile
    == builtins.readFile defaulted.modules.multi-instance.specFile;
  # The wrapper must keep runtime overrides instead of overwriting them; this
  # pins the ${VAR:-default} escaping that makes nested launchers possible.
  # Both the host value (false -> 0) and the module default (true -> 1) must
  # stay overridable at runtime.
  rootOverrideKept = pkgs.lib.hasInfix "export MULTI_INSTANCE_ROOT=\"\${MULTI_INSTANCE_ROOT:-" hostWrapperText;
  hostBakesZero = pkgs.lib.hasInfix "export MULTI_INSTANCE_HIDE_STORE=\"\${MULTI_INSTANCE_HIDE_STORE:-0" hostWrapperText;
  defaultBakesOne = pkgs.lib.hasInfix "export MULTI_INSTANCE_HIDE_STORE=\"\${MULTI_INSTANCE_HIDE_STORE:-1" defaultWrapperText;
}
