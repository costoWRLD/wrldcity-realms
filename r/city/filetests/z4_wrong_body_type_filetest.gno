// PKGPATH: gno.land/r/test/play
package play

// A muscle car cannot do bread runs.
import (
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/city"
)

var alice = testutils.TestAddress("alice")

func main(cur realm) {
	testing.SetRealm(testing.NewUserRealm(alice))
	city.Register(cross(cur), "amina")
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	muscle := cars.MintNew(cross(cur), alice, "muscle")

	t := city.Now()
	e := city.CurrentEpoch()
	testing.SkipHeights(40)
	testing.SetRealm(testing.NewUserRealm(alice))
	city.CompleteJob(cross(cur), "bread", muscle, 0, city.Destination(alice, "bread", e, 0), t, t+60, 2000)
}

// Error:
// ERR_BODY_TYPE: a muscle cannot do bread runs
