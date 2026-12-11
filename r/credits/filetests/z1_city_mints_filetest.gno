// PKGPATH: gno.land/r/dev/city
package city

// Runs as the city realm: it may mint, and may move credits.

import (
	"gno.land/p/nt/testutils/v0"
	"gno.land/r/dev/credits"
)

func main(cur realm) {
	alice := testutils.TestAddress("alice")
	credits.Mint(cross(cur), alice, 120)
	credits.Move(cross(cur), alice, credits.Treasury(), 20)
	println(credits.BalanceOf(alice), credits.BalanceOf(credits.Treasury()), credits.TotalSupply())
}

// Output:
// 100 20 120
