package jobmath

import (
	"testing"

	"gno.land/p/nt/uassert/v0"
)

const (
	alice = "g1v9kxjcm9ta047h6lta047h6lta047h6lzd40gh"
	bob   = "g1vfhkyh6lta047h6lta047h6lta047h6l03vdhu"
	dev   = "g120x937u8mgl7fpxfxwc6ld6us5sh6hyyq3cjja"
)

// Fixed vectors, also listed in API.md. The expected values were produced by
// separate Python and C# implementations, not by this package. Never edit
// them to make the test pass: a change here breaks the Unity client.
func TestDestinationVectors(t *testing.T) {
	vectors := []struct {
		addr, job               string
		epoch, run, count, want int64
	}{
		{alice, "bread", 998400, 0, 8, 7},
		{alice, "bread", 998400, 1, 8, 4},
		{alice, "bread", 998401, 0, 8, 2},
		{bob, "bread", 998400, 0, 8, 5},
		{alice, "taxi", 998400, 0, 6, 5},
		{bob, "taxi", 998400, 3, 6, 1},
		{dev, "vip", 998400, 2, 6, 3},
		{dev, "bread", 0, 0, 8, 7},
		{dev, "taxi", 1234567890123, 49, 1000, 753},
		{bob, "bread", 998400, 5, 1, 0},
	}
	for _, v := range vectors {
		uassert.Equal(t, v.want, Destination(v.addr, v.job, v.epoch, v.run, v.count),
			DestinationInput(v.addr, v.job, v.epoch, v.run))
	}
	uassert.Equal(t, alice+"|bread|998400|0", DestinationInput(alice, "bread", 998400, 0))
}

func TestDestinationCoversEveryIndex(t *testing.T) {
	seen := map[int64]bool{}
	for run := int64(0); run < 100; run++ {
		d := Destination(alice, "bread", 998400, run, 8)
		uassert.True(t, d >= 0 && d < 8)
		seen[d] = true
	}
	uassert.Equal(t, 8, len(seen))
}

func TestRate(t *testing.T) {
	cases := []struct{ base, typical, actual, floor, ceiling, want int64 }{
		{100, 3, 0, 40, 200, 200},         // nobody worked it: ceiling
		{100, 3, 1, 40, 200, 173},         // one worker: 100*sqrt(3)
		{100, 3, 3, 40, 200, 100},         // typical: base
		{100, 3, 12, 40, 200, 50},         // four times typical: half
		{100, 3, 100, 40, 200, 40},        // crowded: floor
		{100, 3, 1000000000, 40, 200, 40}, // absurdly crowded: still the floor
		{220, 3, 1, 90, 450, 381},         // taxi, one worker
		{400, 2, 1, 200, 800, 565},        // vip, one worker
		{10000, 1000, 1, 1, 10000, 10000}, // largest allowed settings: no overflow
	}
	for _, c := range cases {
		uassert.Equal(t, c.want, Rate(c.base, c.typical, c.actual, c.floor, c.ceiling))
	}
	// More workers never means more pay.
	prev := int64(1 << 62)
	for n := int64(0); n < 60; n++ {
		r := Rate(100, 3, n, 40, 200)
		uassert.True(t, r <= prev && r >= 40 && r <= 200)
		prev = r
	}
}

func TestIsqrt(t *testing.T) {
	for n := int64(1); n < 500; n++ {
		r := Isqrt(n)
		uassert.True(t, r*r <= n && (r+1)*(r+1) > n)
	}
	uassert.Equal(t, int64(0), Isqrt(0))
	uassert.Equal(t, int64(0), Isqrt(-4))
	uassert.Equal(t, int64(31622), Isqrt(1_000_000_000))
}

func TestEpoch(t *testing.T) {
	uassert.Equal(t, int64(998400), EpochOf(1797120000))
	uassert.Equal(t, int64(998399), EpochOf(1797119999))
	uassert.Equal(t, int64(1797120000), EpochStart(998400))
	uassert.Equal(t, EpochStart(998401), EpochEnd(998400))
}
