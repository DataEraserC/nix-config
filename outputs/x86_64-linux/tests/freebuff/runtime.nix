{
  config,
  lib,
  pkgs,
}:
let
  fakeFreebuff = pkgs.writeShellScriptBin "freebuff" ''
    exit 0
  '';

  # Checks that the launcher read-only binds the instance's own identity copy
  # over the configured target, and that copy has the machine-id shape.
  fakeBwrap = pkgs.writeShellScriptBin "bwrap" ''
    set -euo pipefail
    args=("$@")
    found=
    for ((i = 0; i < ''${#args[@]}; i++)); do
      if [ "''${args[$i]}" = "--ro-bind" ] && [ "''${args[$((i + 2))]:-}" = "$BWRAP_TARGET" ]; then
        found=''${args[$((i + 1))]}
      fi
    done
    test -n "$found"
    test -f "$found"
    test "$(wc -c <"$found")" -eq 33
    test "$(tr -d '\n' <"$found" | grep -Ecx '[0-9a-f]{32}')" -eq 1
    test "$found" = "$BWRAP_EXPECT"
    printf '%s\n' "$found" >>"$BWRAP_TRACE"
  '';

  launcher = ../../../../modules/nixos/base/downstream/multi-instance/multi-instance.sh;
in
pkgs.runCommandLocal "freebuff-multi-instance-identity-test"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.gnugrep
      fakeFreebuff
      fakeBwrap
    ];
  }
  ''
    export HOME="$PWD/home"
    export MULTI_INSTANCE_ROOT="$PWD/state"
    export MULTI_INSTANCE_SPEC=${config.modules.multi-instance.specFile}
    export MULTI_INSTANCE_SHARED_ROOT="$PWD/shared"
    export BWRAP_TRACE="$PWD/bwrap.trace"
    export BWRAP_TARGET=/etc/passwd
    mkdir -p "$HOME" "$MULTI_INSTANCE_SHARED_ROOT"

    run_instance() {
      local instance=$1
      BWRAP_EXPECT="$MULTI_INSTANCE_ROOT/freebuff/$instance/system/etc/passwd" \
        ${pkgs.bash}/bin/bash ${launcher} freebuff "$instance" freebuff
    }

    run_instance 1
    first=$(cat "$MULTI_INSTANCE_ROOT/freebuff/1/system/etc/passwd")
    run_instance 1
    test "$first" = "$(cat "$MULTI_INSTANCE_ROOT/freebuff/1/system/etc/passwd")"

    run_instance 2
    test "$first" != "$(cat "$MULTI_INSTANCE_ROOT/freebuff/2/system/etc/passwd")"

    test "$(wc -l <"$BWRAP_TRACE")" -eq 3
    touch $out
  ''
