// PKGPATH: gno.land/r/dev/market
package market

// Runs as the market realm: it may not mint.

import (
	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/credits"
)

func main(cur realm) {
	credits.Mint(cross(cur), testutils.TestAddress("alice"), 1)
}

// Error:
// ERR_FORBIDDEN: only game realms may move credits
