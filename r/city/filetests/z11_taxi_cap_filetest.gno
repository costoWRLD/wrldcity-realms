// PKGPATH: gno.land/r/test/play
package play

// Four fares per epoch; the fifth is refused.
import (
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/cars"
	"gno.land/r/dev/city"
	"gno.land/r/dev/credits"
)

var alice = testutils.TestAddress("alice")

// setup registers alice, funds her and mints her a car of the given model.
func setup(cur realm, funds int64, model string) (van, car string) {
	testing.SetRealm(testing.NewUserRealm(alice))
	van = city.Register(cross(cur), "amina")
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/city"))
	credits.Mint(cross(cur), alice, funds)
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	car = cars.MintNew(cross(cur), alice, model)
	return van, car
}

func buyLicence(cur realm, id string) {
	testing.SetRealm(testing.NewUserRealm(alice))
	city.BuyLicence(cross(cur), id)
}

// work claims one valid 60-second run starting at start.
func work(cur realm, job, car string, run, start int64) int64 {
	dest := city.Destination(alice, job, city.CurrentEpoch(), run)
	testing.SetRealm(testing.NewUserRealm(alice))
	return city.CompleteJob(cross(cur), job, car, run, dest, start, start+60, 2600)
}

func main(cur realm) {
	_, hatch := setup(cur, 1000, "hatch")
	buyLicence(cur, "taxi")
	t := city.Now()
	testing.SkipHeights(60) // 300 seconds
	for i := int64(0); i < 4; i++ {
		println(work(cur, "taxi", hatch, i, t+i*60))
	}
	work(cur, "taxi", hatch, 4, t+240)
}

// Output:
// 450
// 450
// 450
// 450

// Error:
// ERR_CAP: no taxi runs left in that epoch
