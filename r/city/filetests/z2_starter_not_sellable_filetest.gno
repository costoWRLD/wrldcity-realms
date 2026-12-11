// PKGPATH: gno.land/r/dev/market
package market

// Even the market realm cannot move a starter car at the GRC721 level: the
// starter van is minted non-transferable. (cars.Transfer arrives in step 2;
// this checks the ledger-level lock through a registration.)

import (
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/city"
)

func main(cur realm) {
	alice := testutils.TestAddress("alice")
	testing.SetRealm(testing.NewUserRealm(alice))
	id := city.Register(cross(cur), "amina")
	_, _, _, tier, transferable, _ := cars.Info(id)
	println(cars.OwnerOf(id) == alice, tier, transferable)
}

// Output:
// true D false
