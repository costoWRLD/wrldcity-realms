package city

import (
	"strings"
	"testing"

	cfg "gno.land/p/dev/citycfg"
	"gno.land/p/dev/jobmath"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/r/dev/credits"
)

func buy(cur realm, who address, licence string) {
	testing.SetOriginCaller(who)
	BuyLicence(cross(cur), licence)
}

// earn makes p finish n bread runs from time s on, at 200 credits each.
func earn(cur realm, p address, s, n int64) {
	for i := int64(0); i < n; i++ {
		submit(cur, p, s+i*60+60, honest(p, s+i*60))
	}
}

func TestBuyLicence(cur realm, t *testing.T) {
	s := jobmath.EpochStart(700300)
	p := join(cur, s, "lic_p")
	uassert.True(t, strings.Contains(Player(p), `"licences":[],`))
	earn(cur, p, s, 2)

	uassert.AbortsContains(t, cur, "ERR_BAD_ARG", func() { buy(cur, p, "bus") })
	uassert.AbortsContains(t, cur, "ERR_BAD_ARG", func() { buy(cur, p, "") })
	stranger := testutils.TestAddress("lic_x")
	uassert.AbortsContains(t, cur, "ERR_NOT_REGISTERED", func() { buy(cur, stranger, "taxi") })
	uassert.False(t, HasLicence(stranger, "taxi"))

	treasury := credits.BalanceOf(credits.Treasury())
	buy(cur, p, "taxi")
	uassert.Equal(t, int64(100), credits.BalanceOf(p))
	uassert.Equal(t, treasury+300, credits.BalanceOf(credits.Treasury()))
	uassert.True(t, HasLicence(p, "taxi"))
	uassert.False(t, HasLicence(p, "bus"))
	uassert.True(t, strings.Contains(Player(p), `"licences":["taxi"],`))
	uassert.True(t, strings.Contains(Render(""), "lic_p bought a taxi licence for 300 credits"))

	// Each licence is bought once; a second try costs nothing.
	uassert.AbortsContains(t, cur, "ERR_HAS_LICENCE", func() { buy(cur, p, "taxi") })
	uassert.Equal(t, int64(100), credits.BalanceOf(p))

	// The badge belongs to one wallet only.
	uassert.False(t, HasLicence(join(cur, s, "lic_q"), "taxi"))
}

func TestLicencePriceIsTunable(cur realm, t *testing.T) {
	admin := address(cfg.Admin)
	s := jobmath.EpochStart(700310)
	p := join(cur, s, "lprice_p")
	earn(cur, p, s, 1)
	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "licence.taxi.price", 150)
	uassert.True(t, strings.Contains(Render(""), "admin changed licence.taxi.price from 300 to 150"))
	buy(cur, p, "taxi")
	uassert.Equal(t, int64(50), credits.BalanceOf(p))
	testing.SetOriginCaller(admin)
	SetParam(cross(cur), "licence.taxi.price", 300)
}

// Each job has its own worker count, so bread crowds do not lower taxi pay.
func TestJobRatesAreSeparate(cur realm, t *testing.T) {
	crowd(cur, 700320, 3, "sep_a")
	at(jobmath.EpochStart(700321))
	uassert.True(t, strings.Contains(JobBoard(), `"id":"bread","rate":100,`))
	uassert.True(t, strings.Contains(JobBoard(), `"id":"taxi","rate":450,`))
}
