# API.md — city ledger realms (v1.0, source of truth, tag `freeze-1`)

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
├── p/jobmath/             epoch, price formula, destination hash; C# test vectors [step 4: built]
├── r/credits/             GRC20 currency                         [step 1: built]
├── r/cars/                GRC721 cars + model registry           [steps 1–2: built]
├── r/market/              list / delist / buy / buy new          [step 3: built]
├── r/city/                registration, bread and taxi jobs, licences, admin params [built]; upgrades, vip
├── scripts/check.ps1      gno fmt + lint + test on every package (run before each commit)
├── scripts/sync-deps.sh   copies the standard gno packages we import into deps/ (git-ignored)
├── SECURITY.md            admin powers, known limits, review findings
├── scripts/deploy.ps1     deploys to a local gnodev chain, the testnet or mainnet
├── scripts/play_local.py  plays the whole game with real transactions on a local chain
├── samples/               real answers of the read functions (see samples/README.md)
└── deployments/           (after the testnet deploy) the final addresses, one file per chain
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
- Admin = one wallet, `cars.Admin()`: the deployer (`citycfg.Admin`) until it hands the role over
  in two steps (`cars.ProposeAdmin`, then `cars.AcceptAdmin` from the new wallet). Admin-only:
  `cars.AddModel`, `cars.ProposeAdmin`, `city.SetParam`.
- A failed check panics. A panic inside another realm cannot be caught, so the whole
  transaction is cancelled: purchases are all-or-nothing.

## 3. Calling conventions for Unity

- **Writes**: one `MsgCall` signed by the player's wallet; all args are strings on the wire.
- **Reads**: ABCI query `vm/qeval`, data `gno.land/r/<ns>/city.Player("g1…")`. The result is a
  Gno string literal like `("{\"registered\":true,…}" string)`: strip the wrapper, unquote, parse JSON.
  Real requests and answers are in `samples/raw/`. Functions that return a number or a bool are
  not quoted: `(1797174180 int64)`, `(true bool)`.
- **Errors**: panic messages start with a stable code, e.g. `ERR_CAP: …`. In a read, the code is in
  `ResponseBase.Error.value` (see `samples/raw/Error-unknown-car.json`). In a transaction, search
  the error text for `ERR_`: the code is wrapped in a long log.
- **Simulate first.** A refused transaction that reaches a block changes nothing but still costs its
  whole gas fee. Simulating it first gives the same error for free.
- **Ids**: cars `"1"`, `"2"`…; jobs `bread`, `taxi`, `vip`; licence `taxi`; tiers `D C B A`;
  bodies `van hatch muscle supercar minibus lorry truck`.
- **Amounts**: whole credits (`int64`, 0 decimals).
- **Time**: Unix seconds from the chain's **block time** everywhere (Go `time.Now()` inside a
  realm returns the block time). Unity reads `city.Now()` or `now` in `JobBoard`/`Player`. A read
  sees the time of the last block, so it runs a few seconds behind a PC clock.

### Cost of a transaction (measured on a local chain, Dec 13)

Gas price 0.001 ugnot per gas, storage deposit 100 ugnot per byte. 1 GNOT = 1,000,000 ugnot.

| Call | Gas used | Storage deposit |
|---|---:|---:|
| `Register` | 15–34 million | usually 0.87 GNOT, about 1.1 on average, 2.9 at worst |
| `CompleteJob`, first run ever | 17 million | 0.20–0.30 GNOT |
| `CompleteJob`, first run of another job | 18 million | 0.07 GNOT |
| `CompleteJob`, later runs | 17 million | 0.01 GNOT |
| `BuyLicence` | 13 million | 0.05 GNOT |
| `BuyNew` | 20 million | 0.41 GNOT |
| `List` | 11 million | 0.31 GNOT |
| `Delist` | 9 million | gives 0.31 GNOT back |
| `Buy` | 22 million | gives 0.10 GNOT back, to the buyer |
| `SetParam` | 10 million | 0.01 GNOT |
| `ProposeAdmin`, `AcceptAdmin` | 3 million | under 0.01 GNOT |
| any refused call | 6–9 million | 0 |

A storage deposit comes back only when stored data is deleted, and to whoever deletes it. Players and
cars are never deleted, so treat every deposit as spent, except for `List` and then `Delist`.

`Register` varies because players share storage nodes of 8 entries, and the player whose entry splits
a full node pays for the new one (measured with 45 players). Gas also rises slowly with the number of
players. So do not hard-code the limit: simulate, then
use 1.3 times the result, with a fee of `gas × 0.001 × 1.2` ugnot. A new player should start with
about 5 test GNOT.

---

## 4. `p/citycfg` — numbers

**Fixed rules** (constants; change = redeploy):

| Constant | Value | Meaning |
|---|---|---|
| `EpochSeconds` | 1800 | 30-minute epochs |
| `MaxSubmitDelay` | 300 | submit within 5 min of `endTime` (wallet pop-up needs ≥ 2 min) |
| `LateRunWindow` | 900 | a run that started in the previous epoch must be submitted within 15 min of `startTime` |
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

**Listing ceiling** (fixed): a player may ask at most `MaxListMultiple` = 4 times the current city price
of the car's model: van 1200, hatch 2400, muscle 10 000, supercar 32 000 at start prices.

## 5. `p/jobmath` — pure logic shared with C# — **built**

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

C# port (works with older .NET, so also inside Unity):

```csharp
public static long Destination(string addr, string job, long epoch, long run, long count)
{
    var inv = System.Globalization.CultureInfo.InvariantCulture;
    string s = addr + "|" + job + "|" + epoch.ToString(inv) + "|" + run.ToString(inv);
    byte[] h;
    using (var sha = System.Security.Cryptography.SHA256.Create())
        h = sha.ComputeHash(System.Text.Encoding.ASCII.GetBytes(s));
    ulong n = 0;                                   // must be ulong, not long
    for (int i = 0; i < 8; i++) n = (n << 8) | h[i];  // big-endian on every platform
    return (long)(n % (ulong)count);
}
```

**Fixed test vectors.** The input string is `address|job|epoch|run`. Expected values were computed
separately in Python and with the C# code above; the Gno tests check the realm against them.

| # | address | job | epoch | run | count | first 8 hash bytes | index |
|---|---|---|---|---|---|---|---|
| 1 | `g1v9kxjcm9ta047h6lta047h6lta047h6lzd40gh` | bread | 998400 | 0 | 8 | `589809d252cf0eaf` | **7** |
| 2 | `g1v9kxjcm9ta047h6lta047h6lta047h6lzd40gh` | bread | 998400 | 1 | 8 | `654d40bbb568185c` | **4** |
| 3 | `g1v9kxjcm9ta047h6lta047h6lta047h6lzd40gh` | bread | 998401 | 0 | 8 | `99b6d8d00bbdeea2` | **2** |
| 4 | `g1vfhkyh6lta047h6lta047h6lta047h6l03vdhu` | bread | 998400 | 0 | 8 | `5f049be5301cfc0d` | **5** |
| 5 | `g1v9kxjcm9ta047h6lta047h6lta047h6lzd40gh` | taxi | 998400 | 0 | 6 | `34a59f4e1b4bf9df` | **5** |
| 6 | `g1vfhkyh6lta047h6lta047h6lta047h6l03vdhu` | taxi | 998400 | 3 | 6 | `2d9f59b27b6bcf71` | **1** |
| 7 | `g120x937u8mgl7fpxfxwc6ld6us5sh6hyyq3cjja` | vip | 998400 | 2 | 6 | `e4e73144be4bfee1` | **3** |
| 8 | `g120x937u8mgl7fpxfxwc6ld6us5sh6hyyq3cjja` | bread | 0 | 0 | 8 | `5ac82da4e3755d0f` | **7** |
| 9 | `g120x937u8mgl7fpxfxwc6ld6us5sh6hyyq3cjja` | taxi | 1234567890123 | 49 | 1000 | `e4bf55b7e276e5e9` | **753** |
| 10 | `g1vfhkyh6lta047h6lta047h6lta047h6l03vdhu` | bread | 998400 | 5 | 1 | `1947ca7cedfcb8e7` | **0** |

Vectors 7 and 9 start with a byte above `7f` and have a count that is not a power of two, so they
fail if a port uses a signed `long`. Vector 10 checks `count = 1`. Counts and job names are not
limited to the live tables: the function is pure.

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
| `ModelIDs() []string` | anyone | built | ids in registry order, for other realms |
| `NextTier(carId string) string` | anyone | built | tier after one upgrade, `""` at max; `ERR_NOT_FOUND` |
| `ModelPrice(modelId string) int64` | anyone | built | city sale price; `ERR_NOT_FOUND` |
| `Render(path string) string` | gnoweb | built | models; `:car/<id>` page |
| `AddModel(cur realm, modelId, body string, raceEligible, premiumSeating bool, baseTier, maxTier string, price int64)` | admin (direct wallet call) | built | `ERR_FORBIDDEN`, `ERR_EXISTS`, `ERR_BAD_ARG` (id 1–16 of `a-z 0-9 _`, valid body, tiers D–A with base ≤ max, price 1–1 000 000) |
| `ModelOf(carId string) string` | anyone | built | model id; `ERR_NOT_FOUND` |
| `Admin() address`, `PendingAdmin() address` | anyone | built | `PendingAdmin` is empty if nobody is proposed |
| `ProposeAdmin(cur realm, newAdmin address)` | admin (direct wallet call) | built | changes nothing until accepted; replaces an earlier proposal; empty address cancels; emits `AdminProposed`. `ERR_FORBIDDEN`, `ERR_COINS`, `ERR_BAD_ARG` (invalid address, or already the admin) |
| `AcceptAdmin(cur realm)` | the proposed wallet (direct call) | built | takes over at once; emits `AdminChanged`. `ERR_FORBIDDEN`, `ERR_COINS` |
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
| `List(cur realm, carId string, price int64)` | car owner | `ERR_NOT_FOUND` (no such car), `ERR_NOT_OWNER`, `ERR_NOT_TRANSFERABLE` (starter), `ERR_LISTED`, `ERR_PRICE` (must be 1 to `MaxPrice` of the model) |
| `Delist(cur realm, carId string)` | seller | `ERR_NOT_FOUND`, `ERR_NOT_OWNER` |
| `Buy(cur realm, carId string, price int64)` | registered player, not the seller | `ERR_NOT_FOUND`, `ERR_SELF_BUY`, `ERR_PRICE_CHANGED`, `ERR_FUNDS` |
| `BuyNew(cur realm, modelId string, price int64) string` | registered player | `ERR_NOT_FOUND`, `ERR_PRICE_CHANGED`, `ERR_FUNDS`; returns the new car id |
| `MaxPrice(modelId string) int64` | anyone | highest price allowed in `List` right now: 4 × the model's city price, never above 1 000 000; `ERR_NOT_FOUND` |
| `Listing(carId string) string` | anyone | JSON below; `ERR_NOT_FOUND` |
| `IsListed(carId string) bool` | anyone | |
| `ListingCount() int` | anyone | |
| `Listings(offset, limit int) string` | anyone | JSON array, newest first; limit 1–50 (0 or more than 50 means 50) |
| `Render(path string) string` | gnoweb | listings table, recent sales |

`price` in `Buy`/`BuyNew` is the price the player saw (from `Listing` or `cars.ModelPrice`). If it
changed in the meantime, the purchase is refused with `ERR_PRICE_CHANGED: the price is now N`
instead of charging a different amount.

The ceiling is checked in `List` only: a car listed before the admin lowers a price can still be bought.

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
| `CompleteJob(cur realm, job, carId string, run, dest, startTime, endTime, distance int64) int64` | **built** (bread, taxi) | Returns credits paid. Checks below. |
| `BuyLicence(cur realm, licence string)` | **built** | Pays the current price to the treasury; once per wallet, never expires, not transferable. `ERR_NOT_USER`, `ERR_NOT_REGISTERED`, `ERR_BAD_ARG` (unknown licence), `ERR_HAS_LICENCE`, `ERR_FUNDS` |
| `UpgradeCar(cur realm, carId string) string` | step 6 | Pays treasury, one tier up. `ERR_NOT_OWNER`, `ERR_MAX_TIER`, `ERR_LISTED`, `ERR_FUNDS` |
| `SetParam(cur realm, key string, value int64)` | **built** | Admin wallet only. Logged in the activity feed and emitted as a `ParamChanged` chain event (key, old, new). `ERR_FORBIDDEN`, `ERR_BAD_PARAM`, `ERR_LIMIT` |

`SetParam` keys live now: `<job>.base`, `<job>.floor`, `<job>.ceiling`, `<job>.typical`, `<job>.cap`
(job = bread, taxi), `licence.taxi.price`, `car.<model>.price` (forwarded to `cars.SetModelPrice`).
Added with their steps: `upgrade.C.price`, `upgrade.B.price`, `upgrade.A.price` (step 6), `vip.*` (step 7).
A pay change applies from the **next** epoch (the current epoch's rate is frozen first); cap and
price changes apply immediately. `floor ≤ base ≤ ceiling` must hold after **every single** change:
to raise all three, raise `ceiling` first; to lower them, lower `floor` first.

**`CompleteJob` checks**, in this order (Option B, late runs accepted):
1. Direct wallet call (`ERR_NOT_USER`), registered (`ERR_NOT_REGISTERED`), job exists (`ERR_BAD_JOB`).
2. Car exists (`ERR_NOT_FOUND`) and is owned by the caller (`ERR_NOT_OWNER`); body allowed
   (`ERR_BODY_TYPE`); premium seating if needed (`ERR_PREMIUM`).
3. Holds the licence if needed (`ERR_NO_LICENCE`). Checked when the run is submitted.
4. Time (`ERR_TIME`, the message says which): `startTime` is in the current epoch, or in the
   previous one with `now − startTime ≤ 900` (a "late run");
   `endTime ≤ now`; `endTime > startTime`; `now − endTime ≤ 300`; `endTime − startTime ≥ 30`;
   no overlap with any of the player's paid runs (any job), and no start before registration.
5. Cap (`ERR_CAP`): runs done in the run's start epoch for this job < cap.
6. Run counter (`ERR_RUN`): `run` == runs done in the start epoch for this job (0, 1, 2, …).
7. Destination (`ERR_DEST`): `dest == Destination(caller, job, start epoch, run, count)`.
8. Distance (`ERR_DISTANCE`): `distance ≥ table[dest]` and `distance ≤ (endTime − startTime) × 90`.
9. Pay: the first paid run after a boundary settles the job (last epoch's unique workers give the
   new rate, then it is frozen). Mint the start epoch's rate and count the run in that epoch. The
   wallet's first current-epoch run of this job adds one unique worker; a late run never does.

Unity: take `startTime`/`endTime` from the chain clock (`now` in any read), not the PC clock. Block
time can trail real time slightly; on `ERR_TIME: endTime is in the future`, wait a few seconds and resend.

**Late runs.** A run belongs to the epoch it started in: destination, cap, run counter and pay rate
all come from that epoch. Unity derives `run` and `dest` once, when the run starts, and sends
them unchanged even if the epoch ends mid-run. Details:
- The 15-minute limit applies only to runs from the previous epoch. A run inside the current epoch
  has no such limit. The normal "submit within 5 minutes of `endTime`" rule applies to both.
- A late run may be submitted after new-epoch runs, as long as their times do not overlap.
- Runs of the **same** epoch must be submitted in the order they were driven.
- A run that started two or more epochs ago is always refused.

Pay never depends on car stats: VIP pays more because its job row does.

### Reads

| Function | Status | Returns |
|---|---|---|
| `IsRegistered(addr address) bool` | **built** | |
| `NameOf(addr address) string` | **built** | `""` if none |
| `AddressOf(name string) string` | **built** | `""` if none |
| `Now() int64` | **built** | block time |
| `CurrentEpoch() int64` | **built** | |
| `Player(addr address) string` | **built** | see below |
| `JobBoard() string` | **built** | see below |
| `HasLicence(addr address, licence string) bool` | **built** | false for an unknown address or licence |
| `Destination(addr address, job string, epoch, run int64) int64` | **built** | same as jobmath with the live count, to check the C# port; `ERR_BAD_JOB` |
| `Params() string` | **built** | all tunable values as one flat JSON object: `{"bread.base":100,…,"car.van.price":300,…}` |
| `Render(path string) string` | **built** | job rates, players, cars, supply, treasury, last 20 events |

`Player` JSON:
`{"registered":true,"address":"g1…","name":"amina","joinedAt":1765400000,"balance":0,"starterCar":"1","cars":[<car JSON>…],"licences":["taxi"],"lastJobEnd":1765398900,"jobs":{"bread":{"runs":2,"cap":6,"nextRun":2,"rate":100,"destination":5,"runsLastEpoch":4},"taxi":{…}},"epoch":980777,"epochEndsAt":1765400400,"now":1765399000}`
Unregistered: `{"registered":false,"address":"g1…","epoch":…,"epochEndsAt":…,"now":…}`.
`destination` is for the next run; it is `-1` when the cap is reached. `runsLastEpoch` is also the
next `run` value for a late run. `lastJobEnd` is the end of the latest paid run (registration time
if none).

`JobBoard` JSON:
`{"epoch":…,"epochEndsAt":…,"now":…,"jobs":[{"id":"bread","rate":100,"rateLastEpoch":200,"cap":6,"workersThisEpoch":3,"workersLastEpoch":3,"licence":"","bodies":["van","hatch"],"premium":false,"minSeconds":30,"destinations":8,"distances":[400,550,…]},{"id":"taxi","licence":"taxi","bodies":["hatch","muscle"],…}]}`

Reads never write. If no transaction has happened since a boundary, reads compute what the
settled values would be, so Unity always sees the current rate.

## 10. Storage (bounded)

Per player: name, joinedAt, starter id, licences, run times `{epoch, firstStart, lastEnd, prevEnd}`, and
per job `{epoch, runs, prevRuns}`. Per job: `{epoch, workersThisEpoch, workersLastEpoch, rate, prevRate}`.
Cars: one record per car plus an owner index. Market: one record per active listing.
Activity feed: fixed ring of 20. Name index: name → address.

## 11. Assumptions still in force

- New players start with 0 credits. Licence, upgrade and new-car payments go to the treasury.
- Listed cars can still do jobs but cannot be upgraded.
- Names must already be lowercase (`Amina` is rejected, not converted).
- Every write costs the player a little test GNOT for gas (faucet).
- Project name still undecided; realm names are neutral.

## Changelog

**v1.0 (Dec 14)** — admin handover and listing ceiling, tagged `freeze-1`:
- **No existing signature changed.** Unity code written for v0.9 keeps working.
- `market.List` now refuses a price above the model's ceiling, with the existing code `ERR_PRICE`. Its
  text names the model and the limit. Other problems with the car (not yours, starter, already listed)
  are now reported before `ERR_PRICE`.
- New read `market.MaxPrice(modelId) int64`: use it as the limit of the price field when listing.
- New in `cars`: `ModelOf`, `Admin`, `PendingAdmin`, `ProposeAdmin`, `AcceptAdmin`. Not needed by the game client.
- The admin functions refuse attached GNOT too (`ERR_COINS`).

**v0.9 (Dec 13)** — cheaper storage and mainnet review:
- No function signature changes.
- New error `ERR_COINS`: every player call to `city` and `market` refuses attached GNOT. Unity must
  send none.
- `cars.AddModel` emits a `ModelAdded` event.
- `Register` stores about half as much as before; `BuyNew` and the first run of a job store less too.

**v0.8 (Dec 13)** — checked with real transactions on a local chain:
- No function changes. Added `samples/`, the cost table, and how errors look in a real answer.

**v0.7 (Dec 13)** — step 5 (taxi and licence) built:
- No function signature changes. `BuyLicence` and `HasLicence` are as planned.
- `JobBoard` and `Player.jobs` now also list `taxi`; `Player.licences` is filled in.
- New `SetParam` keys `taxi.*` and `licence.taxi.price` (also in `Params`; that is where Unity reads
  the licence price).

**v0.6 (Dec 13)** — late runs (Option B):
- No function signature changes.
- `CompleteJob` also accepts a run from the previous epoch within 15 minutes of its start, using
  that epoch's destination, cap, counter and rate.
- `JobBoard` jobs gain `rateLastEpoch`; `Player` job entries gain `runsLastEpoch`.

**v0.5 (Dec 13)** — step 4 (bread job, epochs, caps, assignment; Option A) built:
- No function signature changes. `CompleteJob` and `SetParam` are as planned in v0.4.
- New read `cars.ModelIDs() []string`.
- `JobBoard` jobs gain `minSeconds` and `distances`. `Player` gains `lastJobEnd` and `jobs`.
- A run cannot start before the player registered (`ERR_TIME`).
- `SetParam` also emits a `ParamChanged` event. Licence, upgrade, taxi and vip keys arrive with their steps.
- Destination test vectors and a C# port added (section 5).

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
