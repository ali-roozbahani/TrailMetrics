# Is the caller of a hook the agent $name? Input: the hook's JSON. `jq -e --arg name <name> -f` exits 0 for yes, 1 for no.
# Yes: `.agent_type` is exactly the name, or `<plugin>:<name>`, the form an agent of a plugin has. <plugin> is one name of
# letters, digits, `.`, `_` and `-`. Compared here and not in the shell, which drops line breaks at the end of a value.
# Used by require-local-review.sh (the reviewer) and scripts/subagent/guard.sh (the worker).
.agent_type
| type == "string" and (
    . == $name
    or (split(":") | length == 2 and .[1] == $name and (.[0] | test("\\A[A-Za-z0-9][A-Za-z0-9._-]*\\z")))
  )
