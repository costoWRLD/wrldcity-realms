// PKGPATH: gno.land/r/test/play
package play

// The whole handover: the role moves only when the proposed wallet accepts, and
// it counts in both realms that have admin functions.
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
	println("after propose:", cars.Admin() == first, cars.PendingAdmin() == next)

	testing.SetRealm(testing.NewUserRealm(first))
	city.SetParam(cross(cur), "bread.base", 110) // still the admin

	testing.SetRealm(testing.NewUserRealm(next))
	cars.AcceptAdmin(cross(cur))
	println("after accept:", cars.Admin() == next, cars.PendingAdmin() == "")

	testing.SetRealm(testing.NewUserRealm(next))
	city.SetParam(cross(cur), "bread.base", 120)
	testing.SetRealm(testing.NewUserRealm(next))
	cars.AddModel(cross(cur), "minibus", "minibus", false, false, "C", "B", 3000)
	println("new admin works:", cars.ModelPrice("minibus"))
}

var _ = other

// Output:
// after propose: true true
// after accept: true true
// new admin works: 3000
