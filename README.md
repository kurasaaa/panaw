# PANAW

**PANAW** (formerly TRIKEFAIR) is a tricycle fare, route and pick-up app for Guimaras, Philippines. A server computes the fare from a fare rule, locks it before the trip starts, and issues a signed receipt that anyone can check by scanning a QR code. The same web app is packaged as an Android app with Capacitor.

> Fare figures are provisional or demonstration data. Only the New Poblacion TODA Terminal has project data of its own, and even that is not yet verified against the Buenavista Sangguniang Bayan ordinance. See [Limitations](#limitations-and-future-improvements).

## Project Overview

- Passengers pick a municipality, terminal and destination, see the fare and route, and request a pick-up or ride.
- Drivers go online, accept pick-ups and trips, and report their location.
- An administrator (the "monitor") edits rules, closes road segments, removes listings and approves drivers.
- Coverage: the five municipalities of Guimaras (Buenavista, Jordan, Nueva Valencia, San Lorenzo, Sibunag).
- Two run modes, shown in the app:
  - **Connected centralized mode**: every phone talks to one Node.js server (Render + Neon PostgreSQL).
  - **Local demo mode**: the Android build runs the same backend code on the phone, with no internet.

## Engineering Background

Tricycle fares are set by ordinance but agreed verbally, and that gap is where overcharging happens. PANAW makes the fare a server-side fact:

- No client sends a peso amount. Clients send inputs (destination, passenger count, hire type, discount claims) and the server returns the money.
- No endpoint changes a fare after it is locked.
- The night window uses the server clock, not the phone clock.

## Components and Hardware

Not applicable: PANAW is software only. It uses the phone's GPS through the browser/WebView. Infrastructure is listed under [Deployment and Infrastructure](#deployment-and-infrastructure).

## Software and Technologies

| Part | Use |
|---|---|
| Node.js 18+ (22 on Render) | Server, using the built-in `http` module |
| `pg` 8 (the server's only dependency) | PostgreSQL storage when `DATABASE_URL` is set |
| Plain HTML/CSS/JavaScript | Passenger app, driver console, monitor, receipt and tracking pages |
| Leaflet (bundled in `public/vendor/leaflet`) | Maps |
| QR encoder (`public/vendor/qrcode.js`, MIT, Kazuhiko Arase) | Receipt QR codes |
| Inter, JetBrains Mono, Space Grotesk (`packaging/fonts`) | Fonts bundled for offline use |
| Capacitor 8 (`@capacitor/android`, `core`, `cli`) | Android packaging, app id `com.panaw.app` |
| Gradle (`android/gradlew`) | Builds the APK |
| Render + Neon | Free hosting and database |
| Playwright (`playwright-core`, installed on demand) | Browser QA tests in `design/qa` |

## System Architecture

```mermaid
flowchart LR
  subgraph Phone["Android app (Capacitor WebView) or browser"]
    UI["Passenger app / driver console / monitor"]
    LOCAL["packaging/embedded runtime<br/>(local demo mode)"]
  end
  subgraph Server["Render web service panaw-api (server.js)"]
    API["/api/* routes"]
    FARE["src/fare.js fare engine"]
    NET["src/network.js route engine"]
    HUB["src/hub.js accounts, rides, safety, listings"]
    TRIPS["src/trips.js trip lifecycle + signed receipts"]
    DB["src/db.js datastore"]
  end
  PG[("Neon PostgreSQL")]
  JSON[("data/db.json (laptop)")]
  DATA["data/*.json rules, terminals, routes, destinations"]
  UI -- "online build: HTTPS" --> API
  UI -- "offline build" --> LOCAL
  LOCAL --> FARE & NET & HUB & TRIPS
  API --> FARE & NET & HUB & TRIPS
  FARE & NET --> DATA
  TRIPS & HUB --> DB
  DB --> PG
  DB -.-> JSON
```

The same `fare.js`, `network.js`, `hub.js` and `trips.js` run on the server and, copied into the APK by `scripts/build-www.js`, on the phone.

## Working Principle

1. The passenger chooses a municipality, terminal and destination. `network.js` finds the shortest route over the road graph (`data/routes.json`), honouring closed segments.
2. `POST /api/quote` returns a fare from `fare.js` without storing anything.
3. `POST /api/trips` recomputes the fare on the server and locks the trip (`status: locked`). Any amount in the request body is ignored.
4. A driver accepts (`accepted`), then starts (`in_progress`). Location and deviation events are posted to the trip.
5. The trip is completed or cancelled. On completion the server signs the receipt (HMAC-SHA256 over `trip id | total | lockedAt`, first 12 hex characters).
6. The receipt page (`/receipt`) is opened from the QR code and the signature is verified against the server.
7. In the PANAW app flow, passengers sign up or log in (`/api/hub/*`), request a pick-up or ride, and can share a public tracking link (`/api/track/:token`) with an emergency contact.

## Deployment and Infrastructure

This section replaces the circuit and pin sections.

| Item | Value |
|---|---|
| Hosting | Render web service `panaw-api` (`render.yaml`), Singapore region, free plan (sleeps after 15 minutes idle; the first request is slow) |
| Root directory | `trikefair_final/trikefair` |
| Build / start | `npm ci --omit=dev` / `node server.js` |
| Health check | `GET /api/health` |
| Database | Neon PostgreSQL via `DATABASE_URL` (Render's disk is wiped on every deploy). Without it, `data/db.json` is used |
| Android app id | `com.panaw.app` (`capacitor.config.json`) |
| Online APK server | `packaging/environments.json` (`https://panaw-api.onrender.com`) |

Environment variables (set on the host, never committed):

| Variable | Purpose |
|---|---|
| `DATABASE_URL` | Neon connection string (ends `?sslmode=require`) |
| `DRIVER_PINS` | `unitId:pin,unitId:pin`. Driver actions need the matching `X-Driver-Pin` header. Unset means open (laptop demo) |
| `ADMIN_KEY` | Monitor password, sent as `X-Admin-Key`. Render generates it. Unset means open |
| `PORT` | Server port (default 3000) |
| `PANAW_DEMO=1` | Adds sample accounts and simulated trikes (laptop demo only) |
| `TRIKEFAIR_SECRET` | Receipt-signing key. Set it in production (see Limitations) |

## Roles and Access

| Role | What they do | Access |
|---|---|---|
| Passenger | Quote, book, request pick-up, track, rate, list places | Account token (`Authorization: Bearer`) for the PANAW app; quotes and receipts are public |
| Driver | Go online, accept/decline pick-ups and trips, send location | `X-Driver-Pin` for their unit id; app drivers go online only after the admin approves them |
| Admin (monitor) | Edit rules and network, close segments, remove listings, approve drivers, reset | `X-Admin-Key` |

Passwords are stored as scrypt hashes. Login attempts are limited to 10 failures per 10 minutes per IP.

## API Routes

Defined in `trikefair_final/trikefair/server.js`.

| Group | Routes |
|---|---|
| Rules and network | `GET /api/rules`, `GET /api/network`, `GET /api/health` |
| Fare and trips | `POST /api/quote`, `POST /api/trips`, `GET /api/trips`, `GET /api/trips/:id`, `POST /api/trips/:id/{accept,start,events,complete,cancel}`, `GET /api/trips/:id/receipt`, `GET /api/trip-records` |
| Reports | `POST /api/reports`, `GET /api/reports` |
| Places | `GET /api/places`, `POST /api/places`, `POST /api/places/:id/delete` |
| Pick-ups | `POST /api/pickups`, `GET /api/pickups`, `GET /api/pickups/:id`, `POST /api/pickups/:id/{accept,decline,arrived,cancel}` |
| Vehicles | `GET /api/vehicles`, `POST /api/vehicles/:id/location`, `POST /api/vehicles/:id/offline`, `POST /api/drivers/:id/check` |
| PANAW app hub | `GET /api/hub/view`, `POST /api/hub/:action` (login, signup, logout, ...), `GET /api/track/:token` |
| Admin | `POST /api/admin/{rules,network,reset}`, `POST /api/admin/places/:id/remove`, `GET /api/admin/app-drivers`, `POST /api/admin/app-drivers/:id/approve` |

Pages: `/` (app), `/classic`, `/driver`, `/monitor`, `/receipt`.

## Control Logic and Algorithms

### Fare calculation (`src/fare.js`)

```text
extraKm    = max(0, distanceKm - baseKm)
singleBase = base + extraKm * perKm          (regular or special rates)
night      = hour >= nightStart OR hour < nightEnd   (server clock; applies only if nightSurchargeEnabled)
regular:  each passenger pays singleBase (+ night rate); total = sum of rounded shares
special:  one whole-unit fare singleBase (+ night rate), split among the passengers
discount: discounted passengers pay gross * (1 - discountRate)
rounding: every share is rounded to fareStep; total = exact sum of the rounded shares
```

Passengers are clamped to 1-4. Discount types: student (LGU ordinance), senior (RA 9994), PWD (RA 10754).

Rates in `data/rules.json` (Buenavista provisional matrix):

| Setting | Value |
|---|---|
| Regular base fare / base distance / per extra km | P15 / 2 km / P1 |
| Special (whole unit) base / per extra km | P25 / P2 |
| Fare step | P0.25 |
| Discount | 20% |
| Night surcharge | 15%, disabled by default; window 22:00 to 04:00 |
| Route deviation tolerance | 0.35 km |

`data/fare_rules.json` holds the rule sets assigned to terminals through `fareRuleId`:

| Rule set | Status |
|---|---|
| `trikefair_buenavista` | PROVISIONAL; reads `rules.json`; used by New Poblacion TODA Terminal |
| `demo_sample` | DEMO / SAMPLE RATE: regular P25 for the first 2 km then P1/km, special P70 then P20/km, step P5; used by the five other terminals in `terminals.json` |
| `npbtoda_card` | New Poblacion TODA fare card; defined in the file but not assigned to any terminal in `terminals.json` |

Example (regular, 1 passenger, 4.6 km, no discount, no night, Buenavista rates): 15 + (4.6 - 2) x 1 = P17.60, rounded to the P0.25 step = P17.50.

### Trip states (`src/trips.js`)

`locked` -> `accepted` -> `in_progress` -> `completed`, or `cancelled`. Closed trips cannot change.

### Receipt signature

`HMAC-SHA256(secret, "<id>|<total>|<lockedAt>")`, first 12 hex characters, upper case, compared in constant time.

### Route engine (`src/network.js`)

Shortest path over the nodes and edges in `data/routes.json`, with road closures set from the monitor. Road distances were estimated from surveyed coordinates with a 1.3 road factor (note in `rules.json`).

## Installation and Setup

### Run the server on a laptop

```bash
cd trikefair_final/trikefair
npm install            # installs pg only
node server.js         # http://localhost:3000, driver console at /driver
```

For a two-device demo, join the same Wi-Fi and open the printed "On this network" address on the phone. If the phone cannot connect, allow Node.js through Windows Firewall (private networks), or run `netsh advfirewall firewall add rule name="PANAW" dir=in action=allow protocol=TCP localport=3000` in an admin prompt. To wipe data, `POST /api/admin/reset` or delete `data/db.json` and restart.

### Deploy to Render

1. Render, New, Blueprint, pick this GitHub repo (`render.yaml` is used).
2. Enter `DATABASE_URL` (Neon) and `DRIVER_PINS` when asked. `ADMIN_KEY` is generated; read it in the service's Environment tab.
3. If the service URL differs from the default, update `packaging/environments.json`.

### Build the Android app (Windows)

```bash
npm install
npm run apk            # offline build (local demo mode) -> PANAW.apk
npm run apk:online     # online build, calls the Render server -> PANAW-online.apk
```

Each runs `scripts/build-www.js` (copies the web app and packaging layer into `www/`), `npx cap sync android`, then Gradle `assembleDebug`. The Android SDK and a JDK are required. `scripts/make-icons.ps1` and `scripts/fetch-fonts.js` regenerate icons and fonts.

## Testing and Validation

Server tests (no hardware, no extra packages):

```bash
cd trikefair_final/trikefair
node tests/run-tests.js
```

They cover fare regression against golden outputs (`tests/fixtures/fare-golden.json`), the route engine and closures, data validation, and the API on a temporary copy of the app (receipt signing, PIN and admin-key enforcement, pick-ups, listings, accounts, tracking link, driver approval, reset). Result when this README was written: **53 passed, 0 failed**.

Browser tests in `design/qa` drive Microsoft Edge through Playwright against the built HTML, for example `controls.test.js` (125 control checks) and `recheck.test.js` (real app build). They were not re-run for this README. Tests on physical phones are not documented in the project files. To run them:

```bash
cd design/qa
npm install --no-save playwright-core@1.48.2      # once; uses your installed Edge, downloads no browser
node ../build-redesign.js
node controls.test.js ../panaw-redesign.html      # 125 end-to-end control checks
node recheck.test.js ../../trikefair_final/trikefair/public/app.html   # real app build (no demo accounts)
```

## Limitations and Future Improvements

- Fare data is provisional or demo: the Buenavista ordinance number is a placeholder in `rules.json`, and every terminal except New Poblacion is a demo terminal whose location still needs verifying.
- Distances are estimated from coordinates (1.3 road factor), not measured.
- Only tricycles have routes and fares; jeepney and multicab are placeholders in `transport_modes.json`.
- `src/trips.js` falls back to a built-in signing key if `TRIKEFAIR_SECRET` is not set, so set it on any public server.
- With `DRIVER_PINS` and `ADMIN_KEY` unset, access is open; this is meant only for a laptop demo.
- The free Render plan sleeps when idle.

## Repository Structure

```text
.
├── README.md, render.yaml, package.json, capacitor.config.json
├── trikefair_final/trikefair/      the web app and server (folder name is historical)
│   ├── server.js                   HTTP server and API routes
│   ├── src/                        fare, trips, network, hub, pickups, places, db
│   ├── data/                       rules, fare_rules, terminals, routes, destinations, ...
│   ├── public/                     app, driver, monitor, receipt, track pages; vendor/
│   └── tests/                      run-tests.js and fixtures
├── android/                        Capacitor Android project
├── packaging/                      offline runtime, fonts, environments.json
├── scripts/                        build-www.js, fetch-fonts.js, make-icons.ps1
└── design/                         prototype/redesign sources and QA tests (design/qa)
```

Local notes, reports and `.docx` files are kept out of git.
