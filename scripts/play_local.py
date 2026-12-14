"""Plays the game on a local gnodev chain with real signed transactions.

Deploy first (scripts/deploy.ps1 -Network local -Key devkey -Broadcast), then:

    python scripts/play_local.py            about 5 minutes
    python scripts/play_local.py --late     afterwards: one run across a real
                                            epoch boundary (waits up to 30 minutes)

The first form needs a fresh chain: both players register at the start. It checks every
balance and owner along the way, stops at the first surprise, saves the answers
of the read functions to samples/, and writes the gas table to build/gas.md.
Local test keys only: the second player's key is created in build/.
"""
import base64, json, os, re, subprocess, sys, time, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SETUP = "C:/dev/gno-setup"
GNOKEY = SETUP + "/gopath/bin/gnokey.exe"
RPC = "127.0.0.1:26657"
os.environ["GNOROOT"] = SETUP + "/gno"
DEP = json.load(open(ROOT + "/build/local.json", encoding="utf-8"))
assert DEP["chainId"] == "dev", "local chain only"
TX_LOG = []


def gnokey(args, stdin="\n"):
    r = subprocess.run([GNOKEY] + args, input=stdin.encode(), capture_output=True)
    return r.returncode, (r.stdout + r.stderr).decode("utf-8", "replace")


class Wallet:
    def __init__(self, label, key, home):
        self.label, self.key, self.home = label, key, home
        _, out = gnokey(["list", "-home", home])
        self.addr = re.search(r"\d+\. %s \(.*?addr: (g1\w{38})" % key, out).group(1)


def rpc(path, data, errors_ok=False):
    """One abci_query, exactly as the Unity client will send it."""
    body = {"jsonrpc": "2.0", "id": "1", "method": "abci_query",
            "params": {"path": path, "data": base64.b64encode(data.encode()).decode(), "height": "0", "prove": False}}
    req = urllib.request.Request("http://" + RPC, json.dumps(body).encode(), {"Content-Type": "application/json"})
    res = json.load(urllib.request.urlopen(req, timeout=20))
    base = res["result"]["response"]["ResponseBase"]
    if base["Error"] and not errors_ok:
        raise RuntimeError(base.get("Log", "")[:300])
    return body, res, base64.b64decode(base["Data"] or "").decode()


def read(realm, expr):
    """Evaluates a read function and returns its value as a Python value."""
    _, _, text = rpc("vm/qeval", DEP[realm] + "." + expr)
    value, typ = re.match(r"^\((.*) ([\w./]+)\)$", text, re.S).groups()
    if typ in ("int", "int64"):
        return int(value)
    if typ == "bool":
        return value == "true"
    return json.loads(value)  # a quoted string


def read_json(realm, expr):
    return json.loads(read(realm, expr))


def send(w, realm, func, *args, expect=None, note=""):
    """Sends a real transaction. expect = text of the error that must come back."""
    cmd = ["maketx", "call", "-pkgpath", DEP[realm], "-func", func]
    for a in args:
        cmd += ["-args", str(a)]
    # "simulate skip" so that failing transactions really reach a block.
    cmd += ["-gas-wanted", "60000000", "-gas-fee", "100000ugnot", "-simulate", "skip", "-chainid", "dev",
            "-remote", RPC, "-home", w.home, "-insecure-password-stdin", w.key]
    code, out = gnokey(cmd)
    num = lambda label: int(m.group(1)) if (m := re.search(label + r"\s*:\s*(-?\d+)", out)) else 0
    name = "%s.%s" % (realm, func) + (" (%s)" % note if note else "")
    if expect is None:
        assert code == 0, "%s failed:\n%s" % (name, out)
        result = (re.search(r"^\((.*) [\w./]+\)", out, re.M) or [None, ""])[1]
    else:
        assert code != 0 and expect in out, "%s should fail with %s:\n%s" % (name, expect, out)
        result = re.search(r"(ERR_[^\n\"\\]*)", out).group(1)
    TX_LOG.append(dict(player=w.label, call=name, ok=expect is None, result=result.strip('"'),
                       gas=num("GAS USED"), storage=num("STORAGE DELTA"), deposit=num("STORAGE FEE"), raw=out))
    print("  %-6s %-46s %s  gas %s" % (w.label, name, "ok  " + result if expect is None else "REFUSED " + result, num("GAS USED")), flush=True)
    return result


def same(what, got, want):
    assert got == want, "%s: got %r, expected %r" % (what, got, want)
    print("         check: %s = %r" % (what, got), flush=True)


def balance(w):
    return read("credits", 'BalanceOf("%s")' % w.addr)


def claim(w, job, car, start, seconds=30):
    """The arguments of CompleteJob for an honest run, as Unity would build them."""
    p, board = read_json("city", 'Player("%s")' % w.addr), read_json("city", "JobBoard()")
    row = next(j for j in board["jobs"] if j["id"] == job)
    epoch, late = start // 1800, start // 1800 < board["epoch"]
    run = p["jobs"][job]["runsLastEpoch" if late else "nextRun"]
    dest = read("city", 'Destination("%s","%s",%d,%d)' % (w.addr, job, epoch, run))
    return [job, car, run, dest, start, start + seconds, row["distances"][dest]]


def wait_chain(t):
    while (n := read("city", "Now()")) < t:
        time.sleep(min(2, t - n))


def drive(jobs):
    """Each (wallet, job, car) drives one 30-second run, all at the same time."""
    claims = []
    for w, job, car in jobs:
        start = read_json("city", 'Player("%s")' % w.addr)["lastJobEnd"]
        now = read("city", "Now()")
        if start < now - 120 or start // 1800 != now // 1800:
            start = now
        claims.append((w, claim(w, job, car, start)))
    for w, c in claims:
        wait_chain(c[5])
        before, rate = balance(w), next(j for j in read_json("city", "JobBoard()")["jobs"] if j["id"] == c[0])["rate"]
        send(w, "city", "CompleteJob", *c)
        same("%s was paid" % w.label, balance(w) - before, rate)
    return claims


def sample(name, realm, expr):
    """Saves the decoded JSON, and the raw RPC request and answer."""
    body, res, _ = rpc("vm/qeval", DEP[realm] + "." + expr, errors_ok=name.startswith("Error"))
    os.makedirs(ROOT + "/samples/raw", exist_ok=True)
    dump = lambda path, obj: open(path, "w", encoding="utf-8", newline="\n").write(json.dumps(obj, indent=2) + "\n")
    if not name.startswith("Error"):
        dump(ROOT + "/samples/%s.json" % name, read_json(realm, expr))
    dump(ROOT + "/samples/raw/%s.json" % name, {"expression": realm + "." + expr, "request": body, "response": res})


def late_run(amina):
    amina.van = read("cars", 'StarterOf("%s")' % amina.addr)
    print("\nA run across the epoch boundary")
    board = read_json("city", "JobBoard()")
    end, rate = board["epochEndsAt"], board["jobs"][0]["rate"]
    wait_chain(end - 30)
    c = claim(amina, "bread", amina.van, end - 20, 40)
    wait_chain(end + 20)
    before = balance(amina)
    send(amina, "city", "CompleteJob", *c, note="late run")
    same("the late run paid the old rate", balance(amina) - before, rate)
    row = read_json("city", "JobBoard()")["jobs"][0]
    print("         new epoch: rate %d, workers last epoch %d, this epoch %d" % (row["rate"], row["workersLastEpoch"], row["workersThisEpoch"]))
    same("the new epoch has no worker yet", row["workersThisEpoch"], 0)
    drive([(amina, "bread", amina.van)])
    same("the new epoch has one worker", read_json("city", "JobBoard()")["jobs"][0]["workersThisEpoch"], 1)
    print("\nALL CHECKS PASSED")


def main():
    home2 = ROOT + "/build/player2-home"
    if "player2 (" not in gnokey(["list", "-home", home2])[1]:
        gnokey(["add", "player2", "-home", home2, "-insecure-password-stdin", "-nobackup"], "\n\n")
    amina, brian = Wallet("amina", "devkey", SETUP + "/gnokey-home"), Wallet("brian", "player2", home2)
    if "--late" in sys.argv:
        return late_run(amina)
    code, out = gnokey(["maketx", "send", "-send", "1000000000ugnot", "-to", brian.addr, "-gas-wanted", "5000000", "-gas-fee", "10000ugnot",
                        "-chainid", "dev", "-remote", RPC, "-home", amina.home, "-insecure-password-stdin", amina.key])
    assert code == 0, out

    print("\n1. Register")
    sample("Player-unregistered", "city", 'Player("%s")' % amina.addr)
    for w in (amina, brian):
        w.van = send(w, "city", "Register", w.label).strip('"')
        car = read_json("cars", 'Car("%s")' % w.van)
        same("%s's car" % w.label, [car["model"], car["tier"], car["owner"] == w.addr, car["transferable"]], ["van", "D", True, False])
    sample("Listings-empty", "market", "Listings(0,50)")

    print("\n2. Bread runs")
    claims = drive([(amina, "bread", amina.van), (brian, "bread", brian.van)])
    send(amina, "city", "CompleteJob", *claims[0][1], expect="ERR_TIME", note="same run again")
    while balance(amina) < 600:
        drive([(amina, "bread", amina.van)])

    print("\n3. Amina buys a new hatch from the city and lists it")
    hatch = send(amina, "market", "BuyNew", "hatch", 600).strip('"')
    send(amina, "market", "List", amina.van, 100, expect="ERR_NOT_TRANSFERABLE", note="starter van")
    ceiling = int(read("market", 'MaxPrice("hatch")'))
    send(amina, "market", "List", hatch, ceiling + 1, expect="ERR_PRICE", note="above the ceiling")
    price = balance(brian) + 100
    send(amina, "market", "List", hatch, price)
    sample("Listings", "market", "Listings(0,50)")

    print("\n4. Purchases that must fail and change nothing")
    def state():
        return dict(amina=balance(amina), brian=balance(brian), treasury=read("credits", "BalanceOf(Treasury())"),
                    supply=read("credits", "TotalSupply()"), owner=read_json("cars", 'Car("%s")' % hatch)["owner"], listed=read("market", 'IsListed("%s")' % hatch))
    before = state()
    send(brian, "market", "Buy", hatch, price, expect="ERR_FUNDS", note="100 credits short")
    same("balances and owner", state(), before)
    send(amina, "market", "Delist", hatch)
    send(amina, "market", "List", hatch, price - 50)
    drive([(brian, "bread", brian.van)])
    before = state()
    send(brian, "market", "Buy", hatch, price, expect="ERR_PRICE_CHANGED", note="old price")
    same("balances and owner", state(), before)

    print("\n5. The good purchase")
    price -= 50
    send(brian, "market", "Buy", hatch, price)
    after = dict(before, amina=before["amina"] + price, brian=before["brian"] - price, owner=brian.addr, listed=False)
    same("balances and owner", state(), after)

    print("\n6. Taxi")
    start = max(read("city", "Now()") - 30, read_json("city", 'Player("%s")' % brian.addr)["lastJobEnd"])
    wait_chain(start + 30)
    send(brian, "city", "CompleteJob", *claim(brian, "taxi", hatch, start), expect="ERR_NO_LICENCE", note="no licence")
    while balance(brian) < 300:
        drive([(brian, "bread", brian.van)])
    b, t = balance(brian), state()["treasury"]
    send(brian, "city", "BuyLicence", "taxi")
    same("brian paid the treasury", [b - balance(brian), state()["treasury"] - t], [300, 300])
    drive([(brian, "taxi", hatch)])

    print("\n7. The admin role goes to brian and back")
    send(brian, "cars", "AcceptAdmin", expect="ERR_FORBIDDEN", note="nothing proposed")
    send(amina, "cars", "ProposeAdmin", brian.addr)
    send(brian, "city", "SetParam", "bread.base", 110, expect="ERR_FORBIDDEN", note="not accepted yet")
    send(brian, "cars", "AcceptAdmin")
    send(amina, "city", "SetParam", "bread.base", 110, expect="ERR_FORBIDDEN", note="no longer admin")
    send(brian, "cars", "ProposeAdmin", amina.addr)
    send(amina, "cars", "AcceptAdmin")
    same("admin", read("cars", "Admin()"), amina.addr)

    print("\n8. Samples")
    send(amina, "city", "SetParam", "bread.base", 110)
    send(amina, "city", "SetParam", "bread.base", 100)
    sample("Player", "city", 'Player("%s")' % brian.addr)
    sample("JobBoard", "city", "JobBoard()")
    sample("Params", "city", "Params()")
    sample("Models", "cars", "Models()")
    sample("Error-unknown-car", "cars", 'Car("999")')
    for w in (amina, brian):
        p = read_json("city", 'Player("%s")' % w.addr)
        same("%s's snapshot balance" % w.label, p["balance"], balance(w))

    with open(ROOT + "/build/gas.md", "w", encoding="utf-8", newline="\n") as f:
        f.write("| Player | Call | Result | Gas used | Storage bytes | Deposit GNOT |\n|---|---|---|---:|---:|---:|\n")
        for x in TX_LOG:
            f.write("| %s | %s | %s | %s | %s | %.4f |\n" % (x["player"], x["call"], "ok" if x["ok"] else "refused: " + x["result"],
                                                             format(x["gas"], ","), format(x["storage"], ","), x["deposit"] / 1e6))
    json.dump(TX_LOG, open(ROOT + "/build/tx.json", "w"), indent=1)
    print("\nALL CHECKS PASSED. Gas table: build/gas.md")


main()
