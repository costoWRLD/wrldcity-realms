// PKGPATH: gno.land/r/dev/city
package city

// A starter car cannot be listed for sale.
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
	cars.SetListed(cross(cur), id, true)
}

// Error:
// ERR_NOT_TRANSFERABLE: car 1
