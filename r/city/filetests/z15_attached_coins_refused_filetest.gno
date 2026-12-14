// PKGPATH: gno.land/r/test/play
package play

// GNOT attached to a call would be stuck in the realm, so it is refused.
import (
	"chain"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/city"
)

func main(cur realm) {
	testing.SetRealm(testing.NewUserRealm(testutils.TestAddress("alice")))
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 1}})
	city.Register(cross(cur), "amina")
}

// Error:
// ERR_COINS: do not attach coins to this call
