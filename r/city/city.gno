// Package city is the game's main realm: registration and (in later steps)
// licences, jobs, epochs and upgrades.
//
// Step 1 (this file): a wallet registers a display name once and receives the
// free, non-transferable D-tier starter van.
//
// Identity always comes from cur.Previous(), which the chain fills in from the
// transaction signature. Write functions also require a direct wallet call
// (IsUserCall), so other realms or scripts cannot act for a player.
package city

import (
	"strconv"
	"strings"
	"time"

	cfg "gno.land/p/dev/citycfg"
	"gno.land/p/nt/avl/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/credits"
)

// player is one registered wallet. Declared in this realm, never returned.
type player struct {
	name     string
	joinedAt int64
	starter  string // starter car id
}

var (
	players avl.Tree // address -> *player
	names   avl.Tree // name -> address

	// Activity feed: a fixed-size ring of the most recent events.
	events    [cfg.RecentEvents]string
	eventNext int
	eventN    int
)

// ---------------------------------------------------------------------------
// Writes (player-signed)

// Register ties a display name to the calling wallet, once per address, and
// mints the free starter van. Returns the starter car id.
//
// Name rules: 3 to 16 characters, lowercase letters a-z, digits 0-9 and
// underscore. Names are unique.
func Register(cur realm, name string) string {
	caller := requireUser(cur)
	if players.Has(caller.String()) {
		panic("ERR_REGISTERED: this wallet is already registered")
	}
	if !validName(name) {
		panic("ERR_BAD_NAME: use 3-16 characters: a-z, 0-9, _")
	}
	if names.Has(name) {
		panic("ERR_NAME_TAKEN: name already taken")
	}

	carID := cars.MintStarter(cross(cur), caller)
	players.Set(caller.String(), &player{name: name, joinedAt: now(), starter: carID})
	names.Set(name, caller)
	logEvent(name + " joined the city and got starter van #" + carID)
	return carID
}

// ---------------------------------------------------------------------------
// Reads (anyone)

// IsRegistered reports whether addr has registered.
func IsRegistered(addr address) bool { return players.Has(addr.String()) }

// NameOf returns the display name of addr, or "" if not registered.
func NameOf(addr address) string {
	p := getPlayer(addr)
	if p == nil {
		return ""
	}
	return p.name
}

// AddressOf returns the address registered under name, or "" if none.
func AddressOf(name string) string {
	v := names.Get(name)
	if v == nil {
		return ""
	}
	return v.(address).String()
}

// Now returns the chain's current block time in Unix seconds.
func Now() int64 { return now() }

// CurrentEpoch returns the current epoch number (block time / epoch length).
func CurrentEpoch() int64 { return now() / cfg.EpochSeconds }

// Player returns a snapshot of addr as JSON. Fields for jobs and licences are
// filled in by later steps; the shape is documented in API.md.
func Player(addr address) string {
	t := now()
	epoch := t / cfg.EpochSeconds
	p := getPlayer(addr)
	if p == nil {
		return "{" + jbool("registered", false) + "," + jstr("address", addr.String()) + "," +
			jint("epoch", epoch) + "," + jint("epochEndsAt", (epoch+1)*cfg.EpochSeconds) + "," + jint("now", t) + "}"
	}
	return "{" +
		jbool("registered", true) + "," +
		jstr("address", addr.String()) + "," +
		jstr("name", p.name) + "," +
		jint("joinedAt", p.joinedAt) + "," +
		jint("balance", credits.BalanceOf(addr)) + "," +
		jstr("starterCar", p.starter) + "," +
		`"cars":` + cars.CarsOf(addr) + "," +
		`"licences":[]` + "," +
		jint("epoch", epoch) + "," +
		jint("epochEndsAt", (epoch+1)*cfg.EpochSeconds) + "," +
		jint("now", t) +
		"}"
}

// ---------------------------------------------------------------------------
// Internal

func now() int64 { return time.Now().Unix() }

// requireUser returns the signing wallet, or panics if the caller is not a
// direct wallet call (e.g. another realm or a MsgRun script).
func requireUser(cur realm) address {
	prev := cur.Previous()
	if !prev.IsUserCall() {
		panic("ERR_NOT_USER: must be called directly from a wallet")
	}
	return prev.Address()
}

func getPlayer(addr address) *player {
	v := players.Get(addr.String())
	if v == nil {
		return nil
	}
	return v.(*player)
}

func validName(s string) bool {
	if len(s) < cfg.NameMinLen || len(s) > cfg.NameMaxLen {
		return false
	}
	for i := 0; i < len(s); i++ {
		c := s[i]
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '_') {
			return false
		}
	}
	return true
}

func logEvent(msg string) {
	events[eventNext] = strconv.FormatInt(now(), 10) + " " + msg
	eventNext = (eventNext + 1) % cfg.RecentEvents
	if eventN < cfg.RecentEvents {
		eventN++
	}
}

// recentEvents returns the feed, newest first.
func recentEvents() []string {
	out := make([]string, 0, eventN)
	for i := 1; i <= eventN; i++ {
		idx := (eventNext - i + cfg.RecentEvents) % cfg.RecentEvents
		out = append(out, events[idx])
	}
	return out
}

func jstr(k, v string) string       { return strconv.Quote(k) + ":" + strconv.Quote(v) }
func jint(k string, v int64) string { return strconv.Quote(k) + ":" + strconv.FormatInt(v, 10) }
func jbool(k string, v bool) string {
	if v {
		return strconv.Quote(k) + ":true"
	}
	return strconv.Quote(k) + ":false"
}

// ---------------------------------------------------------------------------
// gnoweb dashboard

func Render(path string) string {
	var b strings.Builder
	b.WriteString("# The City\n\n")
	t := now()
	epoch := t / cfg.EpochSeconds
	b.WriteString("Epoch " + strconv.FormatInt(epoch, 10) + ", ends in " +
		strconv.FormatInt((epoch+1)*cfg.EpochSeconds-t, 10) + " s.\n\n")
	b.WriteString("| | |\n|---|---|\n")
	b.WriteString("| Players | " + strconv.Itoa(players.Size()) + " |\n")
	b.WriteString("| Cars | " + strconv.FormatInt(cars.TotalCars(), 10) + " |\n")
	b.WriteString("| Credits in circulation | " + strconv.FormatInt(credits.TotalSupply(), 10) + " |\n")
	b.WriteString("| Treasury | " + strconv.FormatInt(credits.BalanceOf(credits.Treasury()), 10) + " |\n\n")
	b.WriteString("## Recent activity\n\n")
	evs := recentEvents()
	if len(evs) == 0 {
		b.WriteString("Nothing yet.\n")
	}
	for _, e := range evs {
		// Event text only contains validated names (a-z, 0-9, _) and numbers.
		b.WriteString("- " + e + "\n")
	}
	return b.String()
}
