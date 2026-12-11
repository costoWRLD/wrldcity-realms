// PKGPATH: gno.land/r/dev/city
package city

// A car sold by the market moves owner, owner index and NFT ledger together,
// and the listed flag is cleared on transfer.
import (
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
)

func main(cur realm) {
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	id := cars.MintNew(cross(cur), alice, "hatch")
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	cars.SetListed(cross(cur), id, true)
	_, _, _, _, transferable, listed := cars.Info(id)
	println("minted", id, "transferable", transferable, "listed", listed)

	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	cars.Transfer(cross(cur), alice, bob, id)
	_, _, _, _, _, listed = cars.Info(id)
	println("owner is bob:", cars.OwnerOf(id) == bob, "listed", listed)
	println("alice cars:", cars.CarsOf(alice), "bob car ids:", len(cars.CarIDsOf(bob)))
}

// Output:
// minted 1 transferable true listed true
// owner is bob: true listed false
// alice cars: [] bob car ids: 1
