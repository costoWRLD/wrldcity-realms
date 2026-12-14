// PKGPATH: gno.land/r/test/play
package play

// A proposed admin has no power before accepting.
import (
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/city"
)

var (
	next  = testutils.TestAddress("next")
	other = testutils.TestAddress("other")
)

func main(cur realm) {
	testing.SetRealm(testing.NewUserRealm(cars.Admin()))
	cars.ProposeAdmin(cross(cur), next)
	testing.SetRealm(testing.NewUserRealm(next))
	city.SetParam(cross(cur), "bread.base", 110)
}

var _ = other

// Error:
// ERR_FORBIDDEN: admin only
