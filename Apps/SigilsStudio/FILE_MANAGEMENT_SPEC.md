# Sigils Studio File Management Specification

## Purpose

This specification adds native macOS file and folder management to Sigils
Studio. The project navigator becomes the primary project-tree manipulation
surface, while the File menu supports both project-relative files and
transient untitled documents.

## Product boundary

Studio performs operations only inside the open project root through the
project navigator. The Save and Save As panels may create a document anywhere
the user is authorized to write. A document saved outside the current project
remains open but does not appear in that project's navigator.

Filesystem operations are owned by Studio services rather than individual
views. Mutations must use `FileManager` and native macOS file coordination where
appropriate, and the workspace must refresh its navigator, index, open tabs,
and persisted state after a successful mutation.

## Document identity

An open document has a stable, private identity independent of its optional
file URL.

- A transient untitled document has no file URL.
- A file-backed document has one canonical, standardized file URL.
- Saving an untitled document assigns its first URL without changing the
  document identity, text, cursor, selection, scroll position, undo history,
  language configuration, or open-tab position.
- Rename and move operations update a file-backed document's URL without
  replacing its in-memory document object.
- Changing a document's `.sigils`/`.rune` extension through Save As updates its
  language-service source identity and runtime/frontmatter behavior while
  preserving the open document.
- `.spec.yml` and `.spec.yaml` documents are recognized as Sigils specification
  files for project test creation and execution.
- Dirty state remains based on the current text and the last successfully
  saved text.
- Unsaved untitled text is never written to disk implicitly.

### Acceptance criteria

1. Two untitled documents may exist at the same time and remain distinct.
2. Saving an untitled document creates or overwrites the selected file only
   after the native save-panel interaction succeeds.
3. A failed or canceled Save operation leaves the untitled document unchanged.
4. Rename and move preserve open document text, dirty state, cursor, messages,
   and tab order.
5. Workspace restoration persists file-backed document URLs but does not
   restore unsaved untitled text across launches.

## File menu commands

The File menu provides:

| Command | Shortcut | Enabled when |
| --- | --- | --- |
| New Sigils File | Command-N | Always |
| New Rune File | Shift-Command-N | Always |
| New Spec File | Option-Command-N | Always |
| New Sigils File in Project... | none | A project is open |
| New Rune File in Project... | none | A project is open |
| New Spec File in Project... | none | A project is open |
| New Folder in Project... | none | A project is open |
| Open Project... | Command-O | Always |
| Save | Command-S | A file-backed or untitled document is active |
| Save As... | Shift-Command-S | A document is active |
| Close Document | Command-W | A document is active |
| Move to Trash | Command-Delete | A navigator item is selected |

Menu availability follows the same model actions as toolbar and navigator
commands; each surface must not expose a second, inconsistent behavior.

New Sigils File creates an untitled, unsaved document whose display name is
`Untitled`, `Untitled 2`, and so on. It starts with empty text and `.sigils`
language behavior. Save opens a native save panel and defaults the filename to
`Untitled.sigils`.

New Rune File follows the same behavior for an untitled `.rune` document and
defaults the filename to `Untitled.rune`. A rune-backed or untitled-rune
document receives rune-specific execution behavior, including frontmatter.

New Spec File creates an untitled YAML specification document and defaults the
filename to `Untitled.spec.yml`.

Save As opens the save panel for any active document and retargets that
document to the selected destination after a successful save. The format
accessory offers Sigils Program (`.sigils`), Rune Library (`.rune`), and
Sigils Spec (`.spec.yml`), defaulting to the active document's format. It adds
or replaces the extension when needed. Saving an existing file with another
format retargets all extension-derived document behavior to the new format.

## Project-relative creation

The project navigator provides a plus button with New Sigils File Here, New
Rune File Here, New Spec File Here, and New Folder Here. The same commands are
available in the navigator background and folder context menus. If a folder is
selected, it is the destination. If a file is selected, the containing folder
is the destination. With no item selected, the project root is the destination.

New Sigils File Here:

1. creates an empty physical file in the destination;
2. uses `Untitled.sigils`, adding ` 2`, ` 3`, and so on until the name is
   available;
3. refreshes the navigator;
4. reveals and selects the new file;
5. starts inline rename editing;
6. opens the file in a pinned tab.

New Rune File Here follows the same sequence, using `Untitled.rune`. It opens
with rune execution behavior and may be renamed like any other file. New Spec
File Here follows the same sequence with `Untitled.spec.yml`. If the user
renames a newly created document to another supported extension, the document
switches to the matching behavior after the filesystem rename succeeds.

## New document templates

New Sigils documents begin empty so programs have no assumed semantics.

New rune documents begin with valid frontmatter and one exported identity
function:

```sigils
---
description: Describe this rune.
usage: "1 !module:identity"
---

{:identity<1
  ->value
  value
}>1
```

The template is starter text, not required schema. Users may delete or replace
it freely.

New spec documents begin with one valid, passing case:

```yaml
name: describes the behavior
commentary: |
  Explain what this example verifies and why the expectation is useful.
code: |
  1 2 +
output:
stack: [3]
```

The YAML template uses the current SpecRunner schema and must be updated with
that schema if it changes. A transient untitled document starts unsaved, while
a project-relative file is clean after its template has been written and
opened.

New Folder Here uses the same destination rules and naming sequence with
`Untitled Folder`. It creates the folder, reveals it, selects it, and starts
inline rename editing.

Canceling inline naming does not remove the created item. The current valid
name remains on disk.

### Acceptance criteria

1. All creation commands work at the root, in a selected folder, and from a
   selected file's containing folder.
2. Creation picks a case-insensitively unique name.
3. The navigator reveals newly created items even when the destination folder
   was previously collapsed.
4. The created file is open and active before rename editing ends.
5. A failed write surfaces an explicit error and leaves the project unchanged.
6. Program and rune creation produce the correct default extension and
   extension-derived execution behavior.
7. A new rune contains the documented starter template, and a new spec contains
   the documented passing case.

## Rename

Rename is available for files and folders from the navigator context menu and
by pressing Return on the selected item. Editing is inline in the navigator
and commits on Return, focus loss, or another item selection. Escape cancels
the edit.

Names cannot be empty or contain path separators. If the case-insensitively
matching target already exists, the rename is rejected and inline editing
remains active. Renaming to the same name is a no-op.

An accepted rename is immediately reflected in:

- the navigator;
- every open tab under the renamed URL;
- active-document selection;
- persisted open-document URLs;
- debug and symbol references;
- the project symbol index.

Renaming a folder retargets all open descendants. Their relative order and
in-memory state are preserved.

### Acceptance criteria

1. File and folder rename preserve open document text and dirty state.
2. Renaming an active document updates the tab label without closing and
   reopening it.
3. A directory rename retargets every affected open document.
4. Invalid and colliding names do not partially rename the item.
5. Rename failures are surfaced without changing the project or navigator.
6. Changing among supported Sigils, rune, and spec extensions refreshes
   extension-derived behavior without replacing the open document.

## Move and drag-and-drop

Dragging a visible file or folder can move it:

- onto a visible folder;
- between visible items, when the drop target can be interpreted as the
  target item's containing folder;
- onto the navigator background, when the operation means the project root.

The drag preview and insertion indication must distinguish valid moves. Dropping
an item onto itself, onto one of its descendants, onto an existing conflicting
name, or outside the project root is rejected. This slice does not provide
cross-application drag import/export or Option-drag copy behavior.

A successful move updates all open descendants in place, then refreshes and
reindexes the project. A failed move does not partially update the workspace.

Relative imports are resolved from a file's new directory the next time the
file runs or debugs. A historical run remains associated with its original
snapshot. Active debugging becomes stale or is discarded whenever a participating
source file moves or is renamed; Studio must not continue stepping against an
invalid source identity.

### Acceptance criteria

1. Files and folders can be moved into a sibling folder and to the project root.
2. Open moved documents retain their content, dirty state, tab order, and
   active selection.
3. Folder moves retarget every open descendant.
4. Invalid and conflicting drops are visibly rejected without changing disk.
5. Relative imports use the moved source directory on the next execution.

## Delete

Reveal in Finder, Duplicate, Move to Trash, and Open (for files) are available
from the project navigator context menu. Delete is represented as Move to
Trash rather than a permanent filesystem removal.

Before moving any item to Trash, Studio displays a confirmation naming the
item. If the item is an open dirty document, or a folder containing an open
dirty document, the confirmation states that unsaved in-memory changes will be
discarded. Cancel leaves both disk and open-document state unchanged.

After confirmation:

1. the item is moved to the macOS Trash;
2. every open document at or below that item is closed;
3. execution or debugging attached to a deleted source is discarded;
4. the navigator, symbol index, and persisted workspace are updated.

Delete is atomic from the workspace's perspective: any open tabs are closed
only after the filesystem move succeeds.

### Acceptance criteria

1. Files and folders move to Trash rather than being permanently deleted.
2. Canceling the confirmation has no side effects.
3. Confirmation for an open dirty item explicitly describes lost changes.
4. A trash failure leaves all documents open and preserves the navigator.
5. Deleting a folder closes all open descendants and removes their symbols.

## Navigator operations

The navigator supports Open, Reveal in Finder, Rename, Duplicate, and Move to
Trash for individual files and folders. Duplicate is naming-only in this slice:
it creates `name copy`, `name copy 2`, and so on in the same directory, copying
folders recursively.

Right-clicking a folder or the navigator background additionally exposes New
Sigils File Here, New Rune File Here, New Spec File Here, and New Folder Here.
Right-clicking a file exposes creation commands targeting its containing
folder.

The existing single-click preview and double-click pin behavior remain
unchanged for files. A single click on a folder selects it. Double-click on a
folder toggles expansion.

## Error and conflict behavior

Errors must identify the item and operation. Studio must not present a
successful result when the filesystem mutation fails.

- Permission and unknown filesystem errors are shown in an alert and leave the
  workspace model unchanged.
- Name collisions are shown inline during rename or as an alert for create,
  duplicate, and move.
- External removal before a mutation is surfaced as a missing-file conflict and
  triggers one safe refresh.
- External rename or replacement detected by the existing periodic refresh
  must not overwrite an open document silently.
- Save retains the existing changed-on-disk and missing-file conflict behavior.

## Coordination and persistence

All workspace URL keys must be updated together after rename or move:

- active document URL;
- document subscriptions;
- preview/pinned state;
- debug source, highlight, and snapshot references;
- project symbol URLs;
- disk-status data;
- persisted open-document paths.

After a successful create, save, Save As, rename, move, duplicate, or delete:

1. the navigator entries are refreshed;
2. the symbol index is rebuilt or incrementally updated;
3. disk status is recalculated for affected open files;
4. workspace preferences reflect canonical file URLs.

Transient untitled documents are excluded from filesystem refresh and disk
conflict checks.

## Run project tests

The project navigator header includes a Run Tests button beside the Open
Project and add-item controls. The Run menu also provides Run Project Tests
with Command-U. The command is enabled when a project root is open and no
project test run, program Run, or debug session is active.

Run Project Tests executes the project through the existing Sigils SpecRunner
using the project root as the path. This retains the shared runner's behavior:
it discovers YAML files recursively, runs each YAML document as an independent
case, and treats low-confidence failures as non-blocking.

Before executing, Studio resolves all dirty open documents:

- Save writes the file and continues.
- Cancel aborts the test run without changing files or console output.
- Don't Save continues with the on-disk version of each document and displays
  a visible notice that unsaved changes were excluded.

Test execution uses disk snapshots so later edits do not mutate an in-flight
run. The UI remains responsive. While testing, the project button displays
progress and the Run Project Tests command is disabled. The first slice does not
provide per-case cancellation.

Results are presented in the lower pane under a Test Results mode. The report
contains:

- each PASS or FAIL line in the SpecRunner's stable output format;
- enforced pass/fail totals;
- low-confidence pass/fail totals;
- a final overall success or failure state.

An overall project test result is successful only when the enforced failure
count is zero. A project with no discoverable YAML specifications produces an
explicit "No YAML spec files found" error rather than a zero-test success.
Ordinary Run, debugger, and REPL state are not overwritten by a project test
report.

### Acceptance criteria

1. The navigator Run Tests button and Command-U menu command invoke the same
   workspace operation.
2. The command scans the complete project root with the shared SpecRunner and
   returns its real per-case results and totals.
3. Dirty-document handling is explicit and cancelable before execution.
4. Unsaved untitled buffers are never included in a disk-based project test run.
5. Results appear in Test Results without replacing program Run or debug state.
6. Enforced failures make the project result fail; low-confidence failures do
   not.
7. A project with no YAML specifications reports an error.
8. Editing during a completed or in-flight run cannot rewrite its immutable
   result.

## Automated tests

Focused tests cover:

- creating multiple untitled document identities and canceling or completing
  Save;
- creating untitled and project-relative `.sigils`, `.rune`, and `.spec.yml`
  documents;
- rune and spec template contents;
- Save As retargeting a document while preserving its in-memory state;
- changing Save As or rename extension among supported formats;
- collision-safe `Untitled.sigils` and folder naming;
- file and recursive folder rename with open dirty descendants;
- file and recursive folder move with open dirty descendants;
- Move to Trash confirmation, success, cancellation, and failure behavior;
- folder duplicate naming;
- rejection of invalid names, cycles, self-drops, and out-of-root moves;
- updates to active selection, tabs, subscriptions, persisted paths, symbols,
  and debug references;
- project-index and navigator refresh after every successful mutation;
- project test discovery, dirty-document gating, report rendering, low
  confidence handling, and no-spec errors.

Tests should exercise Studio filesystem/model services directly. UI integration
tests cover the File menu wiring, navigator context actions, and the
representable's rename/drag/deletion callbacks.

## Manual acceptance

1. Command-N creates an untitled Sigils program, Shift-Command-N creates an
   untitled rune with its starter template, and Option-Command-N creates an
   untitled spec with its starter case. Saving each opens a native save panel
   with the matching default extension.
2. Save As retargets the existing tab without losing text, cursor, or dirty
   state.
3. New Sigils File Here, New Rune File Here, and New Spec File Here create and
   open the matching `Untitled` filename, expand its folder, and begin inline
   rename.
4. Rename a file, a folder containing an open dirty file, and a conflicting
   name.
5. Drag files between folders and to the project root; reject a folder dropped
   onto its own descendant.
6. Create a folder, duplicate it, reveal an item in Finder, and move the item
   to Trash.
7. Cancel deletion of a dirty open document and confirm deletion in a separate
   attempt.
8. Verify navigator and symbol state immediately after every operation and
   after relaunch.
9. Run the project tests from both the navigator button and Command-U, inspect
   pass/fail and low-confidence totals, then verify a no-spec project reports
   an error.
