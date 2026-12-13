# Real answers of the read functions

Recorded by `scripts/play_local.py` from a local gnodev chain, after a short game between two test
players (`amina`, `brian`). All addresses are throwaway test keys.

| File | Call |
|---|---|
| `Player.json` | `city.Player("g1…")`: 2 cars, taxi licence |
| `Player-unregistered.json` | the same for a wallet that has not registered |
| `JobBoard.json` | `city.JobBoard()` |
| `Params.json` | `city.Params()` |
| `Listings.json`, `Listings-empty.json` | `market.Listings(0,50)` |
| `Models.json` | `cars.Models()` |
| `raw/Error-unknown-car.json` | `cars.Car("999")`: what a failed read looks like |

The files here show the JSON after unwrapping. `raw/` has the exact HTTP request body (`request`,
sent with POST to the RPC address) and the complete answer (`response`).

To unwrap an answer:

1. If `result.response.ResponseBase.Error` is not null, stop: its `value` starts with the `ERR_` code.
2. Base64-decode `result.response.ResponseBase.Data`. This gives `("{\"epoch\":998430,…}" string)`.
3. Remove the leading `(` and the trailing ` string)`.
4. Parse what is left as a JSON string. The result is the JSON text in these files.
