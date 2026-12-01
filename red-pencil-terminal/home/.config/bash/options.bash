# shellcheck shell=bash
# options.bash — Bash and Readline options (SPEC §8.2).

set -o emacs

# History expansion off. `!` in a double-quoted string is a common way to
# lose an evening, and Atuin makes `!!`-style recall unnecessary.
set +H

# --- enabled ---------------------------------------------------------------
shopt -s histappend  # append rather than overwrite; concurrent shells coexist
shopt -s cmdhist     # a multiline command is one history entry
shopt -s lithist     # ...stored with newlines, not semicolons
shopt -s checkwinsize # keep $LINES/$COLUMNS right after a resize
shopt -s extglob     # @(a|b), !(x) patterns
shopt -s direxpand   # expand $VAR to its value on tab-completing a path
shopt -s autocd      # a bare directory name means cd
shopt -s cdspell     # fix small typos in cd arguments
shopt -s checkjobs   # warn about running jobs before exit
shopt -s no_empty_cmd_completion # Tab on an empty line never scans all of PATH

# globstar (**) is deliberately off. It makes `**` recurse, and in a large
# tree an accidental `**` walks the whole thing while the line editor waits.
# SPEC §8.2 permits enabling it only after latency testing in big repos;
# it has not passed that test here, so it stays off.

# --- deliberately left disabled --------------------------------------------
# dotglob     — makes `*` match dotfiles; `rm *` then means something else
# failglob    — an unmatched glob aborting the command line is hostile
# nocaseglob  — quietly changes which files a script touches
# huponexit   — kills background jobs on logout
# set -e/-u/-x globally — interactive shells are not scripts
shopt -u dotglob failglob nocaseglob huponexit
