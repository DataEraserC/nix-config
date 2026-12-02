# Concurrent edits: prefer worktrees

Multiple agents may modify this repository at the same time. To avoid conflicting concurrent edits
to a single working tree — which can break commits or corrupt history — agents SHOULD make changes
in a dedicated git worktree (e.g. via the `worktree_create` tool), commit there, and then merge the
result back into the main repository, instead of editing the main working tree directly. Editing the
main working tree directly is acceptable only when no concurrent modification is expected.
