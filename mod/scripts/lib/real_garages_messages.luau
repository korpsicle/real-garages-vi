-- Real Garages VI: Marv Tolliver's messages. No game calls here (tests/core_test.luau runs it outside the game).
--
-- A message arrives when its condition holds on the ledger, after its delay, so it lands like a text a while after
-- what prompted it. What has arrived is kept in the ledger ("msg" records, real_garages_core), so it rolls back with
-- the save like everything else. The phone's own Messages shows them too (real_garages_chat), from memory only: nothing is
-- written to the game's saved messages, and removing the mod leaves the phone as it was. The words are here, not in the save, so they can be reworded at any time.
--
-- Each message: id (one word; per-lot ones end in _<lot id>), delay in seconds, preview (the notice's line and the
-- inbox's preview), text (the whole message), link (a screen of the app: "market", "lot/<lot id>", "car/<id>",
-- "letter", "driver"). {lot}, {car} and {blurb} are filled in from the message's parameter or its lot; {price} is
-- the driver's price (ctx.driver_price). matters: still comes with "Only what matters" picked in Settings.

local T: (string, { [string]: any }?) -> string = nil :: any -- Lang.t, given by load: the tests have no require by name

local Messages = {}

function Messages.load(lang: any) T = lang.t end

Messages.from = { name = "Marv Tolliver", firm = "Tolliver & Associates" }

-- What a condition can ask about the game, given by the script (or a test).
export type Ctx = {
	lots: { any }, -- the data file's lots
	slots: (lot: any) -> number, -- spaces on a lot
	open: ((lot: any) -> boolean)?, -- whether a lot with after_story is there for this player yet
	title: (model: string) -> string, -- a vehicle's display name
	driver_price: string?, -- "$25,000"
	can_form: (() -> boolean)?, -- whether BuckMe has the LLC's fee
	armed: ((model: string) -> string?)?, -- an aircraft's weapons class (data.armed), or nil
}

type Due = { id: string, delay: number, param: string? }

local function used(s: any, lot: string): number
	local n = 0
	for _, c in s.cars do if c.lot == lot then n += 1 end end
	return n
end

local function starter_owned(s: any, ctx: Ctx): boolean
	for _, l in ctx.lots do if l.starter and s.lots[l.id] then return true end end
	return false
end

-- The first lot you bought (not the free space).
local function first_owned(s: any, ctx: Ctx): any?
	for _, l in ctx.lots do if s.lots[l.id] and not l.starter then return l end end
	return nil
end

-- The messages, in the order a new player meets them.
local FIXED = {
	{
		-- the starter deal (2026-12-23): a free space and one free registration, before any LLC. Arriving gives them (grants).
		id = "house", matters = true, delay = 8,
		when = function(s, ctx) return not s.llc and not starter_owned(s, ctx) end,
		preview = "Marv Tolliver, attorney. I handle Brian's paperwork.",
		text = "Marv Tolliver, attorney. I handle Brian's paperwork, which is a full-time job and a cry for help. There's a "
			.. "parking space at the house in Key Lento that isn't on any lease. It's yours, no charge. Put a car on it and I'll "
			.. "file the first one free. Brian says you're reliable. Brian says that about everybody, but I'm an optimist.",
		link = "lot/house",
	},
	{
		id = "house_too", matters = true, delay = 30, -- the same space for a company from before the starter deal
		when = function(s, ctx) return s.llc and not starter_owned(s, ctx) end,
		preview = "Found you a parking space.",
		text = "Found you a parking space. It's at the house in Key Lento, it isn't on any lease, and I'd know, I do Brian's "
			.. "paperwork. It's the company's now. No charge. Don't get used to it.",
		link = "lot/house",
	},
	{
		id = "free_car", delay = 30, -- the free registration, used (instead of first_car: a car gets one of the two)
		when = function(s, ctx)
			local c = s.cars[1]
			return not s.llc and not s.gift and c ~= nil and starter_owned(s, ctx), if c then ctx.title(c.model) else nil
		end,
		preview = "The {car} is on file.",
		text = "The {car} is on file. If anybody asks, you've always owned it. That's the last free thing you'll ever get from a "
			.. "lawyer, so frame it. The next one costs what the state charges, and I take BuckMe.",
	},
	{
		id = "pitch", matters = true, delay = 30, -- the LLC, once the free registration is used and BuckMe can pay for it
		when = function(s, ctx)
			return not s.llc and not s.gift and starter_owned(s, ctx) and ctx.can_form ~= nil and ctx.can_form()
		end,
		preview = "Remember the free parking? That was me being friendly.",
		text = "Remember the free parking? That was me being friendly. This is me being a lawyer. You've outgrown Brian's "
			.. "driveway. My letter's in the Sunshine app.",
		link = "letter",
	},
	{
		id = "intro", matters = true, delay = 8, -- the first text up to 0.17: only shown in saves that have it
		when = function(_s, _ctx) return false end,
		preview = "Got a business idea for you. My letter's in the Sunshine app.",
		text = "Got a business idea for you. Read my letter in the Sunshine app, then we talk money.",
		link = "letter",
	},
	{
		id = "llc", matters = true, delay = 20,
		when = function(s, _ctx) return s.llc end,
		preview = "Paperwork's filed. You're a corporation now.",
		text = "Paperwork's filed. Congratulations, you're a corporation. Corporations need real estate, so I "
			.. "took the liberty: the listings are in the app. The sellers take BuckMe. Everybody takes BuckMe.",
		link = "market",
	},
	{
		id = "first_lot", matters = true, delay = 25, param_lot = true, -- the parameter is the lot's id
		when = function(s, ctx)
			local l = first_owned(s, ctx)
			return l ~= nil, if l then l.id else nil
		end,
		preview = "You own dirt. Put a car on it.",
		text = "You're a landowner. Drive something nice to {lot} and register it there. The company's name "
			.. "goes on the paperwork, not yours. That's the beauty of it.",
		link = "lot/{id}",
	},
	{
		id = "first_car", delay = 40,
		when = function(s, ctx)
			local c = s.cars[1]
			for _, m in s.msgs do if m.id == "free_car" then return false, nil end end
			return s.llc and c ~= nil, if c then ctx.title(c.model) else nil
		end,
		preview = "The {car} is company property now.",
		text = "The {car} is officially company property. If anybody asks, it's a business expense. If the cops "
			.. "ask, you've never heard of me.",
	},
	{
		id = "driver", matters = true, delay = 45, -- the personal driver & mechanic offer, once you own land
		when = function(s, ctx) return first_owned(s, ctx) ~= nil and not s.driver end,
		preview = "About who's been bringing your cars around.",
		text = "About deliveries. The guy who's been bringing your cars around is a cousin of a client. $20 "
			.. "and $30 a mile, BuckMe if you're short on cash, writes 'pizza' in the note, smells like a bowling alley. He'll fix a dent if you pay for the parts "
			.. "and don't ask where they came from. You're a corporation now. Corporations have staff. For "
			.. "{price}, one time, I'll put Rafi on retainer: driver and mechanic, five runs a day on the house, every "
			.. "car comes back running like the showroom. And if one of yours ends up at a crime scene, Rafi gets "
			.. "there before the tow truck. No impound, no paperwork with the company's name on it. Think of it "
			.. "as insurance for the LLC.",
		link = "driver",
	},
	{
		id = "driver_hired", delay = 10,
		when = function(s, _ctx) return s.driver end,
		preview = "Rafi's on the payroll.",
		text = "Rafi's on the payroll. Five runs a day, fixed on the way. He doesn't talk much and he never saw "
			.. "anything. Exactly how I like my employees.",
	},
	{
		id = "rafi_garage", matters = true, delay = 90, -- Rafi's Garage, once you own land (its map marker shows from then too)
		when = function(s, ctx) return first_owned(s, ctx) ~= nil end,
		preview = "Rafi has a side business. I know nothing about it.",
		text = "Rafi has a side business I'm professionally obligated to know nothing about. Nights and weekends he "
			.. "borrows a bay at Euroform Automotive and parts anything with wheels, including the cars the shops "
			.. "won't touch. Pull up at the back door and he'll take it upstairs where the light's good. He'll show "
			.. "you anything for free, but he only bolts it on if the car's on the books. And if he makes a mess of "
			.. "it, he'll put it back the way it left the factory and give you your money back. I didn't tell you "
			.. "that part. It's bad for business.",
	},
	{
		id = "fleet5", delay = 60,
		when = function(s, _ctx) return #s.cars >= 5 end,
		preview = "Five vehicles. The IRS calls that a fleet.",
		text = "Five vehicles. The IRS calls that a fleet. I call it billable hours. Keep it up.",
	},
}

-- The first registered aircraft of each weapons class (data.armed): Marv's reaction. The parameter is its name.
local function first_armed(class: string)
	return function(s: any, ctx: Ctx)
		if not ctx.armed then return false, nil end
		for _, c in s.cars do
			if ctx.armed(c.model) == class then return true, ctx.title(c.model) end
		end
		return false, nil
	end
end

local ARMED = {
	{
		id = "armed_fighter", delay = 30, when = first_armed("fighter"),
		preview = "I'm not going to ask where you got a fighter jet.",
		text = "I'm not going to ask where you got a fighter jet. I am going to bill you like I know. The {car} is "
			.. "on file as an agricultural aircraft, crop dusting, very seasonal. Don't fly it over the courthouse, "
			.. "and if anybody in a uniform calls, the company leases parking spaces. That's all we do.",
	},
	{
		id = "armed_attack", delay = 30, when = first_armed("attack"),
		preview = "A helicopter with rockets isn't a helicopter. It's a foreign policy.",
		text = "A helicopter with rockets on it isn't a helicopter, it's a foreign policy. The {car} is filed as a "
			.. "crop sprayer. If anybody asks what it sprays, you've never heard of me.",
	},
	{
		id = "armed_gunship", delay = 30, when = first_armed("gunship"),
		preview = "Mounted guns. On a helicopter. Registered to a parking company.",
		text = "Mounted guns. On a helicopter. Registered to an LLC that rents parking spaces. The {car} is on "
			.. "file as aerial security equipment, and that one cost me a favor I didn't want to spend.",
	},
}
for _, m in ARMED do table.insert(FIXED, m) end

-- A lot that waits for the end of the story isn't announced, nor taken for known, before that.
local function open(lot: any, ctx: Ctx): boolean
	return not lot.after_story or (ctx.open ~= nil and ctx.open(lot))
end

-- Per lot: a new listing (a lot that came on the market after the LLC was formed) and a full lot.
local function per_lot(lot: any)
	return {
		{
			id = "listed_" .. lot.id, matters = true, delay = 15, lot = lot,
			when = function(s, ctx) return s.llc and not s.lots[lot.id] and open(lot, ctx) end,
			preview = "New listing: {lot}.",
			text = if lot.told then lot.told elseif lot.after_story then "Been holding this one back till you were ready for it: {lot}. Prime spots, right at the front door. It's in the app, and I'm not telling anyone else." -- one bubble
				else "New listing came across my desk: {lot}. {blurb} Details are in the app.",
			link = "market",
		},
		{
			id = "full_" .. lot.id, matters = true, delay = 20, lot = lot,
			when = function(s, ctx)
				local n = ctx.slots(lot)
				return s.lots[lot.id] and n > 0 and used(s, lot.id) >= n
			end,
			preview = "{lot} is full.",
			text = "{lot} is full. I know a guy who knows a guy with more land. Check the listings.",
			link = "market",
		},
	}
end

local function all(ctx: Ctx): { any }
	local out = table.clone(FIXED)
	for _, l in ctx.lots do
		if not l.starter then for _, m in per_lot(l) do table.insert(out, m) end end
	end
	return out
end

local function find(ctx: Ctx, id: string): any?
	for _, m in all(ctx) do if m.id == id then return m end end
	return nil
end

-- Messages whose condition holds and that haven't arrived yet, in order.
function Messages.due(s: any, ctx: Ctx): { Due }
	local have = {}
	for _, m in s.msgs do have[m.id] = true end
	local out = {}
	for _, m in all(ctx) do
		if not have[m.id] then
			local ok, param = m.when(s, ctx)
			if ok then table.insert(out, { id = m.id, delay = m.delay, param = param }) end
		end
	end
	return out
end

-- Up to 0.17 Marv opened with his business idea (intro). Now he introduces himself first (house), and the LLC comes later
-- (pitch): a save that has both loses the old one. True if it did.
function Messages.tidy(s: any): boolean
	local intro, house = nil, false
	for i, m in s.msgs do if m.id == "intro" then intro = i elseif m.id == "house" then house = true end end
	if not (intro and house) then return false end
	table.remove(s.msgs, intro)
	return true
end

-- The texts that come with the starter space: what they change in the ledger. True if this is one.
function Messages.grants(id: string, s: any, ctx: Ctx): boolean
	if id ~= "house" and id ~= "house_too" then return false end
	for _, l in ctx.lots do if l.starter then s.lots[l.id] = true end end
	if id == "house" then s.gift = true end
	return true
end

-- How a text is filed, by what the player picked on the app's Settings page (State.texts): "u" comes in with a bubble, "r" only
-- waits in the app, "s" is never shown. It's filed either way: what a text gives or unlocks doesn't depend on seeing it.
-- matters: deliveries, money and lots. His comments (real_garages_marv) aren't sent at all unless all are wanted.
function Messages.filed_as(id: string, texts: string?, ctx: Ctx): string
	if not texts then return "u" end
	local m = find(ctx, id)
	if not (m and m.matters) then return "s" end
	return if texts == "none" then "r" else "u"
end

-- What arriving does to the ledger beyond the message itself: forming the LLC settles every listing already on
-- the market, so only lots added later are announced as new.
function Messages.settles(id: string, ctx: Ctx): { string }
	local out = {}
	if id == "llc" then
		for _, l in ctx.lots do if not l.starter and open(l, ctx) then table.insert(out, "listed_" .. l.id) end end
	end
	return out
end

-- gsub costs a step of VISE's 120,000 a frame for every character it goes through, a plain find costs none: look first.
function Messages.put(text: string, what: string, with: string): string
	if not string.find(text, what, 1, true) then return text end
	return (string.gsub(text, what, function() return with end))
end

local function fill(text: string, param: string?, lot: any?, ctx: Ctx?): string
	text = Messages.put(text, "{price}", (ctx and ctx.driver_price) or T("a fee"))
	text = Messages.put(text, "{lot}", (lot and lot.name) or param or "")
	text = Messages.put(text, "{id}", (lot and lot.id) or "")
	text = Messages.put(text, "{car}", param or T("vehicle"))
	text = Messages.put(text, "{blurb}", (lot and T(lot.blurb)) or "")
	if string.find(text, "  ", 1, true) then text = string.gsub(text, "  +", " ") end
	return text
end

-- A message as the app and the notice show it, or nil for an id this version doesn't know.
function Messages.render(rec: { id: string, read: string, param: string? }, ctx: Ctx): any?
	local m = find(ctx, rec.id)
	if not m then return nil end
	local lot = m.lot
	if m.param_lot then
		for _, l in ctx.lots do if l.id == rec.param then lot = l end end
	end
	-- the preview is only the start of it: "..." says there's more to read
	local preview, text = fill(T(m.preview), rec.param, lot, ctx), fill(T(m.text), rec.param, lot, ctx)
	if preview ~= text then
		preview = string.gsub(preview, "%.*$", "")
		if string.sub(preview, -3) == "\227\128\130" then preview = string.sub(preview, 1, -4) end
		preview ..= "..."
	end
	return {
		id = rec.id, read = rec.read == "r",
		preview = preview, text = text,
		link = if m.link and (not m.param_lot or lot) then fill(m.link, rec.param, lot) else nil,
	}
end

-- Whether the 3-byte UTF-8 sequence ending at byte i is CJK sentence-ending punctuation (。！？；).
local function is_cjk_end(s: string, i: number): boolean
	if i < 3 then return false end
	local b1, b2, b3 = string.byte(s, i - 2, i)
	return (b1 == 227 and b2 == 128 and b3 == 130)
		or (b1 == 239 and b2 == 188 and (b3 == 129 or b3 == 159 or b3 == 155))
end

-- Whether the 3-byte UTF-8 sequence ending at byte i is a CJK comma or enumeration pause (，、).
local function is_cjk_pause(s: string, i: number): boolean
	if i < 3 then return false end
	local b1, b2, b3 = string.byte(s, i - 2, i)
	return (b1 == 239 and b2 == 188 and b3 == 140) or (b1 == 227 and b2 == 128 and b3 == 129)
end

-- Whether the 3-byte UTF-8 sequence starting at byte i is CJK closing punctuation that shouldn't start a bubble.
local function is_cjk_close_at(s: string, i: number): boolean
	if i + 2 > #s then return false end
	local b1, b2, b3 = string.byte(s, i, i + 2)
	return (b1 == 226 and b2 == 128 and b3 == 157)
		or (b1 == 227 and b2 == 128 and (b3 == 129 or b3 == 130 or b3 == 139))
		or (b1 == 239 and b2 == 188 and (b3 == 129 or b3 == 137 or b3 == 140 or b3 == 154 or b3 == 155 or b3 == 159))
end

-- A text as the phone's Messages takes it: pieces of at most max bytes, broken after a sentence, else between words.
function Messages.bubbles(text: string, max: number): { string }
	local out = {}
	local rest = text
	while #rest > max do
		local cut: number? = nil
		for i = max, 1, -1 do
			-- a sentence ends here: its mark, then a space (or full-width CJK sentence punctuation)
			local b, nxt = string.byte(rest, i), string.byte(rest, i + 1)
			if nxt == 32 and (b == 46 or b == 63 or b == 33) then
				cut = i
				break
			elseif is_cjk_end(rest, i) then
				local q1, q2, q3 = string.byte(rest, i + 1, i + 3)
				if q1 == 226 and q2 == 128 and q3 == 157 then
					if i + 3 <= max then cut = i + 3; break end
				else
					cut = i
					break
				end
			end
		end
		if not cut then
			for i = max, 1, -1 do
				if string.byte(rest, i + 1) == 32 or (is_cjk_pause(rest, i) and not is_cjk_close_at(rest, i + 1)) then
					cut = i
					break
				end
			end
		end
		local at = cut or max
		while at > 0 and bit32.band(string.byte(rest, at + 1) :: number, 0xC0) == 0x80 do
			at -= 1
		end
		if not cut then
			local back = at
			while back >= 3 and is_cjk_close_at(rest, back + 1) do
				back -= 1
				while back > 0 and bit32.band(string.byte(rest, back + 1) :: number, 0xC0) == 0x80 do
					back -= 1
				end
			end
			if back > 0 then at = back end
		end
		if at == 0 then
			at = 1
			while at < #rest and bit32.band(string.byte(rest, at + 1) :: number, 0xC0) == 0x80 do
				at += 1
			end
		end
		table.insert(out, string.sub(rest, 1, at))
		rest = string.gsub(string.sub(rest, at + 1), "^ +", "")
	end
	if rest ~= "" then table.insert(out, rest) end
	return out
end

-- A conversation from its messages, oldest first: the newest that fit in keep bubbles, whole messages only.
function Messages.thread(texts: { string }, max: number, keep: number): { string }
	local groups, n = {}, 0
	for i = #texts, 1, -1 do
		local b = Messages.bubbles(texts[i], max)
		if n + #b > keep then break end
		n += #b
		table.insert(groups, 1, b)
	end
	local out = {}
	for _, b in groups do for _, line in b do table.insert(out, line) end end
	return out
end

return Messages
