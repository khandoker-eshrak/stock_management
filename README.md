# Papry's Kitchen — Fair Stock & Profit Manager

Android stock management and daily profit mobile app built with **Flutter + Drift (SQLite) + Supabase**, following the Papry's Kitchen PRD v1.1.

## Features Included (MVP)
- **Product Catalog (CRUD + Photos):** Create, edit, duplicate, safely delete (unused) or soft-archive (sold) products with Camera/Gallery photos (auto-compressed + fast thumbnails), categories, SKU, unit labels, processing cost (`৳`), selling price (`৳`), and live Unit Profit & Margin % preview.
- **Offline-First & Real-Time Team Sync:** Works 100% offline immediately via local Drift SQLite using exact integer **paisa** math and append-only stock movement deltas. Connect **Supabase** in Settings for live multi-device sync, 6-char Team Join Code onboarding, and background photo sync.
- **Dual Fair-Day Workflow:**
  - **Quick `+1` Tap-to-Sell** (with oversell alert & 5-second Undo) + **Multi-Item Cart Checkout** (discounts `৳`/`%`, cash-received change calculator).
  - **End-of-Day Physical Stock Reconciliation** (`Expected vs. Actual Count` with `Unlogged Sale`, `Count Fix`, or `Damaged/Note` resolution).
- **Daily Operating Expenses & Profit (`৳` BDT):** Track stall rent, transport, ice, packaging, etc., and view live Net Sales, Discounts, COGS, Gross Profit, Expenses, **Net Daily Profit**, Unsold Stock Value (at cost), and per-product profit breakdown (with immutable cost/price snapshots!).
- **Exports & Backup:** WhatsApp-ready formatted daily summary text, CSV daily report, and full JSON backup export.

## Setting Up Multi-Device Team Sync (Supabase — 5 Minutes)
1. Create a free project at https://supabase.com.
2. In **Authentication → Providers**, enable **Anonymous Sign-Ins**.
3. In **SQL Editor**, paste and run [`supabase/schema.sql`](supabase/schema.sql).
4. Copy your **Project URL** and **Anon Key** from **Project Settings → API**.
5. On the Owner's phone: open **Settings → Multi-Device Cloud Sync**, paste the URL & Anon Key, and tap **Connect & Sync This Workspace**.
6. On each teammate's phone: install the same APK, choose **Join Team**, enter the URL, Anon Key, and the **6-character Join Code** shown in Settings.

*(You can also bake the credentials at build time using `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`.)*

## Building the Android APK
```powershell
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter test
flutter build apk --release
```
Output APK: `build/app/outputs/flutter-apk/app-release.apk`

### Persistent Release Keystore (Important for Team Updates!)
To install future APK updates over the existing app **without uninstalling** (preserving unsynced offline data):
1. Generate one keystore and keep it backed up safely:
   ```powershell
   keytool -genkey -v -keystore android/paprys-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias paprys
   ```
2. Create `android/key.properties` (never commit it to Git):
   ```properties
   storePassword=YOUR_STORE_PASSWORD
   keyPassword=YOUR_KEY_PASSWORD
   keyAlias=paprys
   storeFile=paprys-release.jks
   ```
3. Run `flutter build apk --release`. (`android/app/build.gradle.kts` automatically picks up `android/key.properties` when present.)

## Pre-Fair Dry-Run Checklist
- Install the release APK on all team phones and join using the Join Code.
- Upload real products & photos; confirm thumbnails appear on every device.
- Turn on **Airplane Mode** on 2 phones, log overlapping sales + 1 restock + 1 expense, reconnect, and verify stock counts and Net Daily Profit (`৳`) match on every phone.
- Run one mock **Closeout Count** with a `-2` variance marked **Unlogged Sale** and confirm Net Daily Profit updates.
