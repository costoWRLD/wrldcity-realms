// PKGPATH: gno.land/r/test/play
package play

// The ceiling is per model, allows exactly the maximum, and follows the
// city price. A car listed before a price cut can still be bought.
import (
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/city"
	"gno.land/r/dev/credits"
	"gno.land/r/dev/market"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
)

// Shared setup: alice and bob register; the city pays each some credits;
// alice buys a new hatch (600) from the city. Returns alice's hatch id.
// Each call that should come from a wallet or realm sets that identity
// directly before it (a helper cannot set it for its caller).
func setup(cur realm, aliceCredits, bobCredits int64) string {
	testing.SetRealm(testing.NewUserRealm(alice))
	city.Register(cross(cur), "amina")
	testing.SetRealm(testing.NewUserRealm(bob))
	city.Register(cross(cur), "baraka")
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	credits.Mint(cross(cur), alice, aliceCredits)
	if bobCredits > 0 {
		testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
		credits.Mint(cross(cur), bob, bobCredits)
	}
	testing.SetRealm(testing.NewUserRealm(alice))
	return market.BuyNew(cross(cur), "hatch", 600)
}

var _ = cars.Car

func main(cur realm) {
	for _, m := range cars.ModelIDs() {
		println(m, market.MaxPrice(m))
	}
	id := setup(cur, 600, 2400)
	testing.SetRealm(testing.NewUserRealm(alice))
	market.List(cross(cur), id, 2400)

	testing.SetRealm(testing.NewUserRealm(cars.Admin()))
	city.SetParam(cross(cur), "car.hatch.price", 100)
	println("hatch", market.MaxPrice("hatch"))
	testing.SetRealm(testing.NewUserRealm(cars.Admin()))
	city.SetParam(cross(cur), "car.supercar.price", 1000000)
	println("supercar", market.MaxPrice("supercar")) // never above the global limit

	testing.SetRealm(testing.NewUserRealm(bob))
	market.Buy(cross(cur), id, 2400)
	println(cars.OwnerOf(id) == bob, credits.BalanceOf(alice), credits.BalanceOf(bob))
}

// Output:
// van 1200
// hatch 2400
// muscle 10000
// supercar 32000
// hatch 400
// supercar 1000000
// true 2400 0
