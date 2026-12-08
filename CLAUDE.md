# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Building and Testing

Build and test only through Xcode — there is no CLI build script.

- **Build**: `Cmd+B` — must succeed with zero errors before committing.
- **Test**: `Cmd+U` — all tests must pass.
- **Run**: `Cmd+R` — simulator or device.

### Command line (agents): always through `buildq`

This Mac is shared by other repos, agent sessions and the self-hosted Noctiluca CI runner. Every local `xcodebuild` goes through `buildq`, the machine-wide build/test queue (crewmates `scripts/buildq.sh`, installed at `~/.local/bin/buildq`):

- Build (light, up to 2 at once): `buildq --light --label home -- xcodebuild -project Home.xcodeproj -scheme Home -destination 'generic/platform=iOS Simulator' build`
- Tests (heavy, run alone): `buildq --label home -- xcodebuild -project Home.xcodeproj -scheme Home -destination 'platform=iOS Simulator,id=<udid>' -testLanguage en test -only-testing:HomeTests/<Suite>`
- `buildq status` shows who holds the queue. Exit 75 means the job waited `BUILDQ_TIMEOUT` (45 min) and never ran: report it, don't bypass the queue.
- `xcodebuild test` can hang after printing its results on this Mac, and it holds the heavy lock until it exits. Once the result line appears, kill your own `xcodebuild`. Never kill processes you didn't start.
- `-testLanguage en`: the Mac runs in Spanish, and `es` is a known region, so tests asserting English strings fail without it.
- GitHub Actions CI runs on hosted runners and is not queued.

## Local Configuration

`Config.xcconfig` (git-ignored) must exist at the repo root with:

```
SUPABASE_URL = https://...
SUPABASE_ANON_KEY = eyJ...
```

These are injected into `Info.plist` at build time and read by `SupabaseConfig`. The app will `fatalError` at launch if either key is missing.

Apply Supabase schema migrations with:

```
supabase db push
```

Migrations live in `supabase/migrations/`.

---

## Swift 6 Strict Concurrency

**This project targets Swift 6 with full strict concurrency. Never regress to Swift 5.**

| Setting | Value |
|---|---|
| `SWIFT_VERSION` | `6.0` |
| `SWIFT_DEFAULT_ACTOR_ISOLATION` | `MainActor` |

### Rules

- All new code must compile clean — zero concurrency errors, zero data-race warnings.
- `@MainActor` is the default isolation for every type. Only mark `nonisolated` or `actor` when there is a clear reason.
- Never use `@unchecked Sendable`, `nonisolated(unsafe)`, or `@preconcurrency` without a documented safety invariant in the same file.
- Prefer `async/await` over `DispatchQueue`, `OperationQueue`, or `Timer` for new code.
- `Task { }` inherits caller isolation (`@MainActor` by default). Use `Task { @concurrent in ... }` + `await MainActor.run { }` when the work does not need the main actor.
- No `Task.detached` without a written reason.

### Migration debt — forbidden in new code

- `DispatchQueue.main.async` → `await MainActor.run { }` or `@MainActor func`
- `DispatchQueue.global().async` → `Task { @concurrent in ... }`
- Bare `Thread` APIs

---

## Architecture

### Data layer — `SupabaseStore`

`SupabaseStore` (`@Observable`, `final class`) is the in-memory facade the UI binds to. It owns a `SupabaseClient`, a `LocalStore`, and a `SyncEngine`, and exposes typed arrays for every entity:

```
pets, veterinarians, appointments, clinicalEntries,
events, files, householdTasks, customSections,
stockProducts, meals, mealProducts
```

**The app is offline-first. The durable source of truth is on-device SQLite (`LocalStore`), not Supabase.** Supabase is an eventually-consistent replica.

- `SupabaseStore` arrays are **hydrated from `LocalStore`**, not the network. Launch path is network-free.
- Mutations are **optimistic and transactional**: write the entity row + an outbox op in one `LocalStore` transaction, then update the in-memory array. Do not call Supabase directly from mutations — enqueue to the outbox.
- `SyncEngine` (`actor`) drains the outbox (push) and pulls changed rows (cursor-based), reconciling **last-write-wins by `updated_at`**. Deletes are **soft** (`deleted_at` tombstones).
- `Reachability` (`NWPathMonitor`) triggers `SyncEngine.sync` + re-hydrate on reconnect.
- `RemoteGateway` protocol isolates Supabase so sync is unit-testable offline (`HomeTests/Sync/`, `HomeTests/Persistence/`).

Persistence and sync live in `Home/Shared/Persistence/` and `Home/Shared/Sync/`. SQLite access is confined to the `SQLiteDatabase` / `LocalStore` actors. All ten non-file entities sync; binary files go directly to Supabase Storage.

Binary files are stored in the `pet-files` Supabase Storage bucket. `storagePath` is `<petId>/<fileId>.<ext>`.

`SupabaseStore` is created once in `ContentView` and injected via `.environment(store)` so every view in the hierarchy accesses it with `@Environment(SupabaseStore.self)`.

### App entry point

```
HomeApp → ContentView (creates SupabaseStore, calls loadAll(), injects via .environment)
        → loading/error gate
        → MainTabView (3 tabs: Home, Menu, Search)
```

### Tasks — unified timeline

`TasksView` (reached via Menu → Tasks) displays `store.homeTimeline`, a computed property on `SupabaseStore` that merges upcoming `Appointment` entries and all `HouseholdTask` entries into `[HomeItem]`, sorted by due date.

`HomeItem` is an enum (`case appointment(Appointment, Pet)`, `case task(HouseholdTask)`) — add new timeline entry types here.

Task actions (mark done, snooze, delete, add to calendar) are handled in `TasksView` helper methods.

### Pets — per-pet detail

`PetsView` (reached from the Menu hub tile, `MenuHubView` → `HubDestination.pets`) → `PetDetailView` (tabbed: Vet, Appointments, Clinical History, Events, Files).

Each tab reads filtered data from `SupabaseStore` via `appointments(for:)`, `clinicalEntries(for:)`, etc.

`ExtractionService` calls the Claude API to parse vet documents into structured `ClinicalEntry` data.

### Household tasks — sections

`HouseholdTask` has an optional `sectionId`. Sections are either predefined (`TaskSection.Predefined` enum, key-valued) or custom (`TaskSection`, stored in Supabase `task_sections` table).

`HouseholdTask.section` (`TaskSection.Predefined`, key-valued) selects a predefined section; `sectionId` points at a custom `TaskSection`. `TaskSectionPicker` → `AddCustomSectionSheet` is the flow launched from `HouseholdTaskSheet`.

---

## Code Style

- No third-party dependencies except the Supabase Swift SDK.
- API keys in `Config.xcconfig` and Keychain only — never hardcode.
- Each Swift file has one primary type.
- No comments unless the WHY is non-obvious.
- No `@discardableResult` on new functions except where the caller pattern clearly warrants it.
- Accessibility: all icon-only buttons need `.accessibilityLabel`. Decorative images need `.accessibilityHidden(true)`.
- Use `.tint` (not `.accent` or `Color.accentColor`) for `foregroundStyle` referencing the app tint.
- Use `.clipShape(.rect(cornerRadius:))` not `clipShape(RoundedRectangle(cornerRadius:))`.
- Colors come from `Palette` (`Home/Shared/Theme/Palette.swift`): feature fills (`tasks`, `shopping`, `meals`, `pets`, `stock`), `canvasTop`/`canvasMid`/`canvasBottom` (gradient stops), `canvas` (flat fallback only — screens get their background via `.gradientCanvas()`, not `Palette.canvas` directly), `surface` (85% translucent), `accent`, `accentSoft`, `onAccent`. No `.regularMaterial` / glass surfaces; semantic system colors (red/green/orange) only for status and swipe actions.
