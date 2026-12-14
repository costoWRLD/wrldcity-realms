// PKGPATH: gno.land/r/test/play
package play

// The admin's own GNOT is protected too.
import (
	"chain"
	"testing"

	"gno.land/r/dev/cars"
	"gno.land/r/dev/city"
)

func main(cur realm) {
	testing.SetRealm(testing.NewUserRealm(cars.Admin()))
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 1}})
	city.SetParam(cross(cur), "bread.base", 110)
}

// Error:
// ERR_COINS: do not attach coins to this call
