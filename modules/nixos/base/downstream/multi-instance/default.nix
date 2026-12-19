# ===============================================================================
#
# Multi-instance - run a program that hardcodes its state under $HOME as many
# times as you like, each instance with its own state directory.
#
# A program's state paths are listed once, in `apps.<name>.paths`. Each instance
# gets a directory under `stateRoot`, named by `stateDirectoryKey` (which defaults
# to the app key), bind-mounted over every one of those paths with bubblewrap, so
# no package is patched or wrapped. `/tmp` is the host's `/tmp`, bound writable
# so files written there are visible at the same path on the host; paths listed
# in `apps.<name>.isolatedTmpPaths` get their own per-instance directory instead,
# because a program that derives a lock or socket name from a state path sees the
# same path in every instance. The instance store itself is replaced by a tmpfs
# inside the sandbox, so one instance never sees the others.
#
# The sandbox remaps paths; it is not a confinement boundary. $HOME stays
# writable at its real path, so absolute work-directory paths, git config and
# build caches behave exactly as before. Only the listed state paths are
# replaced.
#
# Canonical app keys map to the executable resolved by `command -v`, so an
# entry also covers a binary the user installed themselves. `aliases` accepts
# obsolete CLI names without duplicating the app or its persistent state.
#
# Usage
#   multi-instance <app> <instance> <command> [args...]
#
# <app> <instance> select the environment; <command> runs inside it. The app
# is not started implicitly: `multi-instance trae-cn 1 trae-cn` starts the app,
# `multi-instance trae-cn 1 bash` a shell in the same instance environment.
#
# An instance always starts empty: nothing is copied from the program's existing
# state under $HOME, so a plain run keeps its own login untouched.
# ===============================================================================
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.multi-instance;

  isAppKey = value: builtins.match "[A-Za-z0-9][A-Za-z0-9._+-]*" value != null;
  isStateDirectoryKey =
    value: value != "." && value != ".." && builtins.match "[A-Za-z0-9][A-Za-z0-9._-]*" value != null;
  resolvedExecutable = name: app: if app.executable == null then name else app.executable;
  resolvedStateDirectoryKey =
    name: app: if app.stateDirectoryKey == null then name else app.stateDirectoryKey;

  appType = lib.types.submodule {
    options = {
      executable = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "codebuddy-acp";
        description = ''
          Executable resolved with `command -v`. Null uses the app key; set it
          when the CLI key and actual executable differ.
        '';
      };

      stateDirectoryKey = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "codebuddy";
        description = ''
          Directory name below `stateRoot`. Null uses the app key. Set it when a
          renamed app must keep using its existing per-instance login state.
        '';
      };

      paths = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = ''
          State paths the program hardcodes under $HOME and cannot be told to
          move, e.g. ".config/Some App". One per element; each instance gets its
          own copy of every one of them.
        '';
      };

      seedFiles = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        example = {
          ".config/Some App/keyring-unavailable" = "4102444800\n";
        };
        description = ''
          Files seeded into each instance's state directory on first launch,
          keyed by a path relative to $HOME below one of `paths`, with the
          content as value. A program that stores credentials in the shared
          system keyring offers no switch to move them; a marker file in its
          own state can select the program's file-based credential store
          instead. Seeding only creates a missing file, so later writes by the
          program stay in the instance directory.
        '';
      };

      isolatedTmpPaths = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "/tmp/dcli-{uid}" ];
        description = ''
          Absolute paths under `/tmp` that must be per-instance even though
          `/tmp` itself is the shared host directory. Each instance gets its own
          persistent directory under
          `<stateRoot>/<stateDirectoryKey>/<instance>/tmp/...` bind-mounted over
          each path, so different instances do not see each other's locks or
          sockets while launches of the same instance share them. `{uid}`
          expands to the numeric user id at launch. Use this only for
          program-fixed paths that conflict across instances; general `/tmp`
          stays shared so files written there are visible at the same host path.
        '';
      };

      identityFiles = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "/etc/machine-id" ];
        description = ''
          Absolute system identity files, such as `/etc/machine-id`, that a
          program reads to derive a device identifier. Each instance gets its
          own copy, initialised with 32 random hex characters on first use and
          read-only bind-mounted over the real path. This keeps per-device
          fingerprints distinct when several accounts run on one host.
        '';
      };

      maskedPaths = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "/run/user/{uid}/bus" ];
        description = ''
          Absolute paths made inaccessible inside every instance's sandbox. A
          file or socket is replaced by `/dev/null`; a directory gets an empty
          tmpfs. `{uid}` expands to the numeric user id at launch. Use it for a
          host endpoint that would otherwise link accounts, such as the D-Bus
          session socket backing the desktop keyring. The path is skipped when
          it does not exist.
        '';
      };

      userDataDir = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          One of `paths`: the program's user data directory, for programs whose
          single-instance lock is named after it. Chromium and Electron derive
          the lock socket from that path, which every instance sees unchanged, so
          a second instance hands its window to the first. Set this and the
          directory is mounted a second time under a per-instance path passed as
          `--user-data-dir`, so the lock name differs while the data does not.
        '';
      };

      env = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        example = {
          XDG_CONFIG_HOME = ".config";
        };
        description = ''
          Environment variables naming per-instance directories, keyed by
          variable name, with each value a directory relative to the instance
          store. The variable is exported pointing at that directory, which the
          launcher mounts inside the sandbox for the run. This is for programs
          that place their user data directory under an environment location and
          refuse to leave it: Chromium reads `appData` from `$XDG_CONFIG_HOME`,
          so pointing it at the instance's `.config` gives every instance its own
          user data path, and with it its own single-instance lock, without a
          `--user-data-dir` the program may reject.
        '';
      };

      pair = lib.mkOption {
        type = lib.types.listOf (
          lib.types.submodule {
            options = {
              stateKey = lib.mkOption {
                type = lib.types.str;
                description = ''
                  The `stateDirectoryKey` of the app whose same-instance directory
                  is mounted. Instance numbers pair by name: this app's instance
                  "1" sees that app's instance "1".
                '';
              };
              path = lib.mkOption {
                type = lib.types.str;
                description = ''
                  Directory relative to the paired instance store, also the mount
                  destination relative to $HOME in this app's sandbox.
                '';
              };
            };
          }
        );
        default = [ ];
        example = [
          {
            stateKey = "mobileclaw";
            path = ".config/com.cmss.mobileclaw-desktop";
          }
        ];
        description = ''
          Read-only binds of another app's same-instance directories into this
          app's sandbox, keyed by the other app's `stateDirectoryKey`. The
          instance store keeps every app under
          `<stateRoot>/<stateDirectoryKey>/<instance>`, so instance numbers
          already pair up across apps: instance "1" of this app sees instance
          "1" of the paired app. This is for a CLI companion that reuses the
          GUI app's login — the GUI instance logs in, the paired CLI instance
          of the same number follows through its own fallback path. A path
          listed here should not stay in `paths`: the pair owns it, read-only,
          and the mount is applied after the per-instance paths.
        '';
      };

      persist = lib.mkOption {
        type = lib.types.listOf lib.types.unspecified;
        default = [ ];
        description = ''
          Subset of `paths` to carry across a tmpfs root, in the shape
          `preservation.preserveAt.<store>.users.<user>.directories` accepts: a
          path, or an attrset with `directory` and `mode`. Empty means the paths
          are not preserved.
        '';
      };

      desktop = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.submodule {
            options = {
              label = lib.mkOption {
                type = lib.types.str;
                description = "Name shown in the launcher and as the app's generic name.";
              };
              icon = lib.mkOption {
                type = lib.types.str;
                description = "Icon name, usually the one the package's own .desktop file uses.";
              };
              wmclass = lib.mkOption {
                type = lib.types.str;
                description = "Startup window class, so the window is recognised as this app.";
              };
            };
          }
        );
        default = null;
        description = ''
          Set to `{ label; icon; wmclass; }` to give every instance a launcher
          entry. Programs without it are CLI-only and get none.
        '';
      };
    };
  };

  # The spec is the only thing the launcher reads at runtime: each line starts
  # with the accepted CLI key, executable and stable state-directory key,
  # followed by the canonical app's state paths, an @-prefixed user data
  # directory when it has one, =-prefixed per-instance environment variables
  # naming state directories, ^-prefixed pairings that read-only bind another
  # app's same-instance directory, !-prefixed absolute system identity
  # files (e.g. /etc/machine-id) replaced by a per-instance copy,
  # %-prefixed per-instance paths under /tmp, ~-prefixed absolute paths
  # made inaccessible in the sandbox, and +-prefixed
  # `<relative path>=<store path>` files seeded into the instance state on
  # first launch. Aliases
  # expand to the same canonical
  # app data; they never create a second app, launcher or persistence
  # declaration. Keeping it a file, not shell arguments, means a path with a
  # space (`Trae CN`) never goes through desktop-entry quoting.
  specLine =
    cliName: canonicalName: app:
    lib.concatStringsSep "|" (
      [
        cliName
        (resolvedExecutable canonicalName app)
        (resolvedStateDirectoryKey canonicalName app)
      ]
      ++ app.paths
      ++ lib.optional (app.userDataDir != null) "@${app.userDataDir}"
      ++ lib.mapAttrsToList (name: value: "=${name}=${value}") app.env
      ++ lib.concatMap (p: [ "^${p.stateKey}:${p.path}" ]) app.pair
      ++ lib.concatMap (path: [ "!${path}" ]) app.identityFiles
      ++ lib.concatMap (path: [ "%${path}" ]) app.isolatedTmpPaths
      ++ lib.concatMap (path: [ "~${path}" ]) app.maskedPaths
      ++ lib.mapAttrsToList (
        path: content: "+${path}=${pkgs.writeText "multi-instance-seed" content}"
      ) app.seedFiles
    );
  canonicalSpecLines = lib.mapAttrsToList (name: specLine name name) cfg.apps;
  aliasSpecLines = lib.concatLists (
    lib.mapAttrsToList (
      alias: canonical:
      lib.optional (cfg.apps ? ${canonical}) (specLine alias canonical cfg.apps.${canonical})
    ) cfg.aliases
  );
  spec = pkgs.writeText "multi-instance.spec" (
    lib.concatStringsSep "\n" (canonicalSpecLines ++ aliasSpecLines) + "\n"
  );

  # The only parameters nix passes to the script: the spec it reads and the store
  # its instances live in. bubblewrap and coreutils are the only tools it runs.
  multi-instance = pkgs.writeShellApplication {
    name = "multi-instance";
    runtimeInputs = [
      pkgs.bubblewrap
      pkgs.coreutils
    ];
    text = ''
      export MULTI_INSTANCE_SPEC=${spec}
      export MULTI_INSTANCE_ROOT="''${MULTI_INSTANCE_ROOT:-$HOME/${cfg.stateRoot}}"
      export MULTI_INSTANCE_SHARED_ROOT=${lib.escapeShellArg cfg.sharedRoot}
      export MULTI_INSTANCE_HIDE_STORE="''${MULTI_INSTANCE_HIDE_STORE:-${
        if cfg.hideInstanceStore then "1" else "0"
      }}"
      export MULTI_INSTANCE_TMP_PASSTHROUGH=${lib.escapeShellArg (lib.concatStringsSep ":" cfg.tmpPassthrough)}
    ''
    + builtins.readFile ./multi-instance.sh;
  };

  # A number means that many instances, named "1".."N"; a list names them
  # explicitly, for instances that are not just numbered.
  instanceNames = value: if builtins.isInt value then map toString (lib.range 1 value) else value;

  mkLauncher =
    name: instance:
    let
      meta = cfg.apps.${name}.desktop;
    in
    pkgs.makeDesktopItem {
      name = "multi-instance-${name}-${instance}";
      desktopName = "${meta.label} ${instance}";
      genericName = meta.label;
      comment = "${meta.label}, instance ${instance}, with its own state directory";
      icon = meta.icon;
      # The launcher no longer starts the app implicitly: name the executable
      # as the command. %F stays after it so opened files reach the app.
      exec = "${multi-instance}/bin/multi-instance ${name} ${instance} ${
        resolvedExecutable name cfg.apps.${name}
      } %F";
      categories = [ "Development" ];
      startupWMClass = meta.wmclass;
      startupNotify = true;
    };

  launchers = lib.concatLists (
    lib.mapAttrsToList (name: value: map (mkLauncher name) (instanceNames value)) cfg.instances
  );

  # GNOME names an app by its .desktop file id, and makeDesktopItem names that
  # file after the launcher, so the id is the launcher name plus the suffix.
  instanceDesktopIds =
    name:
    map (instance: "multi-instance-${name}-${instance}.desktop") (instanceNames cfg.instances.${name});

  # A folder holding one entry only hides that entry one level deeper, so a
  # program below `minimumInstances` keeps its plain launcher.
  gnomeFolders = lib.filterAttrs (_: ids: lib.length ids >= cfg.gnomeAppFolders.minimumInstances) (
    lib.mapAttrs (name: _: instanceDesktopIds name) cfg.instances
  );

  # `folder-children` names the folders; each one needs its own dconf group with
  # a display name and the member app ids.
  gnomeFolderSettings = {
    "org/gnome/desktop/app-folders" = {
      folder-children = map (name: "multi-instance-${name}") (lib.attrNames gnomeFolders);
    };
  }
  // lib.concatMapAttrs (name: ids: {
    "org/gnome/desktop/app-folders/folders/multi-instance-${name}" = {
      name = cfg.apps.${name}.desktop.label;
      apps = ids;
    };
  }) gnomeFolders;

  # Every path the programs redirect, plus the store they redirect into. The same
  # path can be listed by two programs (`CodeBuddyExtension` holds auth shared by
  # codebuddy-acp and workbuddy), and duplicate mount units are an error.
  preserveDirectories = lib.unique (
    [
      {
        directory = cfg.stateRoot;
        mode = "0700";
      }
    ]
    ++ lib.concatLists (map (app: app.persist) (lib.attrValues cfg.apps))
  );
in
{
  options.modules.multi-instance = {
    enable = lib.mkEnableOption ''
      the `multi-instance` launcher, which runs a command in an app instance's
      bubblewrap environment with one state directory per instance
    '';

    stateRoot = lib.mkOption {
      type = lib.types.str;
      default = ".local/state/multi-instance";
      description = ''
        Store for per-instance state, relative to $HOME. Each instance uses
        `<stateRoot>/<stateDirectoryKey>/<instance>`; a null
        `stateDirectoryKey` uses the app key. Owner-only: instances hold
        credentials and history.
      '';
    };

    hideInstanceStore = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Replace the instance store with a tmpfs inside the sandbox, so one
        account cannot see another's state. Set to false to bind the host store
        at its real path: useful for debugging this launcher and for a launcher
        started inside another launcher, whose state then lands on the host.

        Runtime override `MULTI_INSTANCE_HIDE_STORE=0` wins over this default.
        WARNING: false weakens isolation — every instance can read and write
        every other instance's credentials, and the read-only guarantee of
        `pair` can be bypassed. Keep true on multi-account hosts.
      '';
    };

    sharedRoot = lib.mkOption {
      type = lib.types.str;
      default = "/etc/multi-instance/shared";
      description = ''
        Read-only root of files injected into every instance of a state key.
        Layout: `<sharedRoot>/<stateDirectoryKey>/<path relative to $HOME>`.
        NixOS deploys the tree with `environment.etc`; the launcher binds each
        file read-only at the matching $HOME path after the per-instance
        mounts, so a program cannot write through it. Unlike `pair`, this is a
        deployment fact, not cross-account writable state.
      '';
    };

    tmpPassthrough = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "/tmp/codeg-delegation-*.sock" ];
      description = ''
        Absolute paths or shell globs under `/tmp` that are bound at their own
        paths inside the sandbox, so a host-owned endpoint stays explicitly
        reachable. `/tmp` itself is the shared host directory, so these paths
        are already visible; the option keeps the desktop session's X11 and ICE
        socket bindings and documents shared IPC endpoints declared by their
        owning module. Each entry is expanded against the host `/tmp` at launch
        time and every match is bound at its own path; a glob with no match is
        skipped. The module itself contributes the X11 and ICE directories with
        `mkBefore`; append with `mkAfter` to keep them.

        This is for endpoints the sandboxed program must CONNECT to, not
        scratch space: shared IPC whose identity is the host inode. Per-instance
        paths in `apps.*.isolatedTmpPaths` are bound after this list and win if
        a path appears in both.
      '';
    };

    apps = lib.mkOption {
      type = lib.types.attrsOf appType;
      default = { };
      description = ''
        Canonical programs that can be run as several instances. `executable`
        controls what `command -v` resolves; obsolete CLI names belong in
        `aliases`. Declaring a program here also exposes its state paths in
        `preserveDirectories`.
      '';
    };

    aliases = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        old-name = "new-name";
      };
      description = ''
        Compatibility names accepted by the `multi-instance` CLI, mapping each
        alias to a canonical key in `apps`. Aliases reuse the canonical
        executable, state key and paths; they do not create another app,
        desktop launcher or preservation declaration.
      '';
    };

    specFile = lib.mkOption {
      type = lib.types.path;
      readOnly = true;
      description = "Generated runtime specification consumed by the multi-instance launcher.";
    };

    preserveDirectories = lib.mkOption {
      type = lib.types.listOf lib.types.unspecified;
      readOnly = true;
      description = ''
        Preservation entries for the instance store and every `apps.*.persist`
        path, in the shape
        `preservation.preserveAt.<store>.users.<user>.directories` accepts. The
        facts live here, next to the paths themselves; the host decides which
        preservation store to put them in, because a host without the
        preservation module has no such option to declare.
      '';
    };

    instances = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.oneOf [
          lib.types.ints.positive
          (lib.types.listOf lib.types.str)
        ]
      );
      default = { };
      description = ''
        Instances to create a desktop launcher for, keyed by program. A number
        means that many instances, named "1".."N"; a list names them explicitly.
        Only programs with `desktop` metadata are accepted.
      '';
    };

    gnomeAppFolders = {
      enable = lib.mkEnableOption ''
        one GNOME app-grid folder per program in `instances`, holding that
        program's launcher entries
      '';

      minimumInstances = lib.mkOption {
        type = lib.types.ints.positive;
        default = 2;
        description = ''
          Group a program only when it has at least this many instances. A
          folder holding a single entry only hides that entry one level deeper.
        '';
      };
    };
  };

  config = lib.mkMerge [
    {
      # Desktop session sockets stay reachable by default. Declared here, not
      # as the option default, so a module appending its own endpoint with
      # mkAfter extends the list instead of replacing the default (an option
      # default is dropped wholesale once any definition exists).
      modules.multi-instance.tmpPassthrough = lib.mkBefore [
        "/tmp/.X11-unix"
        "/tmp/.ICE-unix"
      ];

      assertions = [
        {
          assertion = lib.hasPrefix "/" cfg.sharedRoot;
          message = "modules.multi-instance.sharedRoot: must be an absolute path";
        }
        {
          assertion = lib.all (name: cfg.apps ? ${name} && cfg.apps.${name}.desktop != null) (
            lib.attrNames cfg.instances
          );
          message = "modules.multi-instance.instances: only a program in `apps` with `desktop` metadata can have a launcher";
        }
        {
          assertion = lib.all isAppKey (lib.attrNames cfg.apps);
          message = "modules.multi-instance.apps: app keys must be non-empty command basenames";
        }
        {
          assertion = lib.all isAppKey (lib.attrNames cfg.aliases);
          message = "modules.multi-instance.aliases: alias keys must be non-empty command basenames";
        }
        {
          assertion = lib.intersectLists (lib.attrNames cfg.apps) (lib.attrNames cfg.aliases) == [ ];
          message = "modules.multi-instance.aliases: aliases must not replace canonical `apps` keys";
        }
        {
          assertion = lib.all (canonical: cfg.apps ? ${canonical}) (lib.attrValues cfg.aliases);
          message = "modules.multi-instance.aliases: every target must name a canonical entry in `apps`";
        }
        {
          assertion = lib.all (name: isAppKey (resolvedExecutable name cfg.apps.${name})) (
            lib.attrNames cfg.apps
          );
          message = "modules.multi-instance.apps: `executable` must be one non-empty command basename";
        }
        {
          assertion = lib.all (name: isStateDirectoryKey (resolvedStateDirectoryKey name cfg.apps.${name})) (
            lib.attrNames cfg.apps
          );
          message = "modules.multi-instance.apps: `stateDirectoryKey` must be one non-empty safe directory name";
        }
        {
          assertion = lib.all (app: lib.all (path: !lib.hasPrefix "/" path) app.paths) (
            lib.attrValues cfg.apps
          );
          message = "modules.multi-instance.apps: `paths` are relative to $HOME, so they cannot start with /";
        }
        {
          assertion = lib.all (
            app:
            lib.all (
              path:
              lib.hasPrefix "/tmp/" path
              && !lib.hasSuffix "/" path
              && !lib.hasInfix ".." path
              && !lib.hasInfix "|" path
              && !lib.hasInfix "*" path
              && !lib.hasInfix "?" path
              && !lib.hasInfix "[" path
              && !lib.hasInfix "]" path
            ) app.isolatedTmpPaths
          ) (lib.attrValues cfg.apps);
          message = "modules.multi-instance.apps: `isolatedTmpPaths` must be absolute paths under /tmp without .., |, globs, or a trailing /";
        }
        {
          assertion = lib.all (
            app:
            lib.all (
              path: lib.hasPrefix "/" path && path != "/" && !lib.hasInfix "|" path && !lib.hasInfix ".." path
            ) app.identityFiles
          ) (lib.attrValues cfg.apps);
          message = "modules.multi-instance.apps: `identityFiles` must be absolute file paths without .. or |";
        }
        {
          assertion = lib.all (app: app.userDataDir == null || lib.elem app.userDataDir app.paths) (
            lib.attrValues cfg.apps
          );
          message = "modules.multi-instance.apps: `userDataDir` must also be one of `paths`, so the instance has a directory to mount it from";
        }
        {
          assertion = lib.all (name: builtins.match "[A-Za-z_][A-Za-z0-9_]*" name != null) (
            lib.concatMap (app: lib.attrNames app.env) (lib.attrValues cfg.apps)
          );
          message = "modules.multi-instance.apps: `env` keys must be valid environment variable names";
        }
        {
          assertion = lib.all (value: !lib.hasPrefix "/" value && !lib.hasInfix "|" value && value != "") (
            lib.concatMap (app: lib.attrValues app.env) (lib.attrValues cfg.apps)
          );
          message = "modules.multi-instance.apps: `env` values are instance-store paths relative to the instance directory and cannot be empty, start with /, or contain |";
        }
        {
          assertion = lib.all (
            p:
            lib.any (name: resolvedStateDirectoryKey name cfg.apps.${name} == p.stateKey) (
              lib.attrNames cfg.apps
            )
          ) (lib.concatMap (app: app.pair) (lib.attrValues cfg.apps));
          message = "modules.multi-instance.apps: `pair` stateKey must be the resolved stateDirectoryKey of a declared app";
        }
        {
          assertion = lib.all (
            p: !lib.hasPrefix "/" p.path && !lib.hasInfix "|" p.path && !lib.hasInfix ":" p.path && p.path != ""
          ) (lib.concatMap (app: app.pair) (lib.attrValues cfg.apps));
          message = "modules.multi-instance.apps: `pair` paths are instance-store paths relative to the paired instance and cannot be empty, start with /, or contain | or :";
        }
      ];
    }

    (lib.mkIf cfg.enable {
      environment.systemPackages = [ multi-instance ] ++ launchers;
    })

    # GNOME-only and opt-in. The folder is a system-wide dconf default, so it
    # appears for every user of the host without a per-user module; a user's own
    # dconf edits still win over the default.
    (lib.mkIf (cfg.enable && cfg.gnomeAppFolders.enable && gnomeFolders != { }) {
      programs.dconf.profiles.user.databases = [
        { settings = gnomeFolderSettings; }
      ];
    })

    # Exposed whether or not the launcher is enabled: the paths are facts about
    # the programs, and their existing logins must survive a host that stops
    # enabling this module.
    {
      modules.multi-instance = {
        preserveDirectories = if cfg.apps == { } then [ ] else preserveDirectories;
        specFile = spec;
      };
    }
  ];
}
