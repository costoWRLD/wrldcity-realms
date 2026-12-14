// PKGPATH: gno.land/r/test/play
package play

// After the handover the previous admin cannot change the economy.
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
	first := cars.Admin()
	testing.SetRealm(testing.NewUserRealm(first))
	cars.ProposeAdmin(cross(cur), next)
	testing.SetRealm(testing.NewUserRealm(next))
	cars.AcceptAdmin(cross(cur))
	testing.SetRealm(testing.NewUserRealm(first))
	city.SetParam(cross(cur), "bread.base", 110)
}

var _ = other

// Error:
// ERR_FORBIDDEN: admin only
