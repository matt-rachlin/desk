# shellcheck shell=bash
# .bash_profile — login shells.
#
# Login shells get exactly what interactive shells get. Anything that belongs
# only to a login session (and there is currently nothing) would go after the
# source, not before it.

if [[ -f ~/.bashrc ]]; then
    # shellcheck source=home/.bashrc
    . ~/.bashrc
fi
