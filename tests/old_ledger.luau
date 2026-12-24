-- The ledger as text, the way versions up to 0.20.0-beta.2 wrote it into the save: for the tests, to make an old save with, and
-- to compare two ledgers (all but Rafi's receipts is in it). The mod itself only reads it (real_garages_oldsaves).

local function escape(s: string): string
	return (string.gsub(s, "[^%w]", function(ch) return string.format("%%%02X", string.byte(ch)) end))
end

return function(Core: any, s: any): string
	local out = { "RGVI 1" }
	local fleet = out
	if s.llc then table.insert(out, "llc") end
	if s.gift then table.insert(out, "gift") end
	if s.book then table.insert(out, "book " .. s.book) end
	if s.story then table.insert(out, "story " .. s.story) end
	local ids = {}
	for id in s.lots do table.insert(ids, id) end
	table.sort(ids)
	for _, id in ids do table.insert(out, "lot " .. id) end
	table.insert(out, "next " .. tostring(s.next))
	if s.driver then table.insert(out, "driver") end
	if s.day > 0 or s.runs > 0 then table.insert(out, string.format("runs %d %d", s.day, s.runs)) end
	local kinds = {}
	for k in s.paid do table.insert(kinds, k) end
	table.sort(kinds)
	for _, k in kinds do if s.paid[k] ~= 0 then table.insert(out, string.format("paid %s %d", k, s.paid[k])) end end
	local cids = {}
	for id in s.cost do table.insert(cids, id) end
	table.sort(cids)
	for _, id in cids do if s.cost[id] ~= 0 then table.insert(fleet, string.format("cost %d %d", id, s.cost[id])) end end
	for _, t in s.tx do
		local what = string.gsub(t.what, "[%c]", " ")
		table.insert(out, string.format("tx %d %s %d %s", t.day, t.kind, t.amount, what))
	end
	for _, c in s.cars do
		local health = if c.eng or c.body then string.format("%d/%d", c.eng or 100, c.body or 100) else "-"
		table.insert(fleet, string.format("car %d %s %s %d %s %s %s%s", c.id, c.model, c.lot, c.slot,
			if c.state == "parked" then "p" else "o", c.look or "-", health,
			if c.ver then string.format(" %08X", c.ver) else ""))
	end
	for _, c in Core.out_cars(s) do
		if c.pos then
			table.insert(fleet, string.format("out %d %.1f %.1f %.1f %.2f", c.id, c.pos[1], c.pos[2], c.pos[3], c.pos[4] or 0))
		elseif c.used then
			table.insert(fleet, "out " .. c.id)
		end
	end
	local msgs = {}
	for _, m in s.msgs do
		-- a settled listing of a lot you own by now can never come up again: not worth its bytes
		local settled = if m.read == "s" then string.match(m.id, "^listed_(.+)$") else nil
		if settled and s.lots[settled] then continue end
		table.insert(msgs, (if m.read == "u" then "+" elseif m.read == "s" then "~" else "") .. m.id
			.. (if m.param or m.lot then ":" .. (if m.param then escape(m.param) else "") else "")
			.. (if m.lot then ":" .. m.lot else ""))
	end
	if #msgs > 0 then table.insert(out, "msgs " .. table.concat(msgs, " ")) end
	local top, hex = 0, {}
	for n in s.said do top = math.max(top, n) end
	for at = 1, top, 4 do
		local d = 0
		for i = 0, 3 do if s.said[at + i] then d += bit32.lshift(1, i) end end
		table.insert(hex, string.format("%x", d))
	end
	if top > 0 then table.insert(out, "said " .. table.concat(hex)) end
	return table.concat(out, "\n")
end
