// PKGPATH: gno.land/r/test/play
package play

// Alice relists higher before bob's purchase lands: bob is not overcharged.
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
	id := setup(cur, 600, 2000)
	testing.SetRealm(testing.NewUserRealm(alice))
	market.List(cross(cur), id, 500)
	testing.SetRealm(testing.NewUserRealm(alice))
	market.Delist(cross(cur), id)
	testing.SetRealm(testing.NewUserRealm(alice))
	market.List(cross(cur), id, 1500)
	testing.SetRealm(testing.NewUserRealm(bob))
	market.Buy(cross(cur), id, 500)
}

// Error:
// ERR_PRICE_CHANGED: the price is now 1500
