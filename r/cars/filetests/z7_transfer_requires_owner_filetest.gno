// PKGPATH: gno.land/r/dev/city
package city

// The market cannot move a car out of a wallet that does not own it.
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
	id := cars.MintNew(cross(cur), alice, "muscle")
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	cars.Transfer(cross(cur), bob, bob, id)
}

// Error:
// ERR_NOT_OWNER: car 1 is not owned by the seller
