## Windows workspaces · 2026-12-02

Metadata keeps the read count, selection and batch rules together. Open a saved preset from the inspector. The rename preview shows a thumbnail beside each original and proposed name. On the map, the layer control leads the toolbar and additional commands are under ⋯.

## Import feedback · 2026-12-02

Import checks each file against its extension. The status bar shows how many photos were accepted when an import completes or is cancelled. Expand **Import details** after a failure to see the affected files.

## Windows workspace redesign · 2026-12-01

The metadata workspace shows the selected photo above its fields. A check, pencil, lock or warning identifies the state of each photo. Search and selection remain available in compact windows. The map groups location controls below the preview. The rename workspace places the active scheme beside the original and proposed names.

## Windows development build · 2026-12-01

Select photos by track time, then fill only missing locations. The preview shows the selection count. Use the star to save a confirmed WGS-84 location. Rename rules skip missing fields by default. GIF, BMP, WebP, AVIF and JP2 support metadata inspection.

WIN-RELEASE-GATES-20261023: Lexical action32 and runtime counter transfer are deferred until after the first Windows release. Ordinary name sorting is accepted with its existing FIXED_WITH_LIMITS scope, without full Foundation equivalence. Presets carry rules and parameters; runtime counters stay local. Other v1 limits await a separate decision. The unchanged portable ZIP is reused; deployment, licensing, performance and remaining native/environment gates stay open. [v1 scope](../RENAME-V1-COMPATIBILITY.md).

WIN-LAUNCH-CLOSEOUT-20261019：Music features are deferred from the Windows first release. The whole scheme is preserved but unavailable, including disabled music rules. Actions72–77 and music-only template tokens are unavailable. Existing configurations are retained. Rejected import/export/freeze/execute does not consume counters; old journals remain restorable. Photo authorship, copyright, exact metadata and general photo templates remain supported.

Music actions72–77 use existing photo metadata and safe renaming; no audio library or player is added.

WIN-PRE-RELEASE-20261019: Escape closes an open dropdown first. Closing an editor returns focus to its opening control. This remains a local development candidate pending final acceptance and release approval.

POSTM9-R4 development: ordinary names use canonical comparison keys; the three-file sample follows Mac order. Full Foundation parity remains unverified. Recovery reads reuse a window-owned worker. [Behavior](../BEHAVIOR.md).

POSTM9-R3 development: Mac v1 subset name filters recognize NFC/NFD canonical equivalence. Rule and filter identities survive round trips; natural sorting uses Windows local behavior. Candidate verification and remaining limits are recorded separately.

POSTM9 development: fixed device catalogue with product/model choices and custom input, eight common flash codes, and extended Win32 paths for qualified local save/restore. Clean deployment and redistribution remain pending.

R10: independent track visibility and workspace recovery. Generate GPX from selected photos, explicitly export/read back and add it to tracks. Missing offsets or unknown datums are skipped with reasons; generation does not save photos.

R09b: independent manual regions use a frozen selection, fill gaps by default and require explicit overwrite. Online result persistence remains BLOCKED pending licensing.

R09a: offline manual favorites and map display preferences. Preview does not apply GPS. Live service and device location remain unverified.

R08b: advanced sequences, persistent counters and grouped conflict suffixes. Mac preset conversion supports an explicit subset; unknown execution never reuses counters.

R07: comparison displays up to 20 photos while freezing the whole selection, with exact fields/sources and disk/effective draft values in separate columns. CSV export/apply uses every frozen target; unknown columns are ignored and invalid rows are skipped atomically. Duplicate identities, unsafe paths and malformed structure reject the whole input; System times cannot be cleared. Disk XMP snapshots and draft-inclusive exports are separate. XMP import preserves missing fields and reports conflicts/ignored families (8 MiB, 64 levels, no DTD or external entities). Exports never overwrite sources or existing files; cross-platform path identities are not remapped automatically.

R06b: native JPEG/PNG/TIFF previews and bounded embedded JPEG previews for DNG/existing RAW types share the two caches. Other RAW samples remain unverified; HEIC previews remain unavailable. Removal affects only the in-memory paired group; unapplied input blocks removal. Undo preserves drafts, order, selection and sources; changed or missing sources become stale and read-only, and reimported identities block duplicate restoration. Disk files are never deleted by removal.

> 2026-10-14 · R06a adds recursive import, stable JPEG/RAW display groups, pausable preparation, DPI-sized thumbnails and a map photo strip. Members keep independent sources and write permissions. Pending user acceptance; formats and cache limits are documented in [IMPORT-THUMBNAILS](../IMPORT-THUMBNAILS.md)。

> 2026-10-14 · R05 adds ordered date presets and compatible per-photo copying across metadata sources, with one atomic draft application/undo and parameter-only restoration of the last saved preset. R04c agent delivery accepted; R05 awaits acceptance. Existing deployment and protection risks remain. [Contract](../DATE-PRESETS.md).

> R04c developer candidate adds 21 exact EXIF numeric, enum, orientation and resolution fields, two IPTC date/time components and two original-file timestamps, for JPEG without sidecars only. Windows timestamps require lossless 100ns precision and cannot be cleared; pure timestamp copies preserve image bytes. Mixed saves and v2 restoration verify actual properties; v1 protection remains. R04b was accepted as Windows agent delivery; R04c awaits user acceptance. Existing risks remain. [R04c](../NUMERIC-TIME.md).

> R04b development candidate adds twelve exact IPTC text/list fields for JPEG files without sidecars. UTF8 byte limits and explicit encoding are required; unknown-encoding settings are refused, and deletion must preserve remaining raw datasets. R04a was accepted; R04b awaits user acceptance. [Scope / 支持範圍](../IPTC-FIELDS.md).

> 2026-10-14 · R04a development candidate: typed XMP lists and exact sources, JPEG EXIF text/device fields and three grouped dates. JPEG capture EXIF and sidecar XMP CreateDate drive existing date consumers; clearing does not fall back. R03b agent delivery accepted; R04a awaits acceptance. Existing deployment and filesystem limits remain. [Field support](../METADATA-FIELDS.md).

## 2026-10-13 · R03b

R03b adds explicit in-place saving with mandatory, unique byte backups, real-target readback, persistent recovery records and restore by a reviewed record. Copy remains the default; Ctrl+S still saves selected copies and retains drafts. Only verified local NTFS JPEG, paired JPEG/DNG XMP and standalone XMP are enabled. Unknown outcomes keep files, backups and drafts and block blind writes, reread rebinding and rename. Custom ACLs, links, alternate streams and unsupported filesystems are refused. GPS clearing with EXIF fallback and the SDK/NOTICE/SwiftPM deployment limits remain open. R03a agent delivery was accepted; R03b requires separate acceptance. [Details](../SAVE-TARGETS.md).

> 2026-10-13 · R03a adds an explicit save summary, all pending files and current workspace field scopes, plus new same-directory XMP sidecars for JPEG/DNG. Ctrl+S still prepares selected copies; confirm before writing. Copy saves retain session drafts. Existing sidecars use copies; in-place writing remains unavailable. Clearing XMP coordinates cannot hide embedded EXIF GPS, so that new-sidecar case is refused pending a product decision.

## 2026-10-13 · Source inspector R02

Common/full views share the metadata model. Configure the fixed 24 defaults by name or technical tag; an explicitly empty list remains empty after restart. The full search and copy retain source roles, namespaces and duplicate identities. Reference rows remain visible when missing, while unread, failed and stale snapshots are marked. Manual reread prepares snapshots in the background, skips drafts or unapplied input, checks identities/revisions/sources before committing, and retains the old snapshot on cancellation or failure. Counts distinguish physical source instances from net draft fields (GPS is one logical field). Explicit copies retain original-session drafts; reread copies have a fresh baseline. Existing XMP write permissions and date-core-v2 remain in force. v2 was accepted as the agent delivery; R02 awaits acceptance. SDK-free deployment, runtime licenses/NOTICE and SwiftPM/14001 remain open. The approved Apple Photos, Apple Maps and Finder-tag platform exceptions do not exempt other Windows features.

> 2026-10-13 · Historical dates now use the pinned shared date-core-v2 projection for photo sorting, rename date sorting/filtering and photo-to-track time conversion. Integer seconds and nanoseconds preserve precision and original date text. Track matching requires an explicit offset, 100 ns representability and platform range; it never invents UTC or rounds. This development candidate awaits acceptance. No-Swift-SDK deployment, runtime licensing/NOTICE and Windows SwiftPM/14001 remain unresolved; not for formal distribution.

> R01b date entries use shared validation. Historical sorting/track projections remain incomplete. R01a development results are accepted; R01b awaits acceptance. Deployment, runtime licensing and SwiftPM limitations remain.

> 2026-10-12: The local metadata preset library supports save-new, update, copy, rename, confirmed deletion and single-preset JSON import/export. Selection loads the editor; Apply is still explicit. Copy/rename/export use the saved content and preserve unsaved edits. Switching and reloading protect pending parameters and offer save/discard/cancel for edited chains; closing defaults to keep editing. Restart restores only the list, with no active preset or unsaved drafts. Empty libraries stay empty; no automatic migration or templates. Library: UTF-8, 1MiB/256 entries; single JSON remains v1, 128KiB/27 operations. Same-session stale writes are refused using a Local mutex and SHA; cross-session/non-cooperating writers are not globally transactional. Implemented and locally verified, awaiting user acceptance. Previous ordered presets were accepted based on Windows agent results. [Format / 用法](../METADATA-PRESETS.md).

> 2026-10-12: Rename schemes now form a persistent local library: create, update, save as, rename, delete, JSON import/export and five initial templates. Examples are independent; unsaved changes offer Save/Discard/Cancel. Restart restores the last saved scheme; an empty library stays empty. Saving schemes never renames photos. Old Windows rules remain readable; new rules require version 2, without Mac interchange. Implemented and verified; awaiting user acceptance. The preceding batch track matching was accepted based on Windows agent validation; earlier limitations remain.

> 2026-10-11: Selected-photo track matching keeps Calculate results → Apply results review. Fill missing locations is the default; advanced options explicitly overwrite existing locations or use only the current loaded track. Each photo uses its effective capture time, including drafts; missing zones and unrepresentable sub-100ns precision are rejected without guessing. Tracks match independently; ambiguity is not resolved by import order. Filtering unsuccessful results changes viewing only. Applying changes successful photos with net changes and supports one batch undo, preserving earlier drafts. All selected photo and participating track sources are checked before committing. CSV Apply only adds drafts; explicit copy save writes files without overwriting. Implemented and verified; awaiting user acceptance. Earlier track and direct-apply batches were accepted based on Windows agent validation; remaining limitations stay open.

> 2026-10-11: Metadata date modes, CSV and ordinary fields now use one Apply to pending drafts. Preset/XMP loading only fills parameters; saving a preset does not save photos. Undo Last Apply restores the complete pre-batch drafts, keeping earlier edits; save/reload expires it. Final all-selection source checks and copy-only saving remain. Implemented and verified; both this batch and tracks await user acceptance. Older notes below retain their historical state.

> 2026-10-11: The six-component date-page offset now skips confirmed missing timestamps, labels each skip, and disables adding date drafts when all timestamps are missing. Invalid values, read failures and source changes still reject the preview. Implemented and locally verified; pending user acceptance.

> The five date-page modes now use the pinned Swift file for asynchronous previews and qualified drafts, pending user acceptance. Build the host first using [these instructions](../../DateHost/README.md). Other date entry points retain C#; clean deployment and distribution remain unverified.

# PhotoTrail Windows

### Windows development status

The local Windows test build supports 27 common XMP fields, copy-only saving, CSV/XMP exchange, batch dates including filename capture, JPEG/PNG previews and embedded JPEG previews in DNG, maps/tracks and recoverable renaming. Appearance preferences survive restart. OpenFreeMap with MapLibre is the default; Google requires your own key and real API validation remains pending. Full fields, UI translations, more formats and other computers remain unfinished. No formal release. See the [Windows development guide](../../README.md).

Recent track paths are merged between instances in the same Windows session.

GPS clipboard copies coordinates from one photo; preview them for selected targets before adding a GPS draft and saving copies. Altitude, measurement time and regions are excluded.

Camera maker, model, lens and lens serial number are editable as XMP. Existing EXIF equipment fields remain intact; serial numbers preserve leading zeros.

Digitized, created and modified XMP dates are editable independently, using the same strict date format. Batch dates continue to change capture time only.

Seven XMP exposure fields are editable with validated numbers or fractions. Drafts normalize numbers; original EXIF exposure fields remain intact. There are now 27 manual fields.

## 2026-10-11 · Settings and list preferences

Metadata text size and spacing are independent three-level local preferences (default 0). Text changes by ±2pt, converted to ±8/3 WPF DIP; vertical padding is 2/6/10 and minimum row height 30/40/48. Changes apply immediately. Full tag names default on; when off, the source family remains visible and tooltips, accessibility, raw-field search and copying keep the full name. Metadata keys and write scope do not change.

The photo list defaults to filename ascending and offers name, capture time and import order in either direction. Ordered comparators persist as name/captured/import plus descending; unknown entries are skipped and an empty valid sequence falls back to name ascending. Stable ties and selected identities are preserved. List order is separate from rename processing order and frozen plans.

Recent map searches default on, trim whitespace, deduplicate case-insensitively for the current culture, move reused terms to the front and retain at most three. Turning recording off hides history and stops additions without deleting it; re-enabling restores it. Clear removes only search history. Resetting display, sorting and recording defaults retains history, keys, provider and appearance. Choosing history fills the query without networking. Explicit place search uses the existing authorized Google provider and only previews results.

Implemented and targeted checks passed; user acceptance is pending. Live Google search, other display scales and clean deployment remain unverified.

2026-10-11: Rename processing now supports input order, lexical/native natural names, capture/create/modify time, extension, folder, size, camera make/model, city, rating, a metadata tag and manual order. Associated JPG/RAW/XMP files stay grouped under the leader; missing values remain last in either direction, ties are stable, numbers/dates compare by value and mixed metadata by numeric/text category. Sort first, filter groups by any matching member, then number included groups continuously. Filters cover name/path, type, folder, camera, inclusive date bounds, GPS and tag presence; failed reads are not missing fields.

Use the native group list to move one or several groups before a target or to the blank end, or enter an explicit visible position. Filtered moves fill only visible slots; hidden groups stay in place. Alt+Up/Down moves and Ctrl+Z undoes the last move. Order is session-only, appends new groups and preserves identity across rename, partial execution and recovery. Result display sorting/filtering changes neither numbering nor execution scope; moving is restricted to idle processing order with all results visible. Processing changes invalidate the frozen plan. Existing no-overwrite, draft, source hash, cancellation and journal recovery protection remains; newly appearing companions reject execution.

Old Windows version-1 schemes remain readable; optional sort, descending and metadataSortTag are added without filters or manual IDs. There is no default city scheme library to migrate. Photo list sorting remains independent. Implemented and targeted checks passed, including real single/multiple/filtered/end mouse drops and keyboard moves; user acceptance pending. Other DPI, all formats, large workloads and clean deployment remain unverified; prior limitations remain.


## 2026-10-11

Date component replacement and six-component offset skip confirmed missing dates per photo. Unchanged values and zero offsets do not enable Apply because of existing drafts. Invalid parameters, types and changed sources across the entire selection reject the batch. Implemented and verified; awaiting user acceptance.


## 2026-10-11

The map page previews/applies signed time and east/north track offsets, undoes the last session adjustment and explicitly reloads the original. Effective/original snapshots persist locally across restarts; changed or missing sources reject matching and further adjustment. GPX export creates a new file and verifies readback, without changing sources or automatically writing photos. Segments, untimed points and elevations remain; time precision is 100ns. Source styles/extensions are not retained. Implemented and verified; awaiting user acceptance.

## Ordered metadata presets

The preset tab composes, edits, deletes and reorders operations for the existing 27 writable XMP fields, with JSON save/load. Loading only fills the chain; apply once to selected drafts, undo the last application, then explicitly save copies. Set, clear, fill missing, text/keyword operations and per-photo field copying are supported. Text append repeats on each application; date algorithms and unknown actions are rejected as a whole. Only a Mac v1 subset is supported, not full interchange.


R08a adds grapheme rules, bounded regex, verified sources and intermediate names; freeze checks identity/SHA/System/ACL, with no overwrite. [Limits](../RENAME-RULES.md).


## M8 / M9

M8/M9 development candidate: ordered rename pairing/date sources, strict preset conversion, session camera zone, all/current-page save scope and undoable map editing. Location clearing is limited to qualified JPEG/JPEG+XMP copies. Copies retain session drafts. Service, format, accessibility/environment qualification and user acceptance remain pending.
