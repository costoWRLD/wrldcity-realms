# API.md — city ledger realms (v0.4, source of truth)

Status per function: **built** (code + tests passing), or **planned** (step number from the
build order). Signatures marked planned may still change; every change is listed in the
changelog at the end.

Checked against gno commit `a9d308e` (2026-12-10) and the `chain/mainnet` tag (the code line the
Onyx testnet `onyx-1` runs). Uses `p/nt/grc20/v0`, `p/nt/grc721/v0`, `p/nt/avl/v0`.

---

## 1. Folder layout

```
city-realms/
├── API.md, README.md (later), SETUP-NOTES.md
├── gnowork.toml           marks this folder as a Gno workspace (packages find each other)
├── p/citycfg/             fixed rules + starting economy values (one file)
├── p/jobmath/             (step 4) epoch, price formula, destination hash; C# test vectors
├── r/credits/             GRC20 currency                         [step 1: built]
├── r/cars/                GRC721 cars + model registry           [steps 1–2: built]
├── r/market/              list / delist / buy / buy new          [step 3: built]
├── r/city/                registration [built], jobs, licences, upgrades, admin params
├── scripts/check.ps1      gno fmt + lint + test on every package (run before each commit)
├── scripts/sync-deps.sh   copies the standard gno packages we import into deps/ (git-ignored)
└── scripts/deploy.ps1     (later) testnet deploy/redeploy
```

Local package paths use the namespace `dev`: `gno.land/r/dev/city` etc. For the testnet the
deploy script rewrites `dev` to the deployer's `g1…` address.

Deploy order: `citycfg` → `jobmath` → `credits` → `cars` → `city` → `market`.
`market` imports `city` (to check registration); nothing imports `market`.

## 2. Trust model (plain language)

- A player signs one transaction calling `city` or `market`. Those realms learn who the player
  is from `cur.Previous().Address()` (filled in from the signature) and require a direct wallet
  call (`IsUserCall`), so another realm or a script cannot act for a player.
- `credits` and `cars` accept writes only from an allow-list of realm paths in `citycfg`
  (`cur.Previous().PkgPath()`), e.g. only `city` may mint.
- Admin = the deployer address `citycfg.Admin`. Admin-only: `cars.AddModel`, `city.SetParam`.
- A failed check panics. A panic inside another realm cannot be caught, so the whole
  transaction is cancelled: purchases are all-or-nothing.

## 3. Calling conventions for Unity

- **Writes**: one `MsgCall` signed by the player's wallet; all args are strings on the wire.
- **Reads**: ABCI query `vm/qeval`, data `gno.land/r/<ns>/city.Player("g1…")`. The result is a
  Gno string literal like `("{\"registered\":true,…}" string)`: strip the wrapper, unquote, parse JSON.
- **Errors**: panic messages start with a stable code, e.g. `ERR_CAP: …`.
- **Ids**: cars `"1"`, `"2"`…; jobs `bread`, `taxi`, `vip`; licence `taxi`; tiers `D C B A`;
  bodies `van hatch muscle supercar minibus lorry truck`.
- **Amounts**: whole credits (`int64`, 0 decimals).
- **Time**: Unix seconds from the chain's **block time** everywhere (Go `time.Now()` inside a
  realm returns the block time). Unity reads `city.Now()` or `now` in `JobBoard`/`Player`.

---

## 4. `p/citycfg` — numbers

**Fixed rules** (constants; change = redeploy):

| Constant | Value | Meaning |
|---|---|---|
| `EpochSeconds` | 1800 | 30-minute epochs |
| `MaxSubmitDelay` | 300 | submit within 5 min of `endTime` (wallet pop-up needs ≥ 2 min) |
| `LateRunWindow` | 900 | Option B only: a previous-epoch run must be submitted within 15 min of `startTime` |
| `MaxSpeedMps` | 90 | ≈ 324 km/h average; generous so honest players are never rejected |
| `*MinSeconds` | 30 | minimum run duration, each job |
| Destination tables | bread 8, taxi 6, vip 6 | placeholder road distances (metres); count = table length |
| Name rules | 3–16 chars, `a-z 0-9 _` | |

Placeholder distances (metres, by destination index):
bread `400 550 700 850 1000 1200 1400 1600`; taxi `800 1100 1400 1800 2200 2600`;
vip `1500 2000 2500 3000 3500 4000`.

**Economy starting values** (copied into `city` at deploy; tunable with `city.SetParam`):

| job | base | floor | ceiling | typical | cap | licence | bodies | premium |
|---|---|---|---|---|---|---|---|---|
| bread | 100 | 40 | 200 | 3 | 6 | — | van, hatch | no |
| taxi | 220 | 90 | 450 | 3 | 4 | taxi | hatch, muscle | no |
| vip | 400 | 200 | 800 | 2 | 3 | taxi | muscle, supercar | yes |

Prices: taxi licence 300; cars van 300, hatch 600, muscle 2500, supercar 8000;
upgrades D→C 400, C→B 1200, B→A 3500. Job/body matrix is fixed (not tunable).

Models (fixed): van D–C; hatch C–B race; muscle B–A race premium; supercar A–A race premium.

**Sanity limits for `SetParam`**: pay values 1–10 000 and floor ≤ base ≤ ceiling;
typical 1–1 000; cap 1–50; prices 1–1 000 000.

## 5. `p/jobmath` — pure logic shared with C# (step 4)

- `EpochOf(t) = floor(t / EpochSeconds)`; epoch ends at `(EpochOf(t)+1) * EpochSeconds`.
- `Rate(base, typical, actual, floor, ceiling)`: `actual == 0` → `ceiling`; else
  `base * isqrt(typical * 1_000_000 / actual) / 1000`, clamped. Bread at start values:
  0 workers → 200, 1 → 173, 3 → 100, 12 → 50, 100 → 40 (floor).
- `Destination(addr, job, epoch, run, count)`:
  1. ASCII string `addr + "|" + job + "|" + epoch + "|" + run` (base-10, no padding),
     e.g. `g1…|bread|984412|0`.
  2. `h = SHA-256(string bytes)`.
  3. `n` = first 8 bytes of `h` as unsigned 64-bit **big-endian**.
  4. `index = n mod count`.
  C#: `SHA256.HashData(Encoding.ASCII.GetBytes(s))`, `BinaryPrimitives.ReadUInt64BigEndian(h)`, `% (ulong)count`.
- **Test vectors**: at least 5 (input string → index) will be generated by the Gno tests in step 4
  and listed here.

---

## 6. `r/credits` — City Credits (CRED), GRC20 — **built**

No public `Transfer`/`Approve`: the GRC20 ledger is private to the realm, so players cannot move
credits; only the realms below can. Treasury = the city realm's address.

| Function | Who | Returns / fails |
|---|---|---|
| `Name() string`, `Symbol() string`, `Decimals() int`, `TotalSupply() int64`, `Holders() int` | anyone | |
| `BalanceOf(addr address) int64` | anyone | 0 if none |
| `Treasury() address` | anyone | city realm address |
| `Mint(cur realm, to address, amount int64)` | city realm | `ERR_FORBIDDEN`, `ERR_AMOUNT`, `ERR_BAD_ARG` |
| `Move(cur realm, from, to address, amount int64)` | city, market realms | `ERR_FORBIDDEN`, `ERR_AMOUNT`, `ERR_BAD_ARG` (bad address or from == to), `ERR_FUNDS` |
| `Render(path string) string` | gnoweb | supply, holders, treasury |

## 7. `r/cars` — City Cars (CCAR), GRC721

Starter cars are non-transferable, enforced twice: `Transfer` refuses them, and a GRC721
transfer hook refuses any ledger-level move. Cars move only through the market.

| Function | Who | Status | Returns / fails |
|---|---|---|---|
| `MintStarter(cur realm, to address) string` | city realm | built | car id; `ERR_FORBIDDEN`, `ERR_EXISTS` (one per address), `ERR_BAD_ARG` |
| `Car(carId string) string` | anyone | built | car JSON; `ERR_NOT_FOUND` |
| `OwnerOf(carId string) address` | anyone | built | `ERR_NOT_FOUND` |
| `CarsOf(addr address) string` | anyone | built | JSON array, by id |
| `CarIDsOf(addr address) []string` | anyone | built | ids, for other realms |
| `Info(carId string) (owner address, body string, premium bool, tier string, transferable, listed bool)` | anyone | built | for eligibility checks |
| `StarterOf(addr address) string` | anyone | built | `""` if none |
| `Model(modelId string) string`, `Models() string` | anyone | built | model JSON; `ERR_NOT_FOUND` |
| `TotalCars() int64` | anyone | built | |
| `NextTier(carId string) string` | anyone | built | tier after one upgrade, `""` at max; `ERR_NOT_FOUND` |
| `ModelPrice(modelId string) int64` | anyone | built | city sale price; `ERR_NOT_FOUND` |
| `Render(path string) string` | gnoweb | built | models; `:car/<id>` page |
| `AddModel(cur realm, modelId, body string, raceEligible, premiumSeating bool, baseTier, maxTier string, price int64)` | admin (direct wallet call) | built | `ERR_FORBIDDEN`, `ERR_EXISTS`, `ERR_BAD_ARG` (id 1–16 of `a-z 0-9 _`, valid body, tiers D–A with base ≤ max, price 1–1 000 000) |
| `SetModelPrice(cur realm, modelId string, price int64)` | city realm (from `SetParam`) | built | `ERR_FORBIDDEN`, `ERR_NOT_FOUND`, `ERR_BAD_ARG` |
| `MintNew(cur realm, to address, modelId string) string` | market realm | built | car id (transferable, model's base tier); `ERR_FORBIDDEN`, `ERR_NOT_FOUND`, `ERR_BAD_ARG` |
| `Transfer(cur realm, from, to address, carId string)` | market realm | built | clears `listed`; `ERR_FORBIDDEN`, `ERR_NOT_FOUND`, `ERR_NOT_OWNER`, `ERR_NOT_TRANSFERABLE`, `ERR_BAD_ARG` (bad or same recipient) |
| `SetListed(cur realm, carId string, listed bool)` | market realm | built | `ERR_FORBIDDEN`, `ERR_NOT_FOUND`, `ERR_NOT_TRANSFERABLE` (listing a starter) |
| `Promote(cur realm, carId string) string` | city realm | built (used by `city.UpgradeCar`, step 6) | new tier; `ERR_FORBIDDEN`, `ERR_NOT_FOUND`, `ERR_MAX_TIER`, `ERR_LISTED` |

Car JSON: `{"id":"1","model":"van","body":"van","owner":"g1…","tier":"D","maxTier":"C","transferable":false,"listed":false,"raceEligible":false,"premiumSeating":false}`
Model JSON: `{"id":"van","body":"van","raceEligible":false,"premiumSeating":false,"baseTier":"D","maxTier":"C","price":300}`

## 8. `r/market` — **built**

All writes need a direct wallet call (`ERR_NOT_USER`) from a registered player (`ERR_NOT_REGISTERED`),
except `Delist`, which only needs to be the seller.

| Function | Who | Fails with |
|---|---|---|
| `List(cur realm, carId string, price int64)` | car owner | `ERR_PRICE` (1–1 000 000), `ERR_NOT_FOUND` (no such car), `ERR_NOT_OWNER`, `ERR_NOT_TRANSFERABLE` (starter), `ERR_LISTED` |
| `Delist(cur realm, carId string)` | seller | `ERR_NOT_FOUND`, `ERR_NOT_OWNER` |
| `Buy(cur realm, carId string, price int64)` | registered player, not the seller | `ERR_NOT_FOUND`, `ERR_SELF_BUY`, `ERR_PRICE_CHANGED`, `ERR_FUNDS` |
| `BuyNew(cur realm, modelId string, price int64) string` | registered player | `ERR_NOT_FOUND`, `ERR_PRICE_CHANGED`, `ERR_FUNDS`; returns the new car id |
| `Listing(carId string) string` | anyone | JSON below; `ERR_NOT_FOUND` |
| `IsListed(carId string) bool` | anyone | |
| `ListingCount() int` | anyone | |
| `Listings(offset, limit int) string` | anyone | JSON array, newest first; limit 1–50 (0 or more than 50 means 50) |
| `Render(path string) string` | gnoweb | listings table, recent sales |

`price` in `Buy`/`BuyNew` is the price the player saw (from `Listing` or `cars.ModelPrice`). If it
changed in the meantime, the purchase is refused with `ERR_PRICE_CHANGED: the price is now N`
instead of charging a different amount.

`Buy`: credits buyer → seller, car seller → buyer, listing removed, one transaction; any failure
cancels all of it. `BuyNew`: model price buyer → treasury, then a transferable car at the model's
base tier is minted. No market fee.

Listing JSON:
`{"carId":"4","seller":"g1…","sellerName":"amina","price":3000,"listedAt":1765400000,"car":<car JSON>}`

## 9. `r/city`

### Writes

| Function | Status | What / fails with |
|---|---|---|
| `Register(cur realm, name string) string` | **built** | Once per wallet; mints the starter van; returns its id. `ERR_NOT_USER`, `ERR_REGISTERED`, `ERR_BAD_NAME`, `ERR_NAME_TAKEN` |
| `CompleteJob(cur realm, job, carId string, run, dest, startTime, endTime, distance int64) int64` | step 4 | Returns credits paid. Checks below. |
| `BuyLicence(cur realm, licence string)` | step 5 | Pays treasury. `ERR_NOT_REGISTERED`, `ERR_HAS_LICENCE`, `ERR_FUNDS`, `ERR_BAD_ARG` |
| `UpgradeCar(cur realm, carId string) string` | step 6 | Pays treasury, one tier up. `ERR_NOT_OWNER`, `ERR_MAX_TIER`, `ERR_LISTED`, `ERR_FUNDS` |
| `SetParam(cur realm, key string, value int64)` | step 4 | Admin only. Logged in the activity feed. `ERR_FORBIDDEN`, `ERR_BAD_PARAM`, `ERR_LIMIT` |

`SetParam` keys: `<job>.base`, `<job>.floor`, `<job>.ceiling`, `<job>.typical`, `<job>.cap`
(job = bread, taxi, vip); `licence.taxi.price`; `upgrade.C.price`, `upgrade.B.price`,
`upgrade.A.price`; `car.<model>.price` (forwarded to `cars.SetModelPrice`).
A pay change applies from the **next** epoch (the current epoch's rate stays frozen); cap and
price changes apply immediately.

**`CompleteJob` checks** (Option A baseline):
1. Registered (`ERR_NOT_REGISTERED`), job exists (`ERR_BAD_JOB`).
2. Lazy epoch settlement: the first call after a boundary rolls the job's counters and freezes
   the new rate from last epoch's unique-worker count.
3. Owns the car (`ERR_NOT_OWNER`); body allowed (`ERR_BODY_TYPE`); premium seating if needed (`ERR_PREMIUM`).
4. Holds the licence if needed (`ERR_NO_LICENCE`).
5. Time (`ERR_TIME`): `startTime < endTime ≤ now`; `now − endTime ≤ 300`;
   `endTime − startTime ≥ 30`; `startTime ≥` this wallet's previous run end (any job; no overlaps);
   **Option A:** `EpochOf(startTime)` must equal the current epoch.
6. Cap (`ERR_CAP`): runs done this epoch for this job < cap.
7. Run counter (`ERR_RUN`): `run` == runs done this epoch for this job (0, 1, 2, …).
8. Destination (`ERR_DEST`): `dest == Destination(caller, job, epoch, run, count)`.
9. Distance (`ERR_DISTANCE`): `distance ≥ table[dest]` and `distance ≤ (endTime − startTime) × 90`.
10. Mint the epoch's frozen rate; count the run; if it is the wallet's first run of this job this
    epoch, add one unique worker.

**Option B** (separate git branch, after A is committed): a run whose start epoch is the
**previous** epoch is also accepted if `now − startTime ≤ 900`. Everything for that run uses its
start epoch: destination hash, cap, run counter, and the previous epoch's frozen rate. It does
not add to the previous epoch's worker count. The realm keeps per-player per-job records for the
current and previous epoch, and each job's previous frozen rate. The overlap check applies to all
runs. Deadline: if B isn't passing its tests by end of Dec 13, we fall back to A.

Pay never depends on car stats: VIP pays more because its job row does.

### Reads

| Function | Status | Returns |
|---|---|---|
| `IsRegistered(addr address) bool` | **built** | |
| `NameOf(addr address) string` | **built** | `""` if none |
| `AddressOf(name string) string` | **built** | `""` if none |
| `Now() int64` | **built** | block time |
| `CurrentEpoch() int64` | **built** | |
| `Player(addr address) string` | **built** (job/licence fields step 4–5) | see below |
| `JobBoard() string` | step 4 | see below |
| `HasLicence(addr address, licence string) bool` | step 5 | |
| `Destination(addr address, job string, epoch, run int64) int64` | step 4 | same as jobmath, to check the C# port |
| `Params() string` | step 4 | all tunable values as JSON |
| `Render(path string) string` | **built** (rates step 4) | players, cars, supply, treasury, last 20 events |

`Player` JSON now (built):
`{"registered":true,"address":"g1…","name":"amina","joinedAt":1765400000,"balance":0,"starterCar":"1","cars":[<car JSON>…],"licences":[],"epoch":980777,"epochEndsAt":1765400400,"now":1765399000}`
Unregistered: `{"registered":false,"address":"g1…","epoch":…,"epochEndsAt":…,"now":…}`.
Step 4 adds `"lastJobEnd":…` and `"jobs":{"bread":{"runs":2,"cap":6,"nextRun":2,"rate":100,"destination":5},…}`.

`JobBoard` JSON (step 4):
`{"epoch":…,"epochEndsAt":…,"now":…,"jobs":[{"id":"bread","rate":100,"cap":6,"workersThisEpoch":3,"workersLastEpoch":3,"licence":"","bodies":["van","hatch"],"premium":false,"destinations":8}]}`

Reads never write. If no transaction has happened since a boundary, reads compute what the
settled values would be, so Unity always sees the current rate.

## 10. Storage (bounded)

Per player: name, joinedAt, starter id, licences, last run end, per job `{epoch, runs}` (Option B:
two such records). Per job: `{epoch, workersThisEpoch, workersLastEpoch, rate, prevRate}`.
Cars: one record per car plus an owner index. Market: one record per active listing.
Activity feed: fixed ring of 20. Name index: name → address.

## 11. Assumptions still in force

- New players start with 0 credits. Licence, upgrade and new-car payments go to the treasury.
- Listed cars can still do jobs but cannot be upgraded.
- Names must already be lowercase (`Amina` is rejected, not converted).
- Every write costs the player a little test GNOT for gas (faucet).
- Project name still undecided; realm names are neutral.

## Changelog

**v0.4 (Dec 12)** — step 3 (market) built:
- **Signature change:** `market.Buy(cur, carId, price)` and `market.BuyNew(cur, modelId, price)` take the
  price the player saw (new error `ERR_PRICE_CHANGED`). Protects buyers from a relist or re-price
  landing just before their purchase.
- New reads `market.IsListed(carId) bool`, `market.ListingCount() int`.
- Listing JSON gains `sellerName` and the full `car` object.

**v0.3 (Dec 12)** — step 2 (cars) built:
- New reads `cars.NextTier(carId) string` and `cars.ModelPrice(modelId) int64` (so `city.UpgradeCar` and
  `market.BuyNew` can read the cost before charging).
- `cars.AddModel` requires a direct call from the admin wallet.
- `cars.Transfer` also clears the `listed` flag.
- No other signature changes.

**v0.2 (Dec 11)** — after review of v0.1:
- `cars.OwnerOf` returns `address` (was string).
- New reads: `credits.Holders`, `cars.CarIDsOf`, `cars.Info`, `cars.StarterOf`, `cars.TotalCars`,
  `city.CurrentEpoch`, `city.Params`.
- New admin write `city.SetParam(key, value)` (Q1). `cars.SetModelPrice` is now called by the city
  realm on behalf of `SetParam`, not by the admin directly.
- `Player` gains `address`, `joinedAt`, `starterCar`, `now`.
- Destination hash includes the job name (Q3). Destination counts and placeholder distances (Q8);
  `CompleteJob` now checks `distance ≥ table[dest]`; max speed 90 m/s.
- Economy numbers from Q2. `p/listings` dropped (Q6). Option A/B plan for epoch boundaries (Q7).
- Error code `ERR_NOT_USER` added to `Register` (and all player writes).
