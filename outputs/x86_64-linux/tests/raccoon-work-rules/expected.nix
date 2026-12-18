{
  homeProjection = {
    projected = true;
    sameLinkAsOtherTargets = true;
    pointsAtGlobalRules = true;
  };

  multiInstanceRules = {
    entryDeployed = true;
    sourceIsGlobalRules = true;
    keepsDownstreamPointer = true;
    keyedByStateKey = true;
    targetIsWorkspaceAgentsMd = true;
  };
}
