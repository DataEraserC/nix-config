# ===============================================================================
#
# docs-trees - generator module for machine-wide documentation trees.
#
# Mechanism only, no data: other modules (e.g. agents-downstream/) register
# entries into a named tree; this module validates them at eval time, builds
# each tree with the Nix-independent Python builder in ./builder, and installs
# it under the tree's `target`.
#
# Trees: `trees.<name>` groups one set of low-correlation content (e.g. the
# fork's downstream/ tree keeps rules/ and tools/ categories under one shared
# index). Each tree has its own target, entries registry, and generated
# package; trees never share nodes. Registrants pick the tree they belong to.
#
# Registry semantics (per tree): one `entries` attrset keyed by tree-relative
# node path. A key ending in ".md" is a leaf document (`body` required: path or
# text); any other key is a directory node whose optional `body` becomes the
# header of its generated index.md. "." is the root node. Every node's
# `summary` is a one-line description shown next to its link in the parent
# index.md. Unregistered intermediate directories are created implicitly.
# `index.md` is a reserved name; generation is deterministic.
# ===============================================================================
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.docs-trees;

  entryType = lib.types.submodule {
    options = {
      summary = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "One-line description shown next to this node's link in its parent index.md.";
      };
      body = lib.mkOption {
        type = lib.types.nullOr (lib.types.either lib.types.path lib.types.lines);
        default = null;
        description = ''
          Node content: for a leaf (key ending in .md), the document itself,
          as a file path or inline text; for a directory node, the header of
          its generated index.md. Required for leaves, optional for directories.
        '';
      };
    };
  };

  treeType = lib.types.submodule (
    { name, config, ... }:
    {
      options = {
        target = lib.mkOption {
          type = lib.types.str;
          description = ''
            Absolute installation directory under /etc (deployed via
            environment.etc). Entry paths are relative to this directory;
            registrants namespace themselves inside the tree (e.g. rules/,
            tools/).
          '';
        };
        entries = lib.mkOption {
          type = lib.types.attrsOf entryType;
          default = { };
          description = ''
            Registry of documentation nodes keyed by tree-relative path. Keys
            ending in .md are leaf documents; other keys are directory nodes;
            "." is the root. See the module header for the full semantics.
          '';
        };
        package = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          description = "The generated tree, for reuse by other installers (Home Manager, darwin).";
        };
      };

      # Per-tree defaults and generation live in the submodule itself, so
      # they never feed back into the merged `trees` value the assertions
      # and environment.etc read (that would be infinite recursion).
      config = lib.mkIf cfg.enable {
        # Root index header: the tree-wide reading contract, owned by the
        # generator; registrants own their namespace subtrees.
        entries.".".body = lib.mkDefault ''
          Machine-wide documentation tree `${name}`, generated from the
          `modules.docs-trees` registry in the nix-config repository. Read this
          index first, then open only the files relevant to your task; do not
          load the whole tree up front.
        '';

        package =
          pkgs.runCommand "docs-tree-${name}"
            {
              nativeBuildInputs = [ pkgs.python3 ];
            }
            ''
              python3 ${./builder/build.py} --manifest ${manifestOf name config} --out $out
            '';
      };
    }
  );

  isLeaf = name: lib.hasSuffix ".md" name;

  # Node paths must be relative, normalized, and not the reserved index.md.
  pathOk =
    name:
    name == "."
    || (
      !(lib.hasPrefix "/" name)
      && !(builtins.elem ".." (lib.splitString "/" name))
      && !(lib.hasSuffix "/" name)
      && !(lib.hasInfix "//" name)
      && baseNameOf name != "index.md"
    );

  # A file path must not prefix any other node path (within one tree).
  conflictsOf =
    entries:
    lib.concatMap (
      f: lib.filter (other: other != f && lib.hasPrefix "${f}/" other) (lib.attrNames entries)
    ) (lib.filter isLeaf (lib.attrNames entries));

  manifestOf =
    name: tree:
    pkgs.writeText "docs-tree-${name}-manifest.json" (
      builtins.toJSON {
        version = 1;
        entries = lib.mapAttrs (
          _: e:
          {
            inherit (e) summary;
          }
          // (
            if e.body == null then
              { }
            else if lib.isPath e.body then
              { source = e.body; }
            else
              { body = e.body; }
          )
        ) tree.entries;
      }
    );

  # Two trees must not install into the same directory or nest inside one
  # another: environment.etc would collide or shadow generated content.
  targetList = lib.mapAttrsToList (name: tree: { inherit name; inherit (tree) target; }) cfg.trees;
  targetOverlaps = lib.concatMap (
    a:
    lib.filter (b: a.name != b.name && (a.target == b.target || lib.hasPrefix "${a.target}/" b.target)) targetList
  ) targetList;

  registeredCount = lib.foldl' (n: tree: n + lib.length (lib.attrNames tree.entries)) 0 (
    lib.attrValues cfg.trees
  );
in
{
  options.modules.docs-trees = {
    enable = lib.mkEnableOption "generation and installation of the registered documentation trees";

    trees = lib.mkOption {
      type = lib.types.attrsOf treeType;
      default = { };
      description = ''
        Named documentation trees. Each tree groups one set of related
        content with its own installation target and node registry; trees
        are independent (low-correlation sets stay separate, related
        categories share one tree and its index).
      '';
    };
  };

  config = {
    # Registrants write entries unconditionally; without the generator nothing
    # is built. Warn generically so any data module is covered, not just the
    # fork rules.
    warnings =
      lib.optional (registeredCount > 0 && !cfg.enable)
        "modules.docs-trees: ${toString registeredCount} entries are registered but modules.docs-trees.enable is false: nothing is generated or installed.";

    assertions = lib.mkIf cfg.enable (
      [
        {
          assertion = targetOverlaps == [ ];
          message = "modules.docs-trees: tree targets must not coincide or nest: ${
            lib.concatMapStringsSep ", " (o: "${o.name} -> ${o.target}") targetOverlaps
          }";
        }
      ]
      ++ lib.concatMap (
        tree:
        [
          {
            assertion = lib.hasPrefix "/etc/" tree.target && !(lib.hasSuffix "/" tree.target);
            message = "modules.docs-trees: target must be an absolute path under /etc/ without a trailing slash: ${tree.target}";
          }
          {
            assertion = lib.all pathOk (lib.attrNames tree.entries);
            message = "modules.docs-trees: entries paths must be relative, normalized, and not named index.md (tree target ${tree.target})";
          }
          {
            assertion = lib.all (n: !(isLeaf n) || tree.entries.${n}.body != null) (
              lib.attrNames tree.entries
            );
            message = "modules.docs-trees: every leaf (.md) entry needs a body (tree target ${tree.target})";
          }
          {
            assertion = conflictsOf tree.entries == [ ];
            message = "modules.docs-trees: path conflict, a file prefixes other nodes: ${lib.concatStringsSep ", " (conflictsOf tree.entries)} (tree target ${tree.target})";
          }
        ]
      ) (lib.attrValues cfg.trees)
    );

    environment.etc = lib.mkIf cfg.enable (
      lib.listToAttrs (
        lib.mapAttrsToList (_: tree: {
          name = lib.removePrefix "/etc/" tree.target;
          value.source = tree.package;
        }) cfg.trees
      )
    );
  };
}