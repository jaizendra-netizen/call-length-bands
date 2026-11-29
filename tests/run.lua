package.path = "./?.lua;./?/init.lua;" .. package.path
local M = require("call_length_bands")
local lua = arg and arg[-1] or "lua"
local fails = 0
local function check(name, ok) print((ok and "ok   " or "FAIL ") .. name); if not ok then fails = fails + 1 end end
local function errs(text, edges) local ok, e = pcall(M.analyze, text, edges); return (not ok) and tostring(e) or nil end
local function edge_err(s) local ok, e = pcall(M.parse_edges, s); return (not ok) and tostring(e) or nil end
local function rep(res, name) for _, r in ipairs(res.reps) do if r.rep == name then return r end end end

local H = "call_id,rep,seconds\n"

-- h:mm:ss
check("hms 0", M.hms(0) == "0:00:00")
check("hms 2524 = 0:42:04", M.hms(2524) == "0:42:04")
check("hms over an hour", M.hms(3725) == "1:02:05")
check("hms over a day keeps counting hours", M.hms(90000) == "25:00:00")

-- edges and labels
local e = M.parse_edges("30,120,300,600")
local labels = M.band_labels(e)
check("default band labels", #labels == 5 and labels[1] == "0 to 29 s" and labels[2] == "30 to 119 s"
  and labels[3] == "120 to 299 s" and labels[4] == "300 to 599 s" and labels[5] == "600 s or more")
check("edges may have spaces", #M.parse_edges(" 10 , 20 ") == 2)
check("a single edge makes two bands", #M.band_labels(M.parse_edges("60")) == 2)
check("edges must increase", (edge_err("30,30") or ""):find("strictly increase", 1, true) ~= nil)
check("edges must not decrease", edge_err("120,30") ~= nil)
check("edge 0 is bad", edge_err("0,30") ~= nil)
check("edge text is bad", edge_err("30,abc") ~= nil)
check("edge decimal is bad", edge_err("30,1.5") ~= nil)
check("empty edge is bad", edge_err("30,,60") ~= nil)
check("empty edges list is bad", edge_err("") ~= nil)

-- band edges: 29 / 30 and 599 / 600
local b = M.analyze(H .. "a,X,29\nb,X,30\nc,X,119\nd,X,120\ne,X,599\nf,X,600\ng,X,0\n")
check("band edges land in the right band",
  b.bands[1].calls == 2 and b.bands[2].calls == 2 and b.bands[3].calls == 1 and b.bands[4].calls == 1 and b.bands[5].calls == 1)

-- median and p90
local odd = M.analyze(H .. "a,X,10\nb,X,30\nc,X,20\n")
check("median of odd count", odd.median == "20.0")
local even = M.analyze(H .. "a,X,10\nb,X,31\nc,X,20\nd,X,40\n")
check("median of even count = mean of the two middle", even.median == "25.5")
local ten = {}
for i = 1, 10 do ten[#ten + 1] = string.format("c%d,X,%d", i, i * 10) end
local t10 = M.analyze(H .. table.concat(ten, "\n") .. "\n")
check("p90 of 10 calls is the 9th smallest (90)", t10.p90 == 90)
local one = M.analyze(H .. "a,X,7\n")
check("p90 of 1 call is that call", one.p90 == 7 and one.median == "7.0")
local n11 = {}
for i = 1, 11 do n11[#n11 + 1] = string.format("c%d,X,%d", i, i) end
check("p90 of 11 calls is the 10th smallest", M.analyze(H .. table.concat(n11, "\n") .. "\n").p90 == 10)

-- the README example (sample.csv), hand-checked
local f = assert(io.open("sample.csv")); local sample = f:read("a"); f:close()
local s = M.analyze(sample)
check("sample: 12 calls", s.calls == 12)
check("sample: total 2524 s = 0:42:04", s.total == 2524 and M.hms(s.total) == "0:42:04")
check("sample: median 107.0 (mean of 95 and 119)", s.median == "107.0")
check("sample: p90 640 (11th smallest of 12)", s.p90 == 640)
check("sample: longest c12 900 s", s.longest.id == "c12" and s.longest.sec == 900)
check("sample: band counts 3,4,2,1,2", s.bands[1].calls == 3 and s.bands[2].calls == 4 and s.bands[3].calls == 2
  and s.bands[4].calls == 1 and s.bands[5].calls == 2)
check("sample: band shares 25.0, 33.3, 16.7, 8.3, 16.7", s.bands[1].share == "25.0" and s.bands[2].share == "33.3"
  and s.bands[3].share == "16.7" and s.bands[4].share == "8.3" and s.bands[5].share == "16.7")
check("sample: reps sorted by calls desc", s.reps[1].rep == "Alpha" and s.reps[2].rep == "Beta" and s.reps[3].rep == "Gamma")
check("sample: Alpha 5 calls, 0:16:42, median 95.0, 20.0%", rep(s, "Alpha").calls == 5 and M.hms(rep(s, "Alpha").total) == "0:16:42"
  and rep(s, "Alpha").median == "95.0" and rep(s, "Alpha").shortest_share == "20.0")
check("sample: Beta 4 calls, 0:07:53, median 84.0, 50.0%", rep(s, "Beta").calls == 4 and M.hms(rep(s, "Beta").total) == "0:07:53"
  and rep(s, "Beta").median == "84.0" and rep(s, "Beta").shortest_share == "50.0")
check("sample: Gamma 3 calls, 0:17:29, median 119.0, 0.0%", rep(s, "Gamma").calls == 3 and M.hms(rep(s, "Gamma").total) == "0:17:29"
  and rep(s, "Gamma").median == "119.0" and rep(s, "Gamma").shortest_share == "0.0")

-- custom edges change the bands
local c = M.analyze(sample, M.parse_edges("60,600"))
check("custom edges: 3 bands 0 to 59 / 60 to 599 / 600 or more", #c.bands == 3 and c.bands[1].label == "0 to 59 s"
  and c.bands[1].calls == 5 and c.bands[2].calls == 5 and c.bands[3].calls == 2)

-- ties: longest call by id ascending, reps by calls desc then name
local tie = M.analyze(H .. "z9,B,100\na1,A,100\nm5,b,50\n")
check("longest call tie goes to the lowest id", tie.longest.id == "a1")
check("rep tie on calls goes to the name ascending (case-insensitive), labels merge case", #tie.reps == 2
  and tie.reps[1].rep == "B" and tie.reps[1].calls == 2)

-- rounding of shares: 1/16 = 6.25 -> 6.3 (half up)
local r16 = {}
for i = 1, 16 do r16[#r16 + 1] = string.format("c%d,X,%d", i, i == 1 and 5 or 500) end
check("share rounds half up (6.25 -> 6.3)", M.analyze(H .. table.concat(r16, "\n") .. "\n").bands[1].share == "6.3")

-- bad input
check("duplicate call_id", (errs(H .. "a,X,1\na,Y,2\n") or ""):find("duplicate call_id 'a'", 1, true) ~= nil)
check("bad seconds names the row", (errs(H .. "a,X,1\nb,X,2.5\n") or ""):find("row 2: bad seconds '2.5'", 1, true) ~= nil)
check("negative seconds is bad", (errs(H .. "a,X,-1\n") or ""):find("row 1: bad seconds '-1'", 1, true) ~= nil)
check("text seconds is bad", errs(H .. "a,X,abc\n") ~= nil)
check("empty seconds is bad", errs(H .. "a,X,\n") ~= nil)
check("empty rep names the row", (errs(H .. "a,,5\n") or ""):find("row 1: empty rep", 1, true) ~= nil)
check("empty call_id names the row", (errs(H .. ",X,5\n") or ""):find("row 1: empty call_id", 1, true) ~= nil)
check("missing columns", (errs("call_id,rep\na,X\n") or ""):find("missing column: seconds", 1, true) ~= nil)
check("no rows", (errs(H) or ""):find("no rows", 1, true) ~= nil)
check("empty input", errs("") ~= nil)

-- command line: exit codes
local function run(args)
  local ok, how, code = os.execute(lua .. " bin/call-length-bands " .. args .. " >/dev/null 2>&1")
  if ok then return 0 end
  return code
end
check("cli ok exits 0", run("sample.csv --edges 30,120,300,600") == 0)
check("cli default edges exits 0", run("sample.csv") == 0)
check("cli missing file exits 1", run("no-such-file.csv") == 1)
check("cli bad --edges exits 1", run("sample.csv --edges 30,10") == 1)
check("cli unknown option exits 1", run("sample.csv --bogus") == 1)

if fails > 0 then print(fails .. " failed"); os.exit(1) end
print("all passed")
