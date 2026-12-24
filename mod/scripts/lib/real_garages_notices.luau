-- Real Garages VI: the game's notices with our pictures, from Marv or from Sunshine.

local Messages = require("real_garages_messages")

local Notices = {}

-- Pictures for the notices (Marv's monogram, Sunshine's logo), loaded once a session (false: the game couldn't
-- take it; cards go without).
Notices.pics = {} :: { [string]: string | boolean }

function Notices.picture(pic: string): string?
	if type(vise.gameui) ~= "table" or not vise.gameui.available() then return nil end
	if Notices.pics[pic] == nil then
		local key, why = vise.gameui.picture_load("real_garages_phone/apps/sunshine/" .. pic .. ".png", "ssr_" .. pic)
		Notices.pics[pic] = if type(key) == "string" then key else false
		if not Notices.pics[pic] then vise.log("[real-garages] picture " .. pic .. " didn't load: " .. tostring(why)) end
	end
	local key = Notices.pics[pic]
	return if type(key) == "string" then key else nil
end

local function card(who: string, pic: string, line: string)
	if type(vise.gameui) ~= "table" or not vise.gameui.available() then return end
	local id, err = vise.gameui.notice("card", who, line, Notices.picture(pic), 8)
	if type(id) ~= "number" then
		vise.log("[real-garages] card notice refused (" .. tostring(err) .. "), sending a tip")
		vise.gameui.notice("tip", "", who .. ": " .. line, nil, 8)
	end
end

function Notices.notice(line: string) card(Messages.from.name, "marv", line) end
-- The game's notices show about 40 characters of their line and cut the rest (2026-12-18): keep each one short.
function Notices.sunshine(line: string) card("Sunshine", "sunshine", line) end

return Notices
