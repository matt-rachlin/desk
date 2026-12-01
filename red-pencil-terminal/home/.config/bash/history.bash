# shellcheck shell=bash
# history.bash — legacy Bash history (SPEC §11.4).
#
# Atuin is authoritative. This file keeps ~/.bash_history correct anyway, for
# three reasons: it is the fallback when Atuin is unavailable, other tools
# read it, and `history` should not lie.

HISTFILE="$HOME/.bash_history"
HISTSIZE=100000
HISTFILESIZE=200000

# ignoreboth = ignorespace + ignoredups.
# ignorespace is the mechanism behind the documented "prefix a command with a
# space to keep it out of history" escape hatch (SPEC §11.3, §26.1).
HISTCONTROL=ignoreboth:erasedups

# '&' means "a duplicate of the previous line". Anything broader here would
# silently hide commands the operator expects to find again.
HISTIGNORE='&'

HISTTIMEFORMAT='%F %T '

# Append this shell's new lines to the file on every prompt, so two terminals
# open at once do not overwrite each other's history. `history -a` only
# appends what this shell added; it does not re-read, which would reorder
# local history under the operator mid-session.
_rp_history_sync() { history -a; }
_rp_prompt_append _rp_history_sync
