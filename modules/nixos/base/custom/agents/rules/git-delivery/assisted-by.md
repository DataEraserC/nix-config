# AI Contribution Attribution

Upstream `AGENTS.md` AI Disclosure and the Nixpkgs Automation/AI policy it cites apply unchanged
and take precedence; this file does not restate or weaken them. It only pins what the
`Assisted-by:` trailer must never lose: both halves of the identity, in upstream's form — the
harness that produced the change and the model that harness actually ran, e.g.
`Assisted-by: WorkBuddy (<model>)`. A trailer with no model, a model the agent did not run, or a
guessed identifier violates the upstream rule. `Co-authored-by` and fields whose semantics are
ownership, accountability, or contact never carry AI attribution.
