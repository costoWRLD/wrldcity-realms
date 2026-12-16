# Wrld City

A low-poly Kenyan-style city game where you drive jobs, earn credits and trade cars with other players.
The shared ledger (ownership, credits, prices, listings, licences and job results) lives in Gno realms.

## Live links

| | Link |
|---|---|
| City dashboard (testnet) | https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/city |
| Car market dashboard (testnet) | https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/market |
| Mainnet | Deploying. Links will be added here when live. |
| Game | [Game link: add before submission] |

Realm paths on the testnet (chain `onyx-1`):

```
gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/city
gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/market
gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/cars
gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/credits
```

All addresses and transaction ids are in [deployments/testnet.json](deployments/testnet.json).

## Vision

**Wrld City** is a persistent low-poly city game where you earn, own and trade in a world shaped by the
other people living in it. You start with a free van and a bread delivery job. You earn credits, buy
better cars, get licences, and sell cars to other players. Everything that must be shared and trusted
lives on Gno.land: who owns which car, how many credits each player has, what each job pays, and who
holds which licence.

You play in your own private copy of the city. Nobody sees your car drive past in real time. What other
players do still changes your world: job pay rises and falls with how many players are working, cars you
can buy appear in the market, and your balance can change while you are offline because someone bought
your car.

### Why Gno

- The rules are open code. Anyone can read the realms before they play, and the dashboards show the live
  state.
- Cars are NFTs and credits are a token, built on the standard GRC721 and GRC20 packages.
- A purchase is one all-or-nothing transaction: credits move to the seller and the car moves to the buyer
  together, or nothing happens.
- Other developers can write realms that read this one, for example a racing league or a delivery company
  that checks who owns which car.

## How to play

The Unity WebGL client is in development; controls and screenshots will be added. The realms behind every
step below are live on the testnet.

1. **Connect your wallet.** Install [Adena](https://adena.app) and get free test GNOT from the
   [faucet](https://faucet.gno.land). Have about 5 test GNOT to start with.
2. **Register a name.** 3 to 16 characters: `a-z`, `0-9` and `_`. Names are unique and permanent. You pay a
   one-time storage cost, usually about 1-2 GNOT and in rare cases up to about 3, because your player
   record is stored on the chain.
3. **Get your starter van.** It is free and yours for good: it cannot be sold.
4. **Take a bread job** from the bakery. The city assigns your drop-off, so you cannot pick an easy one.
5. **Drive to the drop-off.** Each run takes at least 30 seconds. Submit it within 5 minutes of arriving.
6. **Get paid in City Credits.** You can do up to 6 bread runs per half hour. Pay depends on how many
   players worked the job in the previous half hour.
7. **Move up.** A taxi licence (300 credits) and a hatch (600) or muscle car (2,500) open taxi fares, which
   pay more than bread. Buy new cars from the city, or look for a better price from another player. You can
   sell any car except your starter van.

Every action is one transaction you approve in your wallet, and each costs a small network fee. Credits
exist only inside the game and have no real-money value.

## How it works

### Three layers

| Layer | What it holds | Where it lives |
|---|---|---|
| **Ledger** | Ownership, credits, prices, listings, licences, job results | Gno realms, on-chain |
| **Mirror** | A copy of the ledger for the game to show, refreshed every 30 to 60 seconds | The Unity client |
| **Moment** | Driving, physics, traffic, the run itself | Your browser only |

The realm cannot watch you drive, so it does not pretend to. It checks that a claimed run is plausible:
you own the car, the car may do this job, you hold the licence if one is needed, the destination is the one
assigned to you, the time and distance are possible, you are under your cap, and the run does not overlap
another one.

### The economy

- **City Credits** are created only when a player completes a job. Players cannot send credits to each
  other directly; credits move only when something is bought.
- **Half-hour epochs.** The city runs on 30-minute periods measured by the chain's clock. Each job's pay is
  frozen for the whole period.
- **Pay follows supply.** The more players worked a job in the last period, the less it pays in this one;
  the fewer, the more. The rate is `base x sqrt(typical workers / actual workers)`, kept between a floor and
  a ceiling.

  | Job | Pay per run | Runs per player per epoch | Needs |
  |---|---|---|---|
  | Bread | 40 to 200 | 6 | van or hatch |
  | Taxi | 90 to 450 | 4 | hatch or muscle car, and a taxi licence |

- **Caps.** The limit on paid runs per player keeps one person from flooding the city with credits.
- **Assigned destinations** come from a SHA-256 hash of your address, the job, the epoch and the run number.
  The client can compute the same answer, and the realm checks it before paying.
- **Cars never change the pay.** The body type decides which jobs a car can do. A better car opens
  better jobs; it does not multiply the reward.
- **Fair prices.** Buyers confirm the price they saw, so a seller cannot raise it at the last second. A
  listing can ask at most 4 times the city price of that model.

## The four realms

| Realm | Purpose | Path |
|---|---|---|
| `credits` | City Credits, the in-game currency (GRC20). Only `city` can create them. | `gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/credits` |
| `cars` | Cars (GRC721), car models, and the admin role. | `gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/cars` |
| `market` | List, delist and buy cars; buy new cars from the city. | `gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/market` |
| `city` | Registration, jobs, epochs, pay, licences, economy settings. | `gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/city` |

Two pure packages support them: `p/citycfg` (every rule and number in one file) and `p/jobmath` (the pay
formula, epochs and destination hash). Every function is documented in [API.md](API.md).

## Status and roadmap

### Live today on the testnet

- Registration with a unique name and a free starter van that cannot be sold.
- The city dealership: buy a new van, hatch, muscle car or supercar.
- The player market: list a car, delist it, or buy one from another player in one transaction.
- Bread and taxi jobs with epochs, changing pay, caps, assigned destinations and plausibility checks.
- The taxi licence.
- Admin settings for the economy numbers, with limits on every change and a public log, and a two-step
  admin handover.
- Dashboards for all four realms.

In development: the Unity WebGL client.

### Planned, not built

**Next**
- **Car upgrades.** Pay credits to move a car up one tier, from D to A. Upgrades will never change a car's
  body type or its pay.
- **VIP fares.** Premium passenger jobs for muscle cars and supercars.
- **More jobs.** Bus routes, parcel delivery, garbage and raw-materials runs.

**Then**
- **Rentals.** Rent your car out while you are offline. The renter pays the owner; no new credits are created.
- **Apartments.** Rent income, unlocked districts and garages.
- **Player-owned businesses.** Shops, a garage, a bakery, parking, billboards and a taxi company.
- **Loans.** A down payment plus interest, with the car as collateral.

**Competition**
- Races by car tier, ghost races against recorded runs, an optional live lobby, and a weekly track vote.
- Wagers and sponsorships.

**Social and governance**
- An in-game phone with a feed, a listings browser and a showroom.
- Crews with shared garages and leaderboards.
- Player votes on fares and city taxes, replacing the admin wallet's role over time.
- Seasons of about six weeks that reset leaderboards, never cars, credits or licences.

Crash damage, repair costs and market fees are deliberately left out until the basic economy is proven.

## Test vectors

The destination of a run is computed the same way by the realm and by any client:

1. Build the ASCII string `address|job|epoch|run`, with plain decimal numbers.
2. Take its SHA-256 hash.
3. Read the first 8 bytes as an unsigned 64-bit big-endian number.
4. The destination index is that number modulo `count`, the job's number of destinations.

| # | Address | Job | Epoch | Run | Count | First 8 hash bytes | Index |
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

The Gno tests check the realm against this table. [API.md](API.md#5-pjobmath--pure-logic-shared-with-c--built)
has a C# version of the function.

## Run locally

The scripts are written for Windows PowerShell and expect the Gno toolchain in `C:\dev\gno-setup`.
[SETUP-NOTES.md](SETUP-NOTES.md) explains how to build it.

Copy the standard packages we import, once (Git Bash):

```
bash scripts/sync-deps.sh
```

Format, lint and test every package:

```powershell
powershell -File scripts\check.ps1
```

Play the whole game with real transactions on a local chain. Start `gnodev` in one window, from a folder
outside this repo (the exact command, with the test key it needs, is in
[SETUP-NOTES.md](SETUP-NOTES.md#local-chain-with-real-transactions)). Then, in a second window:

```powershell
powershell -File scripts\deploy.ps1 -Network local -Key devkey -Broadcast
python scripts\play_local.py
```

`play_local.py` registers two players, works jobs, trades a car, buys a licence, hands the admin role over
and back, and checks every balance and owner on the way. It also confirms that invalid actions are refused.

`scripts\deploy.ps1` without `-Broadcast` is always a preview: it shows what would be deployed and sends
nothing.

## Verify on-chain

- **See the live state.** Open the dashboards:
  [city](https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/city),
  [market](https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/market),
  [cars](https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/cars),
  [credits](https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/credits).
- **Read the deployed code.** Choose **Source** on any of those pages.
- **Ask a realm a question.** Choose **Actions**, then go to the **Expression Evaluator**
  ([city](https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/city$help#expression-evaluator),
  [market](https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/market$help#expression-evaluator),
  [cars](https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/cars$help#expression-evaluator)).
  It is free and needs no wallet.

| Realm | Expression | Answer |
|---|---|---|
| city | `Player("g1...")` | a player's name, balance, cars, licences and next runs |
| city | `JobBoard()` | this epoch's pay, caps and rules for each job |
| city | `Params()` | every economy number the admin can change |
| market | `Listings(0, 10)` | the 10 newest cars for sale |
| cars | `Models()` | every car model and its price |
| cars | `Admin()` | the admin's address |

## Repo layout

```
p/citycfg/        rules and starting numbers
p/jobmath/        pay formula, epochs, destination hash
r/credits/        currency realm
r/cars/           cars realm
r/market/         market realm
r/city/           registration, jobs, licences
scripts/          checks, deployment, local playthrough
samples/          recorded answers of the read functions, for client developers
deployments/      live addresses
API.md            every function, its arguments and its errors
SECURITY.md       admin powers, review findings, known limits
SETUP-NOTES.md    toolchain setup and chain facts
```

Tests sit next to the code: `*_test.gno` for units, `filetests/` for full scenarios and refused cheats.

## Security and known limits

The full list is in [SECURITY.md](SECURITY.md). It is a self-review, not an outside audit.

- **No GNOT is held by any realm.** Calls with GNOT attached are refused.
- **The admin is one wallet.** It can change pay, caps and prices within fixed limits, and add car models. It
  cannot create credits directly or take anyone's cars or credits. The two-step handover prevents mistakes;
  it does not help once a key is stolen.
- **Driving cannot be proven.** A script that submits believable runs can earn credits up to the caps.
- **Extra wallets can be abused.** One person with several wallets can lower a job's pay for everyone, or pass
  credits between them by trading cars. The price ceiling slows this down; it does not stop it.
- **Distances are placeholders** until the city map is finished.
- **Deployed code cannot be changed.** A fix means a new deployment without the existing players.
- **The testnet can be reset**, which would erase all progress.

## Licence

[Licence: add before submission]
