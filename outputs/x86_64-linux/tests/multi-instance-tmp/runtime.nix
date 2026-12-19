{
  config,
  lib,
  pkgs,
}:
let
  fakeTmpDemo = pkgs.writeShellScriptBin "tmp-demo" ''
    exit 0
  '';

  # Checks the launcher's mount plan: shared host /tmp, per-instance isolated
  # paths mounted after it and before the hidden store's tmpfs, passthrough
  # bindings kept, and inherited TMPDIR recreated.
  fakeBwrap = pkgs.writeShellScriptBin "bwrap" ''
    set -euo pipefail

    args=()
    while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
      args+=("$1")
      shift
    done
    test "$#" -ge 2
    test "$1" = --
    shift

    find_mount() {
      local flag=$1 dest=$2 i
      for ((i = 0; i < ''${#args[@]}; i++)); do
        if [ "''${args[$i]}" = "$flag" ] && [ "''${args[$((i + 2))]:-}" = "$dest" ]; then
          printf '%s\n' "''${args[$((i + 1))]}"
          return 0
        fi
      done
      return 1
    }
    find_flagarg() {
      local flag=$1 want=$2 i
      for ((i = 0; i < ''${#args[@]}; i++)); do
        if [ "''${args[$i]}" = "$flag" ] && [ "''${args[$((i + 1))]:-}" = "$want" ]; then
          printf '%s\n' "$i"
          return 0
        fi
      done
      return 1
    }
    find_bind_index() {
      local dest=$1 i
      for ((i = 0; i < ''${#args[@]}; i++)); do
        if [ "''${args[$i]}" = --bind ] && [ "''${args[$((i + 2))]:-}" = "$dest" ]; then
          printf '%s\n' "$i"
          return 0
        fi
      done
      return 1
    }
    count_binds() {
      local dest=$1 i n=0
      for ((i = 0; i < ''${#args[@]}; i++)); do
        if [ "''${args[$i]}" = --bind ] && [ "''${args[$((i + 2))]:-}" = "$dest" ]; then
          n=$((n + 1))
        fi
      done
      printf '%s\n' "$n"
    }

    uid=$(id -u)
    isolated_dest="/tmp/mi-demo-$uid"
    case "''${BWRAP_CASE:?BWRAP_CASE must name the expected invocation}" in
      shared-tmp)
        test "$(find_mount --bind /tmp)" = /tmp
        if find_flagarg --tmpfs /tmp >/dev/null; then
          exit 1
        fi
        ;;
      isolated-1 | isolated-2)
        test "$(find_mount --bind /tmp)" = /tmp
        src=$(find_mount --bind "$isolated_dest")
        case "$BWRAP_CASE" in
          isolated-1) test "$src" = "$MULTI_INSTANCE_ROOT/tmp-demo/1/tmp/mi-demo-$uid" ;;
          isolated-2) test "$src" = "$MULTI_INSTANCE_ROOT/tmp-demo/2/tmp/mi-demo-$uid" ;;
        esac
        test -d "$src"
        test "$(stat -c %a "$src")" = 700
        test "$(find_bind_index /tmp)" -lt "$(find_bind_index "$isolated_dest")"
        test "$(find_bind_index "$isolated_dest")" -lt "$(find_flagarg --tmpfs "$MULTI_INSTANCE_ROOT")"
        ;;
      cwd-tmp)
        # Launched from /tmp: the shared /tmp bind must come before the isolated
        # bind, and no cwd bind may cover the isolated path afterwards.
        test "$(find_mount --bind /tmp)" = /tmp
        src=$(find_mount --bind "$isolated_dest")
        test "$src" = "$MULTI_INSTANCE_ROOT/tmp-demo/1/tmp/mi-demo-$uid"
        test -d "$src"
        test "$(count_binds /tmp)" = 1
        test "$(find_bind_index /tmp)" -lt "$(find_bind_index "$isolated_dest")"
        test "$(find_bind_index "$isolated_dest")" -lt "$(find_flagarg --tmpfs "$MULTI_INSTANCE_ROOT")"
        ;;
      passthrough)
        test "$(find_mount --bind /tmp)" = /tmp
        test "$(find_mount --bind "$PROBE_PASSTHROUGH_DIR/x11")" = "$PROBE_PASSTHROUGH_DIR/x11"
        test "$(find_mount --bind "$PROBE_PASSTHROUGH_DIR/codeg-delegation-42.sock")" = "$PROBE_PASSTHROUGH_DIR/codeg-delegation-42.sock"
        ;;
      tmpdir)
        test -n "$(find_flagarg --dir "$TMPDIR")"
        ;;
      tmpdir-outside)
        if find_flagarg --dir /var/tmp/mi-outside >/dev/null; then
          exit 1
        fi
        ;;
      masked)
        test "$(find_mount --ro-bind "/tmp/mi-masked-$uid")" = /dev/null
        ;;
      *)
        exit 2
        ;;
    esac

    printf '%s\n' "$BWRAP_CASE" >> "$BWRAP_TRACE"
  '';
  launcher = ../../../../modules/nixos/base/downstream/multi-instance/multi-instance.sh;
in
pkgs.runCommandLocal "multi-instance-tmp-test"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      fakeTmpDemo
      fakeBwrap
    ];
  }
  ''
    export HOME="$PWD/home"
    export MULTI_INSTANCE_ROOT="$PWD/state"
    export MULTI_INSTANCE_SPEC=${config.modules.multi-instance.specFile}
    export MULTI_INSTANCE_SHARED_ROOT="$PWD/shared"
    export BWRAP_TRACE="$PWD/bwrap.trace"
    export PROBE_PASSTHROUGH_DIR="$PWD/passthrough"
    export MULTI_INSTANCE_HIDE_STORE=1
    mkdir -p "$HOME" "$MULTI_INSTANCE_SHARED_ROOT" "$PWD/passthrough/x11"
    : > "$PWD/passthrough/codeg-delegation-42.sock"
    touch "/tmp/mi-masked-$(id -u)"

    BWRAP_CASE=shared-tmp ${pkgs.bash}/bin/bash ${launcher} tmp-demo 1 tmp-demo
    BWRAP_CASE=masked ${pkgs.bash}/bin/bash ${launcher} mask-demo 1 tmp-demo
    BWRAP_CASE=isolated-1 ${pkgs.bash}/bin/bash ${launcher} tmp-demo 1 tmp-demo
    BWRAP_CASE=isolated-1 ${pkgs.bash}/bin/bash ${launcher} tmp-demo 1 tmp-demo
    BWRAP_CASE=isolated-2 ${pkgs.bash}/bin/bash ${launcher} tmp-demo 2 tmp-demo
    (cd /tmp && BWRAP_CASE=cwd-tmp ${pkgs.bash}/bin/bash ${launcher} tmp-demo 1 tmp-demo)

    MULTI_INSTANCE_TMP_PASSTHROUGH="$PWD/passthrough/x11:$PWD/passthrough/codeg-delegation-*.sock" \
      BWRAP_CASE=passthrough ${pkgs.bash}/bin/bash ${launcher} tmp-demo 1 tmp-demo
    TMPDIR=/tmp/mi-inherited-test \
      BWRAP_CASE=tmpdir ${pkgs.bash}/bin/bash ${launcher} tmp-demo 1 tmp-demo
    TMPDIR=/var/tmp/mi-outside \
      BWRAP_CASE=tmpdir-outside ${pkgs.bash}/bin/bash ${launcher} tmp-demo 1 tmp-demo

    expected=$(printf 'shared-tmp\nmasked\nisolated-1\nisolated-1\nisolated-2\ncwd-tmp\npassthrough\ntmpdir\ntmpdir-outside')
    test "$(cat "$BWRAP_TRACE")" = "$expected"
    touch "$out"
  ''
