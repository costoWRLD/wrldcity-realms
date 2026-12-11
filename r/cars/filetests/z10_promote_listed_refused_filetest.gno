// PKGPATH: gno.land/r/dev/city
package city

// A listed car cannot be upgraded.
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
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	cars.Promote(cross(cur), id)
}

// Error:
// ERR_LISTED: delist the car before upgrading it
