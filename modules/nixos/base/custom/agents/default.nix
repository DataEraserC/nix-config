# ===============================================================================
#
# docs-trees - generator module for machine-wide documentation trees.
#
# Mechanism only, no data: other modules (e.g. agents-downstream/) register
# entries into a named tree; this module validates them at eval time, builds
# each tree with the Nix-independent Python builder in ./builder, and installs
# it under each of the tree's `targets`.
#
# Trees: `trees.<name>` groups one set of low-correlation content (e.g. the
# fork's downstream/ tree keeps rules/ and tools/ categories under one shared
# index). Each tree has its own targets, entries registry, and generated
# package; trees never share nodes. Registrants pick the tree they belong to.
# A tree may install at several paths (one generated tree, several deployment
# points); no two installation paths may coincide or nest, because
# environment.etc would otherwise collide or shadow generated content.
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
        targets = lib.mkOption {
          type = lib.types.nonEmptyListOf lib.types.str;
          description = ''
            Absolute installation directories under /etc (each deployed via
            environment.etc). Entry paths are relative to these directories;
            registrants namespace themselves inside the tree (e.g. rules/,
            tools/). The same generated tree is installed at every path.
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

  # No two installations (including two paths of one tree) may coincide or
  # nest: environment.etc would collide or shadow generated content.
  targetList = lib.concatMap (
    name:
    lib.imap0 (i: target: {
      inherit name target;
      index = "${name}#${toString i}";
    }) cfg.trees.${name}.targets
  ) (lib.attrNames cfg.trees);
  targetOverlaps = lib.concatMap (
    a:
    lib.filter (
      b: a.index != b.index && (a.target == b.target || lib.hasPrefix "${a.target}/" b.target)
    ) targetList
  ) targetList;
  targetLabel = o: "${o.name} -> ${o.target}";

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
        content with its own installation paths and node registry; trees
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
            lib.concatMapStringsSep ", " targetLabel targetOverlaps
          }";
        }
      ]
      ++ lib.concatMap (
        tree:
        [
          {
            assertion = lib.all (t: lib.hasPrefix "/etc/" t && !(lib.hasSuffix "/" t)) tree.targets;
            message = "modules.docs-trees: every target must be an absolute path under /etc/ without a trailing slash";
          }
          {
            assertion = lib.all pathOk (lib.attrNames tree.entries);
            message = "modules.docs-trees: entries paths must be relative, normalized, and not named index.md (tree targets ${lib.concatStringsSep ", " tree.targets})";
          }
          {
            assertion = lib.all (n: !(isLeaf n) || tree.entries.${n}.body != null) (
              lib.attrNames tree.entries
            );
            message = "modules.docs-trees: every leaf (.md) entry needs a body (tree targets ${lib.concatStringsSep ", " tree.targets})";
          }
          {
            assertion = conflictsOf tree.entries == [ ];
            message = "modules.docs-trees: path conflict, a file prefixes other nodes: ${lib.concatStringsSep ", " (conflictsOf tree.entries)} (tree targets ${lib.concatStringsSep ", " tree.targets})";
          }
        ]
      ) (lib.attrValues cfg.trees)
    );

    environment.etc = lib.mkIf cfg.enable (
      lib.listToAttrs (
        map (o: {
          name = lib.removePrefix "/etc/" o.target;
          value.source = cfg.trees.${o.name}.package;
        }) targetList
      )
    );
  };
}