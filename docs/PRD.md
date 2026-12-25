# PRD: Papry's Kitchen — Fair Stock & Profit Manager

| Field | Value |
| :--- | :--- |
| **Status** | **v1.1 — Confirmed Scope (Ready for UI Design & Build)** |
| **Product** | Android Stock Management & Daily Profit App |
| **Business** | Papry's Kitchen (online homemade food business) |
| **Event Context** | Multi-product food fair staffed by a team across multiple Android phones |
| **Platform & Distribution** | **Android only** — direct **APK install** (no Play Store review delay required) |
| **Currency** | **BDT (`৳`)** — Bangladeshi Taka |
| **Connectivity Model** | **Offline-first + Real-time multi-device team sync** |
| **Last Updated** | 2026-12-25 |

---

## 1. Problem Statement & Opportunity

Papry's Kitchen brings a large catalog of homemade food items to a busy fair with multiple team members working at the stall. Without a shared live system, tracking product quantities, processing costs, daily fair expenses, and actual daily profit via paper notebooks or chat messages causes:

- **Overselling and missed restocks** because teammates on different phones don't see each other's sales.
- **Lost visibility under spotty fair internet** when web-only tools freeze or lose entries.
- **Distorted profit numbers** when processing costs, stall expenses (rent, transport, ice, packaging), or price edits aren't captured accurately.
- **Slow lookup & exhausting closeout** when counting and reconciling dozens of products at the end of a long fair day.

This Android app equips the Papry's Kitchen team with one fast, photo-driven, offline-safe, real-time-synced tool to manage products, log sales instantly, reconcile stock at closing, and see exact daily profit in BDT (`৳`).

---

## 2. Confirmed Product Scope (MVP vs. Future)

### Confirmed MVP Goals (Phase 1 — Fair Ready)
1. **Product Catalog CRUD + Photos:** Add, edit, safely delete/archive products with compressed images, categories, processing cost (`৳`), selling price (`৳`), and stock count.
2. **Real-Time Multi-Device Team Sync + Offline Mode:** Every team member's Android phone works offline with zero interruption and syncs changes automatically via atomic deltas when connected.
3. **Dual Sales & Stock Workflow:**
   - **During the fair:** Fast **Tap-to-Sell (`+1`)** and **Multi-Item Cart** checkout.
   - **At closing:** **End-of-Day Physical Stock Reconciliation** (`Expected vs. Actual Count`) with variance classification.
4. **Daily Operating Expenses:** Track day-level fair expenses (stall rent, transport, ice, extra packaging bags, etc.) deducted from profit.
5. **Exact Daily Profit Reporting (`৳`):** Live dashboard calculating Net Sales, COGS, Gross Profit, Daily Expenses, and **Net Daily Profit** using immutable cost/price snapshots.
6. **Direct Android APK Distribution:** Smooth sideloaded install across team phones with a stable signing keystore so updates never wipe unsynced data.

### Explicitly Deferred (Post-MVP / P1–P2)
> [!NOTE]
> These items were intentionally left out of the Phase 1 MVP to keep the build fast and stall-ready before the fair. They remain clean extension points in the data model.

- **P1 (Quick Fast-Follow):** Wastage / spoilage & free-sample cost deduction from profit, payment method breakdown (`Cash` / `bKash` / `Nagad` / `Card`), Owner PIN to mask cost/profit on staff phones, multi-day fair event carryover, decimal quantities (e.g., `0.5 kg`).
- **P2 (Post-Fair Growth):** Recipe/ingredient BOM auto-costing, Bluetooth thermal receipt printing, barcode/QR labels, iOS build, online order integration (Facebook/WhatsApp/website).

---

## 3. Target Users

| Role | Typical Person | Primary Actions |
| :--- | :--- | :--- |
| **Owner / Admin** | Papry | Full catalog management (create/edit/delete products, set cost & price), manage team join code, add daily expenses, run end-of-day stock reconciliation, review daily profit & export summary. |
| **Team Member / Staff** | Fair stall teammate | Browse/search live product grid, log quick sales or multi-item carts, record mid-day restocks, assist with end-of-day physical counts. *(Optional Owner PIN cost-hiding deferred to P1.)* |

---

## 4. End-to-End Fair Workflow

```mermaid
flowchart LR
    A["Pre-Fair Setup\nOwner adds products, photos,\ncost (৳), price (৳), opening stock"] --> B["Sync to Team Phones\nTeammates install APK &\njoin Papry's Kitchen workspace"]
    B --> C["Open Fair Day\nVerify opening stock &\nlog daily expenses (rent, ice, bags)"]
    C --> D["During Fair Rush\nQuick Tap-to-Sell or Cart;\nlive sync + offline queue"]
    D --> E["Mid-Day Restock / Void\nAdd fresh batch (+Qty)\nor undo/void mistaken sale"]
    E --> D
    D --> F["End-of-Day Reconciliation\nEnter physical remaining stock;\nresolve Expected vs. Actual variance"]
    F --> G["Daily Profit Report (৳)\nSales - COGS - Expenses\n= Net Daily Profit + Share"]
```

---

## 5. Functional Requirements

Priority tiers: **P0** = Must-have for fair MVP · **P1** = Fast-follow enhancement · **P2** = Future backlog.

### 5.1 Product Catalog (CRUD + Images)

| ID | Requirement | Priority | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **CAT-1** | Create product with Name, Photo, Category, Unit label (e.g., `pcs`, `box`, `jar`, `plate`), Processing Cost (`৳`), Selling Price (`৳`), Initial Stock, Low-Stock Threshold, and optional SKU/Notes. | P0 | Required fields validated (`selling_price >= 0`, `processing_cost >= 0`, `stock >= 0`). Form displays live **Unit Profit (`৳`)** and **Margin (%)** preview. |
| **CAT-2** | Add, replace, or remove product image from **Android Camera** or **Android Photo Picker / Gallery**. | P0 | Images auto-resize/compress (max 1024px WebP/JPEG, ~100–250 KB) + ~20 KB cached thumbnail for fast scrolling and low mobile-data sync. Uses Android Photo Picker (no broad media permission required on Android 13+). |
| **CAT-3** | Edit any product detail (name, photo, category, cost, price, stock threshold, active status). | P0 | Editing `processing_cost` or `selling_price` applies **only to future sales**. Past sales and historical daily profit remain locked via transaction snapshots. |
| **CAT-4** | Safely delete or archive products. | P0 | Products with **no** sales or movement history can be permanently deleted after confirmation. Products **with** history are **soft-deleted (archived)** so past daily reports never break. |
| **CAT-5** | Search, category chips, status filters, and sorting for large catalogs. | P0 | Instant local search (< 100ms) by name/SKU; horizontal category chips (`All`, `Snacks`, `Meals`, `Desserts`, `Drinks`, etc.); filters (`In Stock`, `Low Stock`, `Sold Out`); sort by Name, Best Selling, Lowest Stock, Highest Profit. |
| **CAT-6** | Duplicate product & Active/Hidden toggle. | P1 | Duplicate similar items in 1 tap (e.g., *Chicken Momo* → *Beef Momo*) to speed up bulk catalog entry. |

### 5.2 Stock Management & Movement Ledger

| ID | Requirement | Priority | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **STK-1** | Display live available stock across all team phones with status pills (`Normal`, `Low Stock`, `Sold Out`). | P0 | Updates instantaneously on the local phone and broadcasts to teammates within ~1–3 seconds when online. |
| **STK-2** | Append-only typed stock movements: `OPENING`, `RESTOCK (+)`, `SALE (-)`, `VOID_REVERSAL (+)`, `RECONCILIATION (±)`, `MANUAL_ADJUST (±)`. | P0 | Every movement records client UUID, timestamp, product, integer quantity delta, staff name/device, and optional note. Never silently overwrites history. |
| **STK-3** | Oversell warning without deadlocking the queue. | P0 | If tapping to sell brings stock below 0 (e.g., two phones sell the last item offline), show non-blocking warning (`Stock low/negative — reconcile later`) and **never drop a real customer sale**. |
| **STK-4** | **End-of-Day Physical Stock Reconciliation** screen. | P0 | Lists every active product with `Opening + Restock - Sold = Expected` and an input for `Actual Counted`. Auto-computes `Variance = Actual - Expected`. Staff classify any non-zero variance as: **Unlogged Sale** (creates a sale record so revenue & profit match reality), **Count Correction** (adjusts stock only), or **Damaged / Missing Note** (adjusts stock with note). |
| **STK-5** | Wastage/spoilage & free-sample cost tracking directly deducted from profit. | P1 | Adds `WASTAGE (-)` and `SAMPLE (-)` movement types with cost impact in Net Profit. |
| **STK-6** | Decimal quantities for items sold by weight (e.g., `0.5 kg`). | P1 | Per-product toggle to permit decimal quantities; MVP defaults to whole units. |

#### Worked Reconciliation Example

| Product | Opening | Restock | Logged Sold | Expected | Actual Counted | Variance | Resolution Example |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| Chocolate Brownie (box) | 30 | +10 | 28 | 12 | 10 | **-2** | Mark **Unlogged Sale** → logs 2 sold (`+৳` revenue & COGS) |
| Beef Tehari (plate) | 40 | 0 | 35 | 5 | 5 | **0** | Matched — ready to close |
| Mango Pickle (jar) | 20 | 0 | 14 | 6 | 7 | **+1** | Mark **Count Correction** → updates stock to 7 |

### 5.3 Sales Logging (Fast Rush-Hour Mode)

| ID | Requirement | Priority | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **SLS-1** | **Quick Tap-to-Sell (`+1`)** mode on the photo grid. | P0 | Single-item sale logged in **≤ 2 taps** with haptic feedback, immediate stock decrement, and a 5-second **Undo** toast. |
| **SLS-2** | **Cart / Multi-Item Checkout** mode for multi-product buyers. | P0 | Tap items to add to cart, adjust qty with `− / +` steppers, apply optional flat (`৳`) or `%` discount, optional cash-received calculator showing **Change Due (`৳`)**, and tap `Complete Sale`. |
| **SLS-3** | Today's Sales Log + Void/Undo. | P0 | Shows recent sales (with timestamp, teammate name, items, total). Voiding reverses stock via `VOID_REVERSAL (+)` and updates profit immediately without deleting audit history. |
| **SLS-4** | Price & cost snapshots on every `SALE_ITEM`. | P0 | Saves `unit_cost_snapshot` and `unit_price_snapshot` at transaction time. |
| **SLS-5** | Payment method tagging (`Cash`, `bKash`, `Nagad`, `Rocket`, `Card`). | P1 | Adds per-method daily totals for cash-box & mobile-wallet verification. |

### 5.4 Daily Operating Expenses & Profit Calculator

All amounts are calculated in **BDT (`৳`)** per calendar day (fair day) using snapshotted unit prices and costs:

$$\text{Unit Profit} = \text{Selling Price} - \text{Processing Cost}$$

$$\text{Unit Margin (\%)} = \frac{\text{Selling Price} - \text{Processing Cost}}{\text{Selling Price}} \times 100$$

$$\text{Net Sales} = \sum (\text{Qty Sold} \times \text{Unit Price Snapshot}) - \text{Discounts}$$

$$\text{COGS} = \sum (\text{Qty Sold} \times \text{Unit Cost Snapshot})$$

$$\text{Gross Profit} = \text{Net Sales} - \text{COGS}$$

$$\text{Net Daily Profit} = \text{Gross Profit} - \text{Daily Operating Expenses}$$

*(Future P1 extension: subtracting `Wastage & Sample Cost` directly inside Net Daily Profit.)*

| ID | Requirement | Priority | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **PRF-1** | **Daily Operating Expenses** module (CRUD). | P0 | Add/edit/delete expenses for the selected day with Category (`Stall Rent`, `Transport`, `Ice / Cooling`, `Packaging / Bags`, `Utilities`, `Team Meals`, `Other`), Title, Amount (`৳`), optional Note, and synced teammate stamp. |
| **PRF-2** | **Daily Profit Dashboard** with date picker. | P0 | Prominent **Net Daily Profit (`৳`)** hero card (green profit / red loss) plus breakdown cards: **Net Sales**, **Discounts**, **COGS**, **Gross Profit**, **Daily Expenses**, **Items Sold**, and **Unsold Stock Value (at cost)**. |
| **PRF-3** | **Product-Level Profit Breakdown**. | P0 | Per-product table showing Units Sold, Revenue (`৳`), Cost (`৳`), Profit (`৳`), and Margin (`%`); sortable by Best Sellers, Highest Profit, or Remaining Stock. |
| **PRF-4** | **Share & Export Daily Summary**. | P0 | One-tap **Copy / Share to WhatsApp** formatted text summary (`৳` totals + top 5 items + expenses + net profit) and CSV export of products, sales, expenses, and movements. |
| **PRF-5** | Cumulative multi-day / date-range summary. | P1 | Roll up multiple fair days into one total fair profit view. |

### 5.5 Real-Time Multi-Device Team Sync & Offline Resilience

| ID | Requirement | Priority | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **SYN-1** | **Workspace Pairing / Team Login**. | P0 | Owner creates the *Papry's Kitchen* workspace and generates a **Team Join Code** (or email/password accounts). Teammates install the APK, enter their display name + join code, and immediately pull the full product catalog and thumbnails. |
| **SYN-2** | **Offline-First Local Write Queue**. | P0 | All creates/edits/sales/expenses/reconciliations write to local SQLite first with a **client-generated UUID** (idempotency key) so retries never duplicate sales or stock deductions. |
| **SYN-3** | **Conflict-Free Atomic Stock Sync**. | P0 | Sync pushes `STOCK_MOVEMENT` deltas (`-1`, `+20`), never raw `current_stock` overwrites. Two teammates selling simultaneously offline both preserve their sales cleanly. |
| **SYN-4** | **Visible Sync Status Indicator**. | P0 | Persistent top-bar pill: `Synced` (green), `Syncing…` (blue), `Offline · N pending` (amber), `Retry Sync` (red, tappable). |
| **SYN-5** | **Background Image Sync**. | P0 | Captured photos appear instantly locally; compressed photo uploads to cloud storage in the background when online. Other phones lazy-download and cache thumbnails on disk. |
| **SYN-6** | **Product Metadata Conflict Rule**. | P0 | Last-write-wins by server/UTC `updated_at` for product edits (name, price, cost, category); archived state takes precedence over stale unarchived edits. |
| **SYN-7** | **Owner PIN Privacy Lock** (hide costs/profit on staff phones). | P1 | Deferred — in MVP, team members trustingly share access; schema includes `USER.role` so PIN gating drops in cleanly later. |

### 5.6 Android APK Packaging & Updates

| ID | Requirement | Priority | Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **APK-1** | Signed universal/split release APK (`minSdk 24` / Android 7.0+ recommended for broad phone support). | P0 | Signed with **one consistent release keystore** stored safely so new APKs upgrade in place **without uninstalling** (preserving offline queue data). |
| **APK-2** | Lightweight APK size & install guide. | P0 | Target APK size ≤ 30–40 MB; include 1-page team install checklist (enable *Install unknown apps*, grant Camera permission, sign in with Join Code). |
| **APK-3** | Optional in-app update notice. | P1 | Checks a lightweight version config when online and prompts teammates to download a newer APK link if a fair-eve bugfix ships. |

---

## 6. Information Architecture & Core Screens

4-tab bottom navigation engineered for **one-handed thumb operation**:

1. **Sell** *(Default fair-day screen)*
   - Header: Date badge, Search icon/bar, **Sync Status pill**, `Quick +1` / `Cart` toggle.
   - Category filter chips (`All`, `Snacks`, `Meals`, `Desserts`, `Drinks`, etc.).
   - 2- or 3-column photo grid: thumbnail, short name, selling price (`৳`), color-coded live stock badge (`12 left` / `Low: 3` / `Out`).
   - Sticky bottom bar (in Cart mode): item count, total (`৳`), `Checkout`.
2. **Products**
   - Search, category/status filters, sort dropdown, `+ Add Product` FAB.
   - Product list cards showing thumbnail, name, category, selling price (`৳`), processing cost (`৳`), unit profit (`+৳X / Y%`), stock badge, and quick Edit/Archive menu.
   - Add/Edit form with Camera/Gallery picker, live **Profit Preview** card, and validation.
3. **Stock**
   - Three sub-tabs:
     - **Restock / Adjust** (fast `+` / `−` buttons with reason note)
     - **Closeout Count** (`Expected` vs `Actual Counted` table, variance chips, resolution action)
     - **Movement Log** (timestamped, filterable audit trail showing who did what)
4. **Profit**
   - Date switcher + **`Share WhatsApp Summary`** / **`Export CSV`** buttons.
   - Hero card: **Net Daily Profit (`৳`)** + net margin %.
   - Financial breakdown rows: `Net Sales`, `− Discounts`, `− COGS`, `= Gross Profit`, `− Daily Expenses`, `= Net Daily Profit`, plus `Unsold Stock Value (at cost)`.
   - **Daily Expenses** section (`+ Add Expense` button & editable list).
   - **By Product** performance list (sold qty, revenue, cost, profit, margin %).
5. **Settings** *(gear icon in header)*
   - Team Workspace & Join Code, Connected Devices / Pending Sync Queue inspector, Categories manager, Manual Backup/Export JSON, App Version info.

---

## 7. Proposed Data Model

```mermaid
erDiagram
    WORKSPACE ||--o{ USER : has
    WORKSPACE ||--o{ CATEGORY : defines
    WORKSPACE ||--o{ PRODUCT : owns
    WORKSPACE ||--o{ SALE : records
    WORKSPACE ||--o{ EXPENSE : incurs
    CATEGORY ||--o{ PRODUCT : classifies
    PRODUCT ||--o{ STOCK_MOVEMENT : tracks
    PRODUCT ||--o{ SALE_ITEM : appears_in
    SALE ||--o{ SALE_ITEM : contains
    USER ||--o{ SALE : logs
    USER ||--o{ STOCK_MOVEMENT : logs
    USER ||--o{ EXPENSE : logs

    WORKSPACE {
        uuid id PK
        string name
        string currency_code
        string join_code
        datetime created_at
    }

    USER {
        uuid id PK
        uuid workspace_id FK
        string display_name
        string role
        string device_id
        datetime created_at
    }

    CATEGORY {
        uuid id PK
        uuid workspace_id FK
        string name
        int sort_order
        datetime updated_at
    }

    PRODUCT {
        uuid id PK
        uuid workspace_id FK
        uuid category_id FK
        string sku
        string name
        string local_image_path
        string remote_image_url
        string unit_label
        decimal processing_cost_bdt
        decimal selling_price_bdt
        int cached_stock
        int low_stock_threshold
        boolean is_active
        boolean is_archived
        datetime updated_at
    }

    STOCK_MOVEMENT {
        uuid id PK
        uuid workspace_id FK
        uuid product_id FK
        uuid user_id FK
        date business_date
        string type
        int qty_delta
        decimal unit_cost_snapshot_bdt
        string reference_sale_id
        string note
        string sync_status
        datetime created_at
    }

    SALE {
        uuid id PK
        uuid workspace_id FK
        uuid user_id FK
        date business_date
        decimal subtotal_bdt
        decimal discount_bdt
        decimal net_total_bdt
        string status
        string note
        string sync_status
        datetime created_at
    }

    SALE_ITEM {
        uuid id PK
        uuid sale_id FK
        uuid product_id FK
        int quantity
        decimal unit_cost_snapshot_bdt
        decimal unit_price_snapshot_bdt
        decimal line_total_bdt
    }

    EXPENSE {
        uuid id PK
        uuid workspace_id FK
        uuid user_id FK
        date business_date
        string category
        string title
        decimal amount_bdt
        string note
        string sync_status
        datetime updated_at
    }
```

### Data Integrity Guarantees
1. **Idempotent client UUIDs:** Every record is generated on-device with a UUIDv4 so offline retries never double-count sales, movements, or expenses.
2. **Exact money representation:** Store BDT amounts as integer minor units (paisa) or exact `NUMERIC(12, 2)` — never IEEE floats. Display `৳1,250` cleanly when `.00`, or `৳1,250.50` when fractional.
3. **Immutable transaction snapshots:** Profit queries always read `SALE_ITEM.unit_cost_snapshot_bdt` and `unit_price_snapshot_bdt`.
4. **Ledger-derived stock:** `cached_stock` is always reconcilable as `SUM(STOCK_MOVEMENT.qty_delta)` for the product.
5. **Local business date (`Asia/Dhaka` / device local):** Tag `business_date` using the local fair date (not raw UTC) so late-night sales past 18:00 UTC don't roll into the next day in Bangladesh (`UTC+6`).

---

## 8. Non-Functional Requirements

| Area | Target |
| :--- | :--- |
| **Performance** | 60 fps scrolling with 200+ products & cached photo thumbnails; cold launch < 2.5s on budget/mid-range Android phones (3–4 GB RAM). |
| **Offline & Sync** | 100% of core fair tasks work offline; automatic exponential-backoff retry when connectivity returns; 0 lost transactions across app restarts or battery swaps. |
| **Data Usage** | Compressed thumbnails (~20 KB) + full compressed image (~150 KB) minimize mobile-data burn at crowded fairs. |
| **Outdoor Readability** | High-contrast **Light Mode** default for bright fair tent/daylight conditions; ≥ 48×48 dp tap targets; tabular numerals for aligned `৳` columns. |
| **Battery Efficiency** | Avoid busy polling loops; use push/realtime channel when app is foregrounded + WorkManager sync flush on reconnect. |
| **Safety & Recovery** | Confirmation dialogs before Delete/Archive/Void; Undo toast on quick-sell; manual JSON/CSV export backup. |

---

## 9. Recommended Technical Architecture

| Layer | **Option A: Flutter + Supabase (Recommended)** | Option B: Flutter + Firebase | Option C: Native Kotlin + Supabase |
| :--- | :--- | :--- | :--- |
| **UI & APK Build** | **Flutter** (`flutter build apk --release`, smooth grids, optional future iOS for free) | Flutter | Jetpack Compose (Android-only, smallest APK) |
| **Local Offline DB** | **Drift (SQLite)** with explicit outbox sync queue | Firestore built-in offline cache | **Room (SQLite)** with explicit outbox queue |
| **Cloud Backend & Real-Time Sync** | **Supabase** (Postgres + Auth + Storage + Realtime channels) | Firebase (Firestore + Storage + Auth) | Supabase |
| **Why Pick It** | Best fit for **exact relational profit math, append-only stock movement ledger, idempotent SQL upserts, and low-cost free tier** | Fastest prototyping for simple realtime listeners; trickier for SQL-style profit aggregation & reporting | Best if you already write Kotlin/Android exclusively |

> [!TIP]
> **Recommended Stack:** **Flutter + Drift (SQLite) + Supabase (Postgres, Storage, Realtime)** — gives rock-solid relational integrity for `৳` profit math and append-only stock deltas, great performance on mid-range Android devices, simple release APK distribution, and generous free-tier headroom for Papry's Kitchen's fair.

---

## 10. Phased Delivery Plan

| Phase | Target | Deliverable |
| :--- | :--- | :--- |
| **Phase 1: Core Local MVP** | Build Sprint 1 | Flutter Android project, Drift SQLite schema, Product CRUD + Camera/Photo Picker + compression, categories/search/filter, Quick `+1` & Cart sales, Daily Expenses, Profit Dashboard (`৳`), WhatsApp summary & CSV export. |
| **Phase 2: Real-Time Team Sync & Closeout** | Build Sprint 2 (Pre-Fair!) | Supabase backend + Storage + Join Code onboarding, idempotent outbox sync queue + live Realtime updates + background image upload, End-of-Day Physical Stock Reconciliation screen, signed release APK + team dry-run test. |
| **Phase 3: Post-MVP Fair Enhancements** | Fast-Follow (P1) | Wastage/sample cost deduction, `Cash/bKash/Nagad/Card` payment split, Owner PIN cost lock, multi-day fair carryover, decimal weight units (`kg`/`g`), in-app APK update prompt. |
| **Phase 4: Business Growth** | Future (P2) | Recipe/ingredient BOM cost calculator, thermal receipt printer, QR/barcode labels, online order integration, iOS build. |

---

## 11. Pre-Fair Dry-Run Checklist & Success Metrics

### Pre-Fair Acceptance Test (Run 1–2 Days Before Fair)
- Install release APK on **all team phones** and join the workspace.
- Upload real product catalog + photos; confirm thumbnails load on every phone.
- Turn on **Airplane Mode** on 2 phones, log 10 overlapping sales + 1 expense + 1 restock, reconnect, and verify **exact stock & Net Profit (`৳`) match on every device**.
- Run one mock **End-of-Day Reconciliation** with an intentional `-2` variance and verify Net Profit updates correctly.

### Success Metrics
- **Log Speed:** ≤ 2 taps / ≤ 3 seconds for a single-item sale.
- **Sync Freshness:** ≤ 3 seconds live propagation across stall phones on 4G/Wi-Fi.
- **Data Reliability:** **0 lost sales or stock adjustments** during offline windows.
- **Closeout Speed:** Full stock reconciliation + daily profit check finished in **< 5 minutes** after stall close.
