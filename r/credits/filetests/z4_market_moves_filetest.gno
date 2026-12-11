// PKGPATH: gno.land/r/dev/market
package market

// Runs as the market realm: it may move credits, but not more than the payer
// holds. A failed move aborts the whole transaction (it cannot be recovered
// by the caller), so nothing else in that transaction takes effect either.

import (
	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/credits"
)

func main(cur realm) {
	alice := testutils.TestAddress("alice")
	bob := testutils.TestAddress("bob")
	credits.Move(cross(cur), alice, bob, 1) // alice has nothing
}

// Error:
// ERR_FUNDS: not enough credits
