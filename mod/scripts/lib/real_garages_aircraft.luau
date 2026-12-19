-- Real Garages VI: every aircraft's length in metres, nose to tail, as the game gives it (MISC::GET_MODEL_DIMENSIONS),
-- measured in game on 1.0.2.1 with the Field Tools' aircraft lab, 2026-12-19. Aircraft are priced by length
-- (real_garages_data.aircraft); one missing here is measured in game when it's registered. Wingspans (or rotors)
-- are in the comments: an aircraft fits a space by the larger of the two (a lot's max_len_m).
-- Not listed: the DZY 80 and DZY 200, which the game gives no real size for (nil, 0.9 m), so they cost the
-- minimum.
return {
	["216cstreamer"] = 16.3, -- Streamer 216-C, wingspan 19.8
	buzzard = 11.6, -- Buzzard, rotors 10.1
	dodo = 11.5, -- Dodo, wingspan 14.8
	duster = 8.6, -- Duster, wingspan 10.6
	duster2 = 10.6, -- 300-H, wingspan 15.9
	jet = 72.4, -- 020, wingspan 66.3
	jet2 = 47.1, -- 015A, wingspan 44.1
	mallard = 7.4, -- Mallard, wingspan 8.2
	mammatus = 11.3, -- Mammatus, wingspan 14.8
	maverick = 15.6, -- Maverick, rotors 14.5
	nimbus = 21.6, -- Nimbus, wingspan 20.8
	seasparrow = 12.8, -- Sea Sparrow, rotors 10.9
	shamal = 20.6, -- Shamal, wingspan 14.5
	supervolito = 13.0, -- SuperVolito, rotors 11.0
	swift = 13.1, -- Swift, rotors 11.1
	volatus = 15.5, -- Volatus, rotors 12.5
}
