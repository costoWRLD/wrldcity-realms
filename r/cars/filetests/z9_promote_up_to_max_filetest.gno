// PKGPATH: gno.land/r/dev/city
package city

// The city promotes one tier at a time up to the model max: van D -> C, then
// stop. Body type never changes.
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
	println(cars.NextTier(id))
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	println(cars.Promote(cross(cur), id))
	_, body, _, tier, _, _ := cars.Info(id)
	println(body, tier, cars.NextTier(id) == "")
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	cars.Promote(cross(cur), id)
}

// Output:
// C
// C
// van C true

// Error:
// ERR_MAX_TIER: car 1 is already at its maximum tier
