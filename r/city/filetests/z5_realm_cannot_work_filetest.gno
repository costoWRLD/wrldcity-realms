// PKGPATH: gno.land/r/test/play
package play

// Another realm cannot claim a run for a player.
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
	t := city.Now()
	testing.SkipHeights(40)
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/evil/bot"))
	city.CompleteJob(cross(cur), "bread", van, 0, 0, t, t+60, 2000)
}

var _ = cars.Car

// Error:
// ERR_NOT_USER: must be called directly from a wallet
