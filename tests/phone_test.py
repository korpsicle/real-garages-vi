"""The phone script against a pretend VISE: a refused tile is asked for once, other refusals again, and the phone
host's browser is started when the phone comes out.

  python tests/phone_test.py <luau>
"""
import pathlib
import subprocess
import sys
import tempfile

root = pathlib.Path(__file__).resolve().parent.parent
STUB = r'''
local clock, tick, listeners, hellos, loads, adds, said, answer = 0, nil, {}, 0, 0, 0, 0, "not_supported"
local warms, out = 0, false
local function emit(name, v)
	if name == "rgvi_phone.to_host" and v.t == "hello" then
		hellos += 1
		for _, f in listeners["rgvi_phone.host"] do f({ t = "apps", list = { { id = "sunshine", label = "Sunshine", icon = "x.png" } } }) end
	elseif name == "rgvi_phone.to_host" and v.t == "warm" then warms += 1
	elseif name == "rgvi_phone.refused" then said += 1 end
end
local vise: any = {
	log = function() end, joaat = function() return 1 end, time = { clock = function() return clock end },
	native = { available = function() return true end, call = function() return 0 end, handle_valid = function() return false end },
	events = { emit = emit, on = function(name, f) listeners[name] = listeners[name] or {}; table.insert(listeners[name], f) end },
	on_tick = function(f) tick = f end, on_unload = function() end,
	gameui = { picture_load = function() loads += 1; return "0x1" end, picture_release = function() return true end, notice = function() end,
		phone = { is_open = function() return out end, app_poll = function() return 0 end, app_remove = function() end,
			app_add = function() adds += 1; if answer then return nil, answer end; return 7 end } },
}
local function require(name): any
	if name == "real_garages_buttons" then return { new = function() return {} end } end
	if name == "real_garages_input" then return { reader = function() return function() return false end end } end
	return {}
end
local function run(seconds) for _ = 1, seconds * 10 do clock += 0.1; tick(0.1) end end
'''
CASES = {
    "refused for good": '''answer = "not_supported"
run(120)
assert(adds == 1 and loads == 1 and hellos == 1, `asked {adds} times, icon loaded {loads} times, {hellos} hellos`)
assert(said == 1, "the main script was told " .. said .. " times")
vise.events.emit("rgvi_phone.to_host", { t = "hello" }) -- the main script, after a reload of its own
assert(said == 2 and adds == 1 and loads == 1, "told again, without asking VISE again")''',
    "refused for now": '''answer = "not_ready"
run(35)
assert(adds >= 3 and said == 0, `asked {adds} times, told {said}`)
answer = nil
run(12)
local n = adds
run(60)
assert(adds == n, "asked again after the tile was there")''',
    "the browser starts with the phone": '''answer = nil
run(5)
assert(warms == 0, "started while the phone is away")
out = true
run(5)
out = false
run(5)
out = true
run(5)
assert(warms == 1, `started {warms} times`)
for _, f in listeners["rgvi_phone.host"] do f({ t = "gone" }) end
run(5)
assert(warms == 1, "a host that is gone was told")
vise.events.emit("rgvi_phone.to_host", { t = "hello" }) -- it's back, with its apps
run(5)
assert(warms == 2, "a new host starts its browser too")''',
}
script = (root / "mod/scripts/real_garages_phone.luau").read_text(encoding="utf-8")
failed = 0
with tempfile.TemporaryDirectory() as tmp:
    for what, test in CASES.items():
        f = pathlib.Path(tmp) / "t.luau"
        f.write_text(STUB + "do\n" + script + "\nend\n" + test + '\nprint("ok")\n', encoding="utf-8")
        r = subprocess.run([sys.argv[1], str(f)], capture_output=True, text=True, encoding="utf-8")
        if r.returncode or not r.stdout.strip().endswith("ok"):
            failed += 1
            print(f"FAILED: {what}\n{r.stdout}{r.stderr}")
print(f"{len(CASES) - failed} passed, {failed} failed")
sys.exit(failed > 0)
