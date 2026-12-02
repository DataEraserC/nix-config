{
  config,
  pkgs,
}:
let
  fakeCodeBuddy = pkgs.writeShellScriptBin "codebuddy-acp" ''
    exit 0
  '';
  fakeCodeArts = pkgs.writeShellScriptBin "codearts" ''
    exit 0
  '';
  fakeTrae = pkgs.writeShellScriptBin "trae-cn" ''
    exit 0
  '';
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
    find_index() {
      local flag=$1 dest=$2 i
      for ((i = 0; i < ''${#args[@]}; i++)); do
        if [ "''${args[$i]}" = "$flag" ] && [ "''${args[$((i + 2))]:-}" = "$dest" ]; then
          printf '%s\n' "$i"
          return 0
        fi
      done
      return 1
    }

    case "''${BWRAP_CASE:?BWRAP_CASE must name the expected invocation}" in
      canonical-1 | canonical-8 | legacy-1)
        test "$#" -eq 2
        test "$1" = ${fakeCodeBuddy}/bin/codebuddy-acp
        test "$2" = --acp
        src=$(find_mount --ro-bind "$HOME/.codebuddy/CODEBUDDY.md")
        test -n "$src"
        test -L "$src"
        test "$(readlink -f "$src")" = "$RULES_FILE"
        test -n "$(find_mount --ro-bind "$HOME/.codebuddy/EXTRA.md")"
        test "$(find_index --bind "$HOME/.codebuddy")" -lt "$(find_index --ro-bind "$HOME/.codebuddy/CODEBUDDY.md")"
        ;;
      codearts | alias-default)
        test "$#" -eq 2
        test "$1" = ${fakeCodeArts}/bin/codearts
        test "$2" = --version
        if find_mount --ro-bind "$HOME/.codebuddy/CODEBUDDY.md"; then
          exit 1
        fi
        ;;
      trae-cn)
        test "$#" -eq 3
        test "$1" = ${fakeTrae}/bin/trae-cn
        test "$2" = "--user-data-dir=$MULTI_INSTANCE_ROOT/trae-cn/profile/data"
        test "$3" = --inspect
        ;;
      *)
        exit 2
        ;;
    esac

    printf '%s\n' "$BWRAP_CASE" >> "$BWRAP_TRACE"
  '';
  launcher = ../../../../modules/nixos/base/custom/multi-instance/multi-instance.sh;
in
pkgs.runCommandLocal "codebuddy-acp-multi-instance-state-test"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      fakeCodeBuddy
      fakeCodeArts
      fakeTrae
      fakeBwrap
    ];
  }
  ''
    export HOME="$PWD/home"
    export MULTI_INSTANCE_ROOT="$PWD/state"
    export MULTI_INSTANCE_SPEC=${config.modules.multi-instance.specFile}
    export BWRAP_TRACE="$PWD/bwrap.trace"
    export RULES_FILE=${../../../../agents/global-rules.md}
    export MULTI_INSTANCE_SHARED_ROOT="$PWD/shared"
    mkdir -p "$HOME" "$MULTI_INSTANCE_SHARED_ROOT/codebuddy/.codebuddy"
    ln -s "$RULES_FILE" "$MULTI_INSTANCE_SHARED_ROOT/codebuddy/.codebuddy/CODEBUDDY.md"
    ln -s "$RULES_FILE" "$MULTI_INSTANCE_SHARED_ROOT/codebuddy/.codebuddy/EXTRA.md"

    BWRAP_CASE=canonical-1 ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 --acp
    BWRAP_CASE=canonical-8 ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 8 --acp
    BWRAP_CASE=legacy-1 ${pkgs.bash}/bin/bash ${launcher} codebuddy 1 --acp
    BWRAP_CASE=codearts ${pkgs.bash}/bin/bash ${launcher} codearts default --version
    BWRAP_CASE=alias-default ${pkgs.bash}/bin/bash ${launcher} codearts-old compat --version
    BWRAP_CASE=trae-cn ${pkgs.bash}/bin/bash ${launcher} trae-cn profile --inspect

    expected=$(printf 'canonical-1\ncanonical-8\nlegacy-1\ncodearts\nalias-default\ntrae-cn')
    test "$(cat "$BWRAP_TRACE")" = "$expected"

    test -d "$MULTI_INSTANCE_ROOT/codebuddy/1/.codebuddy"
    test -d "$MULTI_INSTANCE_ROOT/codebuddy/1/.local/share/CodeBuddyExtension"
    test -d "$MULTI_INSTANCE_ROOT/codebuddy/8/.codebuddy"
    test -d "$MULTI_INSTANCE_ROOT/codebuddy/8/.local/share/CodeBuddyExtension"
    test ! -e "$MULTI_INSTANCE_ROOT/codebuddy-acp"
    test -d "$MULTI_INSTANCE_ROOT/codearts/default/.codeartsdoer"
    test -d "$MULTI_INSTANCE_ROOT/codearts/compat/.codeartsdoer"
    test ! -e "$MULTI_INSTANCE_ROOT/codearts-old"
    test -d "$MULTI_INSTANCE_ROOT/trae-cn/profile/.config/Trae CN"
    touch "$out"
  ''
