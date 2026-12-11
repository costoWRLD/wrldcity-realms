// PKGPATH: gno.land/r/dev/city
package city

// Only the city realm may promote cars or change model prices.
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
	cars.SetModelPrice(cross(cur), "hatch", 650)
	println(cars.ModelPrice("hatch"))
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	cars.SetModelPrice(cross(cur), "hatch", 1)
}

// Output:
// 650

// Error:
// ERR_FORBIDDEN: only game realms may change cars
