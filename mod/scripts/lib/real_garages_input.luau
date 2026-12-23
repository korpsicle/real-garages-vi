-- Is one of our buttons held? For the phone app and Rafi's menu, over the list in real_garages_buttons. Makes game calls.
--
-- Three places are asked, and any will do: the game's own menu actions (whatever brings a pad or a keyboard into the game
-- ends there, with the player's own bindings, so no compatibility layer is named here), the controller as VISE sees it,
-- and fixed keys in case neither answers. Reading the menu actions follows phone-kit's pull request 7 by Swoy
-- (third_party/phone-kit).

local Input = {}

-- pressed-this-tick as well as held: a tap can fit between two ticks
local function ask(fn: string, what: any): boolean
	local ok, yes = pcall((vise.input :: any)[fn], what)
	return ok and yes == true
end

-- A function for Buttons.step and Buttons.reset. `call` is the script's native call, `tag` starts its log lines, and
-- `blocked` says whether the script is keeping the menu actions from the game now. A blocked action reads as not held, and
-- this build has no native that reads a blocked one: so each is allowed, read and blocked again, all before the game's own
-- scripts run (the way phone-kit's pull request 7 does it).
function Input.reader(call: any, tag: string, blocked: () -> boolean): (any) -> boolean
	local said: { [string]: boolean } = {}
	local function action_held(actions: { number }): boolean
		local yes = false
		for _, c in actions do
			pcall(call, "PAD::ENABLE_CONTROL_ACTION", "i32,u32->", 0, c)
			local ok, down = pcall(call, "PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, c)
			if blocked() then pcall(call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false) end
			if ok and down == true then yes = true end
		end
		return yes
	end
	return function(b: any): boolean
		local from: string? = if action_held(b.actions) then "the game's menu actions" else nil
		if not from and (ask("pad_is_down", b.pad) or ask("pad_just_pressed", b.pad)) then from = "VISE's pad" end
		if not from then
			for _, vk in b.keys do
				if ask("is_key_down", vk) or ask("just_pressed", vk) then from = "a fixed key" break end
			end
		end
		-- once each, for bug reports: which places answer depends on what the game runs on
		if from and not said[b.id .. from] then
			said[b.id .. from] = true
			vise.log(string.format("%sbutton %s seen through %s", tag, b.id, from))
		end
		return from ~= nil
	end
end

return Input
