// PKGPATH: gno.land/r/test/play
package play

// A better car (hatch) may do bread runs, for exactly the same pay as the van.
import (
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/city"
)

var alice = testutils.TestAddress("alice")

func main(cur realm) {
	testing.SetRealm(testing.NewUserRealm(alice))
	van := city.Register(cross(cur), "amina")
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	hatch := cars.MintNew(cross(cur), alice, "hatch")

	t := city.Now()
	e := city.CurrentEpoch()
	testing.SkipHeights(40) // 200 seconds
	testing.SetRealm(testing.NewUserRealm(alice))
	println(city.CompleteJob(cross(cur), "bread", van, 0, city.Destination(alice, "bread", e, 0), t, t+60, 2000))
	testing.SetRealm(testing.NewUserRealm(alice))
	println(city.CompleteJob(cross(cur), "bread", hatch, 1, city.Destination(alice, "bread", e, 1), t+60, t+120, 2000))
}

// Output:
// 200
// 200
