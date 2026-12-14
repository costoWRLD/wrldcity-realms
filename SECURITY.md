# Security review (Dec 13, 2026, updated Dec 14)

A self-review of the four realms at tag `freeze-1`. It is not an outside audit. The
standard packages we build on (`avl`, `bptree`) are marked "unaudited" by their authors too.

## What is at stake

- **No realm holds, receives or pays out GNOT.** Credits and cars cannot be exchanged for GNOT
  anywhere in the code. A bug here can ruin the game's economy, not drain anyone's wallet.
- **Real money players do spend:** transaction fees and storage deposits (see "Costs" in API.md).
- **Deployed code is permanent.** There is no pause, upgrade or migration function.

## Who the admin is

One wallet, readable by anyone with `cars.Admin()`. It starts as the address that deploys, written into
`p/citycfg` by the deploy script. It must call directly from the wallet; a call through another realm or
a script is refused.

The role can be handed over in two steps: the admin calls `cars.ProposeAdmin(newWallet)`, then the new
wallet calls `cars.AcceptAdmin()`. Until then nothing changes, so a mistyped address is harmless. The
old admin loses the role at once. The role cannot be given up or split.

| Function | What it can change | Limits |
|---|---|---|
| `city.SetParam` | job pay, caps, licence price, car prices | pay at most 10,000 per run, cap at most 50 runs per epoch, prices 1 to 1,000,000; pay changes start next epoch; logged and emitted as `ParamChanged` |
| `cars.AddModel` | adds a car model | valid body and tiers, price 1 to 1,000,000; cannot edit or remove a model; emitted as `ModelAdded` |
| `cars.ProposeAdmin` | proposes the next admin | the proposed wallet must accept; emitted as `AdminProposed`, then `AdminChanged` |

The admin **cannot** mint credits or cars for free, take or move a player's cars or credits, spend the
treasury, rename or ban players, change the rules of a job, or change code.

If the admin key is **lost**, the game keeps running with its last settings, for good. If it is
**stolen**, the thief can flood the economy (maximum pay, cars for 1 credit) and can also hand the role to
a wallet of their own, which locks the real admin out. The handover is a precaution, to move the role to a
safer wallet in time; it is not a rescue after a theft.

## Functions other realms may call

| Function | Only callable by |
|---|---|
| `credits.Mint`, `cars.MintStarter`, `cars.Promote`, `cars.SetModelPrice` | `city` |
| `credits.Move` | `city`, `market` |
| `cars.MintNew`, `cars.Transfer`, `cars.SetListed` | `market` |

The caller's path comes from the chain and cannot be faked. The paths are under the deployer's
address, where only the deployer can publish.

## Findings

**Fixed in this review**
1. *GNOT attached to a call would have been stuck forever.* Every function a wallet can
   call now refuses it (`ERR_COINS`).
2. *`AddModel` left no trace.* It now emits `ModelAdded`.
3. *The admin could not be replaced.* Added the two-step handover above.
4. *A car could be "sold" for up to 1,000,000 credits*, a one-step way to move any amount between a
   person's wallets although direct transfers do not exist. A listing may now ask at most 4 times the
   city price of the car's model. **This slows funnelling down, it does not stop it:** two wallets can
   still pass a hatch back and forth, selling high and buying back low, for at most 2,399 credits per
   round of four transactions, all visible in the sales feed.

**Open: known limits of the design**
5. *Driving cannot be proven* (by design). A bot can claim perfect runs without playing. Caps and time
   checks limit it to 6 bread and 4 taxi runs per wallet per 30 minutes.
6. *Extra wallets can push a job's pay down* for everyone next epoch, to the floor at worst (bread 40).
7. *`BuyLicence` does not state the price the player saw*, unlike `Buy` and `BuyNew`. If the admin raises
   the price in the seconds before the purchase, the player pays the new price (in credits).
8. *Names are permanent and unmoderated.* Only `a-z 0-9 _` is possible, so they cannot break a page, but
   an offensive name or `admin` can be registered.
9. *Storage deposits go back to whoever frees the space.* The buyer of a listed car receives about
   0.1 GNOT of the deposit its seller paid.

**Checked, no problem found**
- Identity always comes from the transaction signature, never from an argument.
- Purchases are all-or-nothing (proved with real failed transactions).
- The starter van cannot be sold, also not at the level of the NFT ledger.
- Overlaps, replays, future times, wrong destinations and number overflows in `CompleteJob` are refused.
- No list grows without limit in a single call that other players depend on.
- No function returns a pointer to stored data, and the token ledgers are private.
