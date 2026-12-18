# Wrld City

A low-poly Kenyan-style city game where you drive jobs, earn credits and trade cars with other players.
The shared ledger (ownership, credits, prices, listings, licences and job results) lives in Gno realms.

## Live links

| | Link |
|---|---|
| City dashboard (mainnet) | https://gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/city |
| Car market dashboard (mainnet) | https://gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/market |
| City dashboard (testnet) | https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/city |
| Car market dashboard (testnet) | https://onyx.testnets.gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/market |
| Play the game (mainnet) | https://costowrld.github.io/wrld-city-play/ |
| Demo video | https://youtu.be/2R5IUspTMms |

Realm paths, the same on mainnet (chain `gnoland-1`) and the testnet (chain `onyx-1`):

```
gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/city
gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/market
gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/cars
gno.land/r/g1t02zvwqyd735g5dgkgv7crhptjerud33udfnle/wrldcity/credits
```

Both networks run the same code. All addresses and transaction ids are in
[deployments/mainnet.json](deployments/mainnet.json) and [deployments/testnet.json](deployments/testnet.json).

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

Play in your browser at **https://costowrld.github.io/wrld-city-play/**. The Unity WebGL game connects to
Gno.land mainnet through the Adena wallet: every registration and paid delivery is a real transaction.

1. **Connect your wallet.** Install [Adena](https://adena.app) and switch it to Gno.land mainnet
   (`gnoland-1`). Have about 5 GNOT to start with: mainnet GNOT is real. (The same realms run on the
   testnet, where GNOT is free from the [faucet](https://faucet.gno.land).)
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
formula, epochs and destination hash).

Every function is documented in [API.md](API.md), the admin's powers and the known limits in
[SECURITY.md](SECURITY.md), and the local setup and tests in [SETUP-NOTES.md](SETUP-NOTES.md).

## Status and roadmap

### Live today on mainnet and the testnet

- Registration with a unique name and a free starter van that cannot be sold.
- The city dealership: buy a new van, hatch, muscle car or supercar.
- The player market: list a car, delist it, or buy one from another player in one transaction.
- Bread and taxi jobs with epochs, changing pay, caps, assigned destinations and plausibility checks.
- The taxi licence.
- Admin settings for the economy numbers, with limits on every change and a public log, and a two-step
  admin handover.
- Dashboards for all four realms.

The Unity WebGL game is live and connects to mainnet: players register, drive bread deliveries and are
paid in City Credits through the Adena wallet.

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
