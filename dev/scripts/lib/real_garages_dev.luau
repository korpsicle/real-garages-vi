-- The dev tools app's switches. Installed only by tools/install.ps1 -Dev, never part of a release: without this file no
-- dev call is answered. Turn on what a session needs and install again; the app shows only what's on.
return { tools = {
	mark = true, -- Mark this spot: logs where you stand and face, for a new lot or any fixed spot
	near = true, -- Vehicles near me: logs every vehicle around you and whose it is
	slots = false, -- Place slot here / Reset slots: spaces on the lot you're at, kept in the mod's storage
	bay = false, -- Put Rafi's bay here / back to default
	messages = false, -- Replay Marv's messages: they all arrive again
	driver = false, -- Let the driver go: Marv offers him again
} }
