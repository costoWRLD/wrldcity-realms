// PKGPATH: gno.land/r/test/play
package play

// The right car is not enough.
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
	t := city.Now()
	testing.SkipHeights(48)
	work(cur, "taxi", hatch, 0, t)
}

var _ = buyLicence

// Error:
// ERR_NO_LICENCE: this job needs the taxi licence
