// PKGPATH: gno.land/r/test/play
package play

// Listings page newest first; Render shows them with seller names.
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
	h := setup(cur, 5000, 0)
	testing.SetRealm(testing.NewUserRealm(alice))
	m := market.BuyNew(cross(cur), "muscle", 2500)
	testing.SetRealm(testing.NewUserRealm(alice))
	market.List(cross(cur), h, 700)
	testing.SetRealm(testing.NewUserRealm(alice))
	market.List(cross(cur), m, 3000)
	println(market.Listings(0, 1))
	println(market.Listings(1, 5) == "["+market.Listing(h)+"]", market.Listings(2, 5))
	println(market.Render(""))
}

// Output:
// [{"carId":"4","seller":"g1v9kxjcm9ta047h6lta047h6lta047h6lzd40gh","sellerName":"amina","price":3000,"listedAt":1234567890,"car":{"id":"4","model":"muscle","body":"muscle","owner":"g1v9kxjcm9ta047h6lta047h6lta047h6lzd40gh","tier":"B","maxTier":"A","transferable":true,"listed":true,"raceEligible":true,"premiumSeating":true}}]
// true []
// # Car Market
//
// Cars for sale: 2 · Sales so far: 2
//
// | Car | Body | Tier | Seller | Price |
// |---|---|---|---|---|
// | #4 | muscle | B | amina | 3000 |
// | #3 | hatch | C | amina | 700 |
//
// ## Recent sales
//
// - 1234567890 amina bought a new muscle (car #4) for 2500
// - 1234567890 amina bought a new hatch (car #3) for 600
