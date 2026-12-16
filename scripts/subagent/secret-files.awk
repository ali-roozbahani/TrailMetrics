# The project's secrets files with the name a message gives each one. Used by guard.sh and worktree.sh, so both say the same.
# Input: `project_config_list platforms`, a line `--`, `project_config_list secret_files`. Fields are separated by tabs.
# Output, one line per file: <path> <worktree flag> <file name> <name in a message>
# A file in a folder whose flag is a platform's id (`--<id>`) is "the <platform label> secrets config"; any other is its path.
BEGIN { FS = OFS = "\t" }
$0 == "" { next }
$0 == "--" { files = 1; next }
!files { label["--" $1] = $2; next }
{
    n = split($1, part, "/")
    print $1, $2, part[n], (n > 1 && ($2 in label)) ? "the " label[$2] " secrets config" : $1
}
