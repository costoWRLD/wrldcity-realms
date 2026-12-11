// PKGPATH: gno.land/r/dev/city
package city

// Even the market realm cannot transfer a starter car.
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
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	id := cars.MintStarter(cross(cur), alice)
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	cars.Transfer(cross(cur), alice, bob, id)
}

// Error:
// ERR_NOT_TRANSFERABLE: car 1
