{
  config,
  lib,
  outputs,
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

    case "''${BWRAP_CASE:?BWRAP_CASE must name the expected invocation}" in
      canonical-1 | canonical-8 | legacy-1)
        test "$#" -eq 2
        test "$1" = ${fakeCodeBuddy}/bin/codebuddy-acp
        test "$2" = --acp
        src=$(find_mount --ro-bind "$HOME/.codebuddy/rules/global-rules.md")
        test -n "$src"
        test -L "$src"
        test "$(readlink -f "$src")" = "$RULES_FILE"
        test -n "$(find_mount --ro-bind "$HOME/.codebuddy/EXTRA.md")"
        test "$(find_index --bind "$HOME/.codebuddy")" -lt "$(find_index --ro-bind "$HOME/.codebuddy/rules/global-rules.md")"
        ;;
      codearts | alias-default)
        test "$#" -eq 2
        test "$1" = ${fakeCodeArts}/bin/codearts
        test "$2" = --version
        if find_mount --ro-bind "$HOME/.codebuddy/rules/global-rules.md"; then
          exit 1
        fi
        ;;
      trae-cn)
        test "$#" -eq 3
        test "$1" = ${fakeTrae}/bin/trae-cn
        test "$2" = "--user-data-dir=$MULTI_INSTANCE_ROOT/trae-cn/profile/data"
        test "$3" = --inspect
        ;;
      cmd-shell)
        # `-- bash -l` runs bash in the same sandbox: same mounts as canonical-1,
        # the typed argv verbatim, and no app --user-data-dir injection.
        test "$#" -eq 2
        test "$1" = ${pkgs.bash}/bin/bash
        test "$2" = -l
        # find_mount matches the destination (arg after the source).
        test -n "$(find_mount --bind "$HOME/.codebuddy")"
        test -n "$(find_mount --ro-bind "$HOME/.codebuddy/rules/global-rules.md")"
        ;;
      cmd-trae)
        # A `--` command must not receive the app's derived --user-data-dir.
        test "$#" -eq 1
        test "$1" = ${pkgs.coreutils}/bin/env
        test -n "$(find_mount --bind "$HOME/.config/Trae CN")"
        ;;
      hide-on)
        test -n "$(find_flagarg --tmpfs "$MULTI_INSTANCE_ROOT")"
        if find_mount --bind "$MULTI_INSTANCE_ROOT" "$MULTI_INSTANCE_ROOT"; then
          exit 1
        fi
        ;;
      hide-off)
        test "$(find_mount --bind "$MULTI_INSTANCE_ROOT" "$MULTI_INSTANCE_ROOT")" = "$MULTI_INSTANCE_ROOT"
        if find_flagarg --tmpfs "$MULTI_INSTANCE_ROOT" >/dev/null; then
          exit 1
        fi
        test "$(find_index --bind "$HOME" "$HOME")" -lt \
          "$(find_index --bind "$MULTI_INSTANCE_ROOT" "$MULTI_INSTANCE_ROOT")"
        # data/env mounts create directories inside $root, so the store mount
        # must also precede them or they would be shadowed (launcher comment).
        if [ -n "$(find_flagarg --dir "$MULTI_INSTANCE_ROOT/codebuddy/1/env")" ]; then
          test "$(find_index --bind "$MULTI_INSTANCE_ROOT" "$MULTI_INSTANCE_ROOT")" -lt \
            "$(find_index --dir "$MULTI_INSTANCE_ROOT/codebuddy/1/env")"
        fi
        ;;
      *)
        exit 2
        ;;
    esac

    printf '%s\n' "$BWRAP_CASE" >> "$BWRAP_TRACE"
  '';
  launcher = ../../../../modules/nixos/base/downstream/multi-instance/multi-instance.sh;
  # Prints the wrapper's MULTI_INSTANCE_* export preamble: the only lines the
  # wrapper adds to the launcher. Evaluated by the tests below so the fake
  # bwrap stays first on PATH (the real wrapper prepends real bubblewrap).
  wrapperExports = pkgs.writeText "wrapper-exports.sh" ''
    sed -n '/^export MULTI_INSTANCE_/p' "$1"
  '';
  # The deployed wrapper: the launcher plus the four export lines Nix prepends.
  # Tests below run it to prove runtime overrides survive those exports.
  wrapper = lib.findFirst (p: (p.name or "") == "multi-instance") null (
    outputs.nixosConfigurations.ai-niri.config.environment.systemPackages
  );
  # A build with the module default (true): idols-ai sets false, so force the
  # option back to its default to keep testing the default-value path.
  wrapperDefault = lib.findFirst (p: (p.name or "") == "multi-instance") null (
    (outputs.nixosConfigurations.ai-niri.extendModules {
      modules = [ { modules.multi-instance.hideInstanceStore = lib.mkForce true; } ];
    }).config.environment.systemPackages
  );
in
assert wrapper != null && wrapperDefault != null;
pkgs.runCommandLocal "codebuddy-acp-multi-instance-state-test"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      wrapper
      wrapperDefault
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
    mkdir -p "$HOME" "$MULTI_INSTANCE_SHARED_ROOT/codebuddy/.codebuddy/rules"
    ln -s "$RULES_FILE" "$MULTI_INSTANCE_SHARED_ROOT/codebuddy/.codebuddy/rules/global-rules.md"
    ln -s "$RULES_FILE" "$MULTI_INSTANCE_SHARED_ROOT/codebuddy/.codebuddy/EXTRA.md"

    BWRAP_CASE=canonical-1 ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 codebuddy-acp --acp
    BWRAP_CASE=canonical-8 ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 8 codebuddy-acp --acp
    BWRAP_CASE=legacy-1 ${pkgs.bash}/bin/bash ${launcher} codebuddy 1 codebuddy-acp --acp
    BWRAP_CASE=codearts ${pkgs.bash}/bin/bash ${launcher} codearts default codearts --version
    BWRAP_CASE=alias-default ${pkgs.bash}/bin/bash ${launcher} codearts-old compat codearts --version
    BWRAP_CASE=trae-cn ${pkgs.bash}/bin/bash ${launcher} trae-cn profile trae-cn --inspect

    # `-- <command>` runs the typed command in the instance's sandbox.
    # `-- <command>` runs the typed command in the instance's sandbox.
    BWRAP_CASE=cmd-shell ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 ${pkgs.bash}/bin/bash -l
    BWRAP_CASE=cmd-trae ${pkgs.bash}/bin/bash ${launcher} trae-cn profile ${pkgs.coreutils}/bin/env
    # Negative cases: no command (bare or after --) exits 2; an unknown command
    # or a bare flag like --acp exits 127 before bwrap runs (no trace entries).
    set +e
    ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1
    rc=$?
    set -e
    if [ "$rc" -ne 2 ]; then
      echo "missing command accepted (exit $rc)" >&2
      exit 1
    fi
    set +e
    ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 --
    rc=$?
    set -e
    if [ "$rc" -ne 2 ]; then
      echo "empty -- command accepted (exit $rc)" >&2
      exit 1
    fi
    set +e
    ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 --acp
    rc=$?
    set -e
    if [ "$rc" -ne 127 ]; then
      echo "bare --acp exit $rc, want 127 (command not found)" >&2
      exit 1
    fi
    set +e
    ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 no-such-command-xyz
    rc=$?
    set -e
    if [ "$rc" -ne 127 ]; then
      echo "unknown command exit $rc, want 127" >&2
      exit 1
    fi

    BWRAP_CASE=hide-on ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 codebuddy-acp --acp
    BWRAP_CASE=hide-off env MULTI_INSTANCE_HIDE_STORE=0 \
      ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 codebuddy-acp --acp
    # errexit stays active inside an `if` condition, and the launcher itself runs
    # set -euo pipefail, so its intended exit 2 would abort the builder there.
    # Disable errexit just for the negative case and assert the exit status.
    set +e
    env MULTI_INSTANCE_HIDE_STORE=yes ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 codebuddy-acp --acp
    rc=$?
    set -e
    if [ "$rc" -ne 2 ]; then
      echo "invalid MULTI_INSTANCE_HIDE_STORE accepted (exit $rc)" >&2
      exit 1
    fi

    # The deployed wrapper prepends the real bubblewrap to PATH, which would
    # shadow the fake bwrap. Evaluate the wrapper's own export preamble (the
    # lines under test) and run the launcher with the fake still first on PATH.
    # 1) The host's Nix value reaches the launcher with the env var unset.
    #    idols-ai sets hideInstanceStore = false, so its wrapper bakes in 0.
    (
      unset MULTI_INSTANCE_HIDE_STORE
      eval "$(${pkgs.bash}/bin/bash ${wrapperExports} ${wrapper}/bin/multi-instance)"
      export MULTI_INSTANCE_SHARED_ROOT="$PWD/shared"
      BWRAP_CASE=hide-off ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 codebuddy-acp --acp
    )
    # 2) Runtime override beats the Nix value without a rebuild: hide again.
    (
      export MULTI_INSTANCE_HIDE_STORE=1
      eval "$(${pkgs.bash}/bin/bash ${wrapperExports} ${wrapper}/bin/multi-instance)"
      export MULTI_INSTANCE_SHARED_ROOT="$PWD/shared"
      BWRAP_CASE=hide-on ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 codebuddy-acp --acp
    )
    # 3) A build with the module default (true) bakes in 1; extendModules keeps
    #    the host's false from leaking into the default-value check.
    (
      unset MULTI_INSTANCE_HIDE_STORE
      eval "$(${pkgs.bash}/bin/bash ${wrapperExports} ${wrapperDefault}/bin/multi-instance)"
      export MULTI_INSTANCE_SHARED_ROOT="$PWD/shared"
      BWRAP_CASE=hide-on ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 codebuddy-acp --acp
    )
    # 4) An explicit root survives the wrapper's export (nested launchers).
    (
      export MULTI_INSTANCE_ROOT="$PWD/other-state"
      eval "$(${pkgs.bash}/bin/bash ${wrapperExports} ${wrapper}/bin/multi-instance)"
      export MULTI_INSTANCE_SHARED_ROOT="$PWD/shared"
      BWRAP_CASE=hide-off ${pkgs.bash}/bin/bash ${launcher} codebuddy-acp 1 codebuddy-acp --acp
    )
    test -d "$PWD/other-state/codebuddy/1/.codebuddy"

    expected=$(printf 'canonical-1\ncanonical-8\nlegacy-1\ncodearts\nalias-default\ntrae-cn\ncmd-shell\ncmd-trae\nhide-on\nhide-off\nhide-off\nhide-on\nhide-on\nhide-off')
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
