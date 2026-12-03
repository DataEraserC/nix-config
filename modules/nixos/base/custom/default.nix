{ mylib, ... }:
{
  imports = mylib.scanPaths ./.;

  # The fork's agent-docs data modules register content unconditionally;
  # enable the generator so it is built and installed by default.
  modules.agent-docs.enable = true;
}
