# Backports the IBusAttrList use-after-free fixes onto ibus 1.5.34; tracked as DS-018
# in WORKAROUNDS_downstream.md with the removal condition.
_: _final: prev: {
  ibus = prev.ibus.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./fix-attrlist-uaf-5bbe88a1.patch
      ./fix-attrlist-leak-1a331e69.patch
    ];
  });
}
