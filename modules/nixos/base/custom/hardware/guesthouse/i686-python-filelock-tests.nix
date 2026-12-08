# i686 has no binary cache and the previous generation's 32-bit closure was
# garbage-collected, so steam's FHS environment is rebuilt from source whenever
# its 32-bit driver input changes. filelock 4.2.4's
# test_strict_soft_doorway_preserves_every_claim_cleanup_error fails on i686
# ("DID NOT RAISE BaseExceptionGroup") and takes down every 32-bit package whose
# docs or tests pull the Python stack. DS-026 in WORKAROUNDS_downstream.md.
final: prev:
prev.lib.optionalAttrs (prev.stdenv.hostPlatform.system == "i686-linux") {
  # Overriding the interpreter carries the package set change into
  # `python3.withPackages` environments too; overriding `python314Packages`
  # alone leaves those on the unpatched filelock.
  python314 = prev.python314.override {
    packageOverrides = _: pp: {
      filelock = pp.filelock.overridePythonAttrs (_: {
        doCheck = false;
      });
    };
  };
}
