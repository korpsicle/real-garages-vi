-- Real Garages VI: what Rafi asks the main script (answered in real_garages_rafi).

local Sunshine = {}

-- Sunshine's answers ----------------------------------------------------------------------------------------------
function Sunshine.garage(h: string?): any
	if not vise.exports.has("real_garages.garage") then return nil end
	local ok, info = pcall(vise.exports.call, "real_garages.garage", h)
	return if ok then info else nil
end

-- Registering from the bay (0.11.0): what Marv would charge and where it could go, and doing it.
function Sunshine.reg_offer(h: string): any
	if not vise.exports.has("real_garages.reg_offer") then return nil end
	local ok, o = pcall(vise.exports.call, "real_garages.reg_offer", h)
	return if ok and type(o) == "table" then o else nil
end

-- tracker: Rafi's price for taking the tracker out, paid together with the fee (nil: there is none).
function Sunshine.reg_register(h: string, lot_id: string, tracker: number?): any
	if not vise.exports.has("real_garages.reg_register") then return { ok = false, why = "Sunshine isn't running." } end
	local ok, r = pcall(vise.exports.call, "real_garages.reg_register", h, lot_id, tracker)
	if ok and type(r) == "table" then return r end
	return { ok = false, why = "Sunshine couldn't answer: " .. tostring(r) }
end

-- Presets (0.13.0): tells Sunshine the car was made into a version (0 = back to factory); returns its name now
function Sunshine.set_version(h: string, ver: number): string?
	if not vise.exports.has("real_garages.set_version") then return nil end
	local ok, name = pcall(vise.exports.call, "real_garages.set_version", h, ver)
	return if ok and type(name) == "string" then name else nil
end

-- Something for Marv to write about (real_garages_marv): "preset", "factory", "tracker", "spent", "armor"
function Sunshine.tell_marv(what: string, h: string)
	if vise.exports.has("real_garages.tell_marv") then pcall(vise.exports.call, "real_garages.tell_marv", what, h) end
end

-- Whether the save can take what's bought next (sunshine: the car is one of Marv's, so its parts are kept there too)
function Sunshine.room(sunshine: boolean): boolean
	if not vise.exports.has("real_garages.room") then return true end
	local ok, room = pcall(vise.exports.call, "real_garages.room", sunshine)
	return not (ok and room == false)
end

function Sunshine.hold(h: string?, skipped: { number }?, kept: { number }?)
	if vise.exports.has("real_garages.garage_hold") then
		pcall(vise.exports.call, "real_garages.garage_hold", h, skipped, kept)
	end
end

return Sunshine
