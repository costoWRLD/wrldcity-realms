// PKGPATH: gno.land/r/test/play
package play

// GNOT attached to a purchase is refused: prices are in credits, and the coins
// would be stuck in the realm.
import (
	"chain"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/city"
	"gno.land/r/dev/market"
)

func main(cur realm) {
	testing.SetRealm(testing.NewUserRealm(testutils.TestAddress("alice")))
	city.Register(cross(cur), "amina")
	testing.SetRealm(testing.NewUserRealm(testutils.TestAddress("alice")))
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 600}})
	market.BuyNew(cross(cur), "hatch", 600)
}

// Error:
// ERR_COINS: do not attach coins to this call
