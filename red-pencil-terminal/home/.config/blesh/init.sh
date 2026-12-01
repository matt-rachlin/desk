# shellcheck shell=bash
# init.sh — ble.sh configuration (SPEC §9, §10.1, §13, §14).
#
# ble.sh sources this automatically at load time. It runs before the shell's
# own modules, so anything here that depends on a tool being present must be
# guarded, and anything that must win over a tool's own setup belongs in
# bindings.bash instead.

# ===========================================================================
# Ghost text (SPEC §9)
# ===========================================================================

bleopt complete_auto_complete=1

# 140 ms after the last keystroke. Long enough that typing a familiar command
# straight through never triggers a query, short enough that pausing to think
# produces a suggestion before you have finished thinking. Raise it to
# 220-300 ms on a slow network filesystem — SPEC §9.3 puts that knob in
# ~/.config/bash/local.bash, and this is the single place it is defined.
bleopt complete_auto_delay=${RP_GHOST_DELAY:-140}

# Do not open the completion menu on idle. The menu is what Tab is for; a menu
# that appears on its own is the "flooding the screen" behavior SPEC §0 rules
# out in favor of one suggestion.
bleopt complete_auto_menu=

# ===========================================================================
# Completion menu (SPEC §10.1)
# ===========================================================================

# Align into columns with descriptions where the source provides them.
bleopt complete_menu_style=desc
bleopt menu_align_max=20
bleopt complete_menu_maxlines=12

# Typing after the menu opens narrows it rather than dismissing it.
bleopt complete_menu_filter=1

# Complete the unambiguous prefix first, then cycle. This is what makes the
# first Tab feel like Bash and the second Tab feel like a menu.
bleopt complete_ambiguous=1
bleopt complete_menu_complete=1

# ===========================================================================
# Editing behavior
# ===========================================================================

# Bracketed paste stays on: multiline paste lands in the buffer for review and
# is never executed line by line (SPEC §15.7, §26.6). The option is spelled
# term_bracketed_paste_mode; `paste_bracketed` does not exist and setting it
# prints an error on every shell start.
bleopt term_bracketed_paste_mode=1

# Never beep. The terminal's bell is disabled too (SPEC §15.8).
bleopt edit_abell=
bleopt edit_vbell=

# History is Atuin's; ble.sh should not also write ~/.bash_history entries at
# odd times.
bleopt history_share=

# Show the exit status of a failed command in the info line rather than
# decorating the prompt with it twice.
bleopt exec_errexit_mark='[%d]'

# ===========================================================================
# Red Pencil syntax palette (SPEC §13)
# ===========================================================================
#
# Colour communicates syntax and state, not decoration. The rule this palette
# follows: anything the shell will run is bone, anything it cannot run is
# vermilion, and everything else is a supporting hue at lower contrast.

# --- commands ---
ble-face syntax_command='fg=#E7DDCC'          # valid command: normal weight
ble-face command_builtin='fg=#E7DDCC'
ble-face command_function='fg=#E7DDCC'
ble-face command_alias='fg=#E7DDCC'
ble-face command_file='fg=#E7DDCC'
ble-face command_keyword='fg=#8BA9BA,bold'    # if/for/while — structure
ble-face command_directory='fg=#89B3AC'       # autocd target

# --- errors: the one place saturation is earned ---
ble-face syntax_error='fg=#DC654D,underline'
ble-face argument_error='fg=#DC654D,underline'
ble-face filename_warning='fg=#DC654D'
ble-face filename_orphan='fg=#DC654D,underline' # broken symlink

# --- arguments ---
ble-face argument_option='fg=#6F8FA3'  # --flag: desaturated blue
ble-face syntax_varname='fg=#C49A56'   # $VAR: ochre
ble-face syntax_param_expansion='fg=#C49A56'
ble-face syntax_quoted='fg=#80956A'    # "string": muted green
ble-face syntax_quotation='fg=#80956A,bold'
ble-face syntax_escape='fg=#9CAF7A'
ble-face syntax_expr='fg=#A77D9D'      # $(( )) and command substitution
ble-face syntax_glob='fg=#B68DAA'
ble-face syntax_history_expansion='fg=#DC654D' # disabled by set +H; flag it
ble-face syntax_comment='fg=#6F6B63'
ble-face syntax_delimiter='fg=#D8CEC0'
ble-face syntax_brace='fg=#D8CEC0'
ble-face syntax_tilde='fg=#89B3AC'
ble-face syntax_document='fg=#80956A'
ble-face syntax_document_begin='fg=#80956A,bold'
ble-face syntax_function_name='fg=#8BA9BA,bold'

# --- paths ---
ble-face filename_directory='fg=#89B3AC'         # existing directory: brighter
ble-face filename_directory_sticky='fg=#89B3AC,underline'
ble-face filename_executable='fg=#9CAF7A'
ble-face filename_link='fg=#6F9A94'
ble-face filename_other='fg=#6F9A94'
ble-face filename_url='fg=#89B3AC,underline'

# --- ghost text (SPEC §9.5) ---
# Muted graphite, upright, no background block. It must read as a proposal,
# not as something already committed — which is exactly why it does not get
# the syntax palette applied to it.
ble-face auto_complete='fg=#6F6B63'

# --- menu and region ---
ble-face menu_filter_input='fg=#E06A4D,bold'
ble-face menu_filter_fixed='fg=#E7DDCC,bold'
ble-face menu_complete_match='fg=#E06A4D'
# Selected row: a vermilion-tinted background rather than saturated red text,
# so the row reads as selected without the text becoming an error (SPEC §10.1).
ble-face menu_complete_selected='bg=#4A332B,fg=#F3EBDD'
ble-face menu_desc_default='fg=#6F6B63'
ble-face menu_desc_type='fg=#6F8FA3'
ble-face menu_desc_quote='fg=#80956A'
ble-face region='bg=#4A332B,fg=#F3EBDD'
ble-face region_insert='bg=#4A332B,fg=#F3EBDD'
ble-face region_match='bg=#3B3934,fg=#E06A4D'
ble-face region_target='bg=#E06A4D,fg=#1E1D1A'
ble-face disabled='fg=#3B3934'
ble-face overwrite_mode='bg=#C49A56,fg=#1E1D1A'
ble-face prompt_status_line='bg=#23221F,fg=#D8CEC0'

# ===========================================================================
# Suggestion acceptance (SPEC §9.4)
# ===========================================================================
#
# ble.sh's defaults already provide most of the required table:
#
#   Right / C-f / C-e / End  accept the whole suggestion at end of line
#   S-RET                    accept without executing
#   M-right                  accept the next word
#
# Two things have to change. `auto_complete/accept-line` is bound by default
# to C-j and C-RET, and it accepts *and runs* the suggestion — precisely the
# behavior SPEC §9.6 forbids and acceptance scenario 5 tests for. And M-f
# accepts a "cword", which is a different unit from M-right's word; the spec
# lists them as the same action, so they are made the same action.
#
# The widget is replaced rather than its keys rebound.
#
# Rebinding was tried first and is wrong twice over. The keys live in
# ble-decode/keymap:auto_complete/define, a keymap consulted only while a
# suggestion is pending, so `ble-bind -f C-j ...` in the default keymap has no
# effect at all — Ctrl+J still accepted and ran. And binding into that keymap
# with `-m auto_complete` from here left it in a state where no suggestion
# ever appeared again, trading a safety bug for a functionality bug.
#
# Replacing the widget removes the behavior wherever it is reachable from,
# including keys a future ble.sh might add. cancel-default rather than a
# no-op: with a suggestion pending, Ctrl+J now dismisses it and then does what
# Ctrl+J normally does, so it still submits the line the operator typed. What
# disappears is only the combined accept-and-run action.
ble/util/import/eval-after-load core-complete '
  function ble/widget/auto_complete/accept-line {
    ble/widget/auto_complete/cancel-default
  }
'

# Escape needs no binding of its own: __default__ in the auto_complete keymap
# is cancel-default, so any key without a specific binding dismisses the
# suggestion and then behaves normally (SPEC §9.4).
#
# Alt+F and Alt+Right are left at ble.sh's defaults (insert-cword and
# insert-word). SPEC §9.4 lists both as "accept next semantic word"; ble.sh
# distinguishes a shell word from a plain word, and both readings are
# defensible, so the working defaults stand rather than being churned.

# ===========================================================================
# Editing keymap (SPEC §14.1)
# ===========================================================================

# Ctrl+X Ctrl+E opens the current line in $EDITOR and brings it back for
# review — it does not run what the editor saved.
ble-bind -f 'C-x C-e' edit-and-execute-command

# Alt+. cycles through the last argument of previous commands.
ble-bind -f 'M-.' insert-last-argument

# Ctrl+L moves the prompt to the top and keeps scrollback (SPEC §14.4).
ble-bind -f 'C-l' clear-screen

# Ctrl+G aborts whatever widget is open and restores the buffer.
ble-bind -f 'C-g' discard-line
