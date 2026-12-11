// PKGPATH: gno.land/r/test/play
package play

// Happy path: alice buys a new hatch, lists it, bob buys it. Credits and car
// move together; the listing disappears.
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
	id := setup(cur, 1000, 600)
	println("after BuyNew:", credits.BalanceOf(alice), credits.BalanceOf(credits.Treasury()), cars.OwnerOf(id) == alice)

	testing.SetRealm(testing.NewUserRealm(alice))
	market.List(cross(cur), id, 500)
	println("listed:", market.IsListed(id), market.ListingCount())

	testing.SetRealm(testing.NewUserRealm(bob))
	market.Buy(cross(cur), id, 500)
	_, _, _, _, _, listed := cars.Info(id)
	println("after Buy:", credits.BalanceOf(alice), credits.BalanceOf(bob), cars.OwnerOf(id) == bob, listed, market.IsListed(id), market.Listings(0, 10))
}

// Output:
// after BuyNew: 400 600 true
// listed: true 1
// after Buy: 900 100 true false false []
