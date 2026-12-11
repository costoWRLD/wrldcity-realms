// PKGPATH: gno.land/r/dev/city
package city

// Only the market moves cars; the city realm cannot.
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
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	cars.Transfer(cross(cur), alice, bob, id)
}

// Error:
// ERR_FORBIDDEN: only game realms may change cars
