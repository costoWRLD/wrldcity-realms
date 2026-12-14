// PKGPATH: gno.land/r/test/play
package play

// A realm cannot take the admin role, even if its address was proposed.
import (
	"chain"
	"testing"

	"gno.land/r/dev/cars"
)

const evil = "gno.land/r/test/evil"

func main(cur realm) {
	testing.SetRealm(testing.NewUserRealm(cars.Admin()))
	cars.ProposeAdmin(cross(cur), chain.PackageAddress(evil))
	testing.SetRealm(testing.NewCodeRealm(evil))
	cars.AcceptAdmin(cross(cur))
}

// Error:
// ERR_FORBIDDEN: must be called directly from a wallet
