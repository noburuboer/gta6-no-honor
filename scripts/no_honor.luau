-- No Honor 1.1.0: Jason and Lucia always have the Professional criminal
-- profile, GTA VI's honor system. Killing someone, or anything else the game
-- counts against them, never changes it, and their breaking points
-- (Irredeemable included) are cleared. A VISE Luau script for GTA VI 1.0.2.1.
--
-- VISE Menu (Insert or F4) > Extensions & Custom Menus > No Honor switches it
-- off and shows the profiles. vise.log lines start with "no honor: ". With Honor Editor
-- installed too, Honor Editor decides and No Honor waits.
--
-- By noburu (Fluxer: noburu#5904). https://github.com/noburuboer/gta6-no-honor

local EDITION = "no_honor"
local VERSION = "1.1.0"

-- Settings: what the mod starts with. The menu's switch, once used, wins (it
-- is remembered).
local SETTINGS = {
	-- true: both stay Professional. false: the game's own profile.
	enabled = true,
}

-- The shared body of No Honor and Honor Editor. tools/build.py puts each mod's
-- header and its EDITION ("no_honor" or "editor") in front of this file.
--
-- How (GTA VI 1.0.2.1): each story character's criminal profile is a score in
-- the game's player manager, from -100 to 4, higher is better, and a count of
-- breaking points from 0 to 3 (at 3 the profile is Irredeemable). The game
-- buckets the score into its profile levels at -10, -40 and -70:
--   -10 to 4: Professional (level 7)    -40 to -11: Hardened (level 5)
--   -70 to -41: Violent (level 4)       -100 to -71: Psycho (level 2)
-- The game's scripts lower the score on events such as a killing someone
-- sees. These natives read and write both, as rage.tools' research of
-- 1.0.2.1 names them:
--   PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_VALUE      (character) -> float
--   PLAYER::_SET_STORY_CHARACTER_TEMPERAMENT_VALUE      (character, float)
--   PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_CONDITION  (character) -> int
--   PLAYER::_SET_STORY_CHARACTER_TEMPERAMENT_CONDITION  (character, int)
--   PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_LEVEL      (character) -> int
-- A held profile is written back the frame after the game changes it.

local NO_HONOR = EDITION == "no_honor"
local MOD = if NO_HONOR then "No Honor" else "Honor Editor"
local LOG = if NO_HONOR then "no honor: " else "honor editor: "
local EDITOR_ALIVE = "honor_editor.alive" -- Honor Editor says so every 2 s; No Honor then leaves the profiles to it

local GET_SCORE = "0xDBC5FD94E329B1B7"
local SET_SCORE = "0x4FA3A918D3A62600"
local GET_BREAKS = "0x8E7E5529D775CC9F"
local SET_BREAKS = "0xB99BA0E3611EFFBB"
local GET_LEVEL = "0x6FD083FFCF8D1155"
local CURRENT_CHARACTER = "0x726FFB7950D1EB82" -- PLAYER::_GET_CURRENT_PLAYER_ID
local SCREEN_FADED_OUT = "0x20D007B80AB8D37F" -- CAMERA::IS_SCREEN_FADED_OUT
local LOADING_SCREEN = "0x6F9A64F38E2B40A7" -- DLC::GET_IS_LOADING_SCREEN_ACTIVE

local SCORE_MIN = -100
local SCORE_MAX = 4
local GIVE_UP_AFTER = 30 -- writes in a row the game refuses before a character is left alone
local LOG_EVERY_S = 1 -- at most one "held" line a second per character

type Tier = { id: string, name: string, score: number, breaks: number }
-- The profiles to pick: each one's score in the middle of the game's band
-- for it (Professional at the top), Irredeemable with its three breaking points.
local TIERS: { Tier } = {
	{ id = "professional", name = "Professional", score = 4, breaks = 0 },
	{ id = "hardened", name = "Hardened", score = -25, breaks = 0 },
	{ id = "violent", name = "Violent", score = -55, breaks = 0 },
	{ id = "psycho", name = "Psycho", score = -85, breaks = 0 },
	{ id = "irredeemable", name = "Irredeemable", score = -100, breaks = 3 },
}
-- The game's levels for a score, by name (checked in the game).
local LEVEL_NAMES: { [number]: string } = { [7] = "Professional", [5] = "Hardened", [4] = "Violent", [2] = "Psycho" }
local TIER_BY_ID: { [string]: Tier } = {}
for _, t in TIERS do
	TIER_BY_ID[t.id] = t
end
local GAME = "game" -- the editor's choice that leaves a character to the game
local TEST = "test" -- the test tools' choice: a score of their own

-- Scores the test tools step through, one a click.
local TEST_SCORES = { 4, 0, -10, -20, -30, -40, -50, -60, -70, -80, -90, -100 }

local clock = 0 -- seconds since the script started, from the frames' times

local function log(text: string)
	vise.log(LOG .. text)
end

local warned: { [string]: boolean } = {}
local function call(name: string, sig: string, ...: any): (boolean, any)
	local ok, a = pcall(vise.native.call, name, sig, ...)
	if not ok then
		if not warned[name] then
			warned[name] = true
			log(name .. " failed: " .. tostring(a))
		end
		return false, nil
	end
	return true, a
end

local function stored(key: string, default: any): any
	local ok, v = pcall(vise.storage.get, key)
	if ok and v ~= nil and type(v) == type(default) then
		return v
	end
	local s = (SETTINGS :: any)[key]
	if s ~= nil and type(s) == type(default) then
		return s
	end
	return default
end

local function remember(key: string, value: any)
	pcall(vise.storage.set, key, value)
end

local function hex(n: any): string
	if type(n) ~= "number" then
		return tostring(n)
	end
	return string.format("%08X", n % 4294967296)
end

local function score_text(v: number): string
	return string.format("%.1f", v)
end

local function notice(title: string, body: string, seconds: number?)
	local gameui = (vise :: any).gameui
	if gameui == nil or type(gameui.notice) ~= "function" then
		return
	end
	pcall(gameui.notice, "tip", title, body, nil, seconds or 5)
end

-- ---------------------------------------------------------------------------
-- The characters and what each one is held at

type Character = {
	key: string,
	name: string,
	hash: number,
	choice: string, -- GAME, TEST or a tier id
	test_score: number,
	fails: number,
	stopped: boolean,
	last_log: number,
	held: number, -- changes written back since the start
}

local function character(key: string, name: string, hash: number): Character
	return { key = key, name = name, hash = hash, choice = GAME, test_score = SCORE_MAX, fails = 0, stopped = false, last_log = -math.huge, held = 0 }
end

local jason = character("jason", "Jason", vise.joaat("jason"))
local lucia = character("lucia", "Lucia", vise.joaat("lucia"))
local characters: { Character } = { jason, lucia }

local on = true -- No Honor's switch / Honor Editor's "hold"
if NO_HONOR then
	on = stored("enabled", true)
	jason.choice = "professional"
	lucia.choice = "professional"
else
	on = stored("hold", true)
	for _, c in characters do
		local choice = stored(c.key, GAME)
		c.choice = if choice == GAME or TIER_BY_ID[choice] ~= nil then choice else GAME
	end
end

local function choice_name(c: Character): string
	if c.choice == GAME then
		return "Game's own"
	elseif c.choice == TEST then
		return "test score " .. score_text(c.test_score)
	end
	local t = TIER_BY_ID[c.choice]
	return if t ~= nil then t.name else c.choice
end

-- What a character is held at now: the score and the breaking points, or nil.
local function target(c: Character): (number?, number?)
	if c.choice == TEST then
		return c.test_score, 0
	end
	local t = TIER_BY_ID[c.choice]
	if t == nil then
		return nil, nil
	end
	return t.score, t.breaks
end

local function read(c: Character): (number?, number?, number?)
	local ok, s = call(GET_SCORE, "u32->f32", c.hash)
	if not ok or type(s) ~= "number" or s ~= s then
		return nil, nil, nil
	end
	local okb, b = call(GET_BREAKS, "u32->i32", c.hash)
	local okl, l = call(GET_LEVEL, "u32->i32", c.hash)
	return s, if okb and type(b) == "number" then b else nil, if okl and type(l) == "number" then l else nil
end

-- Writes a character's held profile back when the game changed it.
local function hold(c: Character)
	if c.stopped then
		return
	end
	local want_score, want_breaks = target(c)
	if want_score == nil or want_breaks == nil then
		return
	end
	local ok, s = call(GET_SCORE, "u32->f32", c.hash)
	if not ok or type(s) ~= "number" or s ~= s then
		return
	end
	if math.abs(s - want_score) > 0.001 then
		call(SET_SCORE, "u32,f32->", c.hash, want_score)
		local ok_after, after = call(GET_SCORE, "u32->f32", c.hash)
		if ok_after and type(after) == "number" and math.abs(after - want_score) <= 0.001 then
			c.fails = 0
			c.held += 1
			if s ~= 0 and clock - c.last_log >= LOG_EVERY_S then
				c.last_log = clock
				log(string.format("%s: the game set the score to %s, held at %s", c.name, score_text(s), score_text(want_score)))
			end
		elseif ok_after and after == 0 and s == 0 then
			-- No record for this character yet (not met, or between saves): nothing to hold.
			return
		else
			c.fails += 1
			if c.fails >= GIVE_UP_AFTER then
				c.stopped = true
				log(string.format("%s: the game does not keep %s (it has %s): left to the game", c.name, score_text(want_score), tostring(after)))
				return
			end
		end
	end
	local okb, b = call(GET_BREAKS, "u32->i32", c.hash)
	if okb and type(b) == "number" and b ~= want_breaks then
		call(SET_BREAKS, "u32,i32->", c.hash, want_breaks)
		log(string.format("%s: breaking points %d, held at %d", c.name, b, want_breaks))
	end
end

-- The profile the game shows for a score, level and breaking points.
local function shown(l: number?, b: number?): string
	if b ~= nil and b >= 3 then
		return "Irredeemable"
	end
	local name = if l ~= nil then LEVEL_NAMES[l] else nil
	return name or ("level " .. tostring(l))
end

local function describe(c: Character): string
	local s, b, l = read(c)
	if s == nil then
		return c.name .. ": no profile"
	end
	return string.format("%s: %s (score %s, breaking points %s; %s)", c.name, shown(l, b), score_text(s), tostring(b), choice_name(c))
end

local function show_profiles()
	local lines = {}
	for _, c in characters do
		local line = describe(c)
		log(line)
		table.insert(lines, line)
	end
	notice(MOD, table.concat(lines, "\n"), 8)
end

-- ---------------------------------------------------------------------------
-- Test tools (Honor Editor with SETTINGS.test_tools = true)

-- Steps the score of the character played now through every whole number
-- from the bottom to the top and logs where the game's level changes. The
-- score is put back before the frame ends.
local function find_levels(c: Character)
	local s0, _, _ = read(c)
	if s0 == nil then
		log("find levels: " .. c.name .. " has no profile now")
		return
	end
	local ranges = {}
	local last_level: number? = nil
	local from = SCORE_MIN
	for v = SCORE_MIN, SCORE_MAX do
		call(SET_SCORE, "u32,f32->", c.hash, v)
		local ok, l = call(GET_LEVEL, "u32->i32", c.hash)
		local level = if ok and type(l) == "number" then l else -1
		if last_level == nil then
			last_level = level
		elseif level ~= last_level then
			table.insert(ranges, string.format("level %d: %d to %d", last_level, from, v - 1))
			last_level = level
			from = v
		end
	end
	table.insert(ranges, string.format("level %d: %d to %d", last_level or -1, from, SCORE_MAX))
	call(SET_SCORE, "u32,f32->", c.hash, s0)
	for _, r in ranges do
		log("find levels (" .. c.name .. "): " .. r)
	end
	notice(MOD .. " test", table.concat(ranges, "\n"), 12)
end

-- ---------------------------------------------------------------------------
-- The menu: VISE Menu (Insert or F4) > Extensions & Custom Menus

local played: Character? = nil -- the character played now, once known
local find_played: () -> () -- below
local want: { [string]: boolean } = {} -- menu actions to run on the next tick
local bridge: any = nil
local page: any = nil
local test_page: any = nil

local function label_of(c: Character): string
	return c.name .. ": " .. choice_name(c)
end

local ok_lib, MenuBridge = pcall(function()
	return require("menu_bridge")
end)
if ok_lib and type(MenuBridge) == "table" then
	local ok_menu, menu_error = pcall(function()
		bridge = MenuBridge.new()
		if NO_HONOR then
			page = bridge:add_menu("no_honor", "No Honor",
				"Jason and Lucia always have the Professional criminal profile. Killing never changes it.")
			page:add_toggle("enabled", "Keep both Professional", "Off: the game's own criminal profile again, from where it is.", on, function(value: boolean)
				on = value
				remember("enabled", value)
				log(if value then "on" else "off: the game's own profile")
			end)
		else
			page = bridge:add_menu("honor_editor", "Honor Editor",
				"Pick Jason's and Lucia's criminal profile. The mod holds what you pick; killing no longer changes it.")
			page:add_toggle("hold", "Hold the picked profiles", "Off: the game's own criminal profile again, from where it is.", on, function(value: boolean)
				on = value
				remember("hold", value)
				log(if value then "holding the picked profiles" else "off: the game's own profiles")
			end)
			for _, c in characters do
				page:add_action(c.key, label_of(c),
					"Click for the next one: Game's own, Professional, Hardened, Violent, Psycho, Irredeemable.", function()
						want[c.key] = true
					end)
			end
			page:add_action("clear", "Clear breaking points",
				"Takes back both characters' breaking points once, Irredeemable included. Their scores stay.", function()
					want.clear = true
				end)
		end
		page:add_action("show", "Show the profiles", "Score, level and breaking points of both (also in vise.log).", function()
			want.show = true
		end)
		if not NO_HONOR and stored("test_tools", false) then
			local tools = bridge:add_menu("honor_editor_tests", "Honor Editor: test tools",
				"Help to find which score shows which profile.")
			tools:add_action("levels", "Find the level steps", "Logs where the game's level changes from -100 to 4 (the score is put back).", function()
				want.levels = true
			end)
			tools:add_action("test", "Next test score: " .. score_text(TEST_SCORES[1]),
				"Holds the character played now at the next test score. Look at the profile in the game, note its name.", function()
					want.test = true
				end)
			test_page = tools
		end
		bridge:sync(true)
	end)
	if not ok_menu then
		bridge = nil
		log("no menu (" .. tostring(menu_error) .. "): the settings at the top of the file apply")
	end
end

local test_index = 0

local function next_choice(c: Character)
	local order = { GAME }
	for _, t in TIERS do
		table.insert(order, t.id)
	end
	local at = 0
	for i, id in order do
		if id == c.choice then
			at = i
		end
	end
	c.choice = order[at % #order + 1]
	c.stopped = false
	c.fails = 0
	remember(c.key, c.choice)
	if page ~= nil then
		page:set_label(c.key, label_of(c))
	end
	log(c.name .. ": " .. choice_name(c))
	notice(MOD, label_of(c), 4)
end

local function run_menu_actions()
	for _, c in characters do
		if want[c.key] then
			want[c.key] = nil
			next_choice(c)
		end
	end
	if want.clear then
		want.clear = nil
		for _, c in characters do
			call(SET_BREAKS, "u32,i32->", c.hash, 0)
		end
		log("breaking points cleared for both")
		notice(MOD, "Breaking points cleared for Jason and Lucia.", 4)
	end
	if want.show then
		want.show = nil
		show_profiles()
	end
	if want.levels then
		want.levels = nil
		find_played()
		find_levels(played or jason)
	end
	if want.test then
		want.test = nil
		find_played()
		local c = played or jason
		test_index = test_index % #TEST_SCORES + 1
		c.choice = TEST
		c.test_score = TEST_SCORES[test_index]
		c.stopped = false
		if not on then
			on = true
			if page ~= nil then
				page:set_toggle("hold", true)
			end
		end
		hold(c)
		local s, _, l = read(c)
		local body = string.format("%s's score is now %s (level %s, %s). Look at the profile in the game and note its name.",
			c.name, if s ~= nil then score_text(s) else "?", tostring(l), shown(l, 0))
		log("test: " .. body)
		notice(MOD .. " test", body, 8)
		if test_page ~= nil then
			test_page:set_label("test", "Next test score: " .. score_text(TEST_SCORES[test_index % #TEST_SCORES + 1]))
		end
	end
end

-- ---------------------------------------------------------------------------
-- Every frame

local started = false
local greeted = false
local editor_seen_at = -math.huge
local editor_said_at = -math.huge
local paused_logged = false
local menu_sync_s = 0

if NO_HONOR then
	local events = (vise :: any).events
	if events ~= nil and type(events.on) == "function" then
		pcall(events.on, EDITOR_ALIVE, function(_payload: any)
			editor_seen_at = clock
		end)
	end
end

-- "VISE 0.7.1 on windows", for the log: which VISE and system a report comes from.
local function vise_text(): string
	local ok_v, info = pcall(function()
		return (vise :: any).version()
	end)
	local ok_p, platform = pcall(function()
		return (vise :: any).platform()
	end)
	local version = if ok_v and type(info) == "table" and info.version ~= nil then tostring(info.version) else "?"
	return "VISE " .. version .. " on " .. (if ok_p and platform ~= nil then tostring(platform) else "?")
end

local function start()
	started = true
	local ok, current = call(CURRENT_CHARACTER, "->u32")
	log(string.format("%s %s %s (%s); jason %s, lucia %s, playing as %s", MOD, VERSION, if on then "on" else "off",
		vise_text(), hex(jason.hash), hex(lucia.hash), if ok then hex(current) else "?"))
end

-- The character played now (and a third story character, should the game have one).
function find_played()
	local ok, current = call(CURRENT_CHARACTER, "->u32")
	if not ok or type(current) ~= "number" or current == 0 then
		return
	end
	for _, c in characters do
		if c.hash == current then
			played = c
			return
		end
	end
	local extra = character(hex(current), "Character " .. hex(current), current)
	extra.choice = if NO_HONOR then "professional" else GAME
	table.insert(characters, extra)
	played = extra
	log("the character played now (" .. hex(current) .. ") is neither Jason nor Lucia: " .. (if NO_HONOR then "held too" else "left to the game"))
end

local function screen_black(): boolean
	local ok1, faded = call(SCREEN_FADED_OUT, "->b")
	local ok2, loading = call(LOADING_SCREEN, "->b")
	return (ok1 and faded == true) or (ok2 and loading == true)
end

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 1 then dt else 1 / 60
	clock += step
	if bridge ~= nil then
		pcall(function()
			bridge:poll()
			menu_sync_s += step
			if bridge:is_dirty() and menu_sync_s >= 0.25 then
				menu_sync_s = 0
				bridge:sync(false)
			end
		end)
	end
	if not vise.native.available() then
		return
	end
	if not started then
		start()
	end
	if played == nil then
		find_played()
	end
	run_menu_actions()

	if not on then
		return
	end
	if not NO_HONOR and clock - editor_said_at >= 2 then
		editor_said_at = clock
		local events = (vise :: any).events
		if events ~= nil and type(events.emit) == "function" then
			pcall(events.emit, EDITOR_ALIVE, { version = 1 })
		end
	end
	if NO_HONOR and clock - editor_seen_at < 5 then
		if not paused_logged then
			paused_logged = true
			log("Honor Editor is installed too: it decides the profiles, No Honor waits")
		end
		return
	end
	paused_logged = false

	for _, c in characters do
		hold(c)
	end

	if not greeted and played ~= nil and not screen_black() then
		greeted = true
		if NO_HONOR then
			notice(MOD, "Jason and Lucia stay Professional. VISE Menu (Insert or F4) > Extensions & Custom Menus to switch it off.", 6)
		else
			notice(MOD, label_of(jason) .. "\n" .. label_of(lucia) .. "\nVISE Menu (Insert or F4) > Extensions & Custom Menus to pick.", 6)
		end
	end
end)
