-- Sort call lengths (in seconds) into bands and summarise them per rep.
-- It measures call length only: not outcomes, quality or who said what.
local M = {}

local function trim(s) return (s:match("^%s*(.-)%s*$")) end

-- Split one CSV line on commas; a field may be wrapped in double quotes ("" is a quote).
local function split(line)
  local out, i, n = {}, 1, #line
  while true do
    local field
    while line:sub(i, i):match("[ \t]") do i = i + 1 end
    if line:sub(i, i) == '"' then
      local buf = {}
      i = i + 1
      while i <= n do
        local c = line:sub(i, i)
        if c == '"' then
          if line:sub(i + 1, i + 1) == '"' then buf[#buf + 1] = '"'; i = i + 2
          else i = i + 1; break end
        else buf[#buf + 1] = c; i = i + 1 end
      end
      field = table.concat(buf)
      while i <= n and line:sub(i, i) ~= "," do i = i + 1 end
    else
      local j = line:find(",", i, true) or (n + 1)
      field = trim(line:sub(i, j - 1))
      i = j
    end
    out[#out + 1] = field
    if i > n then break end
    i = i + 1
    if i > n then out[#out + 1] = ""; break end
  end
  return out
end

M.DEFAULT_EDGES = "30,120,300,600"

-- "30,120,300,600" -> { 30, 120, 300, 600 }; strictly increasing positive integers.
function M.parse_edges(s)
  if type(s) ~= "string" or not s:match("%S") then error("bad --edges (give a comma list such as 30,120,300,600)", 0) end
  local edges = {}
  for piece in (s .. ","):gmatch("([^,]*),") do
    local part = trim(piece)
    if not part:match("^%d+$") or #part > 9 or tonumber(part) < 1 then
      error("bad --edges value '" .. part .. "' (use positive whole seconds)", 0)
    end
    local v = tonumber(part)
    if #edges > 0 and v <= edges[#edges] then
      error("bad --edges: " .. v .. " does not come after " .. edges[#edges] .. " (edges must strictly increase)", 0)
    end
    edges[#edges + 1] = v
  end
  return edges
end

-- Labels: "0 to 29 s", "30 to 119 s", ..., "600 s or more".
function M.band_labels(edges)
  local labels, lo = {}, 0
  for _, e in ipairs(edges) do
    labels[#labels + 1] = string.format("%d to %d s", lo, e - 1)
    lo = e
  end
  labels[#labels + 1] = string.format("%d s or more", lo)
  return labels
end

local function band_of(edges, sec)
  for i, e in ipairs(edges) do
    if sec < e then return i end
  end
  return #edges + 1
end

function M.hms(total)
  return string.format("%d:%02d:%02d", total // 3600, (total % 3600) // 60, total % 60)
end

-- Percent with one decimal, half rounded up, from integers only: 100 * k / n.
local function share(k, n)
  local tenths = (2000 * k + n) // (2 * n)
  return string.format("%d.%d", tenths // 10, tenths % 10)
end

-- Median of a sorted list of integers, as text with 1 decimal (mean of the two middle for an even count).
local function median_text(sorted)
  local n = #sorted
  local twice
  if n % 2 == 1 then twice = 2 * sorted[(n + 1) // 2]
  else twice = sorted[n // 2] + sorted[n // 2 + 1] end
  return string.format("%d.%d", twice // 2, (twice % 2) * 5)
end

-- Nearest rank: the ceil(0.9 * n)-th smallest.
local function p90(sorted)
  local n = #sorted
  return sorted[(9 * n + 9) // 10]
end

local function label_less(a, b)
  local x, y = a:lower(), b:lower()
  if x ~= y then return x < y end
  return a < b
end

-- text: CSV with columns call_id, rep, seconds. edges: list from parse_edges (default edges when nil).
function M.analyze(text, edges)
  edges = edges or M.parse_edges(M.DEFAULT_EDGES)
  if text:sub(1, 3) == "\239\187\191" then text = text:sub(4) end
  local head, idx = nil, {}
  local n, calls, seen = 0, {}, {}
  for raw in text:gmatch("[^\r\n]+") do
    if raw:match("%S") then
      local cells = split(raw)
      if not head then
        head = cells
        for i, h in ipairs(head) do
          local key = h:lower()
          if (key == "call_id" or key == "rep" or key == "seconds") and not idx[key] then idx[key] = i end
        end
        local missing = {}
        for _, need in ipairs({ "call_id", "rep", "seconds" }) do
          if not idx[need] then missing[#missing + 1] = need end
        end
        if #missing > 0 then error("missing column: " .. table.concat(missing, ", "), 0) end
      else
        n = n + 1
        local id = trim(cells[idx.call_id] or "")
        local rep = trim(cells[idx.rep] or "")
        local sraw = trim(cells[idx.seconds] or "")
        if id == "" then error(string.format("row %d: empty call_id", n), 0) end
        if rep == "" then error(string.format("row %d: empty rep", n), 0) end
        if seen[id] then
          error(string.format("row %d: duplicate call_id '%s' (first seen in row %d)", n, id, seen[id]), 0)
        end
        seen[id] = n
        if not sraw:match("^%d+$") or #sraw > 12 then
          error(string.format("row %d: bad seconds '%s' (use a whole number >= 0)", n, sraw), 0)
        end
        calls[#calls + 1] = { id = id, rep = rep, sec = tonumber(sraw) }
      end
    end
  end
  if not head then error("empty input", 0) end
  if n == 0 then error("no rows found", 0) end

  local labels = M.band_labels(edges)
  local bands = {}
  for i = 1, #labels do bands[i] = { label = labels[i], calls = 0 } end
  local all, total, longest = {}, 0, nil
  local reps, rorder = {}, {}
  for _, c in ipairs(calls) do
    local b = band_of(edges, c.sec)
    bands[b].calls = bands[b].calls + 1
    all[#all + 1] = c.sec
    total = total + c.sec
    if not longest or c.sec > longest.sec or (c.sec == longest.sec and c.id < longest.id) then longest = c end
    local key = c.rep:lower()
    local r = reps[key]
    if not r then
      r = { rep = c.rep, secs = {}, total = 0, shortest = 0 }
      reps[key] = r
      rorder[#rorder + 1] = r
    end
    r.secs[#r.secs + 1] = c.sec
    r.total = r.total + c.sec
    if b == 1 then r.shortest = r.shortest + 1 end
  end
  table.sort(all)
  for _, b in ipairs(bands) do b.share = share(b.calls, #calls) end
  for _, r in ipairs(rorder) do
    table.sort(r.secs)
    r.calls = #r.secs
    r.median = median_text(r.secs)
    r.shortest_share = share(r.shortest, r.calls)
  end
  table.sort(rorder, function(a, b)
    if a.calls ~= b.calls then return a.calls > b.calls end
    return label_less(a.rep, b.rep)
  end)

  return {
    calls = #calls, total = total, median = median_text(all), p90 = p90(all),
    longest = longest, bands = bands, reps = rorder, edges = edges,
  }
end

local function pad(s, w, right)
  if #s >= w then return s end
  if right then return string.rep(" ", w - #s) .. s end
  return s .. string.rep(" ", w - #s)
end

local function table_lines(rows, left_cols)
  local w = {}
  for _, row in ipairs(rows) do
    for c, v in ipairs(row) do w[c] = math.max(w[c] or 0, #v) end
  end
  local out = {}
  for _, row in ipairs(rows) do
    local cells = {}
    for c, v in ipairs(row) do cells[c] = pad(v, w[c], not left_cols[c]) end
    out[#out + 1] = (table.concat(cells, "  "):gsub("%s+$", ""))
  end
  return out
end

function M.render(res)
  local out = {}
  out[#out + 1] = string.format("calls: %d", res.calls)
  out[#out + 1] = "total talk time: " .. M.hms(res.total)
  out[#out + 1] = "median: " .. res.median .. " s"
  out[#out + 1] = string.format("p90 (nearest rank): %d s", res.p90)
  out[#out + 1] = string.format("longest call: %s (%d s)", res.longest.id, res.longest.sec)
  out[#out + 1] = ""
  local edge_list = {}
  for i, e in ipairs(res.edges) do edge_list[i] = tostring(e) end
  out[#out + 1] = "bands (edges " .. table.concat(edge_list, ",") .. " set by you with --edges)"
  local rows = { { "band", "calls", "share" } }
  for _, b in ipairs(res.bands) do rows[#rows + 1] = { b.label, tostring(b.calls), b.share .. "%" } end
  for _, l in ipairs(table_lines(rows, { true })) do out[#out + 1] = l end
  out[#out + 1] = ""
  out[#out + 1] = "per rep (shortest band is " .. res.bands[1].label .. ")"
  rows = { { "rep", "calls", "total_talk", "median_s", "in_shortest_band" } }
  for _, r in ipairs(res.reps) do
    rows[#rows + 1] = { r.rep, tostring(r.calls), M.hms(r.total), r.median, r.shortest_share .. "%" }
  end
  for _, l in ipairs(table_lines(rows, { true })) do out[#out + 1] = l end
  return table.concat(out, "\n") .. "\n"
end

return M
