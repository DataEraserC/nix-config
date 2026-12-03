# ===============================================================================
#
# agent-docs - generator module for the /etc/agents documentation tree.
#
# Mechanism only, no data: other modules (e.g. agents-downstream/) register
# entries; this module validates them at eval time, builds the tree with the
# Nix-independent Python builder in ./builder, and installs it under `target`.
#
# Registry semantics: one `entries` attrset keyed by tree-relative node path.
# A key ending in ".md" is a leaf document (`body` required: path or text);
# any other key is a directory node whose optional `body` becomes the header
# of its generated index.md. "." is the root node. Every node's `summary` is
# a one-line description shown next to its link in the parent index.md.
# Unregistered intermediate directories are created implicitly. `index.md` is
# a reserved name; generation is deterministic.
# ===============================================================================
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.agent-docs;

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

  # A file path must not prefix any other node path.
  conflicts = lib.concatMap (
    f: lib.filter (other: other != f && lib.hasPrefix "${f}/" other) (lib.attrNames cfg.entries)
  ) (lib.filter isLeaf (lib.attrNames cfg.entries));

  manifest = pkgs.writeText "agent-docs-manifest.json" (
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
      ) cfg.entries;
    }
  );
in
{
  options.modules.agent-docs = {
    enable = lib.mkEnableOption "generation and installation of the /etc/agents documentation tree";

    target = lib.mkOption {
      type = lib.types.str;
      default = "/etc/agents";
      description = ''
        Absolute installation directory under /etc (deployed via
        environment.etc). Entry paths are relative to this directory;
        registrants namespace themselves (e.g. downstream/, tools/).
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
      description = "The generated documentation tree, for reuse by other installers (Home Manager, darwin).";
    };
  };

  config = {
    # Registrants write entries unconditionally; without the generator nothing
    # is built. Warn generically so any data module is covered, not just the
    # fork rules.
    warnings =
      lib.optional (cfg.entries != { } && !cfg.enable)
        "modules.agent-docs: ${toString (lib.length (lib.attrNames cfg.entries))} entries are registered but modules.agent-docs.enable is false: nothing is generated or installed.";

    modules.agent-docs = lib.mkIf cfg.enable {
      # Root index header: the tree-wide reading contract, owned by the
      # generator; registrants own their namespace subtrees.
      entries.".".body = lib.mkDefault ''
        Machine-wide agent documentation, generated from the `modules.agent-docs`
        registry in the nix-config repository. Read this index first, then open
        only the files relevant to your task; do not load the whole tree up front.
      '';

      package =
        pkgs.runCommand "agent-docs"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            python3 ${./builder/build.py} --manifest ${manifest} --out $out
          '';
    };

    assertions = lib.mkIf cfg.enable [
      {
        assertion = lib.hasPrefix "/etc/" cfg.target && !(lib.hasSuffix "/" cfg.target);
        message = "modules.agent-docs.target must be an absolute path under /etc/ without a trailing slash";
      }
      {
        assertion = lib.all pathOk (lib.attrNames cfg.entries);
        message = "modules.agent-docs.entries: paths must be relative, normalized, and not named index.md";
      }
      {
        assertion = lib.all (n: !(isLeaf n) || cfg.entries.${n}.body != null) (lib.attrNames cfg.entries);
        message = "modules.agent-docs.entries: every leaf (.md) entry needs a body";
      }
      {
        assertion = conflicts == [ ];
        message = "modules.agent-docs.entries: path conflict, a file prefixes other nodes: ${lib.concatStringsSep ", " conflicts}";
      }
    ];

    environment.etc = lib.mkIf cfg.enable {
      "${lib.removePrefix "/etc/" cfg.target}".source = cfg.package;
    };
  };
}
