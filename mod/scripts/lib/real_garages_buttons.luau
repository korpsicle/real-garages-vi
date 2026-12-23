--!strict
-- The buttons of the phone app and Rafi's menu, as one press each whatever they came from. The keyboard and the controller are read together: a
-- button is held while any source holds it, and only going from held by none to held is a press. Some setups play a pad
-- from the keyboard, and then one key shows up in two places, perhaps a tick apart (GitHub issue 4: rows skipped, Buy
-- confirming itself). Directions repeat while held, like a menu list; A and B never do, so a held Enter buys nothing.
-- No game calls here: the offline tests load it.

export type Button = { id: string, pad: string, keys: { number }, repeats: boolean, actions: { number } }
export type Press = { b: string, r: boolean? }

local Buttons = {}
Buttons.__index = Buttons

-- Each button has three sources, any of which will do:
--   actions: the game's own menu actions (game menu, script pad, frontend: the ones VISE's menus read). Whatever brings a
--            controller or a keyboard into the game ends up here, with the player's own bindings, so nothing here knows or
--            cares which compatibility layer the game runs on
--   pad:     the controller as VISE sees it
--   keys:    fixed keys, for when neither of those answers
Buttons.LIST = {
	{ id = "up", pad = "DPAD_UP", keys = { 0x26 }, repeats = true, actions = { 0x911CB09E, 0x0DC15ADD, 0x6319DB71 } },
	{ id = "down", pad = "DPAD_DOWN", keys = { 0x28 }, repeats = true, actions = { 0x4403F97F, 0xB1DA5574, 0x05CA7C52 } },
	{ id = "left", pad = "DPAD_LEFT", keys = { 0x25 }, repeats = true, actions = { 0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4 } },
	{ id = "right", pad = "DPAD_RIGHT", keys = { 0x27 }, repeats = true, actions = { 0x65F9EC5B, 0x82A9B758, 0xDEB34313 } },
	{ id = "a", pad = "A", keys = { 0x0D }, repeats = false, actions = { 0x43DBF61F, 0x37933367, 0xC7B5340A } }, -- Enter
	{ id = "b", pad = "B", keys = { 0x08, 0x1B }, repeats = false, actions = { 0x308588E6, 0x22A3B800, 0x156F7119 } }, -- Backspace, Esc
	{ id = "x", pad = "X", keys = {}, repeats = false, actions = {} },
	{ id = "y", pad = "Y", keys = {}, repeats = false, actions = {} },
} :: { Button }

local REPEAT_DELAY, REPEAT_EVERY = 0.35, 0.07
Buttons.GAP = 0.05 -- let go for less than this and it's still the same press: one source ended before the other began

type State = { held: boolean, up_at: number, next: number? }

-- `list`: only these buttons (default: all)
function Buttons.new(list: { Button }?)
	local self = setmetatable({ list = list or Buttons.LIST, state = {} :: { [string]: State } }, Buttons)
	for _, b in self.list do self.state[b.id] = { held = false, up_at = -1, next = nil } end
	return self
end

-- Forgets everything; what is held now counts as pressed already.
function Buttons.reset(self: any, is_held: (Button) -> boolean)
	for _, b in self.list do self.state[b.id] = { held = is_held(b), up_at = -1, next = nil } end
end

-- The presses since the last step, at time t (seconds).
function Buttons.step(self: any, t: number, is_held: (Button) -> boolean): { Press }
	local out: { Press } = {}
	for _, b in self.list do
		local s: State = self.state[b.id]
		if not is_held(b) then
			if s.held then s.held, s.up_at = false, t end
		elseif not s.held then
			s.held = true
			if s.up_at < 0 or t - s.up_at >= Buttons.GAP then
				table.insert(out, { b = b.id })
				s.next = if b.repeats then t + REPEAT_DELAY else nil
			end
		elseif s.next and t >= s.next then
			s.next = t + REPEAT_EVERY
			table.insert(out, { b = b.id, r = true })
		end
	end
	return out
end

return Buttons
