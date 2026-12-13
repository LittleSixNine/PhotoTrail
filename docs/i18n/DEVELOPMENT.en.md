# Developing PhotoTrail

[简体中文](../DEVELOPMENT.md) · **English**

Use full Xcode with Swift 6.3 or later and a macOS 26 or newer SDK, plus XcodeGen. SwiftLint runs during builds when installed. Map tests require Node.js 20+. Localization checks use Python 3.

From the repository root:

```sh
make build
make test-localization
make test-map
make test-unit
make test-packages
```

`make test` runs the four check groups. `project.yml` is the source of truth; regenerate the Xcode project after configuration changes. Generated projects and build caches are not versioned. A package can be tested separately with `swift test --package-path Packages/Coords`.

Application tests use `PHOTOTRAIL_OFFLINE_TESTS=1` to avoid private favorites, credentials, update downloads and interactive windows. `make test-unit` uses the separate `local.PhotoTrail.Validation` bundle identifier. Unit tests do not establish visual or live-service acceptance.

## Video regression fixtures

The ImageData package includes small MOV and MP4 fixtures. For device coverage, run `swift test --package-path Packages/ImageData` with `PHOTOTRAIL_TIMED_GPS_FIXTURE` pointing to a video with timed GPS samples and `PHOTOTRAIL_LIVE_MOV_FIXTURE` to a MOV with a pairing identifier. The tests edit temporary copies. The app suite includes `MixedVideoTests` for import, cross-workspace saves and renaming. `MixedVideoUITests` checks the inspector and filters in a separately identified test app. The window test also double-clicks the Apple map and checks the selected video’s coordinate draft and undo.

Set `PHOTOTRAIL_CATALOG_TEST_DIRECTORY` to run the mixed city/director test in a fresh directory on a test volume. Set `PHOTOTRAIL_LARGE_MOVIE_FIXTURE` to a MOV or MP4 larger than 4 GiB to exercise saving and reopening a disposable copy.

## Layout

- `Sources/PhotoTrail/`: app, state, photo operations and SwiftUI views.
- `Sources/PhotoTrail/Views/Maps/`: native maps, AMap web bridge and controls.
- `Sources/PhotoTrail/DevAssets/`: Debug previews and test resources, excluded from Release.
- `Packages/`: coordinates, GPX/KML/KMZ track import and matching, metadata, ExifTool, image I/O, Photos library access, image state and log viewer packages.
- `Tests/`: app unit tests and separate UI tests.
- `Resources/`: icons, assets and privacy manifest.
- `scripts/`: build versioning and checks.
- `skill/`: independent Python photo/GPX tool.

State management uses the existing external UDF package. No translation service or additional localization dependency is required at runtime.

## macOS 14 compatibility builds

The app and all eight local packages target macOS 14, using the newer SDK and the existing Swift 6.2 language mode. Resolved UDF revision `2b129e07e41957dda462838323cb1b0e09b2265c` requires Swift tools 6.3 and targets macOS 14. The build toolchain must also satisfy that dependency. Reuse its resolution with `-disableAutomaticPackageResolution -skipPackageUpdates` instead of updating main.

Check the minimum OS of the actual Debug and Release binaries. For universal builds, explicitly use `ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO`. Compilation does not establish runtime support on older systems or native Intel hardware. Xcode previews using custom traits require macOS 15; the app itself still targets 14. Version 0.5.8 supports macOS 14 and later. Record build checks and runtime acceptance separately, including the tested systems and architectures in release validation records.

## Localization

Supported locales are `zh-Hans`, `en`, `zh-Hant`, `ja`, `ko`, `es`, and `pt-BR`. `Localization.swift` negotiates the system preference, persists an explicit app choice and reads bundled strings. English is the unsupported-language fallback. Portuguese variants use the Brazilian Portuguese translation.

The source catalog is `Sources/PhotoTrail/Localizable.xcstrings`. Keep keys stable. Add every supported translation with translator context when adding user-facing text. Use complete messages with positional placeholders, never sentence fragments assembled around dynamic values. Count labels use neutral wording where possible; if adding grammatical plural forms, use native String Catalog plural variations with numeric arguments.

Permission text lives in each `*.lproj/InfoPlist.strings`. Metadata and RunLogView use their own package resources. AMap receives a JSON-encoded text dictionary at document start. Bridge error codes, protocol keys and accepted service-error codes remain invariant; Swift translates codes only for display. Do not localize persisted enum raw values, coordinate formats on the wire, GPX/XML fields, JSON keys, CLI flags or file extensions.

Language changes update onboarding immediately. Save and reopen the app to apply the choice consistently to system menus, dialogs and cached views. Selecting Simplified Chinese in onboarding selects AMap; the other six languages select Apple Maps. Users can then override the map. Registering first-run defaults and changing language in Settings must not overwrite an existing map choice or camera time zone.

Every README has relative links to all seven languages. Update those guides alongside behavior changes. Screenshots use the isolated app with no private photos or credentials. The license source and third-party notices remain authoritative; translations are reference documents.

`LocalizationUITests` runs the seven-language onboarding and settings checks using an isolated bundle identifier and offline launch mode. The Debug-only `-LOCALIZATIONPREVIEW` argument exposes the UI in offline tests. It does not enable private data reads. UI testing requires an interactive macOS session.

## Identity and data compatibility

The app, module, target and scheme are named PhotoTrail. The default `PHOTOTRAIL_BUNDLE_ID` remains `local.GeoTagCN` to preserve the released sandbox. Legacy identifiers, Keychain service names and cache paths participate in migration; do not remove them during renaming. The web bridge is `photoTrail`. Git tags determine the build version.

Behavior, coordinate handling, saving and privacy contracts are recorded in [BEHAVIOR.md (Chinese)](../BEHAVIOR.md). GeoTag v6.0.2 is the upstream base; see the [license](../../LICENSE) and [third-party notices](../../THIRD_PARTY_NOTICES.md).

AMap credentials are shared in `Library/Application Support/PhotoTrail/` under the real user home, outside each bundle’s container. The project grants read/write access only to this directory while retaining App Sandbox. Background legacy Keychain access suppresses interaction and restores its previous state; explicit reads still use system authorization. `AMapCredentialStoreTests` covers storage defaults, encrypted reload, migration, corrupted or missing files, symbolic links and concurrent first saves with synthetic credentials. Cross-bundle sandbox access is verified separately without reading private credentials.

## Updates

The app reads GitHub's public latest-release endpoint with URLSession. Automatic DMG downloads are optional and off by default. Downloads must match the release asset name and URL and pass size and SHA-256 checks. The app stores the DMG in its sandbox and offers it on a later launch. Installation remains manual: open the image, quit, then drag to Applications. There is no automatic replacement or additional update framework. Offline tests disable checks and downloads.

## Development progress and metadata entry points

See [development history](../CHANGELOG.md). `MetadataLoadingQueue.swift` manages per-window background reads, selection priority, cache and progress. `MetadataListInspectorView.swift` renders fields and opens typed editors. Exiftool `inspectionTags` reads every recognized family; writing keeps a separate allowlist. `MetadataCreatorEditPlan`, `SaveTargets` and `SaveHelper` freeze targets and validate versions, backups and readback. `RenameWorkspaceView` implements the third-tab rule editor and preview. `RenameEngine` computes names, `RenameWorkspace` freezes inputs and counters, and `RenameExecutor` journals native no-overwrite moves and verifies content hashes. `ImageData.applyFileRenames` updates names, source URLs and undo baselines while retaining IDs. The catalog has text, date, sequence, device and location actions plus filtering and advanced options; supported boundaries are documented in [behavior](../BEHAVIOR.md) (Chinese).


## Browsing performance and session caches

Set `PHOTOTRAIL_DISPLAY_BENCH_PATH` to a generated JPEG and run `swift test --package-path Packages/Exiftool --filter MetadataDisplayPerformanceTests` to measure 530 frozen display dictionaries across 73 fields, three times, while checking that source bytes stay unchanged. This measures CPU source resolution, not 530 file reads. Separately compare select-all, menu and first editable window on the same 530 synthetic copies, recording input and accessibility observation overhead.

`PhotoListProjection.swift` reuses list filtering and counts, filmstrip sorting and the metadata inspector's selected-photo snapshot. A UUID changes with photo data, distinguishing edits on different undo branches. Parsed capture dates are reused until that photo's timestamp or the camera time zone changes. Filmstrip context menus are constructed when opened, keeping selection scans and pasteboard reads out of item layout.

Metadata-list thumbnails use 80 points times the display scale. The location filmstrip chooses a 160/256/384/512/768/1024-pixel size from its display width and scale. Small thumbnails and 1024-pixel previews have separate estimated 64 MiB budgets and 384-entry limits; visible images and active decodes are outside those budgets. Local decoding remains limited to two operations, with the current preview ahead of waiting ordinary thumbnails. Thumbnail, metadata-read and list-projection caches are session-only; the released bundle identifier and persistent track-cache paths stay compatible.

`PhotoInteractionTests` covers 2000-photo selection, date/time-zone changes, pairing, separate cache budgets and edits after undo. `MapPhotoPerformanceTests` covers map grouping and replacement scroll containers. These logic tests do not establish scrolling frame rates or acceptance with real RAW files and external disks.

The map sidebar uses `SidebarScrollView` to configure its reserved vertical gutter when the native `NSScrollView` is created, retaining the saved outer-width ratio. Hosted content explicitly inherits the complete `EnvironmentValues` and measures images and wrapping text at the clip view's available width, without a later scan. `SubtleScrollbarTests` covers first layout, environment propagation, dynamic height and scroll position, width-dependent content, and retaining the saved ratio when the complete `PhotoDetailPage` is recreated offscreen. Offscreen checks do not establish a visible first frame or a fix for the user's original scenario.

`LinkedRegionTests` covers filling only missing region values, preserving existing text and drafts, frozen targets, late results and busy states. `SaveAddressTests` covers skipping lookups when the existing preference is off, filling only missing fields during save, retaining coordinates after lookup failure and preserving ineligible snapshots. Settings and the sidebar share `SettingsPreferences.writeRegionKey` (`PhotoTrailWriteRegionWithLocation`, default true); there is no second persistent switch.

Routine track-history writes share a serial queue. Clear, adjustment and deletion stage a complete archive in a same-volume system replacement directory, check the current state and publish it with an atomic rename. Normal termination drains pending writes. Migration and backup-ownership tests use isolated fixtures. Run app tests with a separate bundle identifier. Package tests cover 100,000 timestamped points and orientation-aware downsampling at list and preview sizes.

The 100-photo save test creates a unique photo directory in the independent test container’s Application Support, checks five fields and each original backup, and removes the directory on exit. A separate test changes inode status time (ctime) while retaining the same file contents and verifies that the stale draft stops before backup. The settings UI tests open Settings with Command-comma and verify the selected temporary backup folder after reopening the window.

### Shared photos and preset regression coverage

All tabs import through `ContentView` and `OpenHelper.importFiles`; `PhotoTrailState` owns photos and selection. Rename has no independent file URL list. Removal uses `.removeImages` and undo; rename/restore mappings update shared objects through `.filesRenamed`. Imports are rejected while saving or renaming.

`PhotoTrailRenameLastPreset.v1` stores the last preset’s saved rules and settings, preferring its current saved entry on restart. Scope is not persisted with presets and defaults to all photos. `RenamePresetTests` uses isolated UserDefaults domains for restart, update, rename, deletion and unsaved-rule boundaries. `OpenHelperTests` covers shared imports, deduplication, removal and undo; `RenameTests` verifies shared-path updates. Clipboard and metadata-queue tests cover multi-field paste and refresh behavior. Logic tests do not establish complete real-photo, NAS or GUI acceptance.

## Cross-platform behavior checks

Stable requirement IDs, defaults, geographic algorithm and nonprivate synthetic cases for settings, track adjustments and rename order are maintained in the shared contract. Reuse app, GPX package, map and localization checks when changing these paths. Windows records implementation and machine validation per ID independently; Mac success is not Windows acceptance. [Contract](../FEATURE-CONTRACT-v1.md)。


## Direct-apply checks

`MetadataDirectApplyTests` covers 530-photo draft commit/undo, cancellation after calculation starts, selection/draft/skipped-source changes and late-result isolation. `MetadataDirectApplyValidationTests` checks request-scoped IPTC encoding-read reuse and version changes. Run the scale benchmark with `PHOTOTRAIL_DIRECT_APPLY_BENCH=1 swift test --package-path Packages/ImageData --filter MetadataDirectApplyPerformanceTests`; use `PHOTOTRAIL_DIRECT_XMP_BENCH=1` for XMP calculations. Benchmarks use synthetic temporary inputs and frozen snapshots; calculation, source recheck and draft commit are distinct stages. These results do not establish private-photo timings or UI acceptance.


`MetadataBatchEditingTests` covers independent fields, explicit clearing, exact value groups, keyword membership, scope narrowing, three-photo samples using full-batch timing, stable skip identity for duplicate filenames, one-step undo and unapplied-input quit protection. `MetadataBatchEditSession` preserves input across workspaces without adding photos or scope to presets. `MetadataWorkflowPreview.skipDetails` adds stable photo IDs, names, fields and reasons while retaining legacy string results.

`MetadataBatchEditingTests` additionally covers ordered per-action count partitions, repeated-field task identities and deletion, single-photo completion after selection changes, explicit clearing, and invalid/stale input protection. `MetadataDraftRequest.requiresSelection` defaults to true; only inline single-photo editing relaxes selection/order checks while retaining frozen photo, draft, source and file validation.

The batch field model expands copy-out destinations into existing v1 copy operations. Per-item counts combine destination results by photo (changed, then skipped, then unchanged). Regression tests cover distinct per-photo dates, partial destination skips, preset round trips, and immediate duplicate insertion with independent IDs and parameters.


`CombinedMetadataSaveTests` covers one-write/one-backup location and field saves, JPEG/existing XMP, setting and clearing capture time, map-first editing, save scopes, duplicate targets, stale sources and backup failures. This stays in the Mac adapters without changing the shared date core or preset protocol.

`MetadataWorkflowCardTests` also covers custom filename date tokens, ordering, literal matching, v1 preset round trips and format-text restoration. Format encoding stays in the Mac adapter without changing the shared date protocol.

`MetadataWorkflowCardTests` covers the first-three default, persisted preset shortcuts, deduplication and deleted-name filtering. `MetadataBatchEditingTests` covers quit protection when retained rules and inline input are separate. Cards, overlay animation and divider stability require separate native interaction checks.

`PhotoListClearTests` covers clearing all photos including unselected items, restoring photos and drafts with Undo, preserving tracks/files/access scopes, and blocking removal during save/import/rename or for an empty list. Cmd-K and the toolbar share confirmation; native checks separately cover the three workspaces and linked-region control.


Rename directory access uses security-scoped bookmarks in `RenameWorkspace`. `project.yml` explicitly generates the `com.apple.security.files.bookmarks.app-scope` entitlement alongside user-selected read/write access. Directory coverage compares resolved path components; preview and execution recheck modification access. Pairing and conflict scans receive only the actual input files’ parent directories. `RenameTests` covers persisted parent grants, nested pairing/conflicts, read-only directories, sibling prefixes and escaping symlinks. Automated tests do not replace native folder-picker, cross-process or external-volume remount checks.


The ExFAT rename fallback runs only after renamex_np(RENAME_EXCL) returns ENOTSUP. It creates the destination with O_EXCL/O_NOFOLLOW, copies data and attributes with fcopyfile, synchronizes and verifies hashes/source versions, then unlinks the old name. It does not use an ordinary move that could overwrite a racing target. Copied files may change inode; optional copyCompatible identity metadata supports content/time checks, and optional journal failure stores errors. Native creation-time attributes are applied, but ExFAT fractional seconds are not guaranteed and must be disclosed. RenameTests covers copy moves, collisions/symlinks, persisted errors, old journals and alert state. Real-volume verification uses isolated generated fixtures, never private originals.

`MetadataTagTests/fileTimesAndGPSOnCard` verifies a combined save of file creation time, file modification time, EXIF capture time and GPS on a real exFAT volume. Set `PHOTOTRAIL_EXFAT_TEST_DIRECTORY` to a dedicated directory on that volume and run `swift test --package-path Packages/Exiftool --filter fileTimesAndGPSOnCard`. The test creates and removes its own copy there and writes through a symlink in a temporary workspace, as the app does. Set `PHOTOTRAIL_EXFAT_TEST_FIXTURE` to use a specific JPEG as the copy source.

`MetadataHEICEditingTests` covers single-field edits/removal, HEIC/HEIF/JPEG batch presets, date shifts and copies, IPTC skips, combined location saves, original backups and unchanged image data using public synthetic fixtures. Exiftool also checks EXIF/XMP readback on its HEIC sample.

### Static image formats and JPEG XL metadata

`MetadataImageFormat` centralizes static-image import and controlled EXIF/IPTC/XMP editing. See [format support](../FORMATS.md) (Chinese). Import panels and dropped files use the same catalog. ExifTool can read metadata when ImageIO cannot decode a preview.

The Exiftool package's `MetadataCodecPlugin` compiles `Tools/MetadataBrotli.c` with Xcode clang and the system Compression library. It produces an ad-hoc signed arm64/x86_64 resource targeting macOS 14. SwiftPM packages the generated resource; do not commit the binary. The Perl adapter operates only on bounded temporary metadata buffers (under 100 MB), without Homebrew or external Perl Brotli dependencies.

`MetadataBrotliTests` checks compressed JPEG XL writes, unchanged image data, malformed input and decompression limits. `MetadataFormatParityTests` covers generated PNG/TIFF/GIF/BMP files, namespace rules, combined locations, backups, pixels and date clearing. Set `PHOTOTRAIL_FORMAT_FIXTURES` to a public-fixture directory for additional cases; `PHOTOTRAIL_FORMAT_OUTPUT` retains edited copies for validation. App `MetadataFormatImportTests` exercises import exclusions and the codec inside the sandbox. Fixture-generation tools are development-only dependencies.


`MetadataDateBatchTests` covers Mac date handling’s per-photo source fallback and conflicts, missing dates, offsets, nine-digit subseconds, legacy preset routing, atomic drafts and undo, unchanged and invalid pastes, and IPTC save/backup/readback on temporary JPEG copies. Menu routing and editor dismissal require a separate UI check with an isolated candidate, never the daily app or original photos.

`MetadataUnifiedBatchTests` covers ordered recipes, recipient-only timezone completion, IPTC-only timezone skips, temporary parameters versus explicit updates, legacy v1/corrupt storage protection, and frozen all-photo scope including unselected photos and undo. An isolated app checks preset parameters and sidebar save/dismissal. Date fallback and timezone policies are Mac-local companion data; legacy v1 export refuses these extra policies to avoid silent loss.

Default-date regression checks all ten recipients, IPTC date/time splitting, one-time migration of unchanged defaults in all seven languages, and preservation of renamed, edited, deleted presets and local timezone policies. Failed migration leaves its completion flag unset. `MetadataFileTimeSaveTests` continues to check file-time saves and readback on copies.

`RenameTests` covers skipping only the affected rule by default, explicitly keeping the original name, legacy settings and optional-policy round trips, paired files, read failures and conflicts, plus counter advancement under both policies. `SettingsTrackRenameTests` checks ordering, filtering and workspace integration.


### Imagetool temporary workspace regression

Run `swift test --package-path Packages/Imagetool` for temporary placement, partial initialization rollback, operation errors and cancellation, last-owner cleanup, live-work protection, stale-work recovery, symlink boundaries, and photo/XMP writes and backups. `WorkDirectory` uses a dedicated system temporary subdirectory, 0700 directories, 0600 ownership locks and `flock`. A root lock serializes creation/recovery; close-on-exec descriptors prevent ExifTool children from extending ownership. Explicit cleanup is idempotent; do not end a Sandbox while another copy is still using it.

Verify actual permissions separately with an isolated App Sandbox process using only user-selected file read/write access and the XMP related-item declaration. Select a test photo through the system picker, then check photo reads/writes, existing and newly created XMP files, coordinated backups, and readback after cleanup. Source fixtures must remain unchanged. Two processes sharing the same container must preserve live work and recover abandoned work after one is killed. Unsandboxed package tests do not replace this check; production entitlements need no expansion. Keep machine paths, full logs, probes and copies in private validation storage.

## Natural Earth 5.1.1

Ordinary builds use the bundled data directly. To regenerate it, use Python 3 with pyshp 2.3.1 and Shapely 2.1.2 and run `python3 scripts/build-offline-regions.py ne_10m_admin_1_states_provinces.zip` ([Admin 1, 10m](https://naciscdn.org/naturalearth/10m/cultural/ne_10m_admin_1_states_provinces.zip)) → `Sources/PhotoTrail/OfflineRegions.bin`.
