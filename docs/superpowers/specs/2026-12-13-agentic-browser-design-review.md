# Review: agentic browser v1 design

- **Reviewed:** [2026-12-13-agentic-browser-design.md](2026-12-13-agentic-browser-design.md) on 2026-12-13. Line numbers (L..) refer to that version.
- **Verdict:** scope and fallbacks are good, but not ready to plan. 5 blockers.
- **Status:** all fixes applied to the spec on 2026-12-13 (revised version). Line numbers below refer to the original version. Edge runtime checks are moved to the spec's "First build step".
- **Checked against:** Chrome extension docs, Edge API support list, `../bookmarks-organizer`, and the 2026-12-06 backup and import files. Nothing was run in Edge.

## Fix before planning

### 1. ★ can't be detected as specified (L56)
- `bookmarks.onCreated` doesn't say where a bookmark came from: ★, sync, favorites page or another extension.
- **Fix:** treat as ★ only if the URL is the active tab's URL, the window is focused and no import is running (`onImportBegan` / `onImportEnded`). State that rare false positives are accepted.

### 2. The extension can learn from itself (L58)
- Its own moves and renames fire the same events as Kasif's. Synced moves probably do too (not tested).
- **Fix:** record its own pending operations and ignore those events.

### 3. The API key is readable by content scripts (L72-73)
- `storage.local` is exposed to content scripts by default, which contradicts "never receive the API key".
- **Fix:** call `chrome.storage.local.setAccessLevel({ accessLevel: "TRUSTED_CONTEXTS" })` at startup.

### 4. Privacy rules contradict each other, and leak (L68-70)
- L68 says excluded pages are never sent to the model. L69 sends their title and URL on ★. **Fix:** no model call; send to "To file".
- L70's "model sees only" list omits folder names, correction examples and the question itself. **Fix:** list them.
- The password-field check misses pages after login: bank, health, webmail, private chats. **Fix:** add a one-click "never remember this site", and fill the bank list before first run.
- OpenRouter passes text to third-party providers. **Fix:** add a no-training/no-retention routing setting (not checked against current docs).

### 5. Auto-bookmark rules will create junk (L46-49)
- "3 different days" matches YouTube home, GitHub home, dashboards and chat apps.
- "3 min" matches most videos, and a tab left open while Kasif is away.
- **Fix:** skip home, search and app pages; require recent scroll or input; define what counts as a "visit".

## Should fix
- **Address bar → side panel (L44):** `sidePanel.open()` needs a user action, and the docs don't list address-bar input as one. Name the fallback now: open the answer in a tab.
- **L81 is partly answered:** Edge docs list side panel, omnibox and bookmarks as supported on Windows. Only runtime behavior needs checking.
- **Edge's ★ popup (L50):** may let Kasif pick a name and folder (not tested). If so, the extension could override that choice, which is the spec's own failure case (L108). Test this first.
- **In-page navigation:** GitHub and YouTube change URL without reloading. The spec must reset the timer and re-extract text, or text gets stored under the wrong URL.
- **"To file" is undefined:** real Edge folder or panel list? An auto-bookmark with no matching folder needs a location.
- **Undo is undefined for ★:** delete the bookmark, or restore its original name and place?
- **Forget is incomplete (L74):** say whether it also clears summaries, correction examples and the "never auto-save" list.
- **Memory loss:** no export or backup. Removing the extension deletes everything; an unpacked extension's ID can also change if its folder moves. Pin the ID and add export.
- **Prior work is missing:** `../bookmarks-organizer` is already an Edge extension using OpenRouter that moves and renames bookmarks. Say reuse or replace, and don't run both.
- **Structure (L84-99):**
  - `bookmarks/` mixes 5 jobs; split out ★ watching and filing.
  - Settings and message types have no home.
  - `assistant` can't import `privacy`, so say where the check before sending happens.

## Minor
- **Find test (L123):** set a date, e.g. after 2 weeks of use. On day 1 there's almost no stored text. Also say whether "top 3" means text search or the model's answer.
- **Counts:** 273 (L5) and 272 (L61) are both right: the backup has 273, the import file has 272. Add a note.

## Next actions
- **Kasif:** import the cleaned bookmarks (L64, still marked pending).
- **Kasif:** decide on excluded pages. Recommended: ★ makes no model call there.
- **Spec:** apply the fixes above.
- **First build step:** a small test extension in Edge covering ★ events, the ★ popup, and address bar → side panel.

## Sources
- https://developer.chrome.com/docs/extensions/reference/api/bookmarks
- https://developer.chrome.com/docs/extensions/reference/api/sidePanel
- https://developer.chrome.com/docs/extensions/reference/api/storage
- https://learn.microsoft.com/en-us/microsoft-edge/extensions/developer-guide/api-support
