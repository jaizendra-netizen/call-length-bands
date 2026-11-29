# call-length-bands

Lua command line tool and library. You give it a CSV with one row per call, the rep and the length of the call in whole seconds, and it sorts the calls into length bands and summarises them. The band edges are set by you with --edges: a comma list of strictly increasing positive whole seconds (default 30,120,300,600). With those edges the bands are 0 to 29 s, 30 to 119 s, 120 to 299 s, 300 to 599 s and 600 s or more. It shows the number of calls, total talk time (h:mm:ss), the median (in seconds, 1 decimal; for an even count the mean of the two middle calls), the p90 (nearest rank: the ceil(0.9 * n)-th smallest call) and the longest call (ties go to the lowest call_id). Shares are percentages with 1 decimal, rounded half up. It measures call length only: it says nothing about call outcomes, quality or what was said, and it does not know which length is good.

Part of the [OneGTMLab](https://www.onegtmlab.dev) free GTM tools. Background on the idea: [Cognism](https://www.onegtmlab.dev/tool-directory/sourcing/cognism).

## Install

```
luarocks install call-length-bands
```

## Use

CSV columns: call_id (unique), rep (a label; trimmed, compared case-insensitively, the first spelling is shown) and seconds (a whole number >= 0). The per rep table is sorted by calls (most first), then rep, and shows each rep's calls, total talk time, median seconds and the share of that rep's calls that fall in the shortest band. A duplicate call_id, seconds that is not a whole number >= 0 (the row is named), bad --edges, an unknown option, a missing column, a missing file or a file with no rows stops the tool with an error and exit code 1.

```
$ lua bin/call-length-bands sample.csv --edges 30,120,300,600
calls: 12
total talk time: 0:42:04
median: 107.0 s
p90 (nearest rank): 640 s
longest call: c12 (900 s)

bands (edges 30,120,300,600 set by you with --edges)
band           calls  share
0 to 29 s          3  25.0%
30 to 119 s        4  33.3%
120 to 299 s       2  16.7%
300 to 599 s       1   8.3%
600 s or more      2  16.7%

per rep (shortest band is 0 to 29 s)
rep    calls  total_talk  median_s  in_shortest_band
Alpha      5     0:16:42      95.0             20.0%
Beta       4     0:07:53      84.0             50.0%
Gamma      3     0:17:29     119.0              0.0%
```

## Test

```
lua tests/run.lua
```

Offline, no network calls, no dependencies beyond the language runtime. MIT licensed.
