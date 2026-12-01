-- Yazi init.
--
-- Order matters: plugins that decorate the UI have to run before yazi builds
-- it, and the status-bar edits below assume the default children are present.

-- A continuous frame, so the three panes read as panes rather than as columns
-- of text that happen to be adjacent.
require("full-border"):setup({ type = ui.Border.ROUNDED })

-- Git status in the listing. This machine lives in repositories; knowing a
-- file is modified without leaving the file manager is the single most useful
-- thing yazi can be told about a directory.
require("git"):setup()

-- Trim the bottom status bar:
--   id=3  name     (filename — redundant with the file list)
--   id=5  percent  (Top / Bot / xx%)
--   id=6  position (1/1)
-- Keeps: mode badge, file size, permissions
Status:children_remove(3, Status.LEFT)
Status:children_remove(5, Status.RIGHT)
Status:children_remove(6, Status.RIGHT)
