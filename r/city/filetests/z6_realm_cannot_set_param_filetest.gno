// PKGPATH: gno.land/r/test/play
package play

// Even the market realm cannot change the economy.
import (
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/city"
)

var alice = testutils.TestAddress("alice")

func main(cur realm) {
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	city.SetParam(cross(cur), "bread.base", 150)
}

var _ = cars.Car

// Error:
// ERR_FORBIDDEN: admin only
