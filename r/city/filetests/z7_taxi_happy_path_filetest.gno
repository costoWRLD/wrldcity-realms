// PKGPATH: gno.land/r/test/play
package play

// Buy the licence (300 to the treasury), then earn taxi fares with a hatch and
// with a muscle car: same pay. Bread keeps its own counter and rate.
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
	van, hatch := setup(cur, 1000, "hatch")
	println(city.HasLicence(alice, "taxi"))
	buyLicence(cur, "taxi")
	println(city.HasLicence(alice, "taxi"), credits.BalanceOf(alice), credits.BalanceOf(credits.Treasury()))

	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))
	muscle := cars.MintNew(cross(cur), alice, "muscle")
	t := city.Now()
	testing.SkipHeights(48) // 240 seconds
	println(work(cur, "taxi", hatch, 0, t))
	println(work(cur, "taxi", muscle, 1, t+60))
	println(work(cur, "bread", van, 0, t+120))
	println(credits.BalanceOf(alice), credits.TotalSupply())
}

// Output:
// false
// true 700 300
// 450
// 450
// 200
// 1800 2100
