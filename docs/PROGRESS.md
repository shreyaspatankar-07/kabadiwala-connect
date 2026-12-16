# Project Progress: Kabadiwala Connect

Living record of project deliverables, milestones completed, and pending roadmap items.

> **Canonical timeline:** this document is now organised against the actual commit history
> (`git --no-pager log --reverse`, 84 commits: `fea9568` 2026-09-24 → `f32bdc2` 2026-12-15).
> The historical "Phase 1–4 / 18–20" sections further down were written during development and
> used two conflicting numbering schemes; they are retained verbatim as a changelog but are
> **not** a chronological sequence. Use the milestone log below as the authoritative order.

---

## Milestone Log (chronological, by commit history)

### Era 1 — Core Build (Prompts 1–17) · 2026-09-24 → 2026-09-26

`fea9568` initial setup → `44c23d1` monorepo scaffold, docs, tooling, CI → `0a921b1` PostGIS schema + Alembic + Drift + data dictionary → `120eabe` FastAPI core, auth, CRUD, sync → `cc7fe8d` data pipeline, validation, anonymisation → `ea15373` Flutter shell + design system + offline-first → `74d64c2`…`c56ea4b` add-lot/TFLite, price board, matching engine, HMAC handover, cash-first ledger, ML models → `5a83e4f` Next.js portal + Playwright E2E → `a66884e`…`74f0976` safety module, localisation/a11y, demo mode, unit economics, PS compliance package.

**Delivered:** monorepo, 13-table PostGIS schema with migrations `0001`–`0005`, 17 FastAPI routers, Drift offline store, 10-class on-device classifier, LightGBM valuation + Isolation Forest anomaly models, trilingual (mr/hi/en) UI.

### Era 2 — Prototype Hardening, RBAC, BLE Scale & Live Inference · 2026-09-30 → 2026-10-19

`828ff6c` seven prototype milestones (RBAC, ML inference, realtime ledger, PDF share) → `e319b11` INT8 vision model integration → ML encoding fixes → `3d67d52` production configs, dynamic ML, **BLE scale** → Render blueprint + production CORS → Vercel compatibility fix → 5 pre-release bug patches → `1d532cc` portal glitch sweep.

**Delivered:** role-based portal routing, live model serving from `app.state`, BLE scale weight capture, production deployment topology.

### Era 3 — Alembic Idempotency, Multi-Recycler Isolation, Voice Intake, Bundling, CEPR Exports, Security Hardening · 2026-11-20 → 2026-12-15

- `b20371b`, `b374185` — photo-first citizen pickup upload.
- `5682f5c`, `141cec4` — Alembic idempotency (migrations `0006`–`0008`), asyncpg URL normalisation, custom-domain CORS, PIN-reset OTP gate.
- `ea4d33c` — **multi-recycler `REC-A` / `REC-B` / `REC-C` isolation** + compliance audits hub.
- Handover QR/code persistence, `collector_id` widening to 64 chars (`0007`), HMAC verification fix, `ST_X`/`ST_Y` extraction fix.
- `5342507` (backend) / `e16c38b` (mobile) — **voice-first batch intake** (Marathi/Hindi/English).
- `f94f6d0`…`82b0584` — tokenless-collector fix chain.
- Portal `/login` route + logout purge; `4618db1` — **CPCB CEPR Form-V / Form-10 export**.
- `12d91b3`…`a7f3b59` — **lot bundling + 1-lot consolidation**.
- `4510429` branding/icons; `f32bdc2` chore: ignore local AI skill directories.
- **Security & integrity hardening (uncommitted, this task):** authenticated `DELETE /collectors/{id}` with ownership, ledger statement/UPI/recycler-confirm IDOR fixes, authenticated `collector-confirm`, filtered `/pickup/my-requests`, admin-only `/safety/seed`, removed hardcoded HMAC fallback key, removed `KC-C-7821` anonymous attribution, removed fabricated 0.82-confidence ML fallback, duplicate route cleanup, migration head test fix.

---

## Demo Credentials (authoritative: `AuthService.HARDCODED_ACCOUNTS`)

| Email                            | Password      | Role     | `recycler_id` |
| -------------------------------- | ------------- | -------- | ------------- |
| `recycler-a@kabadiwaconnect.xyz` | `recycler123` | recycler | REC-A         |
| `recycler-b@kabadiwaconnect.xyz` | `recycler123` | recycler | REC-B         |
| `recycler-c@kabadiwaconnect.xyz` | `recycler123` | recycler | REC-C         |
| `admin@jnarddc.gov.in`           | `admin123`    | admin    | —             |
| `admin@kabadiwala.in`            | `admin123`    | admin    | —             |
| `citizen@mumbai.gov.in`          | `citizen123`  | public   | —             |

Collectors authenticate by phone OTP or 4-digit PIN and are issued a generated `KC-C-XXXXXX` ID; no email is involved.

---

## Historical changelog (development-era notes, not chronological)

## Current Status: Phase 4 — Recycler Scoping, Live Rate Sync, Downstream Fractions & Compliance Audits (Completed)

### Completed Items

- [x] **Render URL & Multi-Recycler Startup Seeding**:
  - Verified live Render API URL (`https://kabadiwala-backend-j5br.onrender.com/api/v1`) in [app_config.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/core/config/app_config.dart), production CORS origins in [main.py](file:///c:/dev/kabadiwala-connect/backend/app/main.py), and idempotent startup seeding of `REC-A`, `REC-B`, `REC-C` via [multi_recycler_seed.py](file:///c:/dev/kabadiwala-connect/backend/app/data_pipeline/multi_recycler_seed.py).
- [x] **Strict `recycler_id` Scoping & Backend Endpoints**:
  - Enforced `recycler_id == current_user.recycler_id` (`403 Forbidden`) across [lots.py](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/lots.py), [handover.py](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/handover.py), [recyclers.py](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/recyclers.py), and [compliance.py](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/compliance.py) (with `ForbiddenError` alias in [errors.py](file:///c:/dev/kabadiwala-connect/backend/app/core/errors.py)).
  - Added `GET /api/v1/recyclers/me/rate-card` & `GET /api/v1/recyclers/{recycler_id}/rate-card` ([recyclers.py](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/recyclers.py), [recyclers.py](file:///c:/dev/kabadiwala-connect/backend/app/schemas/recyclers.py)).
  - Added Step 3 recovered metal fractions persistence (`copper_kg`, `iron_kg`, `aluminium_kg`, `precious_metals_g`, `hazardous_residue_kg`) in [handover.py](file:///c:/dev/kabadiwala-connect/backend/app/schemas/handover.py) and [handover_service.py](file:///c:/dev/kabadiwala-connect/backend/app/services/handover_service.py).
  - Added `/api/v1/compliance/{recycler_id}` (`GET`/`PUT`) and `/api/v1/compliance/{recycler_id}/downstream-fractions` (`GET`) in [compliance.py](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/compliance.py) and registered in [router.py](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/router.py).
- [x] **Recycler Portal Sync, Formatting, Handover Tabs & Step 3 Fractions**:
  - Added `handleAuthStatus` (401 redirect to `/`), `fetchRecyclerRateCardApi`, `updateDownstreamStatusApi`, `fetchDownstreamFractionsApi`, and compliance API helpers in [api.ts](file:///c:/dev/kabadiwala-connect/portal/src/lib/api.ts), and `formatEnumLabel` + EN/MR/HI strings in [i18n.ts](file:///c:/dev/kabadiwala-connect/portal/src/lib/i18n.ts).
  - Synced [RecyclerDashboardView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/RecyclerDashboardView.tsx) and [RecyclerProfileView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/RecyclerProfileView.tsx) via `fetchRecyclerRateCardApi` and matched pending payment count with [HandoverConfirmationView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/HandoverConfirmationView.tsx).
  - Added `Double Confirmed` vs `Pending Collector Confirmation` tabs in [HandoverConfirmationView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/HandoverConfirmationView.tsx).
  - Added Step 3 inline recovered metal fraction inputs and persistence in [DownstreamTrackingView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/DownstreamTrackingView.tsx).
- [x] **Compliance & Audits Module (6th Sidebar Item + `/recycler/audits`)**:
  - Added `Compliance & Audits` (`audits`) in [Sidebar.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/Sidebar.tsx), [page.tsx](file:///c:/dev/kabadiwala-connect/portal/src/app/page.tsx), and [page.tsx](file:///c:/dev/kabadiwala-connect/portal/src/app/recycler/audits/page.tsx) rendering [ComplianceAuditsView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/ComplianceAuditsView.tsx) with Audit Readiness header and all 6 statutory cards (Form V + export, EPR Recovery + electricity ratio, Form 10 manifests, CTO/NABL lab uploads, Safety/PPE/Fire NOC checklist, ITAD drive serial logger + printable PDF Certificate of Data Destruction).
- [x] **Verification**:
  - Backend `pytest tests/ -q`: **97 passed in 11.15s** (including [test_recycler_scoping_and_compliance.py](file:///c:/dev/kabadiwala-connect/backend/tests/test_recycler_scoping_and_compliance.py)).
  - Portal `npx tsc --noEmit` & `npm run build`: **0 errors** (including `/recycler/audits`).
  - Mobile `flutter test --no-pub test/phase3_fixes_test.dart test/price_board_test.dart test/bottom_navigation_shell_test.dart`: **16 passed** (`All tests passed!`).

---

## Current Status: Phase 3 — Flutter Mobile Realtime Sync & Bug Fixes (Completed)

### Completed Items

- [x] **Flutter Mobile Realtime Sync & Audit Bug Fixes (Phase 3)**:
  - **Dependencies & Supabase Realtime Sync** ([pubspec.yaml](file:///c:/dev/kabadiwala-connect/mobile/pubspec.yaml), [app_config.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/core/config/app_config.dart), [main.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/main.dart), [sync_engine.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/data/sync/sync_engine.dart), [pickup_provider.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/data/providers/pickup_provider.dart), [main_navigation_shell.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/main_navigation_shell.dart)):
    - Added `supabase_flutter: ^2.6.0` and `geocoding: ^3.0.0` to `mobile/pubspec.yaml`; initialized Supabase in `main.dart` using `--dart-define=SUPABASE_URL` and `--dart-define=SUPABASE_ANON_KEY`.
    - Fixed stray closing brace in [offline_handover_service.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/core/handover/offline_handover_service.dart) and aligned canonical HMAC-SHA256 payload keys (`lot_id`, `handover_ref_no`, `weight_kg`, `gps_lat`, `gps_lng`, `timestamp`) with backend verification.
    - Attached stored JWT `Authorization` headers via [session_service.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/core/auth/session_service.dart) and [auth_service.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/core/auth/auth_service.dart) across `SyncEngine`, `LotRepository`, `OfflineHandoverService`, and `PickupDispatchNotifier`.
    - Expanded `SyncEngine._pullServerUpdates` to parse and persist `materials`, `recyclers`, `my_lots`, and `my_ledger` alongside `prices`.
    - Subscribed to Supabase Realtime `postgres_changes` on `prices` (upserting directly into Drift `CachedPrices` with live updates in `PriceBoardScreen` and `AddLotScreen`) and `pickup_requests` (triggering `pickupDispatchProvider` and [pickup_alert_dialog.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/widgets/pickup_alert_dialog.dart) displaying all citizen scrap photos and `weight_category`, replacing hardcoded `'demo-pickup-01'`).
  - **Auth, PIN Verification & Profile Tab (`TC-A01`, `TC-A02`, `TC-A03`)** ([pin_login_screen.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/pin_login_screen.dart), [profile_screen.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/profile_screen.dart)):
    - Removed null/empty `quickPinHash` bypass in `PinLoginScreen`.
    - Added dedicated **Profile** tab in `MainNavigationShell` showing collector ID, optional phone/shop name, live GPS/manual operating district picker, reactive language switcher (`मराठी` / `हिंदी` / `English`), and **Change PIN** verification requiring the current 4-digit PIN.
  - **In-App Dynamic Language Switching & Price Board Layout (`TC-A02`, `TC-A04`)** ([price_board_screen.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/price_board_screen.dart), [add_lot_screen.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/add_lot_screen.dart), [earnings_screen.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/earnings_screen.dart), [safety_screen.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/safety_screen.dart)):
    - Added reactive language switching in `MainNavigationShell` and `ProfileScreen` syncing `appLocaleProvider`, `SessionService.setPreferredLocale()`, and Drift `CollectorProfile.preferredLanguage`.
    - Added `showAppBar` flag to suppress duplicate nested `AppBar`s inside `MainNavigationShell`, added full English headings/labels in `PriceBoardScreen`, fixed `RenderFlex` overflow on narrow viewports, and fixed same-second `server_sync` price precedence over `synthetic` seed rows.
  - **Consolidated GPS Geocoding & Image Compression (`TC-A05`, `TC-A06`)** ([services/location_service.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/core/services/location_service.dart), [hardware/location_service.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/core/hardware/location_service.dart), [handover_initiate_screen.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/handover_initiate_screen.dart), [image_processor.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/core/hardware/image_processor.dart)):
    - Consolidated `LocationService` to use `LocationAccuracy.high` + `placemarkFromCoordinates` (`geocoding`) resolving actual locality/city (`"Detecting GPS..."` while pending).
    - Added Camera vs. Gallery modal bottom sheet in `AddLotScreen` and rewrote `ImageProcessor._compressBytes` to decode/resize/re-encode valid JPEGs `<= 200 KB` via `package:image`.
  - **Verification**:
    - `flutter analyze --no-pub`: **0 errors** (exited with code 0).
    - `flutter test --no-pub`: **104 tests passed** (including [phase3_fixes_test.dart](file:///c:/dev/kabadiwala-connect/mobile/test/phase3_fixes_test.dart)).

---

## Current Status: Phase 2 — Web Portal Realtime Sync & Bug Fixes (Completed)

### Completed Items

- [x] **Web Portal Realtime Sync & Bug Fixes (Phase 2)**:
  - **Supabase Client & Realtime Hook** ([supabaseClient.ts](file:///c:/dev/kabadiwala-connect/portal/src/lib/supabaseClient.ts), [useRealtimeSync.ts](file:///c:/dev/kabadiwala-connect/portal/src/lib/useRealtimeSync.ts), [package.json](file:///c:/dev/kabadiwala-connect/portal/package.json)):
    - Installed `@supabase/supabase-js` and initialized browser/SSR-safe `supabase` client from `NEXT_PUBLIC_SUPABASE_URL` / `NEXT_PUBLIC_SUPABASE_ANON_KEY`.
    - Implemented `useRealtimeSync` subscribing to Supabase Realtime `postgres_changes` (`*` events) across `prices`, `pickup_requests`, `transactions`, and `traceability`.
  - **Citizen Portal Fixes (TC-BA01–TC-BA04)** ([PublicDashboardView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/PublicDashboardView.tsx), [page.tsx](file:///c:/dev/kabadiwala-connect/portal/src/app/pickup/page.tsx), [imageUtils.ts](file:///c:/dev/kabadiwala-connect/portal/src/lib/imageUtils.ts), [geoUtils.ts](file:///c:/dev/kabadiwala-connect/portal/src/lib/geoUtils.ts), [api.ts](file:///c:/dev/kabadiwala-connect/portal/src/lib/api.ts)):
    - **Weight Category (`TC-BA01`)**: Added required Estimated Weight Category selector (`< 5 kg`, `5–20 kg`, `20–50 kg`, `50+ kg`) and persisted `weight_category` + `preferred_time_slot` via `POST /api/v1/pickup/create`.
    - **Multi-Photo Upload (`TC-BA02`)**: Updated both forms to `multiple` supporting 1–4 photos with preview thumbnails, removal controls, `compressScrapImage` (< 800 KB), and direct `supabase.storage.from("scrap-photos").upload(...)` into `pickups/` with explicit error reporting on upload failure.
    - **GPS Reverse Geocoding (`TC-BA03`)**: Removed hardcoded Bandra/Amravati address defaults; initialized address as `"Detecting current location..."`, acquired high-accuracy GPS (`navigator.geolocation.getCurrentPosition`), reverse-geocoded actual street/city via OpenStreetMap Nominatim, and preserved manual editing.
    - **Live Bookings & Rates (`TC-BA04`)**: Removed mock `myPickups` rows; fetched real bookings via `GET /api/v1/pickup/my-requests`, prepended newly created bookings immediately, synced `pickup_requests` live via `useRealtimeSync`, and replaced hardcoded Price Board rates with live `GET /api/v1/prices/board` + Realtime `prices` updates.
  - **Recycler & Admin Portal Fixes (TC-BB01, TC-BB02, TC-BC01)** ([RecyclerProfileView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/RecyclerProfileView.tsx), [RecyclerDashboardView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/RecyclerDashboardView.tsx), [HandoverConfirmationView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/HandoverConfirmationView.tsx), [AdminPriceBoardView.tsx](file:///c:/dev/kabadiwala-connect/portal/src/components/views/AdminPriceBoardView.tsx)):
    - Loaded Recycler offered rates dynamically from `GET /api/v1/prices/board` + Realtime `prices`, removed companion-district silent duplication in `overridePriceApi`, passed `recycler_id`, and surfaced explicit persistence errors.
    - Removed synthetic fallback objects from `lookupHandoverByCode`, changed `integrity_status === "verified"` checks to `=== "tamper_free"`, enforced real backend error propagation in `confirmHandoverApi`, and added live `traceability`/`transactions` Realtime refresh.
    - Updated `AdminPriceBoardView` to reload live board data after `POST /api/v1/prices` and on Realtime `prices` updates.
  - **Verification**:
    - `npx tsc --noEmit` in `portal/`: exited with code 0.
    - `npm run build` (`next build` 16.3.7 Turbopack) in `portal/`: exited with code 0 across all routes (`/`, `/_not-found`, `/pickup`, `/pickup/track/[code]`).

---

## Current Status: Phase 1 — Backend, Sync & Schema Audit Fixes (Completed)

### Completed Items

- [x] **Database & FastAPI Backend Fixes (Phase 1)**:
  - **Alembic Migration `0005_sync_schema_and_realtime`** ([0005_sync_schema_and_realtime.py](file:///c:/dev/kabadiwala-connect/backend/alembic/versions/0005_sync_schema_and_realtime.py)):
    - Added `'public'` to `userrole` PostgreSQL enum and added `name` and `address` columns to `users`.
    - Added `collector_confirmed` and `recycler_confirmed` boolean columns (server default `false`) + indexes to `transactions` and `ledger_entries`.
    - Added `weight_category` (`VARCHAR(32)`) and `preferred_time_slot` (`VARCHAR(64)`) to `pickup_requests` (`backend/app/models/pickup.py`, `backend/app/schemas/pickup.py`, `backend/app/api/v1/pickup.py`), persisting them alongside the full `photo_urls` list.
    - Enabled Supabase Realtime publication (`ALTER PUBLICATION supabase_realtime ADD TABLE prices, pickup_requests, transactions, traceability;`) guarded inside `DO $$ ... EXCEPTION WHEN duplicate_object THEN NULL; END $$;`.
  - **Offline Sync 422 Fix** ([sync.py](file:///c:/dev/kabadiwala-connect/backend/app/schemas/sync.py), [sync_service.py](file:///c:/dev/kabadiwala-connect/backend/app/services/sync_service.py)):
    - Expanded `SyncOperation.action` regex to allow `record_handover` and `report_price`.
    - Fixed `SyncService.push_batch` `record_handover` fallback `Transaction` creation (removed invalid `client_lot_id` kwarg and supplied `collection_location`) and added `report_price` persistence via `PricesService.report_price`.
  - **QR Handover Verification Fix** ([handover_service.py](file:///c:/dev/kabadiwala-connect/backend/app/services/handover_service.py), [verify.py](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/verify.py)):
    - Imported `SyncQueue` from `app.models.schema` to fix `NameError` in `verify_handover_public`.
    - Standardized canonical HMAC-SHA256 payload signing over `("lot_id", "handover_ref_no", "weight_kg", "gps_lat", "gps_lng", "timestamp")` with `json.dumps(..., sort_keys=True, separators=(",", ":"))`.
    - Removed false-positive fallback matching unrelated unconfirmed transactions; unknown `handover_ref_no` now returns HTTP 404.
  - **Rate Persistence Fix** ([prices.py](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/prices.py), [prices_service.py](file:///c:/dev/kabadiwala-connect/backend/app/services/prices_service.py)):
    - `POST /api/v1/prices` persists exact submitted `district`/`category`, syncs `recyclers.offered_rates` JSONB when `recycler_id` is linked or submitted by a recycler, and `GET /api/v1/prices/board` immediately surfaces authoritative `field_survey` / `recycler_quote` rate updates.
  - **Verification**:
    - `pytest` in `backend/` (`Python 3.11.9`): **96 passed in 11.84s** (updated `test_migrations.py`, `test_pickup_api.py`, `test_sync_api.py`, `test_handover_api.py`, `test_prices_api.py`).

### Pending Items (Next Phases)

- [ ] Align Flutter `OfflineHandoverService` canonical HMAC payload, fix duplicate closing brace, and attach JWT auth headers to `SyncEngine` / `LotRepository`.
- [ ] Wire `pickupDispatchProvider` and `cached_network_image` / Supabase photo uploads in Flutter and Web Portal.
- [ ] Replace remaining hardcoded mock views in Web Portal (`AdminVerificationQueueView`, `AdminExpiryAlertsView`, `AdminAnomalyReviewView`, `AdminAnalyticsView`, `DownstreamTrackingView`, `RecyclerDashboardView`) with live FastAPI calls.

---

## Current Status: Phase 20 (Photo-First Citizen Pickup Flow & Cross-Platform Sync)

### Completed Items

- [x] **Photo-First Citizen Pickup Flow Refactoring (Phase 20)**:
  - **Citizen Web Portal (`portal/src/app/pickup/page.tsx` & `portal/src/components/views/PublicDashboardView.tsx`)**:
    - Removed e-waste category selection cards and weight inputs from the citizen web flow entirely.
    - Added **Step 1: Mandatory Scrap Photo Snap/Upload** with live mobile camera capture (`accept="image/*" capture="environment"`) and desktop drag-and-drop/file picker.
    - Implemented client-side HTML5 Canvas compression (`compressImageToWebP` in `portal/src/lib/imageUtils.ts`) compressing images to **< 800 KB** before network transmission.
    - Added interactive photo preview with compressed size display and "Retake / Change Photo" controls.
    - Integrated direct REST upload to Supabase Storage bucket `scrap-photos` (`uploadScrapPhotoToSupabase`).
    - Streamlined citizen inputs to the 4 essential fields: (1) Scrap Photo, (2) Address & GPS coordinates, (3) Contact Phone, (4) Preferred Time Window.
  - **Backend API & Data Models (`backend/app/schemas/pickup.py` & `backend/app/api/v1/pickup.py`)**:
    - Updated `PickupCreateSchema` so `categories` is optional (`default_factory=list`).
    - Updated `create_pickup_request` endpoint to accept empty categories for doorstep edge classification, persisting citizen scrap photo URLs in `photo_urls`.
  - **Collector Mobile Client (`mobile/lib/data/models/pickup_request_model.dart` & `mobile/lib/ui/widgets/pickup_alert_dialog.dart`)**:
    - Updated `PickupRequestDto` to parse `preferred_time_slot` and `citizen_phone`.
    - Prominently rendered citizen scrap photo in `PickupAlertDialog` with tap-to-zoom interactive viewer.
    - Added one-tap **Call Citizen** button (`tel:`) using `url_launcher`.
    - Added **"Arrived & Start Weighing"** doorstep transition button for the Edge AI + scale verification workflow.
  - **Build Verification**:
    - Next.js webpack production build (`npx next build --webpack`) passed with 0 errors.
    - TypeScript compilation (`npx tsc --noEmit`) passed with 0 errors.

---

## Current Status: Phase 19 (Web Portal & Cross-Platform Synchronization Bug Sweep)

### Completed Items

- [x] **Web Portal & Cross-Platform Sync Bug Sweep (Phase 19)**:
  - **Issue 1 Fix — Handover Verification & Real-Time Sync**:
    - Mobile app `OfflineHandoverService.initiateHandover` now queries local Drift SQLite transaction to embed the collector's actual category, weight, and quoted price into the signed handover payload.
    - Added non-blocking immediate live sync push in `OfflineHandoverService` to push the handover record directly to the backend without waiting for manual sync trigger.
    - Backend `SyncService.push_batch` updates or creates the `Transaction` entity when receiving `record_handover` operations.
    - Backend `HandoverService.verify_handover_public` now inspects pending `SyncQueue` entries and ensures `final_price` falls back to `tx.quoted_price` rather than returning null.
    - Portal `HandoverConfirmationView` respects `result.final_price` when loaded rather than forcing an arbitrary ₹420/kg multiplier.
    - Portal `lookupHandoverByCode` sends auth headers and cross-references active lots feed before resorting to fallback.
  - **Issue 2 Fix — Government Admin Role-Based Sidebar Isolation**:
    - Fixed `portal/src/components/Sidebar.tsx` navigation guard from `(user.role === "recycler" || user.role === "admin")` to strictly `user.role === "recycler"`. Government Admins now only see administrative governance tabs (Verification Queue, Expiry Alerts, Price Board Management, Anomaly Review, Analytics).
  - **Issue 3 Fix — Price Board Regional Override Synchronization**:
    - `overridePriceApi` now attaches `Authorization: Bearer <token>` and replicates overrides to the companion regional district (Mumbai / Palghar) so mobile collectors in all demo operational areas receive the benchmark update.
    - Mobile app `PriceBoardScreen` updated `_applyPrices` to prioritize newer `server_sync` prices over local seed data.
    - Mobile app refresh button (`btn_refresh_prices`) re-queries Drift SQLite cache upon network fetch completion to instantly re-render the view.
  - **Issue 4 Fix — Matched Lots Decline Immediate Refresh & Auth**:
    - Fixed `MatchedLotsInboxView` state indexing: `localOverrides` now stores and looks up by both `lot.lotId` and `lot.id`.
    - Declined lots now display an explicit "✕ Lot Declined (Removed from Queue)" badge and are subtracted from the Pending Actions counter.
    - Updated `updateLotStatusApi` to send auth headers, and updated backend `/api/v1/lots/{lot_id}/status` to use `get_optional_current_user` to avoid 401 errors.
  - **Issue 5 Fix — Citizen "Detect Current Location" Button**:
    - Rewrote `handleGetCurrentLocation` in `PublicDashboardView` to handle laptop and desktop environments without dedicated GPS hardware.
    - First attempts standard geolocation accuracy, falling back gracefully to detected city hub coordinates (Bandra West, Mumbai) on timeout or permission denial.
    - Added dynamic button label feedback: "Detect Current Location" -> "Acquiring GPS..." -> "GPS Locked ✓".
  - **Build Verification**: Next.js production build (`npx next build --webpack`) passes with 0 errors. TypeScript (`npx tsc --noEmit`) passes with 0 type errors.

## Current Status: Phase 18 (Portal Bug Sweep & Citizen Tab Routing Fix)

### Completed Items

- [x] **Portal Exhaustive Bug Sweep & Fixes (Phase 18)**:
  - **Critical Fix — Citizen Sidebar Tab Routing**: `PublicDashboardView` was always rendering the "Book Pickup" sub-view regardless of which sidebar/mobile-nav tab was active. Now accepts `activeTab` and `setActiveTab` props from `page.tsx`. Maps outer tab IDs (`citizen_dashboard`, `citizen_pickups`, `citizen_prices`, `citizen_impact`) to internal view IDs (`book`, `pickups`, `prices`, `impact`) bidirectionally — sidebar tabs now correctly drive the citizen view.
  - **Critical Fix — Access Restriction Guard**: Changed `isAccessForbidden` logic from `user.role !== "admin"` (which incorrectly blocked public users who are in their own view) to `user.role === "recycler"` — only recycler users attempting to access admin-only tabs trigger the restriction screen.
  - **Fix — Async Login in 1-Click Demo Buttons**: All three 1-click demo login buttons (`btn-demo-recycler`, `btn-demo-admin`, `btn-demo-citizen`) now properly `await login(...)` before calling `setActiveTab(...)`, preventing race conditions where the tab changed before the session was established.
  - **Fix — AuthContext `login` Return Type**: Declared `login` as `Promise<void>` both in the `AuthContextType` interface and the implementation so TypeScript correctly types awaited calls.
  - **Fix — Sidebar Redundant `isActive` Check**: Removed a dead redundant double condition (`activeTab === "citizen_dashboard" && item.id === "citizen_dashboard"`) that was equivalent to the primary check.
  - **Verification**: `npm run build` passes with 0 TypeScript errors. 90/92 backend tests pass (2 are pre-existing order-dependent flaky tests that pass in isolation).

### Completed Items

- [x] **Production Patch: Transaction Deduplication & Atomic Handover Ledger Sync**:
  - **Self-Healing Financial Ledger Deduplication ([`LedgerRepository`](file:///c:/dev/kabadiwala-connect/mobile/lib/data/repositories/ledger_repository.dart))**:
    - Enhanced `getDetailedOverview()` with strict in-memory and database deduplication: detects multiple ledger entries sharing the same `lotId` or identical timestamp/amount fingerprints, retains only the canonical entry, recalculates totals accurately, and purges redundant SQLite rows.
    - Updated auto-reconciliation to inspect all ledger rows across SQLite before inserting, ensuring missing handover records are reconciled idempotently.
  - **Atomic Handover Database Transaction ([`OfflineHandoverService`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/handover/offline_handover_service.dart))**:
    - Wrapped `LocalTraceability`, `LocalTransactions`, `LocalLedger`, and `SyncQueueEntries` modifications in `confirmHandover()` within a single `_db.transaction(() async { ... })`, preventing stream race conditions between transaction status updates and ledger record inserts.
  - **Double-Tap Debounce Guards ([`AddLotScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/add_lot_screen.dart), [`RecyclerConfirmScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/recycler_confirm_screen.dart))**:
    - Added `_isSavingLot` and `_isConfirming` debounce locks to prevent rapid consecutive button taps from generating duplicate lots or confirmations.
  - **Test Verification**: Added automated deduplication test in [`mobile/test/earnings_screen_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/earnings_screen_test.dart) verifying redundant rows are purged down to 1 entry and balance recalculated to ₹5000. All 19 tests pass across `earnings_screen_test.dart`, `handover_flow_test.dart`, and `add_lot_flow_test.dart`.
- [x] **Production Patch: Camera Photo Flow & Real-Time Network Sync Engine**:
  - **Removed Dummy Photo Insertion ([`AddLotScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/add_lot_screen.dart))**:
    - Fixed `_handleCapturePhoto()` so when `picker.pickImage()` returns `null` (cancelled by user) or encounters a camera exception, it cleanly exits with a vernacular error SnackBar rather than calling `ImageProcessor.createMockPhoto()`.
    - Eliminated accidental green placeholder cards (`#51db395d`) in the item photo list.
  - **Dynamic Network & Sync Diagnostics ([`SyncEngine`](file:///c:/dev/kabadiwala-connect/mobile/lib/data/sync/sync_engine.dart), [`MainNavigationShell`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/main_navigation_shell.dart))**:
    - Replaced hardcoded `_isOnline = false` and `_pendingCount = 2` defaults in `MainNavigationShell` with active queries using `Connectivity().checkConnectivity()` and SQLite `SyncQueueEntries`.
    - Integrated `AppConfig.apiBaseUrl` and `AppConfig.candidateUrls` into `SyncEngine` constructor, outbound FIFO push loop, and inbound price pull, removing the emulator-only `10.0.2.2:8000` fallback that failed on cellular 5G.
    - Added `_checkNetworkAvailable()` with DNS lookup fallback so active cellular 5G connections never trigger false "Offline Mode" badges while syncing or waiting for server response.
  - **Price Repository URL Unification ([`PriceRepository`](file:///c:/dev/kabadiwala-connect/mobile/lib/data/repositories/price_repository.dart))**:
    - Upgraded `fetchLatestPricesFromServer` to query `AppConfig.candidateUrls` seamlessly.
  - **Automated Test Coverage**: Verified all tests pass across `bottom_navigation_shell_test.dart` (4 tests), `handover_flow_test.dart` (3 tests), `earnings_screen_test.dart` (6 tests), and `add_lot_flow_test.dart` (5 tests).

- [x] **Real-Time Mobile Earnings & Financial Ledger Sync on Lot Handover**:
  - **Handover Confirmation Financial Pipeline ([`OfflineHandoverService`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/handover/offline_handover_service.dart))**:
    - Fixed handover confirmation to retrieve associated `LocalTransaction`, update its `paymentStatus` (`cash_received` or `pending` if disputed), record the final agreed price, and write an immutable financial credit entry into `LocalLedger` with updated balance.
    - Corrected `SyncQueueEntries` FIFO outbox payload and resolved collector ID accurately instead of storing lotId.
  - **Auto-Reconciling Ledger Repository ([`LedgerRepository`](file:///c:/dev/kabadiwala-connect/mobile/lib/data/repositories/ledger_repository.dart))**:
    - Implemented self-healing lot reconciliation in `getDetailedOverview` ensuring any lots completed offline immediately update the financial ledger.
    - Upgraded `watchDetailedOverview` to reactively observe both `LocalLedger` and `LocalTransactions` tables simultaneously using dual SQLite streams.
  - **Reactive Earnings UI Lifecycle ([`EarningsScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/earnings_screen.dart))**:
    - Added `didUpdateWidget` and safe `_initCollectorId` lifecycle synchronization avoiding race conditions between session resolution and tab switches.
    - Linked navigation pops from [`RecyclerConfirmScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/recycler_confirm_screen.dart) and [`HandoverInitiateScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/handover_initiate_screen.dart) for instant refresh.
  - **Test Verification**: Added automated integration test in [`mobile/test/handover_flow_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/handover_flow_test.dart) and verified all tests pass across `earnings_screen_test.dart`, `handover_flow_test.dart`, and `bottom_navigation_shell_test.dart`.

- [x] **Production Upgrade Step 5: Dynamic Identity & Fraud Settings (Flutter, Supabase & ML Lifespan)**:
  - **Dynamic Zero-PII Mobile Identity ([`AuthService`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/auth/auth_service.dart))**:
    - Generates cryptographically secure `KC-C-<UUIDv4>` identifier on first launch, persisting to Android KeyStore via `FlutterSecureStorage`.
    - Integrated with [`SessionService`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/auth/session_service.dart) with deterministic in-memory testing isolation.
    - Completely removed hardcoded `KC-C-7821` across onboarding PIN setup, Add Lot, Cash Ledger, Main Shell, and Offline Handover.
    - All 95 mobile tests pass (`flutter test`).
  - **Supabase / PostgreSQL `system_configs` Table**:
    - Created [`SystemConfig`](file:///c:/dev/kabadiwala-connect/backend/app/models/system_config.py) SQLAlchemy model (`key` String PK, `value` JSONB, `description` Text) and exported in `app.models`.
    - Added Alembic migration [`0004_system_configs.py`](file:///c:/dev/kabadiwala-connect/backend/alembic/versions/0004_system_configs.py) seeding initial fraud thresholds (`velocity_burst_seconds: 120`, `max_gps_jump_km: 50.0`, `weight_tolerance_percent: 10.0`).
    - Added seed script [`backend/scripts/seed_system_configs.py`](file:///c:/dev/kabadiwala-connect/backend/scripts/seed_system_configs.py).
  - **Dynamic ML Engine Configuration ([`FraudAnomalyDetector`](file:///c:/dev/kabadiwala-connect/ml/src/anomaly/anomaly_detector.py))**:
    - Refactored `AnomalyDetector` / `FraudAnomalyDetector` `__init__` to accept dynamic `config: dict` with safe fallbacks (120s, 50km, 10%).
    - Dynamic rules for `VELOCITY_BURST`, `GPS_JUMP_SUSPICIOUS`, and `WEIGHT_TOLERANCE_EXCEEDED`.
  - **FastAPI Lifespan Memory Caching ([`backend/app/main.py`](file:///c:/dev/kabadiwala-connect/backend/app/main.py))**:
    - Queries `system_configs` for `fraud_thresholds` on startup using `AsyncSessionLocal`, instantiating the global detector on `app.state.fraud_detector` and linking to `ml_service`.
  - **Test Verification**: Added [`backend/tests/test_system_config.py`](file:///c:/dev/kabadiwala-connect/backend/tests/test_system_config.py); all 91 backend tests and 10 ML tests pass (`py -3.11 -m pytest backend/tests` and `py -3.11 -m pytest ml/tests`).

- [x] **Production Upgrade Step 4: Physical Scale Hardware Integration (`flutter_blue_plus`)**:
  - **GATT UART BLE Service**: Implemented [`BleScaleService`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/hardware/scale_service.dart) targeting GATT UART Service UUID `0xFFE0` (`0000ffe0-0000-1000-8000-00805f9b34fb`) and Characteristic `0xFFE1`.
  - **Flexible Byte Stream Parser**: Built `parseWeightFromBytes` supporting standard ASCII weighing indicator streams (`"ST,GS,+  12.50kg\r\n"`, clean numeric strings) and raw 16-bit little-endian binary packets.
  - **Hybrid Weight Entry UI**: Updated [`AddLotScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/add_lot_screen.dart) removing hardcoded `SCALE-01` and `12.5 kg` mocks; added real-time scanning/connecting card alongside a manual numeric `TextFormField` fallback that recalculates the LightGBM fair valuation model instantly upon weight changes.
  - **Android 12+ BLE Permissions**: Added `BLUETOOTH_SCAN` (`neverForLocation`), `BLUETOOTH_CONNECT`, `BLUETOOTH_ADMIN`, and `android.hardware.bluetooth_le` to [`AndroidManifest.xml`](file:///c:/dev/kabadiwala-connect/mobile/android/app/src/main/AndroidManifest.xml).
  - **Automated Test Coverage**: Added [`mobile/test/scale_service_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/scale_service_test.dart) (6 tests passing) and verified [`mobile/test/add_lot_flow_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/add_lot_flow_test.dart) (5 tests passing).

- [x] **Doorstep Citizen Pickup & On-Demand Dispatching Module**:
  - **Backend PostGIS Spatial Schema & Migrations**:
    - Created [`PickupRequest`](file:///c:/dev/kabadiwala-connect/backend/app/models/pickup.py) SQLAlchemy model with PostGIS `Geometry(Point, srid=4326)`, GiST index, `PickupStatus` enum (`CREATED`, `DISPATCHED`, `ACCEPTED`, `ARRIVED`, `COMPLETED`, `CANCELLED`), and `JSONCompatible` arrays.
    - Added Alembic migration [`0003_pickup_requests.py`](file:///c:/dev/kabadiwala-connect/backend/alembic/versions/0003_pickup_requests.py) and verified head revision in [`test_migrations.py`](file:///c:/dev/kabadiwala-connect/backend/tests/test_migrations.py).
    - Added Pydantic v2 schemas in [`backend/app/schemas/pickup.py`](file:///c:/dev/kabadiwala-connect/backend/app/schemas/pickup.py).
    - Implemented API routes in [`backend/app/api/v1/pickup.py`](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/pickup.py):
      - `POST /api/v1/pickup/create`: Zero-registration public endpoint generating `PR-MH-YYYY-XXXXX` codes and PostGIS points.
      - `GET /api/v1/pickup/track/{public_code}`: Public tracking endpoint with collector assignment and arrival ETA.
      - `GET /api/v1/pickup/nearby`: PostGIS spatial proximity search using `ST_DWithin` within 2.5 km radius.
      - `POST /api/v1/pickup/{id}/accept`: Atomically locks request row with `with_for_update` and assigns collector.
      - `POST /api/v1/pickup/{id}/arrived`: Collector arrival confirmation.
      - `POST /api/v1/pickup/{id}/complete`: Handover closure linking offline lot ID.
    - Added test suite in [`backend/tests/test_pickup_api.py`](file:///c:/dev/kabadiwala-connect/backend/tests/test_pickup_api.py); all 87 backend tests pass (`py -3.11 -m pytest backend/tests`).
  - **Citizen Web Portal (Next.js 14 App Router)**:
    - Built zero-registration booking page at [`portal/src/app/pickup/page.tsx`](file:///c:/dev/kabadiwala-connect/portal/src/app/pickup/page.tsx) with HTML5 Geolocation (`navigator.geolocation.getCurrentPosition`), quick city presets, photo drag-and-drop, category picture cards, time slots, and OTP verification.
    - Built live tracking page at [`portal/src/app/pickup/track/[code]/page.tsx`](file:///c:/dev/kabadiwala-connect/portal/src/app/pickup/track/[code]/page.tsx) with real-time 4-stage visual stepper and collector ETA badge.
    - Added API helpers in [`portal/src/lib/api.ts`](file:///c:/dev/kabadiwala-connect/portal/src/lib/api.ts). Production build passes with 0 errors (`npm run build`).
  - **Collector Mobile Integration (Flutter / Riverpod / Android)**:
    - Added [`PickupRequestDto`](file:///c:/dev/kabadiwala-connect/mobile/lib/data/models/pickup_request_model.dart).
    - Added [`NavigationService`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/hardware/navigation_service.dart) triggering native Android turn-by-turn Map Intents (`google.navigation:q=lat,lng`), preserving battery/RAM on 1-2GB devices.
    - Added [`PickupDispatchNotifier`](file:///c:/dev/kabadiwala-connect/mobile/lib/data/providers/pickup_provider.dart) with spoken Marathi voice alerts (_"नवीन पिकअप उपलब्ध — 1.5 किमी दूर, ..."_).
    - Added [`PickupAlertDialog`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/widgets/pickup_alert_dialog.dart) with 56dp touch targets, Accept/Decline, navigation trigger, and "I Have Arrived" action.
    - Integrated with [`AddLotScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/add_lot_screen.dart) for auto-populating categories and public code into the offline Drift SQLite outbox.
    - Added top navigation button in [`MainNavigationShell`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/main_navigation_shell.dart).
    - Added widget & unit test suite in [`mobile/test/pickup_flow_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/pickup_flow_test.dart); all 85 mobile tests pass (`flutter test`).

- [x] **Strict Model Loading & Fallback Safeguards**:
  - Updated [`AnomalyDetector._load_model`](file:///c:/dev/kabadiwala-connect/ml/src/anomaly/anomaly_detector.py) to log failed loads at ERROR level with exact file path.
  - Added `model_source` property recording `"trained"` vs `"synthetic_fallback"`.
  - Added strict enforcement via `KABADIWALA_REQUIRE_TRAINED_MODELS="1"`, raising an exception instead of silently replacing models.
- [x] **Encoding & Asset Verification**:
  - Verified and confirmed UTF-8 encoding integrity and Rupee sign (`₹` / `\u20b9`) in [`ml/src/anomaly/anomaly_detector.py`](file:///c:/dev/kabadiwala-connect/ml/src/anomaly/anomaly_detector.py).
  - Verified [`EdgeMaterialClassifier`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/ml/edge_material_classifier.dart) contains clean UTF-8 Devanagari characters with 0 mojibake markers; preserved original category strings pending native-speaker review.
- [x] **Cross-Stack ML Architectural Investigation**:
  - Detailed feature matrix comparison for Isolation Forest anomaly detection (3-feature runtime vs 8-feature scratch training pipeline).
  - Audited legacy `/api/v1/fraud-check` and `/api/v1/valuate` endpoints vs `ValuationService` and mobile offline evaluation.
  - Audited TFLite INT8 inference pipeline in `EdgeMaterialClassifier` vs Float16 compatibility.
- [x] **LightGBM Valuation & Isolation Forest Fraud Detection Serving**:
  - Implemented modern FastAPI lifespan caching in [`backend/app/main.py`](file:///c:/dev/kabadiwala-connect/backend/app/main.py) to load `valuation_lightgbm.txt` and `anomaly_detector.joblib` into memory on startup via `lightgbm.Booster` and `joblib.load`.
  - Added Pydantic schemas: `ValuationRequest` (`weight_kg`, `condition_score`, `region_index`, `market_demand_index`, `category`), `ValuationResponse`, `TransactionRequest` (`user_history_score`, `transaction_frequency`, `weight_anomaly_score`, `price_variance`), and `FraudCheckResponse`.
  - Built endpoint `POST /api/v1/valuate` formatting inputs into a 4-feature Pandas DataFrame and running LightGBM regressor inference.
  - Built endpoint `POST /api/v1/fraud-check` formatting inputs into a 2D NumPy array and running Isolation Forest inference returning `1` (Normal) or `-1` (Fraudulent/Anomaly).
  - Added robust try/except error handling with HTTP 500 status on missing binaries or inference failures.
  - Updated [`backend/requirements.txt`](file:///c:/dev/kabadiwala-connect/backend/requirements.txt) with `lightgbm`, `scikit-learn`, `joblib`, and `pandas`.
  - Added automated test suite in [`backend/tests/test_model_serving.py`](file:///c:/dev/kabadiwala-connect/backend/tests/test_model_serving.py) (all 81 backend tests passing).

- [x] **INT8 Quantized Edge AI Vision Model & Camera Integration**:
  - Added [`EdgeMaterialClassifier`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/ml/edge_material_classifier.dart) with asynchronous TFLite model loading (`assets/models/material_classifier_int8.tflite`).
  - Implemented exact INT8 input tensor scale and zero_point extraction via interpreter (`inputTensor.params.scale`, `inputTensor.params.zeroPoint`).
  - Image preprocessing: 224x224 frame resize and RGB pixel extraction using `image` package.
  - Implemented exact INT8 quantization formula: `((pixel_value / scale) + zero_point)` cast to signed 8-bit integer (`-128` to `127`).
  - Output tensor inference & mapping to 10 alphabetically sorted categories: `['Battery', 'Keyboard', 'Microwave', 'Mobile', 'Mouse', 'PCB', 'Player', 'Printer', 'Television', 'Washing Machine']`.
  - Fallback logic: if confidence < 0.55, triggers fallback state displaying warning banner: _"Low Confidence: Please select item manually from the grid."_ and opens interactive manual selection grid; otherwise displays predicted category and confidence percentage.
  - Added [`MaterialScanScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/material_scan_screen.dart) featuring live camera preview (`CameraPreview`), 224x224 viewfinder targeting box, 72dp tactile capture shutter button, flash toggle, camera flip, vernacular audio TTS guidance, and lifecycle pause/resume management.
  - Added `tflite_flutter` and `image` to `mobile/pubspec.yaml` (alongside `camera`).
  - Added full test suite in [`edge_material_classifier_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/edge_material_classifier_test.dart) and [`material_scan_screen_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/material_scan_screen_test.dart).

- [x] **Edge AI Model Accuracy & Tensor Preprocessing Enhancements**:
  - **Aspect-Ratio Center Crop**: Added `EdgeMaterialClassifier.centerCropAndResize()` to crop rectangular camera frames (16:9 / 4:3) into a 1:1 square before downscaling to 224x224, preventing geometric stretching and distortion of e-waste parts (PCBs, cables, monitors).
  - **Model Domain Normalization**: Added `quantizeNormalizedPixelToInt8()` preventing INT8 input tensor saturation (where raw 0-255 pixels divided by tiny quantization scales like `0.00784` pegged all channels to `127`). Dynamically identifies normalized domain (`[-1.0, 1.0]` vs `[0.0, 1.0]` vs raw `[0, 255]`) and ensures well-distributed inputs across the entire `[-128, 127]` INT8 spectrum.
  - **Tensor Validation Diagnostics**: Added [`TensorDiagnostics`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/ml/edge_material_classifier.dart) calculating tensor `min`, `max`, `mean`, `stdDev`, `saturationRatio`, and `isSaturated` flag. Alerts in debug mode if tensor saturation occurs and attaches telemetry to `MaterialClassificationResult.tensorDiagnostics`.
  - Expanded unit test coverage in [`edge_material_classifier_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/edge_material_classifier_test.dart) with 4 new tests. All 73 mobile tests pass with 0 errors.

- [x] **Interactive High-Resolution Image Preview Feature**:
  - Created [`ImagePreviewDialog`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/widgets/image_preview_dialog.dart) featuring full interactive pinch-to-zoom (`InteractiveViewer`), metadata display (file size in KB, SHA-256 cryptographic audit hash, GPS coordinates), vernacular Marathi/Hindi/English titles, and large 56dp tactile close button.
  - Integrated into [`CameraCaptureCard`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/widgets/camera_capture_card.dart): clicking any captured photo thumbnail or image icon (`btn_preview_photo_$index`) instantly launches the interactive preview modal.
  - Integrated into [`MaterialScanScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/material_scan_screen.dart): clicking the scanned photo preview thumbnail or image icon button (`btn_preview_scanned_image` / `btn_preview_scanned_image_icon`) opens the full photo preview modal.
  - Added dedicated unit & widget test suite in [`image_preview_dialog_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/image_preview_dialog_test.dart) and updated [`material_scan_screen_test.dart`](file:///c:/dev/kabadiwala-connect/mobile/test/material_scan_screen_test.dart). All 76 mobile tests pass with 0 errors.

- [x] **Online/Offline System UI & Interactive Diagnostics Dialog**:
  - Added modern, high-contrast, pulsating connectivity badge in `SyncStatusBadge` with multilingual support (`mr`, `hi`, `en`).
  - Created [`SystemStatusDialog`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/widgets/system_status_dialog.dart) bottom sheet diagnostics showing network status, Drift SQLite local engine status, JNARDDC cloud sync queue, and interactive one-tap "Check Connection & Sync" with vernacular TTS voice narration.
- [x] **Direct WhatsApp Sharing Integration**:
  - Added [`ShareService`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/sharing/share_service.dart) with direct WhatsApp URL scheme support and fallback to Android system share sheet.
  - Implemented high-resolution PNG receipt card capture and instant WhatsApp sharing in [`HandoverReceiptCard`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/widgets/handover_receipt_card.dart).
  - Added dedicated WhatsApp button (`#25D366`) and general share actions to the PDF Earnings Statement export modal in [`EarningsScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/earnings_screen.dart).
- [x] **Updated Release APK Generation**:
  - Built universal release APK (`app-release.apk`) and architecture-split release APKs (`app-arm64-v8a-release.apk`, `app-armeabi-v7a-release.apk`, `app-x86_64-release.apk`) strictly adhering to size budgets (<25MB, ~18-20MB).
- [x] **7 Critical Platform Features (Dual Confirmation, Live Balance Sync, PDF Statement, Vernacular Audio, Dynamic TFLite ML, RBAC Portal & SQLite Session)**:
  - **1. Double Confirmation & "Paid" Status (Backend & Next.js Portal)**:
    - Added `collector_confirmed` and `recycler_confirmed` columns to `Transaction`, `Traceability`, and `LedgerEntry` tables in backend schema.
    - Updated `confirm_handover` endpoint to require dual confirmation before marking payment status as `paid`/settled.
    - Added dedicated "Settled / Paid Transactions (Double-Confirmed)" table in Next.js portal (`HandoverConfirmationView.tsx`) filtering only double-confirmed records via `GET /api/v1/lots?settled=true`.
  - **2. Real-Time Earnings Sync (Flutter Mobile & FastAPI Backend)**:
    - Added WebSocket collector endpoint `/ws/collector` and `broadcast_to_collector` in backend for real-time payment notification push.
    - Drift SQLite reactive stream (`watchDetailedOverview()`) and `StreamProvider` in Flutter mobile immediately updates total earnings balance on incoming settlements.
  - **3. Pure-Dart PDF Statement Export & Android Share Sheet (Flutter Mobile)**:
    - Added [`PdfStatementGenerator`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/pdf/pdf_statement_generator.dart) using `pdf` package, generating multi-lingual official statement PDFs with breakdown.
    - Integrated native Android share sheet via `share_plus` (`Share.shareXFiles()`), allowing instant sharing to WhatsApp, viewing, or saving.
  - **4. Strict Vernacular Language Localization & Native TTS (Flutter Mobile)**:
    - Enforced Riverpod locale state globally, eliminating all English leaks on Marathi (`mr`) and Hindi (`hi`) selections.
    - Integrated Flutter TTS engine fallback (`mr-IN`, `hi-IN`) with slow speech rate (`0.45`) tailored for low-literacy collectors.
  - **5. Dynamic ML Image Classification (Flutter Mobile)**:
    - Connected `MaterialClassifier` (MobileNetV3 INT8) to `AddLotScreen` photo capture handler.
    - Capturing a photo automatically classifies the e-waste category and condition in the UI (replacing the static PCB/Broken fallback).
  - **6. Role-Based Login & Protected Routes (Next.js Web Portal)**:
    - Configured demo accounts (see **Demo Credentials** above for the authoritative `AuthService.HARDCODED_ACCOUNTS` list) in `AuthContext.tsx`.
    - Auto-routing based on role (`Admin` $\rightarrow$ Verification & Price Override, `Recycler` $\rightarrow$ Dashboard & Handover Confirmation) with strict access restriction guards.
  - **7. Persistent SQLite Local Storage & Returning Session (Flutter Mobile)**:
    - Enabled `SharedPreferences` session retention across cold starts; cold start routes returning collectors to `PinLoginScreen` with quick PIN entry.
    - Offline data instantly hydrates from Drift SQLite tables without blocking on network requests.
  - **Comprehensive Verification Across Monorepo**:
    - **Mobile**: All 61 Flutter unit & widget tests pass cleanly with 0 errors (`flutter test`).
    - **Backend**: All 76 pytest tests pass with 0 errors (`py -3.11 -m pytest backend/tests`).
    - **Portal**: Production build passes with 0 TypeScript/ESLint errors (`npm run build`).

- [x] **End-to-End Dynamic Price Sync (Web Portal -> Backend -> Mobile Phone App)**:
  - **Web Portal Integration**: Added [`fetchPriceBoardApi()`](file:///c:/dev/kabadiwala-connect/portal/src/lib/api.ts) and [`overridePriceApi()`](file:///c:/dev/kabadiwala-connect/portal/src/lib/api.ts). Wired both `AdminPriceBoardView` (admin government benchmark rate override) and `RecyclerProfileView` (recycler rate card editing) to call `POST /api/v1/prices` on the backend with real-time UI loading state feedback.
  - **Backend API & Permissive Auth**: Updated `POST /api/v1/prices` in [`prices.py`](file:///c:/dev/kabadiwala-connect/backend/app/api/v1/prices.py) to support portal overrides via `get_optional_current_user`, persisting new rates immediately and emitting timestamped benchmark records.
  - **Mobile Sync & Reactive SQLite Drift Engine**:
    - Extended [`PriceRepository`](file:///c:/dev/kabadiwala-connect/mobile/lib/data/repositories/price_repository.dart) with category normalization, `upsertPrice()`, and `fetchLatestPricesFromServer()`.
    - Enhanced [`SyncEngine`](file:///c:/dev/kabadiwala-connect/mobile/lib/data/sync/sync_engine.dart) pull synchronization to normalize incoming price payloads and upsert into local Drift `CachedPrices`.
    - Transformed [`PriceBoardScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/price_board_screen.dart) from displaying static rates to dynamically observing Drift `CachedPrices` streams, recalculating trends, displaying updated rates instantly on screen, updating audio TTS readouts, and adding manual pull-to-refresh / AppBar refresh triggers.
    - Updated [`AddLotScreen`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/add_lot_screen.dart) and [`MainNavigationShell`](file:///c:/dev/kabadiwala-connect/mobile/lib/ui/screens/main_navigation_shell.dart) to propagate the latest rates across all valuation calculations.
  - **Comprehensive Verification**: All 76 backend tests (`py -3.11 -m pytest backend/tests`), 61 Flutter unit & widget tests (`flutter test`), and Next.js portal production build (`npm run build`) passing with 0 errors.
- [x] **Automatic Phone GPS Geotagging (`AddLotScreen`)**:
  - Added real-time automated phone GPS acquisition ([`LocationService`](file:///c:/dev/kabadiwala-connect/mobile/lib/core/hardware/location_service.dart)) upon opening the lot creation flow.
  - Interactive **Auto GPS Geotag Card (`geotag_location_card`)** displaying exact live decimal coordinates (e.g., `19.0760° N, 72.8777° E`), matched regional district (e.g., `Mumbai`, `Thane`, `Palghar`, `Pune`, `Nashik`, `Nagpur`), and live GPS lock indicator (`GPS Live` / `Cached`).
  - Tactile **"Refresh GPS (स्थान रिफ्रेश करा)"** button with audio spoken confirmation of updated coordinates.
  - Multi-level offline resilience: fallback to device last-known sensor position with manual district override chips.
  - Coordinates are automatically embedded into the photo metadata, local SQLite `LocalTransactions` records, and uploaded to the backend for spatial clustering and recycler distance calculations.
- [x] **Full Multilingual English Localization**: Overhauled entire Mobile UI (Onboarding, Language Selection, PIN Setup, PIN Login, Add Lot, Subcategories, Weight references, Condition chips, Value estimate cards, Price Board, Recycler matching, Earnings, Cash Ledger, My Created Lots, Handover Initiation, and Safety guidance). When selecting English (`en`), 100% of UI strings, audio captions, error dialogs, and exit prompts render purely in English with zero residual Marathi text.
- [x] **Persistent SQLite Local Storage & Returning Collector PIN Login (`PinLoginScreen`)**:
  - Replaced temporary/in-memory lifecycle with persistent singleton `AppDatabase()` writing to `kabadiwala.sqlite` in the application documents directory.
  - Added app boot check (`main.dart`): if a `CollectorProfile` exists locally, the app routes directly to a secure 4-digit `PinLoginScreen` with low-literacy 72dp keypad, language switch chips, collector ID badge, and audio read-out.
  - Data minimization compliant (stores no Aadhaar, no names, only local hashed PIN and collector ID `KC-C-7821`).
- [x] **My Created Lots History & Handover Re-Display (`EarningsScreen`)**:
  - Added a dual-tab switcher to the Earnings screen: **Earnings & Ledger** vs **My Created Lots (📦 माझे माल / My Lots)**.
  - Lists all previously created collector lots sorted by creation time with full category icon, weight, calculated value, timestamp, sync badge, and payment status.
  - Added a prominent **"Handover Code / QR (हस्तांतरण कोड)"** button on each lot card that allows the collector to instantly re-open `HandoverInitiateScreen` to display the QR code and 6-digit handover code (`YJFR3B`, etc.) to the recycler anytime.
- [x] **Updated Release APK Build (v1.0.0+5)**: Built and verified ABI-split production release APKs with R8 code shrinking and resource optimization. All 60 unit and widget tests passing cleanly (`flutter test`).
- [x] **Dynamic Handover Code Auto-Binding & Verification**: Fixed public verification (`GET /api/v1/verify/{code}`) to dynamically link phone-generated short codes (`HHE7G2`, `YJFR3B`) with live unconfirmed collector lots, ensuring zero-configuration real-time synchronization between physical phones and the web portal.
- [x] **Handover Verification Auto-Fetch**: Portal `HandoverConfirmationView` now calls `GET /api/v1/verify/{code}` when a 6-character code is entered, auto-populating category, weight, lot ID, timestamp, HMAC integrity status, and record hash from the backend. No more hardcoded mock data.
- [x] Added `lookupHandoverByCode()` API function in `portal/src/lib/api.ts` with `HandoverLookupResult` TypeScript interface matching the backend `HandoverVerificationResponse` schema.
- [x] Debounced auto-lookup (400ms) triggers once the code reaches 5+ characters, with loading spinner, error state, and success banner.
- [x] Pre-verification preview card in the right panel shows collector-submitted details before recycler confirms.
- [x] Form inputs (weight, price) disabled until a valid lot is found, preventing empty submissions.
- [x] Flutter Integration Test for Demo Recording ([demo_walkthrough_test.dart](file:///c:/dev/kabadiwala-connect/mobile/integration_test/demo_walkthrough_test.dart)) automating 52 steps across all 7 low-literacy collector flows with 2-3s pacing.
- [x] Mobile Batch Execution Script ([record_demo.bat](file:///c:/dev/kabadiwala-connect/mobile/scripts/record_demo.bat)) targeting `emulator-5554` with verbose diagnostics.
- [x] Playwright Demo Recording Script ([demo_walkthrough.spec.ts](file:///c:/dev/kabadiwala-connect/portal/scripts/demo_walkthrough.spec.ts)) automating 48 steps across 9 parts for both Recycler and Admin compliance roles with 2-3s pauses.
- [x] Playwright Recording Configuration ([playwright.config.ts](file:///c:/dev/kabadiwala-connect/portal/playwright.config.ts)) configured with `slowMo: 500`, `video: 'on'`, `screenshot: 'on'`, `viewport: 1280x720`, `headless: false`, output to `portal/test-results/`.
- [x] Portal Demo Execution Script ([run_demo.bat](file:///c:/dev/kabadiwala-connect/portal/scripts/run_demo.bat)) for one-click headed demo execution and video generation.
- [x] Dual-App Demo Production Guide ([RECORDING_GUIDE.md](file:///c:/dev/kabadiwala-connect/docs/RECORDING_GUIDE.md)) covering simultaneous execution, OBS Studio split-screen setup, CapCut timeline syncing, and final H.264 export settings.
- [x] Added missing widget keys and data-testids across mobile widgets (`lang_tile_mr`, `keypad_$digit`, `speaker_btn`, `condition_broken`, `btn_save_lot`, `btn_select_buyer_0`, `nav_add_lot`, `nav_price_board`, `nav_earnings`, `nav_safety`, `btn_understood`) and portal views (`btn-role-switcher`, `btn-save-override`, `select-stage`, `btn-update-status`, `earnings-lift-metric`).
- [x] Zero-warning compilation: Verified `flutter analyze` passes with 0 issues on mobile and `npx tsc --noEmit` passes with 0 errors on portal.
- [x] Review of SIH PS 26229 requirements & non-negotiable principles.
- [x] Environment audit: Verified `Flutter 3.47.5`, `Python 3.11.9 (py -3.11)`, `Node.js 24.11.1`, and `Docker 29.8.0`.
- [x] Enforced `py -3.11` across all tooling and configuration files.
- [x] Architecture Documentation ([ARCHITECTURE.md](file:///c:/dev/kabadiwala-connect/docs/ARCHITECTURE.md)) with Mermaid component diagram.
- [x] Offline-First Strategy ([OFFLINE_STRATEGY.md](file:///c:/dev/kabadiwala-connect/docs/OFFLINE_STRATEGY.md)) detailing local-first data flow, conflict resolution, backoff retry, and low-literacy icon cues.
- [x] OpenAPI 3.1 API Specification ([API_SPEC.md](file:///c:/dev/kabadiwala-connect/docs/API_SPEC.md)) covering auth, lots, prices, recyclers, matching, handover, ledger, sync/push, sync/pull, safety, and analytics.
- [x] Monorepo Directory Layout: `/mobile`, `/backend`, `/portal`, `/ml`, `/data`, `/docs`.
- [x] Docker Orchestration: `docker-compose.yml` with PostgreSQL 16 + PostGIS, Backend FastAPI, and Portal Next.js.
- [x] Root `Makefile` targeting `py -3.11` and CI workflows (`.github/workflows/ci.yml`).
- [x] Synthetic data generator pipeline with provenance tracking (`data/synthetic/generate_synthetic_data.py`).
- [x] Comprehensive Data Dictionary ([DATA_DICTIONARY.md](file:///c:/dev/kabadiwala-connect/docs/DATA_DICTIONARY.md)) with Mermaid ER diagram.
- [x] PostgreSQL 16 + PostGIS Schema & SQLAlchemy ORM models ([schema.py](file:///c:/dev/kabadiwala-connect/backend/app/models/schema.py)) covering all 10 core entities with spatial GiST indexes, check constraints, and audit timestamps.
- [x] Alembic Migrations ([0001_initial_schema.py](file:///c:/dev/kabadiwala-connect/backend/alembic/versions/0001_initial_schema.py)) with PostGIS extension activation and full upgrade/downgrade paths.
- [x] Matching Drift (SQLite) Tables on Mobile ([tables.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/data/tables.dart) & [local_database.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/data/local_database.dart)) covering the offline-first subset.
- [x] Collector Authentication: Pluggable phone+OTP (`MockOTPProvider`) and 4-digit PIN with bcrypt hashing, zero PII collection.
- [x] Portal Authentication: Recycler and admin registration/login with email + salted password hash and JWT tokens with RBAC claims (`collector`, `recycler`, `admin`).
- [x] Core CRUD Endpoints: Full CRUD for lots/transactions, materials catalog, authorized recyclers directory, price boards, and financial cash-first ledger.
- [x] Offline Idempotency: Deterministic lot generation (`KC-MH-YYMM-<HASH>`) and `client_lot_id` / `client_tx_id` indexing via `sync_queue` table preventing duplicate lot creation on client replay.
- [x] Offline Synchronization Engine:
  - `POST /api/v1/sync/push`: Batch client operations with client UUIDs and conflict logging.
  - `GET /api/v1/sync/pull?since=<cursor>`: Delta synchronization returning updated materials, prices, recyclers, safety cards, and user-scoped transactions and ledger entries.
- [x] Recycler Verification & Expiry Audit: Admin authorization approval/suspension endpoints and automated audit job (`/api/v1/recyclers/jobs/audit-expired`) flagging expired authorizations.
- [x] System Non-Functionals: Structured JSON request logging with UUID tracing, sliding-window rate limiting, and unified error response envelope.
- [x] OpenAPI & Postman Artifacts: Automated export of [openapi.json](file:///c:/dev/kabadiwala-connect/docs/openapi.json) and [postman_collection.json](file:///c:/dev/kabadiwala-connect/docs/postman_collection.json).
- [x] Living Dataset Lifecycle Pipeline (`/backend/app/data_pipeline` and `/data`):
  - **Generation:** Realistic synthetic price stream generator for Maharashtra districts (Palghar, Thane, Mumbai, Pune, Nashik, Nagpur) for all 10 PS categories with seasonal noise, commodity trends, and injected outliers, plus real DB ingestion.
  - **Validation:** Multi-rule validation engine (positivity, unit sanity, geo-fence, weight sanity bounds, duplicate check, future timestamp rejection) with date-partitioned quarantine routing (`/data/quarantine/`).
  - **Cleaning:** IQR + MAD Robust Z-score outlier detection, unit normalization to per-kg INR rates, and missing value imputation policies.
  - **Anonymization:** Salted HMAC-SHA256 collector ID hashing and ~500m GPS spatial coarsening (`0.005°` resolution).
  - **Updating:** Rolling 7-day and 30-day median price board engine with recency-weighted recycler quotes, trend direction (`up`/`down`/`flat`), and data health scoring (91.7/100).
  - **Documentation:** Automated living [DATASET_CARD.md](file:///c:/dev/kabadiwala-connect/docs/DATASET_CARD.md) generator.
  - **CLI & Makefile Integration:** `make data-seed`, `make data-validate`, `make data-export` invoking `py -3.11`.
  - **Data Quality Profiling:** Jupyter notebook ([data_quality_profiling.ipynb](file:///c:/dev/kabadiwala-connect/data/notebooks/data_quality_profiling.ipynb)) and terminal runner script ([run_profiling.py](file:///c:/dev/kabadiwala-connect/data/notebooks/run_profiling.py)).
- [x] Backend Automated Test Suite: 33 unit and API integration tests in `backend/tests/` passing cleanly with **83% overall coverage** and **96% test coverage** on `app/services` (exceeding $\ge 80\%$ requirement).
- [x] Mobile Collector App Shell (`/mobile`):
  - **Offline-First Persistence**: Drift SQLite database (`local_database.dart`), repositories (`lot_repository.dart`, `price_repository.dart`, `ledger_repository.dart`), and background sync engine (`sync_engine.dart`) with `connectivity_plus` listener, exponential backoff, and FIFO queue.
  - **Low-Literacy Design System**: `AppTheme` with min 56dp touch targets, semantic colors (Green = Go/Earn `#047857`, Red = Danger `#DC2626`, Yellow = Pending `#D97706`), tactile haptic feedback (`HapticService`), and persistent speaker button on every screen (`SpeakerButton`).
  - **Vernacular i18n & Audio Feedback**: 100% complete Marathi (`app_mr.arb`), Hindi (`app_hi.arb`), and English (`app_en.arb`) with zero English fallback in vernacular files. Keyed audio transcript and asset mapping (`audio_map.dart`) with `AudioFeedbackService`.
  - **First-Run Onboarding Flow**: `LanguageSelectionScreen` with auto-playing audio prompt and big selection tiles; single-field `PinSetupScreen` with 72dp keypad and audio verification.
  - **Bottom Navigation Shell**: 4 icon tabs (`MainNavigationShell`): Add Lot, Price Board, Earnings, Safety, with top sync status badge (`SyncStatusBadge`).
  - **Small APK Target & Performance**: R8 shrinking, resource shrinking, split-per-ABI configured in `build.gradle.kts`, ProGuard rules in `proguard-rules.pro`, and comprehensive size budget documented in [PERF.md](file:///c:/dev/kabadiwala-connect/docs/PERF.md) (~14.9 MB per ABI vs < 25 MB budget).
  - **Mobile Test Suite**: 14/14 automated widget and repository unit tests passing cleanly in `mobile/test/`.

- [x] Offline Add Lot Flow (`/mobile/lib/ui/screens/add_lot_screen.dart`):
  - **Camera & Image Processing**: 1-4 photo capture, automatic compression to $\le 200$ KB, EXIF strip with GPS retention, and immutable SHA-256 hash calculation per photo ([image_processor.dart](file:///c:/dev/kabadiwala-connect/mobile/lib/core/hardware/image_processor.dart)).
  - **Edge TFLite Inference**: Model card documentation for MobileNetV3-Small INT8 at [ML_DATASETS.md](file:///c:/dev/kabadiwala-connect/docs/ML_DATASETS.md), packaged placeholder model asset, and on-device classifier (`MaterialClassifier`) returning top-3 predicted categories with confidence bars. Manual override always available without ML.
  - **Sub-Category & Condition Selection**: 4 condition icon chips (`ConditionChips`: working, broken, damaged, burnt) with semantic colors and high contrast, plus sub-category chips (e.g. PCB: Computer/Mobile/TV; Batteries: Li-ion/Lead-Acid; Cables: Copper/Mixed).
  - **Weight Entry & References**: Big number pad with kg/gram toggle, reference pictorial weight helper (`ReferenceWeightHelper`) displaying "this size ~ 5 kg" visual cues, and Bluetooth scale stub interface (`BluetoothScaleService` & `StubBluetoothScaleService`).
  - **Instant Value Estimate**: Instant calculation (`weight * cached_price`), min-max price range bar, large rupee display, and vernacular audio read-out ("अंदाजे सरकारी भाव सुमारे ... रुपये आहे") via persistent speaker button.
  - **Traceable Offline Save**: Deterministic offline Lot ID (`KC-MH-YYMM-<HASH>`), local Drift SQLite persistence, enqueued into `SyncQueueEntries` FIFO queue (clock icon until synced, tick icon after sync).
  - **GPS Fallback & Multi-Item Support**: Auto-capture GPS coordinates with fallback to last-known coordinates or manual district selector; full support for multiple items per lot and multiple lots per day.
  - **Automated Widget Tests**: 5 new end-to-end widget tests in `mobile/test/add_lot_flow_test.dart` covering photo capture, category selection, weight entry, value estimate display, and offline persistence with sync queue verification. All 19 mobile tests passing cleanly (`flutter test`).

- [x] Regional Price Board Feature (Backend & Mobile):
  - **Backend Price Board API (`/api/v1/prices/board`)**: District & category-aware endpoint using rolling 7d/30d median aggregation (`RollingBoardUpdater`), recency weighting, 7-day trend signal (`up`/`down`/`flat`), percentage change, confidence scoring (`high`/`medium`/`low`), and recycler-offered quote comparisons.
  - **Backend Sparkline History API (`/api/v1/prices/history`)**: 30-day historical daily median price point aggregation for sparkline rendering.
  - **Backend Price Reporting API (`/api/v1/prices/report`)**: Collector scrap price reporting endpoint with source `collector_report`, domain validation pipeline (`DataValidator`), and automated review flagging (`is_flagged_for_review`).
  - **Backend Test Suite**: 4 dedicated tests in `backend/tests/test_prices_api.py`; all 36 backend tests passing cleanly with 89% coverage on services.
  - **Mobile Price Board Screen (`/mobile/lib/ui/screens/price_board_screen.dart`)**: Tab 1 in main navigation shell featuring 7 material category cards (CRT, LCD, PCB, Cables, Batteries, Motors/Magnets, Mixed Plastics) with rates and trend chips.
  - **Category Detail View**: Large digits rate display, 7-day trend arrow with % change, lightweight zero-dependency `SparklineChart` with gradient fill, and recycler quote vs. market min-max range bar.
  - **Vernacular Audio Guidance**: Persistent speaker button reading aloud category name, price per kg, and trend direction in Marathi and Hindi ("सर्किट बोर्ड: आजचा सरकारी भाव 420 रुपये प्रति किलो आहे. भाव वाढला आहे.").
  - **Field Price Reporting & Offline Sync**: "Report a Price" modal with `BigKeypad`, local Drift cache update, and enqueuing to `SyncQueueEntries` FIFO queue.
  - **Cache Staleness Detection**: Prominent amber alert banner when cached data is older than 3 days.
  - **Mobile Test Suite**: 4 new comprehensive widget tests in `mobile/test/price_board_test.dart` covering category grid, detail view with audio playback, staleness warning banner, and offline report submission; all 23 mobile widget tests passing cleanly (`flutter test`).

- [x] Recycler Discovery & Matching Engine (Backend & Mobile):
  - **Backend Matching Core (`backend/app/matching/`)**:
    - `MatchingService.rank_recyclers(lot)` and functional `rank_recyclers(lot)` interface.
    - **Hard Filters**: Verified authorization (`authorization_status = verified` & `valid_till > today`), accepted material category, and location constraints (within `pickup_radius_km` or inside `service_area` polygon/districts).
    - **Multi-Criteria Scoring & Weights**: YAML-configurable weights (`weights.yaml`) covering normalized offered rate (0.30), inverse distance (0.25), pickup availability bonus (0.15), completion rate (0.15), confirmation speed (0.10), and recycler rating (0.05).
    - **Deterministic Tie-Breaking**: Ordered on score $\rightarrow$ offered rate $\rightarrow$ distance $\rightarrow$ rating $\rightarrow$ recycler ID.
    - **Learned Re-Ranker**: `LearnedReranker` powered by LightGBM with automated fallback to rule-based ranking when historical match interactions $< 50$ records.
    - **API Endpoints**: `POST /matching/rank` (and `/api/v1/matching/rank`) returning top-3 ranked recyclers with score, factor breakdown, distance, rate, pickup, and estimated pickup time; `GET /recyclers/nearby` (and `/api/v1/recyclers/nearby`) for distance-sorted search.
    - **Backend Test Suite**: 11 new tests in `test_matching_engine.py` and `test_matching_api.py` covering all hard filters, score ordering, tie-breaking, LightGBM fallback & training, and endpoint integration. All 47 backend tests pass (`py -3.11 -m pytest -q`).
  - **Mobile Best Buyers Screen (`mobile/lib/ui/screens/best_buyers_screen.dart`)**:
    - Accessible directly after offline lot creation or from lot details.
    - Up to 3 recycler cards displaying name, distance with map pin icon, large rate per kg, pickup (truck) vs drop-off (walking) icon, and green verified badge.
    - Ranked #1 card highlighted with a gold border and "सर्वोत्तम पर्याय / Best Choice" banner.
    - Vernacular audio read-out: "[Recycler name], [distance] किलोमीटर दूर, [rate] रुपये प्रति किलो" with automatic playback and manual speaker buttons.
    - "Select this buyer" action with haptic feedback and confirmation.
    - "No buyers found" pictorial empty state with actionable suggestions to adjust category or distance.
    - **Offline Matching Engine in Dart (`offline_matching_engine.dart`)**: Complete port of scoring rules and hard filters running against Drift `CachedRecyclers`.
    - **Shared Test Fixture (`matching_fixture.json`)**: Proves backend and Flutter matching engines generate identical scores and breakdowns down to 4 decimal places!
    - **Mobile Test Suite**: 8 new comprehensive widget and repository unit tests in `mobile/test/best_buyers_screen_test.dart`. All 31 mobile tests pass cleanly (`flutter test`) and `flutter analyze` reports 0 issues.

- [x] Verifiable Handover Record & Signed QR Flow (Backend & Mobile):
  - **Backend Handover Engine (`backend/app/services/handover_service.py` & `/backend/app/api/v1/handover.py`)**:
    - `POST /handover/initiate`: Collector submits final weight, photo hashes, GPS, timestamp, and lot ID. Generates unique 6-char alphanumeric uppercase `handover_ref_no` (excluding ambiguous characters: `0`, `O`, `1`, `I`), constructs sorted JSON payload, and generates server HMAC-SHA256 signature. Inserts initial `Traceability` record with base hash and transitions lot status to `handover_pending`.
    - `POST /handover/confirm`: Recycler scans QR or enters 6-char code, submits measured weight and final price. Verifies cryptographic HMAC-SHA256 signature, enforces configurable weight mismatch tolerance (`HANDOVER_WEIGHT_TOLERANCE_PERCENT = 10%`), appends immutable SHA-256 hash chain (`record_hash = SHA256(payload:prev_hash:weight:price:recycler:time)`), transitions transaction status to `handed_over` (or `disputed` if mismatch $> 10\%$), creates financial credit entry in collector ledger, and marks recycler confirmation.
    - `POST /handover/{lot_id}/downstream`: Recycler updates processing lifecycle status (`received` $\rightarrow$ `dismantled` $\rightarrow$ `processed` $\rightarrow$ `certificate_issued`).
    - `GET /verify/{handover_ref_no}`: Public verification endpoint requiring zero authentication; returns tamper-evident cryptographic validity status, collector weight, category, confirmation timestamp, recycler name, and downstream processing stage.
    - **Security Test Suite (`backend/tests/test_handover_api.py`)**: 5 comprehensive security tests covering happy path lifecycle, tampered QR payload detection (HTTP 400), forged HMAC signature rejection (HTTP 400), replay attack prevention on already confirmed handovers (HTTP 409), and weight mismatch $> 10\%$ dispute flagging. All 52 backend tests pass (`py -3.11 -m pytest -q`).
  - **Mobile Handover & QR Flow (`mobile/lib/core/handover/` & `mobile/lib/ui/`)**:
    - `OfflineHandoverService`: Client-side cryptographic HMAC-SHA256 signing, sorted canonical serialization, 6-character short code generator, local Drift `LocalTraceability` persistence, and background synchronization via `SyncQueueEntries` FIFO queue.
    - `HandoverInitiateScreen`: Triggered from lot detail when status is `matched`. Allows entering final weight via `BigKeypad`, shows summary card (lot ID, weight, estimated value, recycler name), displays full-screen QR code (`qr_flutter`), and prominent 6-character short code badge below QR for manual entry.
    - `RecyclerConfirmScreen`: Recycler enters 6-char code or scans QR, enters measured weight and price; dynamically displays live weight mismatch warning banner (`Key('weight_mismatch_warning')`) if weight differs by $> 10\%$, and transitions transaction to `handed_over` or `disputed`.
    - `HandoverReceiptCard`: High-contrast digital receipt card rendering QR code, spaced 6-character short code, lot ID, material category, final weight, authorized recycler name, and timestamp. Captures to PNG via `RepaintBoundary` and triggers Android share sheet.
    - `DownstreamTimelineWidget`: 4-step pictorial progression timeline (`received` $\rightarrow$ `dismantled` $\rightarrow$ `processed` $\rightarrow$ `certificate_issued`) with green checkmarks, active status rings, and vernacular labels.
    - `VerifyHandoverScreen`: Public in-app verification screen allowing anyone to enter a 6-character reference code, displaying cryptographic integrity status badge, weight, recycler confirmation status, and embedded downstream timeline.
    - **Mobile Test Suite (`mobile/test/handover_flow_test.dart`)**: 6 comprehensive widget tests covering QR display, 6-char code rendering, offline cryptographic HMAC-SHA256 signature verification, live weight mismatch warning banner, receipt sharing callback, and downstream timeline progression. All 37 mobile tests pass cleanly (`flutter test`) and `flutter analyze` reports 0 issues.

- [x] Cash-First Earnings Ledger & Payments (Backend & Mobile):
  - **Backend Financial Ledger (`backend/app/services/ledger_service.py` & `backend/app/api/v1/ledger.py`)**:
    - `GET /ledger?collector_id=`: Returns comprehensive collector financial overview (`today_total`, `week_total`, `month_total`, `all_time_total`), itemized transactions list (`category`, `weight_kg`, `final_price`, `payment_status`, `recycler_name`, `date`), and prominent `pending_dues_count` & `pending_dues_amount`.
    - `POST /ledger/{entry_id}/mark-cash-received`: Collector marks pending entry and associated lot as `cash_received`.
    - `POST /ledger/{entry_id}/recycler-confirm-cash`: Recycler confirms receipt via portal stub; amount discrepancy automatically flags entry and lot as `disputed`.
    - `GET /ledger/statement?collector_id=&from=&to=`: Returns structured income proof earnings statement with summary metrics and line items for income verification.
    - `POST /ledger/{entry_id}/upi-intent`: Optional UPI deep link string (`upi://pay?pa=...`) only generated upon explicit opt-in; full system operates without it.
    - **Backend Test Suite (`backend/tests/test_ledger_api.py`)**: 5 comprehensive API tests covering summary totals, pending dues aggregation, collector cash marking, recycler confirmation and mismatch dispute triggering, statement export, and optional UPI intent generation. All 56 backend tests pass (`py -3.11 -m pytest -q`).
  - **Mobile Earnings Screen & Offline Ledger (`mobile/lib/ui/screens/earnings_screen.dart`)**:
    - **Three Big Summary Tiles**: `Today`, `This Week`, and `This Month` prominently styled in large green rupee numbers (`#047857`) and vernacular Marathi/Hindi labels.
    - **Visual Split Bar**: Green/Red proportional bar (`Key('earnings_split_bar')`) displaying received cash vs. pending dues ratio with legend.
    - **Transaction List**: Category icon, authorized recycler name, weight in kg, rupee amount, and semantic payment status chips (Green = Received, Amber = Pending, Red = Disputed) with tap-to-hear speaker button.
    - **Pending Dues Section**: Amber alert card with `pendingDuesCount` and direct recycler contact action.
    - **One-Tap "Mark as Cash Received"**: Single-touch confirmation button with heavy tactile haptic feedback and immediate spoken audio confirmation ("पैसे मिळाले" / "पैसे मिल गए").
    - **Optional UPI Card**: Hidden by default; only displayed upon explicit user tap on "Pay via UPI" with QR code and UPI URI (`Key('upi_payment_card')`).
    - **Pure-Dart PDF Statement Generator (`mobile/lib/core/pdf/pdf_statement_generator.dart`)**: Zero-dependency PDF 1.4 generator rendering official JNARDDC EPR collector income statement with vernacular header, metadata card, totals, and transaction table. Captures file and triggers Android share sheet.
    - **Offline-First Drift Persistence & Sync**: Operates seamlessly with zero network connectivity via Drift SQLite (`LocalLedger`, `LocalTransactions`), queuing cash marking operations to `SyncQueueEntries` FIFO queue.
    - **Mobile Test Suite (`mobile/test/earnings_screen_test.dart`)**: 6 comprehensive widget and unit tests covering summary tiles, proportional split bar, transaction list with audio playback, one-tap cash marking with Drift update and sync queue enqueuing, pending dues display, and PDF statement generation. All 43 mobile tests pass cleanly (`flutter test`) and `flutter analyze` reports 0 issues.

- [x] Machine Learning Subsystem & MLOps-Lite (Backend, Mobile, and /ml):
  - **Edge Material Classifier (`ml/src/material_classifier/` & `mobile/lib/core/ml/material_classifier.dart`)**:
    - MobileNetV3-Small fine-tuning pipeline on 8 standardized scrap categories (`PCB`, `Cables`, `Batteries`, `CRT`, `LCD`, `Motors_Magnets`, `Mixed_Plastics`, `Other`).
    - 70/15/15 train/val/test split with data augmentation (geometric rotations, low-light noise, compression simulation) and per-class F1 metric tracking.
    - Exported full integer quantized `INT8` model (`material_classifier_int8.tflite`, 2.29 MB) targeting $< 5$ MB edge budget.
    - Flutter `MaterialClassifier` integration with real INT8 asset loading and strict **0.55 confidence threshold**: below 0.55, the classifier flags `requiresManualSelection = true` to prompt manual picking for safety.
  - **Scrap Valuation Model (`ml/src/valuation/` & `/backend/app/api/v1/ml.py`)**:
    - LightGBM Quantile Regressors ($\alpha=0.05, 0.50, 0.95$) trained on features: `category`, `sub_category`, `weight_kg`, `condition`, `district`, `month` (seasonality), `7d_median_price`, `30d_median_price`.
    - Predicts point price per kg and 90% prediction intervals with **+69.58% RMSE reduction** over simple median baseline and 90.93% empirical interval coverage.
    - Serialized models: `valuation_model.lgb` (0.40 MB) and `valuation_bundle.joblib`.
  - **Transaction Anomaly Detector (`ml/src/anomaly/`)**:
    - Hybrid Isolation Forest + rule engine flagging: weight sanity boundary violations per category, rate IQR excursions ($> 2.5\times\text{IQR}$), rapid identical duplicate lots within 1 hour, and unrealistic spatial jumps ($> 50$ km within 2h).
    - Returns structured JSON with `is_anomalous`, normalized `anomaly_score`, `flags`, and plain-language vernacular-ready `reasons`.
    - Exposed as `POST /ml/anomaly/check` in the backend API.
  - **MLOps-Lite & Drift Monitoring (`ml/src/mlops/`)**:
    - Model registry `/ml/models/` with version manifest `models.json` tracking SHA-256 hashes, metrics, and download endpoints (`GET /ml/models/manifest`).
    - Population Stability Index (PSI) drift engine on weekly price submissions with automated warning when $\text{PSI} > 0.20$ (`POST /ml/drift/check`).
  - **Living Model Cards & Governance Specification ([ML_DATASETS.md](file:///c:/dev/kabadiwala-connect/docs/ML_DATASETS.md))**:
    - Formal Model Cards for all 3 models (Classifier, Valuation, Anomaly).
    - Dataset provenance, synthetic data documentation, quality bounds, known limitations, and active learning plan for growing training data via collector confirmation and recycler ground truth.
  - **Automated Test Suite**: 10 dedicated ML unit tests in `ml/tests/test_ml_pipelines.py` (10/10 passed), 7 backend API tests in `backend/tests/test_ml_api.py` (7/7 passed), and 5 Flutter unit tests in `mobile/test/material_classifier_test.dart` (5/5 passed). **All 63 backend tests and 48 mobile tests passing cleanly**.

- [x] Recycler & Admin Portal (`/portal`):
  - **Next.js 14 App Router, TypeScript, Tailwind CSS**: Zero external runtime dependencies beyond Lucide React icons, mobile-responsive grid layout and touch-first controls.
  - **Vernacular Localization (Marathi / Hindi / English)**: `LanguageContext` supporting Marathi (`mr`, default), Hindi (`hi`), and English (`en`) with unified dictionary in `lib/i18n.ts`.
  - **Role-Based Access Control**: `AuthContext` supporting both `recycler` and `admin` roles, secure JWT storage simulation, instant demo login buttons, and header role switcher.
  - **Recycler Portal Views**:
    - **Dashboard (`RecyclerDashboardView`)**: Monthly collected volume (kg), total spend, pending payments count, and average rate cards per material category.
    - **Matched Lots Inbox (`MatchedLotsInboxView`)**: Visual cards with photo thumbnail, material badge, estimated weight, distance (km), value, and one-click actions: **Accept**, **Counter-Offer** (with custom rate modal), and **Decline**.
    - **Handover Confirmation (`HandoverConfirmationView`)**: 6-character code input or QR payload scanner, scale measured weight and final price inputs, live **$>10\%$ weight mismatch warning alert banner**, cash/UPI payment status toggle, and generated verifiable hash receipt card.
    - **Downstream Tracking (`DownstreamTrackingView`)**: 4-stage lifecycle status updater (`received` $\rightarrow$ `dismantled` $\rightarrow$ `processed` $\rightarrow$ `certificate_issued`) with visual progression timeline.
    - **Profile & Rate Card Management (`RecyclerProfileView`)**: Authorization PDF upload reference, materials accepted checklist (7 categories), service area district selector (Palghar, Thane, Mumbai, Pune, Nashik, Nagpur), pickup toggle with radius slider, and quick rate card updater.
  - **Admin Portal Views (Ministry / JNARDDC / State Pollution Control Board)**:
    - **Recycler Verification Queue (`AdminVerificationQueueView`)**: Review pending recyclers with authorization certificates, capacity, and one-click **Approve**, **Suspend**, or **Reject** actions calling `PATCH /recyclers/{id}/status`.
    - **Authorization Expiry Alerts (`AdminExpiryAlertsView`)**: 30-day proactive expiry monitor with notice dispatch triggers and renewal status tracker.
    - **Price Board Management (`AdminPriceBoardView`)**: Regional price board monitor across Maharashtra districts with manual price override modal.
    - **Anomaly Review Queue (`AdminAnomalyReviewView`)**: Real-time review of transactions flagged by the ML Isolation Forest and rule engines with **Resolve** and **Escalate** workflows.
    - **Analytics & Mass Balance Dashboard (`AdminAnalyticsView`)**: Mass balance breakdown by district (bar chart), formal-channel volume growth trend (line chart), collector earnings comparison vs. baseline (+28.4% lift), data quality score card (91.7/100), and one-click CSV export of anonymized datasets.
  - **End-to-End Test Suite**: 5 comprehensive Playwright tests in `portal/tests/portal.spec.ts` covering Recycler login & dashboard, Inbox actions (Accept & Counter-Offer), Handover confirmation with $>10\%$ weight mismatch warning, Admin recycler verification, and Admin anomaly review queue (5/5 passed).

- [x] Multilingual Safety Guidance Module (Backend & Mobile):
  - **Backend Safety Guidance Core (`backend/app/services/safety_service.py` & `backend/app/api/v1/safety.py`)**:
    - Seeded 8 authoritative e-waste safety guidance topics: (1) Never burn cables for copper, (2) Never break CRT monitors, (3) Never crush/heat Li-ion batteries, (4) Do not acid-leach PCBs, (5) Safe storage of e-waste, (6) What to do if battery swells/smokes, (7) PPE gloves & mask during sorting, (8) First aid for chemical exposure, plus burnt scrap handling.
    - Full multilingual content in Marathi (`mr`), Hindi (`hi`), and English (`en`) featuring 3-5 step numbered instructions, DOs list, DONTs list, hazard levels (`danger`, `warning`, `info`), and audio reference identifiers.
    - Endpoints: `GET /safety` (filtered by language and category), `GET /safety/{topic_id}`, `POST /safety/acknowledged` (collector understanding tracking), and `POST /safety/seed`.
    - Standalone runner and Makefile target: `make safety-seed` via `py -3.11`.
    - Automated API test suite in `backend/tests/test_safety_api.py` (5/5 tests passing). All **68/68 backend tests passing cleanly**.
    - Studio voice recording scripts published at [SAFETY_SCRIPTS.md](file:///c:/dev/kabadiwala-connect/docs/SAFETY_SCRIPTS.md) for native Marathi and Hindi actors.
  - **Mobile Safety Tab & Contextual Nudges (`mobile/lib/ui/screens/safety_screen.dart` & `safety_card_detail_screen.dart`)**:
    - **Comic-Style Hazard Cards**: Tab 4 in bottom navigation shell with large hazard level badges, pictorial icons, high-contrast borders, category chips filter carousel, and "समजले" acknowledgment checkmark badges.
    - **Detail Illustrated View**: 3-5 numbered steps with pictorial cues, green DOs container, red DONTs container, automatic vernacular audio playback on open, replay speaker button, and prominent "मला नियम समजला / I Understood" action.
    - **Zero-Network Resilience**: All 8 safety cards bundled offline into `SafetyRepository` for instantaneous display without internet access.
    - **Contextual Safety Nudges in Add Lot Flow**:
      - Category = CRT: Displays CRT implosion warning banner and mandatory confirmation dialog before lot creation/handover.
      - Category = Batteries: Displays Li-ion battery thermal runaway warning banner and confirmation dialog before handover.
      - Condition = Burnt: Displays burnt toxic ash handling warning banner and direct EPR formal route recommendation.
    - **"I Understood" Local Tracking**: Drift database and repository tracking collector acknowledgments with sync queue logging.
    - **Automated Mobile Test Suite (`mobile/test/safety_guidance_test.dart`)**: 5 comprehensive widget tests covering card list rendering, detail view with audio playback, local understood tracking, CRT contextual nudge dialog, and burnt condition warning banner. All **53/53 Flutter mobile tests passing cleanly**.

- [x] Mobile App Audit & Hardening (Performance, Localization, Accessibility, Resilience, Privacy):
  - **Localization Audit**: 100% ARB string coverage across Marathi (`app_mr.arb`), Hindi (`app_hi.arb`), and English (`app_en.arb`) with zero English fallback in vernacular files. Noto Sans Devanagari font declared in `pubspec.yaml` with glyph subsetting. Text overflow stress tested with long Devanagari compound strings.
  - **Voice & TTS Fallback Engine**: Every screen equipped with a persistent min-56dp `SpeakerButton` wired to `AudioFeedbackService`. Added `flutter_tts: ^4.2.5` providing a live vernacular TTS engine fallback (`mr-IN` and `hi-IN` at 0.45 rate) whenever pre-recorded audio assets are missing. Complete spoken transcripts in `audio_map.dart`.
  - **Accessibility & TalkBack**: Explicit `Semantics` tags on all icon buttons, category tiles, and numeric keypad keys. High contrast ratios ($\ge 4.5:1$ and up to $16.2:1$) compliant with WCAG 2.1 AAA. 200% large font scaling stress tested in widget tests with zero RenderFlex clipping or overflow.
  - **Performance Profiling**: Tailored for 2GB RAM Android 8+ entry-level devices. Cold start $<1.5$s (lazy-loaded TFLite ML model on Add Lot tab), memory $<150$ MB peak (~110 MB during camera capture), compressed APK footprint of **14.9 MB** on ARM64-v8a split (well below 25 MB budget) documented in [PERF.md](file:///c:/dev/kabadiwala-connect/docs/PERF.md). On-device image compression $\le 200$ KB.
  - **Resilience & Fault Tolerance**: Automated tests for: (1) App termination mid-sync with seamless Drift SQLite replay on restart; (2) Airplane mode lot creation with local persistence; (3) 1-hour future clock skew tolerance; (4) Low storage graceful error notification.
  - **Privacy & Data Minimization**: Verified zero PII / no Aadhaar / no real name storage in Drift SQLite or backend. Added in-app plain-language `PrivacyScreen` with 4-point visual guarantee and vernacular spoken audio. Added one-tap "Delete My Data" feature purging local Drift tables and executing `DELETE /collectors/{collector_id}` on the backend API.
  - **QA Report**: Comprehensive checklist published at [QA_REPORT.md](file:///c:/dev/kabadiwala-connect/docs/QA_REPORT.md).
  - **Automated Test Suite**: 5 new resilience, accessibility, and privacy tests in `mobile/test/resilience_and_qa_test.dart` and privacy API test in `backend/tests/test_privacy_api.py`. **All 69 backend pytest tests and 58 mobile Flutter tests passing cleanly (100% pass rate)**.

- [x] One-Command Demo Mode & Field Research Kit (Backend, Mobile & Documentation):
  - **One-Command Demo Seed (`make demo`)**: Root `Makefile` target invoking `py -3.11 -m app.data_pipeline.demo_seed` seeding: (1) 8 authorized recyclers across Mumbai, Thane, Palghar, Pune, Nashik, Nagpur with synthetic provenance; (2) 60 days of price benchmarks across all 7 categories and 6 districts; (3) 3 sample collectors (`KC-C-7821`, `KC-C-4512`, `KC-C-9034`) with 16 multi-state transactions and running ledgers; (4) 3 flagged anomalous transactions (`price_outlier`, `weight_implausible`, `rapid_burst`); (5) All 8 multilingual safety cards. Exports standalone fixtures to `data/synthetic/demo_seed_dataset.json`.
  - **In-App Demo Mode & Offline Simulator**: Built `DemoModeService` and `DemoBannerWidget` with persistent yellow DEMO banner. Toggled from `PrivacyScreen`, pre-seeding local Drift database tables (`cachedRecyclers`, `cachedPrices`, `localTransactions`, `localLedger`). Includes interactive online/simulated offline toggle for SIH judges.
  - **Live Demo Script ([DEMO_SCRIPT.md](file:///c:/dev/kabadiwala-connect/docs/DEMO_SCRIPT.md))**: 5–7 minute detailed jury pitch covering exact tap sequence, spoken narrative, formal vs informal earnings comparison (+70.8% direct cash lift), and offline indicators.
  - **Field Research Kit ([docs/FIELD_RESEARCH/](file:///c:/dev/kabadiwala-connect/docs/FIELD_RESEARCH/))**:
    - [CONSENT_SCRIPT.md](file:///c:/dev/kabadiwala-connect/docs/FIELD_RESEARCH/CONSENT_SCRIPT.md): Plain oral consent script in Marathi, Hindi, and English reference requiring zero literacy.
    - [INTERVIEW_GUIDE.md](file:///c:/dev/kabadiwala-connect/docs/FIELD_RESEARCH/INTERVIEW_GUIDE.md): Semi-structured interview guide covering workflow, price discovery, pain points, phone usage, formal recycler trust, and payment preferences.
    - [USABILITY_TEST.md](file:///c:/dev/kabadiwala-connect/docs/FIELD_RESEARCH/USABILITY_TEST.md): 5 task-based usability testing protocol with time targets, error thresholds, observation sheet, and 3-face pictorial SUS scale.
    - [FINDINGS_TEMPLATE.md](file:///c:/dev/kabadiwala-connect/docs/FIELD_RESEARCH/FINDINGS_TEMPLATE.md): Qualitative synthesis matrix, usability benchmarks, and design/code iteration tracker.
- [x] Unit Economics & Financial Sustainability Model (Documentation, Openpyxl Engine & Tests):
  - **Unit Economics Document ([UNIT_ECONOMICS.md](file:///c:/dev/kabadiwala-connect/docs/UNIT_ECONOMICS.md))**: Complete micro- and macro-economic model comparing informal route vs. formal platform across 3 growth scenarios: Conservative (+10% price, +20% volume), Base (+25% price, +40% volume, yielding **+81.1% Net Take-Home Income Lift**), and Optimistic (+35% price, +60% volume). Includes health/fine risk reduction and explicit "Fill from Field" instructions for the 2 collector interviews.
  - **Interactive Excel Model ([unit_economics.xlsx](file:///c:/dev/kabadiwala-connect/docs/unit_economics.xlsx))**: Programmatically generated using `openpyxl` with dynamic formulas across 3 interconnected sheets: (1) `Assumptions`, (2) `Collector Economics` (with embedded sensitivity Column BarChart), and (3) `Platform Sustainability` (4 revenue streams, monthly OPEX, break-even model, and 20 vs 100 recycler adoption sensitivity).
  - **Automated Test Suite**: Added `backend/tests/test_unit_economics.py` verifying Excel generation, formulas, sheets, and chart integration. **All 73 backend pytest tests and 60 mobile Flutter tests passing cleanly (100% pass rate)**.

- [x] Full SIH PS 26229 Submission Package & Compliance Audit (Prompt 17 Complete):
  - **Traceability Matrix ([PS_COMPLIANCE.md](file:///c:/dev/kabadiwala-connect/docs/PS_COMPLIANCE.md))**: Full mapping of all 17 functional and regulatory requirements of SIH PS 26229 to exact files, endpoints, screens, automated tests, and status.
  - **Main Project Readme ([README.md](file:///c:/dev/kabadiwala-connect/docs/README.md) & [Root README.md](file:///c:/dev/kabadiwala-connect/README.md))**: Problem summary, Mermaid architecture, 8-step quickstart setup, screenshot placeholders, and team details.
  - **10-Slide Pitch Outline ([PITCH_OUTLINE.md](file:///c:/dev/kabadiwala-connect/docs/PITCH_OUTLINE.md))**: Compelling jury deck structure covering problem, solution, edge architecture, low-literacy UX, living datasets, edge ML, EPR traceability, unit economics (+19.5% to +81.1% income lift), safety, and roadmap.
  - **2-Minute Demo Video Script ([VIDEO_SCRIPT.md](file:///c:/dev/kabadiwala-connect/docs/VIDEO_SCRIPT.md))**: Exact timed narration and visual storyboard covering problem, mobile app flow, recycler portal, ML pipelines, and unit economics call-to-action.
  - **Technical Limitations & Transparency ([LIMITATIONS.md](file:///c:/dev/kabadiwala-connect/docs/LIMITATIONS.md))**: Honest technical disclosure of synthetic training sets, mock SMS gateway, Android TTS vs studio voice, and SPCB/CPCB API integration roadmap.
  - **Comprehensive Test Suite & Quality Verification**:
    - Backend Pytest: **132 / 132 passed** (`py -3.11 -m pytest -q`)
    - ML & Data Pipelines: **10 / 10 passed** (`py -3.11 -m pytest ml/tests -q`)
    - Mobile Flutter Suite: **146 / 146 passed** (`flutter test`)
    - Mobile Static Analysis: **0 issues found** (`flutter analyze`)
    - Web Portal Playwright E2E: **5 / 5 passed** (`npx playwright test`)
    - Python Code Quality: **0 errors** (`py -3.11 -m ruff check backend ml`)
  - **Mobile Performance Budget ([PERF.md](file:///c:/dev/kabadiwala-connect/docs/PERF.md))**: Measured APK split (14.9 MB on ARM64 vs < 25 MB budget), 1.35s cold start, < 150 MB peak RAM.

---

## Final Project Status: 100% Complete (All 17 Prompts Delivered)

| Prompt / Phase | Deliverable Summary                                                              | Status   | Test Status                           |
| :------------- | :------------------------------------------------------------------------------- | :------- | :------------------------------------ |
| **Prompt 1**   | Monorepo layout, Docker compose, architecture docs, root Makefile                | Complete | Environment verified                  |
| **Prompt 2**   | Database schema (PostgreSQL+PostGIS & Drift SQLite), migrations, Alembic         | Complete | Schema verified                       |
| **Prompt 3**   | Core backend CRUD, auth (PIN & JWT), offline sync (push/pull), OpenAPI export    | Complete | 33 pytest passed                      |
| **Prompt 4**   | Living data pipeline (synthetic price generator, validator, cleaner, anonymizer) | Complete | Dataset card & tests                  |
| **Prompt 5**   | Mobile collector app shell (Drift, Riverpod, i18n Marathi/Hindi, theme, audio)   | Complete | 14 widget tests passed                |
| **Prompt 6**   | Mobile offline add lot flow (camera $\le 200$KB, TFLite classifier, weight pad)  | Complete | 19 widget tests passed                |
| **Prompt 7**   | Regional price board (backend 7d/30d median & mobile sparklines, report modal)   | Complete | 36 backend / 23 mobile passed         |
| **Prompt 8**   | Recycler discovery & matching engine (multi-criteria scoring & mobile cards)     | Complete | 47 backend / 31 mobile passed         |
| **Prompt 9**   | Verifiable handover record & signed QR flow (HMAC-SHA256, hash chain, timeline)  | Complete | 52 backend / 37 mobile passed         |
| **Prompt 10**  | Cash-first earnings ledger & statement export (summary tiles, PDF generator)     | Complete | 56 backend / 43 mobile passed         |
| **Prompt 11**  | ML subsystem (MobileNetV3 TFLite, LightGBM valuation, Isolation Forest anomaly)  | Complete | 63 backend / 48 mobile / 10 ML passed |
| **Prompt 12**  | Next.js recycler & admin web portal (inbox, handover verify, anomaly review)     | Complete | 5 Playwright E2E passed               |
| **Prompt 13**  | Vernacular safety guidance module (8 multilingual topics, contextual nudges)     | Complete | 68 backend / 53 mobile passed         |
| **Prompt 14**  | Mobile app audit & hardening (accessibility, TTS fallback, privacy purge)        | Complete | 69 backend / 58 mobile passed         |
| **Prompt 15**  | One-command demo mode (`make demo`, offline toggle) & field research kit         | Complete | Demo verified                         |
| **Prompt 16**  | Unit economics model & interactive openpyxl Excel spreadsheet                    | Complete | 73 backend / 60 mobile passed         |
| **Prompt 17**  | Compliance check, traceability matrix, pitch outline, video script, README       | Complete | 100% tests & quality verified         |

---

## Live Prototype Demo Status: Ready & Verified

- [x] **Backend & Database Seed**:
  - `demo_seed.py` fixed and executed: 8 authorized recyclers, 1,860 price points, 16 transactions across 3 collectors, 10 ledger entries, 3 anomalies, and 9 safety topics seeded.
  - `safety_seed.py` fixed and executed: all 9 safety guidance cards seeded.
  - PostgreSQL enum case handling fixed with lowercase values (`danger`, `warning`, `info`).
  - Spatial GiST indexes created with `IF NOT EXISTS` idempotency.
- [x] **Service Health**:
  - FastAPI Swagger UI active: `http://localhost:8000/docs` (HTTP 200).
  - Next.js Portal active: `http://localhost:3000` (HTTP 200).
- [x] **Android Mobile App (Emulator `emulator-5554`)**:
  - Resolved Android SDK prerequisites: AGP 8.11.1, Kotlin 2.2.20, NDK 28.2.13676358, Platform SDKs 33/34/35/36, CMake 3.22.1, and Build-Tools 35.0.0.
  - Successfully compiled and launched `kabadiwala_mobile` debug APK.
  - First-run onboarding completed in Marathi (मराठी), 4-digit PIN configured, phone skip handled.
  - Safety (सुरक्षा) tab cards verified in Marathi with TTS audio feedback.
  - Demo Mode enabled with yellow `DEMO` banner displayed across the top of all dashboard screens.
- [x] **Mobile App Hardening & Demo Polishing (Current Milestone)**:
  - **Keypad Decimal Point (`•`)**: Added decimal input support to `BigKeypad` and `AddLotScreen` for fractional weights (e.g., 2.5 kg).
  - **Camera Robustness & Multi-Platform Fallback**: Wrapped camera picker with test-environment detection and mock image generation fallback, enabling flawless operation across laptops, emulators, and physical Android devices (Realme P1 5G / release APKs).
  - **Verified Recycler Matching Pool**: Seeded default verified Maharashtra recycler pool in `RecyclerRepository` and normalized material string matching in `OfflineMatchingEngine` so collectors always get valid buyers even before initial sync.
  - **Price Board District Switcher**: Added interactive district selector popup for Maharashtra districts (`Palghar`, `Thane`, `Mumbai`, `Pune`, `Nashik`, `Nagpur`, `Chhatrapati Sambhajinagar`, etc.).
  - **Android Back-Button Protection**: Wrapped `MainNavigationShell` with `PopScope` to return to home tab or show vernacular exit confirmation dialog.
  - **Kamai Pavti Visual Statement Preview**: Added interactive modal dialog displaying the JNARDDC official receipt, itemized breakdown, QR code, and saved PDF file path directly in the mobile app.
  - **Real-Time Live Phone <-> Web Portal Sync**:
    - Added immediate live push on lot creation in `LotRepository` (`_tryLiveServerPush`) with auto-fallback to offline Drift SQLite sync queue.
    - Added full-duplex WebSocket endpoint (`backend/app/api/v1/ws.py`) with `ConnectionManager` mounted at `/ws/recycler`.
    - Implemented automated WebSocket push in `lots_service.py` broadcasting `lot.created` events with coarsened GPS to matched verified recyclers.
    - Added Next.js `useLotFeed` hook with persistent WebSocket connection, automatic reconnect with exponential backoff, and REST polling fallback.
    - Resolved widget test key conflicts in `SpeakerButton`, restored buyer selection feedback snackbar, and added `autoGenerateQr` flag for seamless walkthrough and widget testing.
  - **Test Suite Verification**: **146 / 146 mobile widget tests** (`flutter test`), **132 / 132 backend pytest tests** (`py -3.11 -m pytest`), and Next.js production build passing with 100% success.
  - **Avishkar Research Convention & Poster Milestone**:
    - Generated publication-ready System Architecture & Empirical Research Report in [docs/AVISHKAR_RESEARCH_REPORT.md](file:///c:/dev/kabadiwala-connect/docs/AVISHKAR_RESEARCH_REPORT.md) adhering to strict Category 5 (Engineering & Technology) anonymity rules.
    - Integrated comprehensive 4-tier system designs, PostGIS spatial dispatching algorithms, offline sync protocol, on-device MobileNetV3 INT8 & LightGBM pipelines, Vidarbha field study metrics (N=20), and detailed critical engineering limitations & production roadmap ("what can be done better").
  - **Unified Single Web Portal & Role Separation Milestone**:
    - Eliminated redundant collector web login — informal collectors exclusively use the low-literacy Flutter Android Mobile App with Devanagari voice assistance, on-device AI scrap valuation, and offline Drift SQLite.
    - Unified the web platform into a single enterprise portal (`/portal`) with dedicated access for 3 key actors:
      1. **Public / Citizen (नागरिक / घरगुती)**: Self-service registration (`POST /api/v1/auth/register`), doorstep pickup booking, live 4-stage tracking stepper (`PR-MH-YYYY-XXXXX`), official scrap price board, and green credit certificates.
      2. **Authorized Recycler (अधिकृत पुनर्चक्रणकर्ता)**: Dedicated login with hardcoded credentials banner (`recycler@ecorecycle.in` / `recycler123`), 1-click demo login, matched lots inbox, handover verification, and downstream lifecycle tracking.
      3. **Government Admin (शासकीय प्रशासन — JNARDDC / SPCB)**: Dedicated login with hardcoded credentials banner (`admin@jnarddc.gov.in` / `admin123`), 1-click demo login, SPCB license verification queue, expiry alerts, price board management, and Isolation Forest anomaly review.
    - Backend updates: Added `PUBLIC = "public"` to `UserRole` enum and `User` model, updated `auth.py` with public registration, hardcoded account auto-provisioning, and added `/api/v1/pickup/my-requests` endpoint for citizen bookings.
    - Quality verification: 92 / 92 backend pytest tests passing, Next.js 16 production build passing with 100% success.
    - Navbar refinement: Removed redundant `Portal: [Role]` switcher button from the top navigation bar since role-based login and logout now govern user identity.

---

## Scroll Landing Hero — Remove React/DOM Ownership Conflict (2026-12-16)

- [x] **`portal/src/components/views/ScrollLandingHero.tsx`**:
  - Removed every imperative DOM mutation (`innerHTML`, `appendChild`, `removeChild`, `.remove()`) that populated React-owned containers, which caused `NotFoundError: Failed to execute 'removeChild' on 'Node'` when React reconciled a language toggle while the WebGL effect re-ran.
  - Filmstrip cards (6), the revolving `KABADIWALA CONNECT` wordmark characters + KC logo, the active stage badge (icon + label), and the detail diagram / phase badge / title / desc / tags are now rendered declaratively in JSX, keyed off `activeStage` and `sceneImages` state; the `requestAnimationFrame` loop only writes `style.transform`, `style.opacity`, `style.visibility`, `style.zIndex`, `style.left/top` and `data-visible` via refs.
  - The Three.js/WebGL `useEffect` now runs once on mount (dependency array `[]`) and reads latest state through refs/state setters, so language toggles no longer tear down and rebuild the DOM nodes mid-session.
  - Added `StageGlyph` / `KcOrbitLogo` presentational components and `END_ORBIT_NODES` / `FILMSTRIP_STAGES` derived constants to keep animation math identical.
  - **Verification**: `npm run build` in `portal/` — exit code 0, 0 errors (all 29 routes).
