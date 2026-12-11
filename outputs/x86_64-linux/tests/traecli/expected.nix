{
  module = {
    enabled = true;
    package = "traecli";
  };

  globalRules.projected = true;

  multiInstanceRules = {
    entryDeployed = true;
    sourceIsGlobalRules = true;
    keepsDownstreamPointer = true;
    keyedByStateKey = true;
    targetIsAgentsMd = true;
  };
}
