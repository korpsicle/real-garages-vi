// rgvi-loadout: the game's own trunk Loadout on Sunshine cars, for Real Garages VI (a VISE plugin, game build 1.0.2.1).
//
// How the game decides (docs/research/trunk-stash.md, labs 20-25): a car's trunk offers "(LB) Loadout" when three
// bits are set in the car's CVehicleLockComponent (global ECS component 0x3F): +0x14 bit 0x20000 (the trunk menu's
// condition for Loadout), +0x18 bit 0x2000 (the weapon swap and the grab animation) and +0x18 bit 0x8 (the gear
// crate in the trunk). The game sets them on the car you registered its way; nothing else about the car is needed,
// and the car keeps its own trunk storage. This plugin sets them on the cars the Real Garages script names, again
// every time it names them, so a car the game recreates gets them back. The bits live on the car, not in the save.
//
// Events (VISE event bus, JSON payloads):
//   rgvi.loadout        in   {"cars":["<32 hex>",..],"bikes":["<32 hex>",..],"bare":[..],"hide":[..]}: script handles (16 bytes each, as hex)
//                            of Sunshine vehicles. Cars get all three bits, bikes the Loadout and swap bits (no crate)
//                            and a wheel with clothes (2.11.0). Bare: cars whose trunk shows nothing, no crate and no
//                            tarp over loot; hide: the same without a Loadout (2.14.0).
//   rgvi.own            in   {"cars":["<32 hex>",..]}: every Sunshine vehicle in the world, of any kind. The game doesn't
//                            store these when you leave one, so it puts no copy of it back (2.3.0)
//   rgvi.loadout.hello  in   any: answered with rgvi.loadout.ready
//   rgvi.loadout.ready  out  {"version":"..","on":true|false,"parts":true|false,"armored_vehicles":true|false,
//                            "everything_free":true|false,"price_multiplier":n,"keeps":true|false}: the three before the
//                            last from real-garages-vi.ini (2.2.0, the multiplier 2.9.0); keeps: rgvi.own works (2.3.0)
//   rgvi.create.preset  in   {"preset":"XXXXXXXX","x":..,"y":..,"z":..,"h":radians}: the game builds a car from the
//                            preset, as its own world spawns do (its create, request byte +0x46): a build on another
//                            mod kit than the model's comes out whole (1.5.0)
//   rgvi.create.done    out  {"result":1|0|-1,"status":n,"preset":"XXXXXXXX"}
//   rgvi.car.preset     in   {"car":"<32 hex>"}: the preset the car was last built with (1.7.0)
//   rgvi.car.preset.done out {"car":"<32 hex>","preset":"XXXXXXXX"} (00000000 when none or unknown)
//   rgvi.delete         in   {"car":"<32 hex>"}: removes a car no script holds (the ones the preset create makes: no
//                            delete native takes on those) (1.9.0)
//   rgvi.deleted        out  {"car":"<32 hex>","result":n}
//   rgvi.untag          in   {"car":"<32 hex>","tag":"XXXXXXXX","on":false|true}: a vehicle tag off or on (1.6.0;
//                            unused: the law tag stays as the game has it)
//   rgvi.untagged       out  {"result":1|0|-1}
//   rgvi.plate          in   {"car":"<32 hex>","text":"ABC 123"}: that text on its license plate, A-Z 0-9 and space, 1 to 8 (2.7.0)
//   rgvi.plate.done     out  {"car":"<32 hex>","result":1|0|-1}: 1 drawn, 0 kept but there's no plate to draw, -1 not done
//   rgvi.plate.ask      in   {"car":"<32 hex>"}: what its plate says
//   rgvi.plate.text     out  {"car":"<32 hex>","shown":"..","kept":".."}: as drawn, and as the vehicle keeps it
//   rgvi.cargo          in   {"car":"<32 hex>"}: the game makes and clears that vehicle's loose cargo again (2.8.0)
//   rgvi.item.add       in   {"inventory":"<8 hex>","parent":"<32 hex>","slot":"<8 hex>","item":"<8 hex>","quantity":"<8 hex>"}: that many of
//                            an item into a vehicle's inventory, under another item in it (its id as the game's natives give it) (2.10.0)
//   rgvi.story.ask      in   any: answered with rgvi.story (2.5.0)
//   rgvi.story          out  {"id":"<16 hex>"}: the game's own id of the story being played, zeros when there is none
//
//   rgvi.vehicles       out  {"at":1,"of":n,"list":[{"file":"..","model":"..","name":"..","category":"..","price":"..","register":"..","trunk_loadout":"..","trunk_loot_visible":"..",
//                            "other":"..","pic":true,"bad_pic":true},..]}, with each rgvi.loadout.ready: the makers' files of custom vehicles
//
// 2.14.0: trunk_loadout and trunk_loot_visible in a custom vehicle's file; a trunk that shows nothing. The game's trunk
// filler (fn 0x14411A230) makes the crate and the tarp, and passes over the tarp when lock +0x18 has 0x80 (docs/research/trunk-stash.md).
// 2.13.0: custom vehicles: reads plugins/real-garages-vi/vehicles/*.ini for the scripts, lines as they are (lib/real_garages_customs decides
// what counts), and puts the JPG beside each one with the app's pictures, as cars/custom_<model>.jpg.
// 2.12.0: the rear doors in Door Material and Two-Tone at Rafi's. What a vehicle's paint calls its doors is a list of pieces its chassis
// brings: 59, 60 (front), 63 and 64 (rear) on 86 models, only the front ones on 98, four-door ones among them (Caracara 4x4). Those
// 98 share one record: it's given the longer list in memory, while the game runs (docs/research/mod-parts.md, "Panels").
// 2.11.0: clothes in the Loadout on motorcycles. The wheel's script asks which vehicle you're at (the only call of
// PLAYER::_GET_STORED_INTERACTION_ENTITY in the game's scripts) and right after it whether that model is a motorcycle; on a yes it
// opens a wheel without clothes (docs/research/trunk-stash.md). For a Sunshine motorcycle that one question is answered no.
// 2.10.0: rgvi.item.add, for what's in the trunks: the game's own script command, called through VISE, so no address of the game's.
// 2.9.0: price_multiplier in the settings file.
// 2.8.0: when the last loose thing leaves a vehicle's bed by itself, the game flags the vehicle (prop-set component, fn 0x14034B9A0,
// +0x4A9 bit 0x80; and +0x5F2 of its vehicle component, copied from there when the first is set up) and from then on neither makes
// nor clears its cargo: old loads fill its 8 places and no new one shows (docs/research/mod-parts.md, "Loose cargo"). Both are cleared.
// 2.6.0: No Plate Holder at Rafi's. A part without a model hides pieces by name, and no part of the game's hides a motorcycle's
// tail tidy without putting another there. So one that no vehicle has (91532B00, it hides a rear window) is given the names of
// everything on a motorcycle's tail as well, in memory, while the game runs (docs/research/mod-parts.md). Saves only name the part.
// 2.5.0: a new game loads no save, so the scripts can't see it start. The game gives every story a random id, keeps it in the
// story's saves and puts it back on a load (docs/research/m0-money-values-saves.md); only read here.
// 2.3.0: the game's script for your last vehicle stores its state when you leave it (VEHICLE::_ADD_VEHICLE_TO_STORED_STATES)
// and builds a copy from that every 30 s while you're near, also with the real one standing there (research/m0-lot.md). For
// the vehicles in rgvi.own the store answers 0, as it does itself when it has no room; every other vehicle goes to the game.
// 2.2.0: reads the mod's settings, plugins/real-garages-vi.ini, for the scripts (they can't read files), and makes the
// file with everything off when it's missing. A setting that isn't yes (or true, on, 1) is off.
// 2.1.0: vehicles with a trunk door but no trunk (lab 26: the Stockade, Mule and other big ones). The game keeps a trunk
// layout per model (model info +0x36C); 0 means no storage, no crate. Such a model is lent another's while the game
// runs, and the Loadout condition that refuses "big" models (fn 0x140BB45A0) is answered for the named vehicles only.
// 2.0.0 dropped the 1.1-1.4 part experiments (add, keep, merge, dump): the preset create made them unneeded.
// The mod component reader is Kerosene's (MIT, (c) 2026 ACDevkit and the Kerosene contributors,
// src/vehmods.cpp, research/vehicles/NOTES.md "the body is a part"), same build 1.0.2.1.
#include <vise.hpp>

#include <windows.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <iterator>
#include <string>
#include <string_view>
#include <vector>

namespace {

constexpr const char* kVersion = "2.14.0";

// fn 0x1407BA630: entity from a script handle (16 bytes), or null; checks the entity class itself.
constexpr uint64_t kEntityFromHandleRva = 0x007BA630;
constexpr uint8_t kEntityFromHandleStart[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x96, 0xCC, 0xC7, 0xFF,
                                              0x48, 0x85, 0xC0, 0x74, 0x1E, 0x48, 0x89, 0xC6, 0x48, 0x8B,
                                              0x00, 0xBA, 0xF1, 0xD2, 0x1D, 0x29};
// fn 0x145EA66C0: the id of the story being played (u64, no arguments), 0 while there is none.
constexpr uint64_t kStoryIdRva = 0x05EA66C0;
constexpr uint8_t kStoryIdStart[] = {0x48, 0x8B, 0x05, 0xD1, 0xE6, 0xF7, 0x03, 0x48, 0x85, 0xC0, 0x74, 0x08,
                                     0x48, 0x8B, 0x80, 0x78, 0x01, 0x00, 0x00, 0xC3, 0x31, 0xC0, 0xC3};
using StoryIdFn = uint64_t();
StoryIdFn* g_story = nullptr;
// fn 0x144EB3780: the CVehicleLockComponent of an entity (by its ECS id at entity +0x9C), or null.
constexpr uint64_t kLockComponentRva = 0x04EB3780;
constexpr uint8_t kLockComponentStart[] = {0xB8, 0x11, 0x05, 0x00, 0x00, 0x48, 0x8D, 0x15, 0x24, 0xBC, 0xD0, 0x05,
                                           0xC4, 0xE2, 0x78, 0xF7, 0xC1, 0x4C, 0x69, 0xC0, 0x38, 0x02, 0x00, 0x00};

constexpr uint32_t kLoadoutBit = 0x20000; // word +0x14
constexpr uint32_t kSwapBit = 0x2000;     // word +0x18
constexpr uint32_t kCrateBit = 0x8;       // word +0x18
constexpr uint32_t kNoTarpBit = 0x80;     // word +0x18
enum class Trunk { Car, Bike, Bare, Hide };
constexpr uint8_t kVehicleType = 2;       // entity +0x30

// fn 0x144E68150: the CVehicleModComponent of an ECS id (the ECS accessor Kerosene calls compC1E), or null.
constexpr uint64_t kModComponentRva = 0x04E68150;
constexpr uint8_t kModComponentStart[] = {0x89, 0xC8, 0x25, 0x00, 0x00, 0x3E, 0x00, 0x3D, 0x00, 0x00, 0x04, 0x00};
// The game's vehicle create (fn 0x144ABE250, the sibling of what VEHICLE::CREATE_VEHICLE ends in, and what VISE::_CREATE_VEHICLE
// calls: VISE's profile hooks.vehicle_create). Its request is the script's 0x60-byte block plus room for parts.
// The byte at +0x46 says the first field is a PRESET hash, not a model: the game finds the preset, its kit and the
// kit's model, and builds the car with it, as its own world spawns do (script native.zscript f_d151, the world
// script's f_14d628; fn 0x144AB91F0 reads it). A build on another kit then comes out whole (1.5.0).
// A vehicle's tags (1.6.0): a bitset at +0x680 of its vehicle component (fn 0x144DB6340 from the ECS id at entity
// +0x9C); a tag's bit is its index in the tag registry (global 0x148566280; fn 0x1432EBD00 finds it), as fn
// 0x1401A2A90 reads it. Police and military presets give tag 79FBB0C5, the law-enforcement one
// (VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE -> fn 0x14506C670): with it, getting in is a car theft to the police.
constexpr uint64_t kVehCompRva = 0x04DB6340;
// fn 0x14034B9A0: the prop-set component of an ECS id. Its start is the same as the one above, up to where it finds its table.
constexpr uint64_t kPropsRva = 0x0034B9A0;
constexpr uint8_t kPropsStart[] = {0x89, 0xC8, 0x25, 0x00, 0x00, 0x3E, 0x00, 0x3D, 0x00, 0x00, 0x04, 0x00, 0x75, 0x3A, 0x81, 0xE1,
                                   0xFF, 0xFF, 0x01, 0x00, 0x0F, 0xAF, 0x0D, 0x29, 0x26, 0x87, 0x0A, 0x48, 0x8B, 0x05, 0x2E, 0x26};
constexpr uint8_t kVehCompStart[] = {0x89, 0xC8, 0x25, 0x00, 0x00, 0x3E, 0x00, 0x3D, 0x00, 0x00, 0x04, 0x00};
constexpr uint64_t kTagIndexRva = 0x032EBD00;
constexpr uint8_t kTagIndexStart[] = {0xB8, 0xFF, 0xFF, 0xFF, 0xFF, 0x85, 0xC9, 0x74, 0x19, 0x41, 0x89, 0xCA};
constexpr uint64_t kTagTestRva = 0x01A2A90; // checked only: its global load proves the registry's address
constexpr uint8_t kTagTestStart[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x8B, 0x05};
constexpr uint64_t kTagRegistryRva = 0x08566280;
using VehCompFn = uint64_t(uint32_t);
using TagIndexFn = uint64_t(uint32_t, uint64_t, uint32_t, uint32_t);
VehCompFn* g_vehcomp = nullptr;
VehCompFn* g_props = nullptr;
TagIndexFn* g_tagindex = nullptr;
// The game's entity removal behind VEHICLE::DELETE_VEHICLE (fn 0x144AB70F0 -> 0x141D291E0): it removes the entity
// only when the script asking is the one that owns it (the owner component's script == the current one), and
// does nothing otherwise. A car the game builds for a create request is owned by whoever sent the request (the
// create's callback, fn 0x144AB8FC0): for the preset create that is this plugin, so neither Sunshine nor Rafi could
// delete those (2026-12-21: each old car stayed). The plugin removes them itself, from the same place (1.8.0).
constexpr uint64_t kRemoveRva = 0x01D291E0;
constexpr uint8_t kRemoveStart[] = {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x89, 0xD3, 0x48, 0x89, 0xCE};
using RemoveFn = void(void*, uint8_t);
RemoveFn* g_remove = nullptr;
constexpr uint64_t kCreateRva = 0x04ABE250; // VISE's hooks.vehicle_create submit; the script native's own (0x144AB82C0) takes the script block
constexpr uint8_t kCreateStart[] = {0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0x68, 0x08, 0x00, 0x00};
struct alignas(16) CreateRequest {
    uint64_t model = 0;          // +0x00 the model, or with preset_flag the preset hash
    uint32_t random_type = 0;    // +0x08
    uint32_t r0 = 0;
    void* variation = nullptr;   // +0x10
    uint32_t variation_hash = 0; // +0x18
    int32_t region = -1;         // +0x1C
    float pos[4]{};              // +0x20
    float heading = 0;           // +0x30 radians
    float ground_offset = 0;     // +0x34
    uint8_t flags[0x18]{};       // +0x38 (+0x3A, +0x45 as the game's plain requests; +0x46: model is a preset)
    float tuning = 0;            // +0x50
    float placement_radius = 3;  // +0x54
    uint64_t r1 = 0;             // +0x58
    uint32_t mod_capacity = 9;   // +0x60
    uint32_t mod_count = 0;
    uint32_t* mods = nullptr;    // +0x68
    uint32_t inline_mods[9]{};   // +0x70
    uint32_t r2[3]{};
    float rotation[4]{};         // +0xA0
    uint32_t script_hash = 0;    // +0xB0
    int32_t source_index = -1;   // +0xB4
    float extra_tuning = 0;
    uint32_t r3 = 0;
};
static_assert(sizeof(CreateRequest) == 0xC0, "the game's create request is 0xC0 bytes");
using CreateFn = uint32_t(CreateRequest*, const void*, int32_t*);
CreateFn* g_create = nullptr;
using EntityFromHandleFn = void*(const void* handle16);
using ModComponentFn = uint64_t(uint32_t ecs);
using LockComponentFn = uint8_t*(uint32_t ecs);

// fn 0x144ED5A70(entity, type): the vehicle's entry point of a type, or -1; type 9 is the trunk door.
constexpr uint64_t kEntryOfTypeRva = 0x04ED5A70;
constexpr uint8_t kEntryOfTypeStart[] = {0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x89, 0xD7};
constexpr int kTrunkEntry = 9;
// fn 0x140BB45A0(entity): the Loadout condition on the model; no when info +0x419 has 0x80 (big) or 0x40 (no trunk).
constexpr uint64_t kModelAllowsRva = 0x00BB45A0;
constexpr uint8_t kModelAllowsStart[] = {0x56, 0x57, 0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x41, 0x20, 0x48, 0x85,
                                         0xC0, 0x74, 0x09, 0xF6, 0x80, 0x19, 0x04, 0x00, 0x00, 0xC0};
constexpr uint32_t kNoStorageBit = 0x20;       // lock word +0x18
constexpr uint32_t kTrunkLayout = 0x36C;       // model info
constexpr uint32_t kModelFlags = 0x419;        // model info
constexpr uint8_t kBigModel = 0x80, kNoTrunkModel = 0x40;
constexpr uint32_t kVanLayout = 0x16E0A2E5;    // Burrito, Shifter, Youga
constexpr uint32_t kSuvLayout = 0x471A534F;    // Dubsta, Landstalker, XLS
constexpr uint32_t kSportsLayout = 0x69B801AA; // Banshee, Comet, Coquette
// Lent by size: big models the vans', the rest the SUVs', but for these.
struct Lend { uint64_t model; uint32_t layout; };
constexpr Lend kLend[] = {
    {0xC38702A78B32861Bull, kVanLayout}, // Shuttle
    {0x17CBD2686317A450ull, kVanLayout}, // Taco Van
    {0xAB50F48174204E80ull, kSportsLayout}, // Carbonizzare
    {0xE35F4C932B2E9C3Full, kSportsLayout}, // Windsor Drop
    {0xD71B36A1BD18A62Cull, kSportsLayout}, // Coquette (1964)
    {0x7BC49229355A3150ull, kSportsLayout}, // Mamba GT (1964)
    {0x9132B1FA6B156C7Cull, kSportsLayout}, // Emerus
};
// How much a trunk holds: a storage class at model info +0x138, read when the trunk's inventory is made (fn 0x143706F50).
// 5A35C197 = 2 spaces, EFFB6D24 or none = 4, A53B57A1 = 6, 141D3563 = 8 (no vehicle has it), F8C87D86 = 10.
constexpr uint32_t kStorageClass = 0x138;
constexpr uint32_t kSpaces10 = 0xF8C87D86;
// fn 0x1400BF810(model hash, 0, 0): the model's record, or null.
constexpr uint64_t kModelInfoRva = 0x000BF810;
constexpr uint8_t kModelInfoStart[] = {0x56, 0x57, 0x55, 0x53, 0x48, 0x85, 0xC9, 0x74, 0x4B, 0x44, 0x8B, 0x15};
using ModelInfoFn = uint8_t*(uint64_t model, uint32_t* index, char any);
ModelInfoFn* g_model_info = nullptr;
constexpr uint64_t kTenSpaces[] = { // box trucks and the like the game gives no size; one it did give is never replaced
    0xB1AABBE379E6C06Bull, // Benson (1997)
    0xDDEF8843112B2F92ull, // Biff
    0x81641535832FBD74ull, // D7700
    0x585D8E38D55ED8B4ull, // Iota
    0x449A8943A9DA8B26ull, // MB2-10
    0x2E5F37F8732E594Full, // Mule
    0xA8E5B3B75595F855ull, // Rubble
    0x3B0670BEA7102573ull, // Ambulance
    0x4987C27AFC041E6Dull, // Ambulance
    0x813B4B530E463889ull, // Brigade
    0x0BB9FDEFC4BDE3DBull, // Police Riot
    0x9F174535F0776A5Bull, // Pumper
    0x3F0D910B190DB6FCull, // Yankee (1980)
    0xCECE28CC3ED61D3Eull, // Spritz
    0x17CBD2686317A450ull, // Taco Van
};
using EntryOfTypeFn = int(void* entity, int type);
using ModelAllowsFn = uint64_t(uint8_t* entity);
EntryOfTypeFn* g_entry = nullptr;
ModelAllowsFn* g_allows = nullptr; // the original
std::atomic<bool> g_trunks{false}; // both are in place
// The big vehicles Loadout is on for: renewed every 2 s by the script, dropped after 5 s (entities are reused).
struct Allowed { std::atomic<uint8_t*> entity{nullptr}; std::atomic<ULONGLONG> at{0}; };
Allowed g_allowed[32];
uint8_t* g_lent[64]{}; // models lent a layout (event thread only)
int g_lent_count = 0;

vise::Host g_api(nullptr);
EntityFromHandleFn* g_entity = nullptr;
LockComponentFn* g_lock = nullptr;
bool g_on = false;
ModComponentFn* g_mods = nullptr;
uintptr_t g_base = 0;
bool g_parts = false; // the mod component reader is there (the car's preset)
bool g_checked = false; // the game image was found and its bytes compared (g_on says how that went)
int g_last_count = -1;

void log(const char* text) { g_api.log(VISE_LOG_INFO, text); }

int hexval(char c)
{
    if (c >= '0' && c <= '9') return c - '0';
    c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    return -1;
}

uint64_t on_model_allows(uint8_t* entity)
{
    if (entity && g_trunks.load(std::memory_order_relaxed)) {
        const ULONGLONG now = GetTickCount64();
        for (auto& a : g_allowed)
            if (a.entity.load(std::memory_order_acquire) == entity && now - a.at.load(std::memory_order_relaxed) < 5000)
                return 1;
    }
    return g_allows(entity);
}

void allow(uint8_t* entity)
{
    const ULONGLONG now = GetTickCount64();
    Allowed* spare = nullptr;
    for (auto& a : g_allowed) {
        if (a.entity.load() == entity) { a.at = now; return; }
        if (!spare && now - a.at.load() >= 5000) spare = &a;
    }
    if (!spare) return;
    spare->at = now;
    spare->entity.store(entity, std::memory_order_release);
}

// Sizes for the models without one. Set ahead of time: a vehicle's storage is made with the vehicle, and keeps its size.
int fill_sizes()
{
    int n = 0;
    __try {
        for (const uint64_t model : kTenSpaces) {
            uint8_t* info = g_model_info(model, nullptr, 0);
            if (!info || (info[0x99] & 7) != 5 || *reinterpret_cast<uint64_t*>(info + 0x60) != model) continue; // 5: a vehicle
            auto* storage = reinterpret_cast<volatile uint32_t*>(info + kStorageClass);
            if (*storage == 0) { *storage = kSpaces10; ++n; }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_model_info = nullptr;
        return -1;
    }
    return n;
}

// The mod parts the game knows (2.6.0): fn 0x143D1E490 looks one up in the table at 0x14AB83EB8 (count +0x14, sorted offsets +0x18,
// from the heap at 0x14AB83EC0). Entry: record +0x10, hash +0x20, links +0x2C (count) and +0x30. Hide-by-name effect record:
// hash +0x8, names +0x10 (room), +0x14 (count) and +0x18.
constexpr uint64_t kPartFindRva = 0x03D1E490;
constexpr uint8_t kPartFindStart[] = {0x56, 0x57, 0x48, 0x8B, 0x05, 0x1F, 0x5A, 0xE6, 0x06, 0x48, 0x85, 0xC0};
constexpr uint64_t kPartTableRva = 0x0AB83EB8, kPartHeapRva = 0x0AB83EC0;
constexpr uint32_t kTailPart = 0x91532B00, kTailEffect = 0x7349C5DA;
uint32_t g_tail_names[] = {
    0x40DB2A2F, // windscreen_r: its own, always first
    0xDCD805B7, // tail_tidy
    0x567B0A43, 0x7F18BFFD, 0x40A73B88, // plate_r; the plate's place on the Avarus, Zombie and Nightblade
    0xC2A3B491, 0xB0FEFE56, 0x51E733C9, 0xEA72BD6C, // platelight, platelight1, platelight_glass
    0xED2ACC8F, 0x06B84FD2, 0x3DCDA6A2, 0xA931529A, // indicator_lr, indicator_rr, and what goes with them
    0xAB32D2CC, 0xFEE64EDD, 0x7E8EE2C7, 0x8350EEB2, 0xC2CF161E, 0x491927CF, 0x7C2279BA, // more of the same, by motorcycle
};
bool g_tail_ok = false;

uint8_t* find_part(uint32_t hash)
{
    auto* table = *reinterpret_cast<uint8_t**>(g_base + kPartTableRva);
    auto* heap = *reinterpret_cast<uint8_t**>(g_base + kPartHeapRva);
    if (!table || !heap || table[0x20] != 1 || table[0x21] == 1) return nullptr;
    const auto* at = *reinterpret_cast<const uint32_t**>(table + 0x18);
    int lo = 0, hi = *reinterpret_cast<const int32_t*>(table + 0x14) - 1;
    while (at && lo <= hi) {
        const int mid = lo + (hi - lo) / 2;
        uint8_t* e = heap + at[mid];
        const uint32_t v = *reinterpret_cast<const uint32_t*>(e + 0x20);
        if (v == hash) return at[mid] ? e : nullptr;
        if (v < hash) lo = mid + 1;
        else hi = mid - 1;
    }
    return nullptr;
}

// 1 given now, 0 nothing to do (yet), -1 not as expected
int give_tail()
{
    __try {
        uint8_t* e = find_part(kTailPart);
        if (!e || e[0x19] != 1) return 0;
        if (*reinterpret_cast<const uint32_t*>(e + 0x2C) != 1) return -1;
        uint8_t* link = **reinterpret_cast<uint8_t***>(e + 0x30);
        if (!link || *reinterpret_cast<const uint32_t*>(link + 0x20) != kTailEffect) return -1;
        uint8_t* r = *reinterpret_cast<uint8_t**>(link + 0x10);
        if (!r || *reinterpret_cast<const uint32_t*>(r + 0x8) != kTailEffect) return -1;
        auto** names = reinterpret_cast<uint32_t**>(r + 0x18);
        if (*names == g_tail_names) return 0;
        if (*reinterpret_cast<const uint32_t*>(r + 0x14) != 1 || !*names || **names != g_tail_names[0]) return -1;
        // the list before its length: whoever reads in between finds the part's own name
        InterlockedExchangePointer(reinterpret_cast<void* volatile*>(names), g_tail_names);
        InterlockedExchange(reinterpret_cast<volatile long*>(r + 0x14), long(std::size(g_tail_names)));
        *reinterpret_cast<volatile uint32_t*>(r + 0x10) = uint32_t(std::size(g_tail_names));
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return -1;
    }
}

// The doors in a vehicle's paint (2.12.0). Paint zone record (class RVA 0x63E0E60): hash +0x8, zone's name +0x10, priority +0x14, pieces
// +0x18 (room), +0x1C (count) and +0x20, a byte each. The Caracara 4x4's chassis leads to the one that 98 models share.
constexpr uint32_t kDoorsChassis = 0xFD02C3A6, kDoorsRecord = 0xAE3016CC, kDoorsZone = 0x87C4912B;
uint8_t g_door_pieces[] = {59, 60, 63, 64}; // what the other models' record has (8AA4EDE8)
bool g_doors_ok = false;

// 1 given now, 0 nothing to do (yet), -1 not as expected
int give_doors()
{
    __try {
        uint8_t* e = find_part(kDoorsChassis);
        if (!e || e[0x19] != 1) return 0;
        const uint32_t links = *reinterpret_cast<const uint32_t*>(e + 0x2C);
        auto** link = *reinterpret_cast<uint8_t***>(e + 0x30);
        if (!link || links > 1000) return -1;
        for (uint32_t i = 0; i < links; ++i) {
            if (!link[i] || *reinterpret_cast<const uint32_t*>(link[i] + 0x20) != kDoorsRecord) continue;
            uint8_t* r = *reinterpret_cast<uint8_t**>(link[i] + 0x10);
            if (!r || *reinterpret_cast<const uint32_t*>(r + 0x8) != kDoorsRecord ||
                *reinterpret_cast<const uint32_t*>(r + 0x10) != kDoorsZone) return -1;
            auto** pieces = reinterpret_cast<uint8_t**>(r + 0x20);
            if (*pieces == g_door_pieces) return 0;
            if (*reinterpret_cast<const uint32_t*>(r + 0x1C) != 2 || !*pieces || (*pieces)[0] != 59 || (*pieces)[1] != 60) return -1;
            // the list before its length, as above
            InterlockedExchangePointer(reinterpret_cast<void* volatile*>(pieces), g_door_pieces);
            InterlockedExchange(reinterpret_cast<volatile long*>(r + 0x1C), long(std::size(g_door_pieces)));
            *reinterpret_cast<volatile uint32_t*>(r + 0x18) = uint32_t(std::size(g_door_pieces));
            return 1;
        }
        return -1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return -1;
    }
}

void VISE_CALL on_doors_tick(void*, double)
{
    static ULONGLONG last = 0;
    const ULONGLONG now = GetTickCount64();
    if (!g_doors_ok || now - last < 1000) return;
    last = now;
    const int n = give_doors();
    if (n > 0) log("rgvi-loadout: door paint covers the rear doors (paint zone AE3016CC)");
    if (n < 0) {
        g_doors_ok = false;
        g_api.log(VISE_LOG_WARN, "rgvi-loadout: paint zone AE3016CC isn't as expected; door paint leaves some rear doors as they are");
    }
}

void VISE_CALL on_tail_tick(void*, double)
{
    static ULONGLONG last = 0;
    const ULONGLONG now = GetTickCount64();
    if (!g_tail_ok || now - last < 1000) return;
    last = now;
    const int n = give_tail();
    if (n > 0) log("rgvi-loadout: No Plate Holder is ready (part 91532B00 hides a motorcycle's tail)");
    if (n < 0) {
        g_tail_ok = false;
        g_api.log(VISE_LOG_WARN, "rgvi-loadout: part 91532B00 isn't as expected; No Plate Holder leaves the bracket on");
    }
}

void VISE_CALL on_tick(void*, double)
{
    static ULONGLONG last = 0;
    const ULONGLONG now = GetTickCount64();
    if (!g_model_info || !g_trunks || now - last < 1000) return;
    last = now;
    const int n = fill_sizes();
    if (n == 0) return;
    char line[96];
    if (n < 0) std::snprintf(line, sizeof line, "rgvi-loadout: reading the vehicle models failed; trunk sizes left alone");
    else std::snprintf(line, sizeof line, "rgvi-loadout: gave %d models without a trunk size 10 spaces", n);
    log(line);
}

// A trunk for a vehicle whose model has a trunk door but no trunk layout. A model that has its own is left alone.
void give_trunk(uint8_t* e, volatile uint32_t* w18)
{
    if (!g_trunks) return;
    auto* info = *reinterpret_cast<uint8_t**>(e + 0x20);
    if (!info || (info[kModelFlags] & kNoTrunkModel) || g_entry(e, kTrunkEntry) < 0) return;
    const uint64_t model = *reinterpret_cast<uint64_t*>(info + 0x60);
    const bool big = (info[kModelFlags] & kBigModel) != 0;
    if (big) allow(e);
    bool lent = false;
    for (int i = 0; i < g_lent_count && !lent; ++i) lent = g_lent[i] == info;
    auto* layout = reinterpret_cast<volatile uint32_t*>(info + kTrunkLayout);
    if (*layout == 0) {
        if (!lent) {
            if (g_lent_count == 64) return;
            g_lent[g_lent_count++] = info;
            lent = true;
        }
        uint32_t lend = big ? kVanLayout : kSuvLayout;
        for (const auto& l : kLend)
            if (l.model == model) lend = l.layout;
        *layout = lend;
        char line[96];
        std::snprintf(line, sizeof line, "rgvi-loadout: gave model %016llX, which has no trunk, layout %08X",
                      static_cast<unsigned long long>(model), lend);
        log(line);
    }
    // the game marked it "no storage" when it found no layout; with one, the mark stays off
    if (lent && (*w18 & kNoStorageBit)) *w18 = *w18 & ~kNoStorageBit;
}

// Sets the bits on one vehicle; returns whether it was a vehicle with the component.
bool apply(const uint8_t handle[16], Trunk kind)
{
    auto* e = static_cast<uint8_t*>(g_entity(handle));
    if (!e || e[0x30] != kVehicleType) return false;
    uint8_t* lock = g_lock(*reinterpret_cast<uint32_t*>(e + 0x9C));
    if (!lock) return false;
    auto* w14 = reinterpret_cast<volatile uint32_t*>(lock + 0x14);
    auto* w18 = reinterpret_cast<volatile uint32_t*>(lock + 0x18);
    if (kind == Trunk::Bare || kind == Trunk::Hide) {
        const uint32_t now18 = *w18;
        if ((now18 & (kNoTarpBit | kCrateBit)) != kNoTarpBit) *w18 = (now18 | kNoTarpBit) & ~kCrateBit;
        if (kind == Trunk::Hide) return true;
    }
    const uint32_t want18 = kind == Trunk::Car ? (kSwapBit | kCrateBit) : kSwapBit;
    if ((*w14 & kLoadoutBit) != kLoadoutBit) *w14 = *w14 | kLoadoutBit;
    if ((*w18 & want18) != want18) *w18 = *w18 | want18;
    if (kind != Trunk::Bike) give_trunk(e, w18);
    return true;
}

// Clothes on motorcycles (2.11.0). fn 0x144501F40: the handler of PLAYER::_GET_STORED_INTERACTION_ENTITY; what it answers, a
// 16-byte script handle, is where the call's second field points. fn 0x14213BE40: is this model a motorcycle; its only caller is
// the native IS_THIS_MODEL_A_BIKE, so the game itself never asks here.
constexpr uint64_t kStoredEntityRva = 0x04501F40;
constexpr uint8_t kStoredEntityStart[] = {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x30, 0x83, 0x79, 0x10, 0x00, 0x48, 0x89, 0xCE, 0x78, 0x37,
                                          0x48, 0x8D, 0x3D, 0x89, 0x25, 0x5D, 0x06, 0x48, 0x89, 0xF9, 0xE8, 0xE1, 0x2B, 0xB0, 0xFB, 0x48};
constexpr uint64_t kIsBikeRva = 0x0213BE40;
constexpr uint8_t kIsBikeStart[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0x31, 0xD2, 0x45, 0x31, 0xC0, 0x31, 0xF6, 0xE8, 0xBF, 0x39, 0xF8,
                                    0xFD, 0x48, 0x85, 0xC0, 0x75, 0x08, 0x89, 0xF0, 0x48, 0x83, 0xC4, 0x20, 0x5E, 0xC3, 0x8A, 0x88};
struct NativeCall { uint64_t* args; uint64_t* result; };
using StoredEntityFn = void(NativeCall*);
using IsBikeFn = uint64_t(uint64_t model); // only al counts
StoredEntityFn* g_stored = nullptr;
IsBikeFn* g_is_bike = nullptr;
SRWLOCK g_bikes_lock = SRWLOCK_INIT;
uint8_t g_bikes[64][16]{};
int g_bike_next = 0;
thread_local uint64_t t_bike_model = 0; // the motorcycle the wheel is being opened at, until the next question about a model
thread_local ULONGLONG t_bike_at = 0;
std::atomic<int> g_clothes{0};
int g_clothes_said = 0;

void remember_bike(const uint8_t handle[16])
{
    AcquireSRWLockExclusive(&g_bikes_lock);
    bool known = false;
    for (const auto& b : g_bikes) known = known || std::memcmp(b, handle, 16) == 0;
    if (!known) {
        std::memcpy(g_bikes[g_bike_next], handle, 16);
        g_bike_next = (g_bike_next + 1) % static_cast<int>(std::size(g_bikes));
    }
    ReleaseSRWLockExclusive(&g_bikes_lock);
}

// The model of one of our motorcycles, or 0.
uint64_t our_bike(const uint8_t handle[16])
{
    static constexpr uint8_t kNone[16]{};
    if (std::memcmp(handle, kNone, 16) == 0) return 0;
    bool ours = false;
    AcquireSRWLockShared(&g_bikes_lock);
    for (const auto& b : g_bikes) ours = ours || std::memcmp(b, handle, 16) == 0;
    ReleaseSRWLockShared(&g_bikes_lock);
    if (!ours) return 0;
    auto* e = static_cast<uint8_t*>(g_entity(handle));
    if (!e || e[0x30] != kVehicleType) return 0;
    auto* info = *reinterpret_cast<uint8_t**>(e + 0x20);
    return info ? *reinterpret_cast<uint64_t*>(info + 0x60) : 0;
}

void on_stored(NativeCall* call)
{
    g_stored(call);
    t_bike_model = 0;
    if (!g_on || !call || !call->result) return;
    uint8_t handle[16];
    std::memcpy(handle, call->result, 16);
    t_bike_model = our_bike(handle);
    t_bike_at = GetTickCount64();
}

uint64_t on_is_bike(uint64_t model)
{
    const uint64_t at = t_bike_model;
    t_bike_model = 0;
    if (at && at == model && GetTickCount64() - t_bike_at < 100) {
        g_clothes.fetch_add(1, std::memory_order_relaxed);
        return 0;
    }
    return g_is_bike(model);
}

// Each 32-hex-digit string in the array after "key".
int apply_list(std::string_view j, const char* key, Trunk kind)
{
    const std::string k = std::string("\"") + key + "\"";
    size_t at = j.find(k);
    if (at == std::string_view::npos) return 0;
    at = j.find('[', at + k.size());
    const size_t end = at == std::string_view::npos ? at : j.find(']', at);
    if (end == std::string_view::npos) return 0;
    int n = 0;
    for (size_t i = at; i < end; ++i) {
        if (j[i] != '"') continue;
        const size_t close = j.find('"', i + 1);
        if (close == std::string_view::npos || close > end) break;
        const std::string_view hex = j.substr(i + 1, close - i - 1);
        i = close;
        if (hex.size() != 32) continue;
        uint8_t h[16];
        bool ok = true;
        for (int b = 0; b < 16 && ok; ++b) {
            const int hi = hexval(hex[2 * b]), lo = hexval(hex[2 * b + 1]);
            ok = hi >= 0 && lo >= 0;
            h[b] = static_cast<uint8_t>(hi * 16 + lo);
        }
        if (ok && apply(h, kind)) {
            ++n;
            if (kind == Trunk::Bike) remember_bike(h);
        }
    }
    return n;
}

bool matches(uintptr_t at, const uint8_t* bytes, size_t n);

// Finds the two game functions once the game image is known (at load, or at the first event if it wasn't yet).
void resolve()
{
    if (g_checked) return;
    vise_target_image_info_v1 image{};
    image.size = sizeof image;
    if (g_api.target_image(&image) != VISE_OK || !image.base_address) return;
    g_checked = true;
    const uintptr_t base = static_cast<uintptr_t>(image.base_address);
    if (matches(base + kEntityFromHandleRva, kEntityFromHandleStart, sizeof kEntityFromHandleStart) &&
        matches(base + kLockComponentRva, kLockComponentStart, sizeof kLockComponentStart)) {
        g_entity = reinterpret_cast<EntityFromHandleFn*>(base + kEntityFromHandleRva);
        g_lock = reinterpret_cast<LockComponentFn*>(base + kLockComponentRva);
        g_on = true;
        log((std::string("rgvi-loadout ") + kVersion + ": Sunshine cars get the trunk Loadout").c_str());
    } else {
        g_api.log(VISE_LOG_WARN, "rgvi-loadout: the game's vehicle records aren't where this build expects them "
                                 "(another game version?); Loadout on Sunshine cars is off");
    }
    g_base = base;
    if (matches(base + kStoryIdRva, kStoryIdStart, sizeof kStoryIdStart)) g_story = reinterpret_cast<StoryIdFn*>(base + kStoryIdRva);
    else g_api.log(VISE_LOG_WARN, "rgvi-loadout: the game's story id isn't where this build expects it; a new game keeps "
                                  "Sunshine's records of the last one");
    if (matches(base + kVehCompRva, kVehCompStart, sizeof kVehCompStart) &&
        matches(base + kTagIndexRva, kTagIndexStart, sizeof kTagIndexStart) &&
        matches(base + kTagTestRva, kTagTestStart, sizeof kTagTestStart) &&
        *reinterpret_cast<const int32_t*>(base + kTagTestRva + 8) == int32_t(kTagRegistryRva - (kTagTestRva + 12))) {
        g_vehcomp = reinterpret_cast<VehCompFn*>(base + kVehCompRva);
        g_tagindex = reinterpret_cast<TagIndexFn*>(base + kTagIndexRva);
    } else {
        g_api.log(VISE_LOG_WARN, "rgvi-loadout: the game's vehicle tags aren't where this build expects them");
    }
    if (matches(base + kPropsRva, kPropsStart, sizeof kPropsStart)) g_props = reinterpret_cast<VehCompFn*>(base + kPropsRva);
    else g_api.log(VISE_LOG_WARN, "rgvi-loadout: a vehicle's loose cargo isn't where this build expects it; Rafi's loads may stop showing");
    if (matches(base + kRemoveRva, kRemoveStart, sizeof kRemoveStart)) g_remove = reinterpret_cast<RemoveFn*>(base + kRemoveRva);
    else g_api.log(VISE_LOG_WARN, "rgvi-loadout: the game's entity removal isn't where this build expects it");
    if (matches(base + kCreateRva, kCreateStart, sizeof kCreateStart)) g_create = reinterpret_cast<CreateFn*>(base + kCreateRva);
    else g_api.log(VISE_LOG_WARN, "rgvi-loadout: the game's vehicle create isn't where this build expects it");
    if (g_entity && matches(base + kModComponentRva, kModComponentStart, sizeof kModComponentStart)) {
        g_mods = reinterpret_cast<ModComponentFn*>(base + kModComponentRva);
        g_parts = true;
    } else {
        g_api.log(VISE_LOG_WARN, "rgvi-loadout: the game's mod records aren't where this build expects them; Rafi can't "
                                 "tell a car's build");
    }
}

uint64_t mod_component(const uint8_t handle[16])
{
    __try {
        auto* e = static_cast<uint8_t*>(g_entity(handle));
        if (!e || e[0x30] != kVehicleType) return 0;
        return g_mods(*reinterpret_cast<uint32_t*>(e + 0x9C));
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

void VISE_CALL on_cars(void*, vise_str_view_t, vise_str_view_t payload)
{
    resolve();
    if (!g_on) return;
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    const int n = apply_list(j, "cars", Trunk::Car) + apply_list(j, "bikes", Trunk::Bike) + apply_list(j, "bare", Trunk::Bare);
    apply_list(j, "hide", Trunk::Hide);
    if (n != g_last_count) {
        g_last_count = n;
        char line[96];
        std::snprintf(line, sizeof line, "rgvi-loadout: Loadout on %d Sunshine vehicle(s)", n);
        log(line);
    }
    if (const int c = g_clothes.load(std::memory_order_relaxed); c != g_clothes_said) {
        g_clothes_said = c;
        log("rgvi-loadout: a wheel with clothes at a Sunshine motorcycle");
    }
}

// The settings file as it ships (plugin/real-garages-vi.ini: keep the two the same).
constexpr char kIniText[] =
    "; Real Garages VI settings. As they are here: normal, balanced play.\r\n"
    "; Change one, save, and restart the game. Kept in VISE's plugins folder, beside rgvi-loadout.asi.\r\n"
    "; If this file goes missing, the mod makes a new one with everything normal.\r\n"
    "\r\n"
    "[settings]\r\n"
    "\r\n"
    "; yes: Rafi also sells body armor (levels 1 to 4) and bulletproof tires and glass, for $110,000 to $150,000 each.\r\n"
    "; No shop in the game sells these, and they're strong.\r\n"
    "armored_vehicles=no\r\n"
    "\r\n"
    "; yes: lots, registration, deliveries, repairs and everything at Rafi's cost nothing.\r\n"
    "everything_free=no\r\n"
    "\r\n"
    "; Every price times this number, 0 to 10: 0.5 is half price, 2 is double, 1 is normal.\r\n"
    "price_multiplier=1\r\n";

// real-garages-vi.ini in the plugins folder; empty when the plugin's own path can't be had. With enable_plugin_watch on, VISE
// runs a copy of this plugin from plugins\.vise-hot: the plugins folder is then one up (GitHub issue 18).
std::wstring ini_path()
{
    HMODULE self = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(&kIniText), &self))
        return {};
    wchar_t path[2048];
    const DWORD n = GetModuleFileNameW(self, path, 2048);
    if (n == 0 || n >= 2048) return {};
    std::wstring dir(path, n);
    size_t cut = dir.find_last_of(L"\\/");
    if (cut == std::wstring::npos) return {};
    dir.resize(cut);
    cut = dir.find_last_of(L"\\/");
    if (cut != std::wstring::npos && !_wcsicmp(dir.c_str() + cut + 1, L".vise-hot")) dir.resize(cut);
    return dir + L"\\real-garages-vi.ini";
}

// Makes the file when there's none (never over one that's there).
void make_ini(const std::wstring& path)
{
    const HANDLE f = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) {
        if (GetLastError() != ERROR_FILE_EXISTS) log("rgvi-loadout: real-garages-vi.ini couldn't be made; settings are off");
        return;
    }
    DWORD wrote = 0;
    WriteFile(f, kIniText, sizeof kIniText - 1, &wrote, nullptr);
    CloseHandle(f);
    log("rgvi-loadout: made real-garages-vi.ini, everything normal");
}

bool setting(const std::wstring& path, const wchar_t* key)
{
    wchar_t v[16] = L"";
    GetPrivateProfileStringW(L"settings", key, L"no", v, 16, path.c_str());
    return !_wcsicmp(v, L"yes") || !_wcsicmp(v, L"true") || !_wcsicmp(v, L"on") || !_wcsicmp(v, L"1");
}

// price_multiplier: a number from 0 to 10, with a point or a comma. 1 when it isn't there or is anything else ("50%" too).
double multiplier(const std::wstring& path)
{
    wchar_t v[64] = L"";
    GetPrivateProfileStringW(L"settings", L"price_multiplier", L"1", v, 64, path.c_str());
    for (wchar_t* c = v; *c; ++c) {
        if (*c == L',') *c = L'.';
        if (*c == L';') { *c = 0; break; }
    }
    wchar_t* end = nullptr;
    const double n = std::wcstod(v, &end);
    bool ok = end != v && n >= 0 && n <= 10;
    for (; ok && *end; ++end) ok = *end == L' ' || *end == L'\t';
    if (!ok) log("rgvi-loadout: price_multiplier in real-garages-vi.ini isn't a number from 0 to 10; prices are normal");
    return ok ? n : 1.0;
}

// ---- custom vehicles (custom-vehicles/README.md) ----

constexpr size_t kMostVehicles = 300;
constexpr long long kMostIni = 64 * 1024, kMostPicture = 4 * 1024 * 1024;

// All of a file, false when it can't be read or is bigger than most
bool read_whole(const std::wstring& path, long long most, std::string* out)
{
    const HANDLE f = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER size{};
    bool ok = GetFileSizeEx(f, &size) && size.QuadPart <= most;
    if (ok) {
        out->resize(size_t(size.QuadPart));
        DWORD got = 0;
        ok = out->empty() || (ReadFile(f, out->data(), DWORD(out->size()), &got, nullptr) && got == out->size());
    }
    CloseHandle(f);
    return ok;
}

std::string utf8(const wchar_t* s, size_t len)
{
    if (!len) return {};
    std::string out(size_t(WideCharToMultiByte(CP_UTF8, 0, s, int(len), nullptr, 0, nullptr, nullptr)), 0);
    WideCharToMultiByte(CP_UTF8, 0, s, int(len), out.data(), int(out.size()), nullptr, nullptr);
    return out;
}

// A text file as UTF-8, however Notepad saved it: UTF-8, UTF-16 or this PC's own letters
std::string as_utf8(std::string raw)
{
    size_t marks = 0;
    while (raw.compare(marks, 3, "\xEF\xBB\xBF") == 0) marks += 3;
    raw.erase(0, marks);
    if (raw.size() >= 2 && uint8_t(raw[0]) == 0xFF && uint8_t(raw[1]) == 0xFE) {
        std::wstring w((raw.size() - 2) / 2, 0);
        std::memcpy(w.data(), raw.data() + 2, w.size() * 2);
        return utf8(w.data(), w.size());
    }
    if (raw.empty() || MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, raw.data(), int(raw.size()), nullptr, 0) > 0) return raw;
    std::wstring w(size_t(MultiByteToWideChar(CP_ACP, 0, raw.data(), int(raw.size()), nullptr, 0)), 0);
    MultiByteToWideChar(CP_ACP, 0, raw.data(), int(raw.size()), w.data(), int(w.size()));
    return utf8(w.data(), w.size());
}

std::string_view trim(std::string_view s)
{
    while (!s.empty() && uint8_t(s.front()) <= ' ') s.remove_prefix(1);
    while (!s.empty() && uint8_t(s.back()) <= ' ') s.remove_suffix(1);
    return s;
}

// ,"key":"text" with at most 200 bytes of the text, whole characters (a name that long is refused by the scripts)
std::string field(const char* key, std::string_view v)
{
    if (v.size() > 200) {
        size_t n = 200;
        while (n && (uint8_t(v[n]) & 0xC0) == 0x80) --n;
        v = v.substr(0, n);
    }
    std::string out = std::string(",\"") + key + "\":\"";
    for (const char c : v) {
        if (c == '"' || c == '\\') out += '\\';
        out += uint8_t(c) < 0x20 || c == 0x7F ? ' ' : c;
    }
    return out + '"';
}

// Whether the scripts take this name: the same rule as Customs.read (real_garages_customs.luau)
bool good_name(std::string_view v)
{
    if (v.size() > 128) return false;
    std::string left;
    for (const char c : v)
        if (!std::strchr("~<>{}", c) && uint8_t(c) != 0x7F) left += c;
    const std::string_view name = trim(left);
    const auto characters = std::count_if(name.begin(), name.end(), [](char c) { return (uint8_t(c) & 0xC0) != 0x80; });
    return characters > 0 && characters <= 32;
}

// The JPG beside the file, put with the app's pictures under the model's name. 1 there, 0 none, -1 not a JPG of the size we take.
int picture(const std::wstring& jpg, const std::wstring& cars, const std::string& model)
{
    // the model's name becomes a file's name: the same letters as the scripts allow
    if (cars.empty() || model.empty() || model.size() > 40) return 0;
    for (const char c : model) if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-')) return 0;
    const std::wstring to = cars + L"\\custom_" + std::wstring(model.begin(), model.end()) + L".jpg";
    WIN32_FILE_ATTRIBUTE_DATA a{}, b{};
    if (!GetFileAttributesExW(jpg.c_str(), GetFileExInfoStandard, &a)) {
        DeleteFileW(to.c_str()); // ours, from a picture that was here before
        return 0;
    }
    if (GetFileAttributesExW(to.c_str(), GetFileExInfoStandard, &b) && a.nFileSizeLow == b.nFileSizeLow && a.nFileSizeHigh == b.nFileSizeHigh &&
        CompareFileTime(&a.ftLastWriteTime, &b.ftLastWriteTime) == 0)
        return 1; // the same one as last time
    std::string bytes;
    if (!read_whole(jpg, kMostPicture, &bytes) || bytes.rfind("\xFF\xD8\xFF", 0) != 0) {
        DeleteFileW(to.c_str());
        return -1;
    }
    CreateDirectoryW(cars.c_str(), nullptr);
    return CopyFileW(jpg.c_str(), to.c_str(), FALSE) ? 1 : 0;
}

// One file as JSON, its lines as they are; the sections are only there for the reader
std::string vehicle(const std::wstring& dir, const std::wstring& file, const std::wstring& cars, std::vector<std::string>& seen)
{
    static constexpr const char* kKeys[] = {"model", "name", "category", "price", "register", "trunk_loadout", "trunk_loot_visible"};
    constexpr size_t kCount = std::size(kKeys);
    std::string raw, values[kCount], other;
    bool have[kCount]{};
    if (read_whole(dir + L"\\" + file, kMostIni, &raw)) raw = as_utf8(raw);
    else raw.clear();
    const std::string_view text(raw);
    for (size_t at = 0; at < text.size();) {
        size_t end = text.find_first_of("\r\n", at);
        if (end == text.npos) end = text.size();
        const std::string_view line = trim(text.substr(at, end - at));
        at = end + 1;
        if (line.empty() || line[0] == ';' || line[0] == '#' || line[0] == '[') continue;
        const size_t eq = line.find('=');
        std::string key(trim(line.substr(0, eq)));
        for (char& c : key) if (c >= 'A' && c <= 'Z') c = char(c + 32);
        size_t k = 0;
        while (k < kCount && key != kKeys[k]) ++k;
        if (k == kCount || eq == line.npos) { if (other.empty()) other = key; continue; }
        if (have[k]) continue; // the first one counts
        std::string_view v = line.substr(eq + 1);
        if (k != 1) v = v.substr(0, v.find(';')); // a note behind it (a name may have one in it)
        values[k] = trim(v);
        have[k] = true;
    }
    for (char& c : values[0]) if (c >= 'A' && c <= 'Z') c = char(c + 32);
    std::string out = "{" + field("file", utf8(file.data(), file.size())).substr(1);
    for (size_t k = 0; k < kCount; ++k) out += field(kKeys[k], values[k]);
    if (!other.empty()) out += field("other", other);
    // the first file of a model counts for the scripts (one whose name they refuse doesn't): a later one leaves its picture alone
    const bool counts = good_name(values[1]) && std::find(seen.begin(), seen.end(), values[0]) == seen.end();
    if (counts) seen.push_back(values[0]);
    const int pic = counts ? picture(dir + L"\\" + file.substr(0, file.size() - 4) + L".jpg", cars, values[0]) : 0;
    if (pic) out += pic > 0 ? ",\"pic\":true" : ",\"bad_pic\":true";
    return out + "}";
}

// All of them, in as many events as it takes: 32 KiB and 512 values are the most for one
void send_vehicles(const std::wstring& ini)
{
    std::vector<std::string> events(1);
    if (!ini.empty()) {
        const std::wstring plugins = ini.substr(0, ini.find_last_of(L"\\/")), dir = plugins + L"\\real-garages-vi\\vehicles";
        const std::wstring app = plugins.substr(0, plugins.find_last_of(L"\\/")) + L"\\scripts\\real_garages_phone\\apps\\sunshine";
        const std::wstring cars = GetFileAttributesW(app.c_str()) == INVALID_FILE_ATTRIBUTES ? std::wstring() : app + L"\\cars";
        std::vector<std::wstring> files;
        WIN32_FIND_DATAW d{};
        const HANDLE f = FindFirstFileW((dir + L"\\*.ini").c_str(), &d);
        if (f != INVALID_HANDLE_VALUE) {
            do {
                const std::wstring name = d.cFileName;
                if (!(d.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && name.size() > 4 && !_wcsicmp(name.c_str() + name.size() - 4, L".ini"))
                    files.push_back(name);
            } while (FindNextFileW(f, &d));
            FindClose(f);
        }
        std::sort(files.begin(), files.end(), [](const std::wstring& a, const std::wstring& b) { return _wcsicmp(a.c_str(), b.c_str()) < 0; });
        if (files.size() > kMostVehicles) {
            log("rgvi-loadout: over 300 custom vehicles; the files after that aren't read");
            files.resize(kMostVehicles);
        }
        int n = 0;
        std::vector<std::string> seen;
        for (const std::wstring& name : files) {
            const std::string one = vehicle(dir, name, cars, seen);
            if (n == 40 || events.back().size() + one.size() > 24 * 1024) { events.emplace_back(); n = 0; }
            events.back() += (n++ ? "," : "") + one;
        }
    }
    for (size_t i = 0; i < events.size(); ++i)
        g_api.emit_event("rgvi.vehicles", "{\"at\":" + std::to_string(i + 1) + ",\"of\":" + std::to_string(events.size()) + ",\"list\":[" + events[i] + "]}",
                         VISE_EVENT_EMIT_DEFERRED);
}

// fn 0x144ABDC30: stores a vehicle's state (16-byte script handle, flag) and returns its number, 0 when it can't.
constexpr uint64_t kStoreStateRva = 0x04ABDC30;
constexpr uint8_t kStoreStateStart[] = {0x56, 0x53, 0x48, 0x83, 0xEC, 0x38, 0x48, 0x8B, 0x01, 0x48, 0x8B, 0x49, 0x08,
                                        0x48, 0x89, 0x44, 0x24, 0x28, 0x48, 0x89, 0x4C, 0x24, 0x30, 0x48, 0x85, 0xC0,
                                        0x74, 0x11}; // VISE takes 32 bytes at most
static_assert(sizeof kStoreStateStart <= VISE_HOOK_MAX_EXPECTED_BYTES);
using StoreStateFn = uint64_t(const uint64_t* handle, uint32_t flag);
StoreStateFn* g_store = nullptr;
bool g_keeps = false;
SRWLOCK g_own_lock = SRWLOCK_INIT;
uint8_t g_own[64][16]{};
int g_own_count = 0;
std::atomic<int> g_refused{0};
int g_refused_said = 0;

uint64_t on_store_state(const uint64_t* handle, uint32_t flag)
{
    if (handle && (handle[0] || handle[1])) {
        bool ours = false;
        AcquireSRWLockShared(&g_own_lock);
        for (int i = 0; i < g_own_count && !ours; ++i) ours = std::memcmp(g_own[i], handle, 16) == 0;
        ReleaseSRWLockShared(&g_own_lock);
        if (ours) { g_refused.fetch_add(1, std::memory_order_relaxed); return 0; }
    }
    return g_store(handle, flag);
}

bool parse_hex(std::string_view hex, uint8_t* out, size_t bytes);

void VISE_CALL on_own(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    uint8_t list[64][16]{};
    int n = 0;
    size_t at = j.find('[');
    const size_t end = j.find(']');
    while (at != std::string_view::npos && end != std::string_view::npos && n < 64) {
        const size_t a = j.find('"', at + 1);
        if (a == std::string_view::npos || a > end) break;
        const size_t b = j.find('"', a + 1);
        if (b == std::string_view::npos) break;
        if (parse_hex(j.substr(a + 1, b - a - 1), list[n], 16)) ++n;
        at = b;
    }
    AcquireSRWLockExclusive(&g_own_lock);
    std::memcpy(g_own, list, sizeof g_own);
    g_own_count = n;
    ReleaseSRWLockExclusive(&g_own_lock);
    if (const int r = g_refused.load(std::memory_order_relaxed); r != g_refused_said) {
        char line[120];
        std::snprintf(line, sizeof line, "rgvi-loadout: the game asked %d time(s) to store a Sunshine vehicle; not stored", r - g_refused_said);
        g_refused_said = r;
        log(line);
    }
}

// rgvi.item.add: INVENTORY::_INVENTORY_ADD_ITEM_BY_GUID with what it reads (docs/research/trunk-stash.md, "Putting a bag in a trunk"): a script
// object, known by the number in its type. Natives may only be called from a tick; events and ticks both come on the script thread.
constexpr uint64_t kAddItem = 0x89A26B655BE4EE2Cull;
constexpr uint32_t kAddReason = 0x9E01FDAB; // the game's own transfer between inventories
struct ItemType { uint64_t unknown[2]; uint64_t id; };
struct ItemRequest {
    const ItemType* type;
    uint32_t reason;    // +0x08
    uint32_t zero0[6];
    uint32_t item;      // +0x24
    int32_t quantity;   // +0x28
    uint8_t parent[16]; // +0x2C
    uint32_t slot;      // +0x3C
    uint32_t zero1[2];
    uint64_t extra;     // +0x48
};
static_assert(sizeof(ItemRequest) == 0x50 && offsetof(ItemRequest, item) == 0x24 && offsetof(ItemRequest, parent) == 0x2C && offsetof(ItemRequest, slot) == 0x3C &&
              offsetof(ItemRequest, extra) == 0x48);
constexpr ItemType kItemType{{0, 0}, 0xD21B3990DF027728ull};
ItemRequest g_item{};
uint32_t g_item_inventory = 0;
bool g_item_waits = false;
bool g_items = false;

void VISE_CALL on_item_tick(void*, double)
{
    if (!g_item_waits) return;
    g_item_waits = false;
    vise::NativeCall call;
    call.push_u32(g_item_inventory);
    call.push_u64(reinterpret_cast<uint64_t>(&g_item));
    if (g_api.invoke_native(kAddItem, call) != VISE_OK) g_api.log(VISE_LOG_WARN, "rgvi-loadout: couldn't ask the game for an item");
}

uint32_t hash_at(std::string_view j, const char* key);

void VISE_CALL on_item_add(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    ItemRequest r{};
    const uint32_t inventory = hash_at(j, "inventory"), quantity = hash_at(j, "quantity");
    r.type = &kItemType;
    r.reason = kAddReason;
    r.item = hash_at(j, "item");
    r.slot = hash_at(j, "slot");
    r.quantity = int32_t(quantity);
    size_t at = j.find("\"parent\"");
    at = at == std::string_view::npos ? at : j.find('"', at + 8);
    const size_t q = at == std::string_view::npos ? at : j.find('"', at + 1);
    // A2: a vehicle's inventory, never the player's
    if (g_item_waits || (inventory >> 24) != 0xA2 || !r.item || !r.slot || quantity < 1 || quantity > 100000 || q == std::string_view::npos ||
        !parse_hex(j.substr(at + 1, q - at - 1), r.parent, 16))
        return;
    g_item = r;
    g_item_inventory = inventory;
    g_item_waits = true;
}

void VISE_CALL on_hello(void*, vise_str_view_t, vise_str_view_t)
{
    resolve();
    const std::wstring ini = ini_path();
    if (!ini.empty()) make_ini(ini);
    const bool armored = !ini.empty() && setting(ini, L"armored_vehicles");
    const bool free = !ini.empty() && setting(ini, L"everything_free");
    char times[32];
    std::snprintf(times, sizeof times, "%.4f", ini.empty() ? 1.0 : multiplier(ini));
    g_api.emit_event("rgvi.loadout.ready",
                     std::string("{\"version\":\"") + kVersion + "\",\"on\":" + (g_on ? "true" : "false") +
                         ",\"parts\":" + (g_parts ? "true" : "false") + ",\"armored_vehicles\":" +
                         (armored ? "true" : "false") + ",\"everything_free\":" + (free ? "true" : "false") + ",\"price_multiplier\":" + times + ",\"keeps\":" +
                         (g_keeps ? "true" : "false") + ",\"items\":" + (g_items ? "true" : "false") + "}",
                     VISE_EVENT_EMIT_DEFERRED);
    send_vehicles(ini);
}

bool parse_hex(std::string_view hex, uint8_t* out, size_t bytes)
{
    if (hex.size() != bytes * 2) return false;
    for (size_t b = 0; b < bytes; ++b) {
        const int hi = hexval(hex[2 * b]), lo = hexval(hex[2 * b + 1]);
        if (hi < 0 || lo < 0) return false;
        out[b] = static_cast<uint8_t>(hi * 16 + lo);
    }
    return true;
}

bool pointer_like(uint64_t p) { return p >= 0x10000ull && (p >> 47) == 0; }

uint32_t hash_at(std::string_view j, const char* key)
{
    const std::string k = std::string("\"") + key + "\"";
    size_t at = j.find(k);
    at = at == std::string_view::npos ? at : j.find('"', at + k.size());
    const size_t q = at == std::string_view::npos ? at : j.find('"', at + 1);
    uint8_t b[4];
    if (q == std::string_view::npos || !parse_hex(j.substr(at + 1, q - at - 1), b, 4)) return 0;
    return (uint32_t(b[0]) << 24) | (uint32_t(b[1]) << 16) | (uint32_t(b[2]) << 8) | b[3];
}

double num_at(std::string_view j, const char* key, bool* ok)
{
    const std::string k = std::string("\"") + key + "\":";
    const size_t at = j.find(k);
    if (at == std::string_view::npos) { *ok = false; return 0; }
    const std::string s(j.substr(at + k.size(), 32));
    char* end = nullptr;
    const double v = std::strtod(s.c_str(), &end);
    if (end == s.c_str()) *ok = false;
    return v;
}

int create_guarded(CreateRequest* r, int32_t* status)
{
    alignas(16) uintptr_t callbacks[12]{};
    __try {
        return int(g_create(r, callbacks, status));
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_create = nullptr;
        return -2;
    }
}

// rgvi.create.preset {"preset":"XXXXXXXX","x":..,"y":..,"z":..,"h":radians}: a car built from a preset as the game
// builds the ones it spawns (its kit's model must be loaded). Out: rgvi.create.done {"result":1|0|-1,"status":n}:
// 1 taken (it appears on a later tick, near the spot), 0 busy (again later), -1 refused or unavailable.
void VISE_CALL on_create(void*, vise_str_view_t, vise_str_view_t payload)
{
    resolve();
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    bool ok = true;
    const uint32_t preset = hash_at(j, "preset");
    const double x = num_at(j, "x", &ok), y = num_at(j, "y", &ok), z = num_at(j, "z", &ok), h = num_at(j, "h", &ok);
    int result = -1;
    int32_t status = 0;
    int id = -1;
    if (g_create && preset && ok) {
        CreateRequest r;
        r.model = preset;
        r.pos[0] = float(x); r.pos[1] = float(y); r.pos[2] = float(z);
        r.heading = float(h);
        r.flags[0x3A - 0x38] = 1;
        r.flags[0x45 - 0x38] = 1;
        r.flags[0x46 - 0x38] = 1;
        r.mods = r.inline_mods;
        id = create_guarded(&r, &status);
        if (status == 5 && id != -1) result = 1;
        else if (status == 1 && id == -1) result = 0;
    }
    char line[160];
    std::snprintf(line, sizeof line, "rgvi-loadout: create from preset %08X: result %d (status %d, id %d)%s", preset, result,
                  int(status), id, g_create ? "" : " (the create isn't available)");
    log(line);
    std::snprintf(line, sizeof line, "{\"result\":%d,\"status\":%d,\"preset\":\"%08X\"}", result, int(status), preset);
    g_api.emit_event("rgvi.create.done", line, VISE_EVENT_EMIT_DEFERRED);
}

// -1 unavailable, 0 the car hasn't got it, 1 taken off
int untag(const uint8_t handle[16], uint32_t tag, bool put_on)
{
    if (!g_entity || !g_vehcomp || !g_tagindex) return -1;
    __try {
        auto* e = static_cast<uint8_t*>(g_entity(handle));
        if (!e || e[0x30] != kVehicleType) return -1;
        const uint64_t comp = g_vehcomp(*reinterpret_cast<uint32_t*>(e + 0x9C));
        const uint64_t reg = *reinterpret_cast<const uint64_t*>(g_base + kTagRegistryRva);
        if (!pointer_like(comp) || !pointer_like(reg)) return -1;
        const uint64_t a = *reinterpret_cast<const uint64_t*>(reg + 0x10);
        if (!pointer_like(a)) return -1;
        const uint64_t idx = g_tagindex(*reinterpret_cast<const uint32_t*>(a + 0x14), *reinterpret_cast<const uint64_t*>(a + 0x18),
                                        *reinterpret_cast<const uint32_t*>(reg + 0x3C), tag);
        const uint32_t i = uint32_t(idx);
        if (i == 0xFFFFFFFFu || i > 4096) return 0;
        auto* word = reinterpret_cast<uint32_t*>(comp + 0x680 + (i >> 5) * 4);
        const uint32_t bit = 1u << (i & 31);
        if (put_on) {
            if (*word & bit) return 0;
            *word |= bit;
            return 1;
        }
        if (!(*word & bit)) return 0;
        *word &= ~bit;
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_vehcomp = nullptr;
        return -1;
    }
}

uint32_t read_u32(uint64_t base, uint32_t off)
{
    if (!base) return 0;
    __try {
        return *reinterpret_cast<const uint32_t*>(base + off);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

// -1 unavailable, 0 not a vehicle, 1 asked the game to remove it
// The removal's own check, read out (0x141D291E0): the entity's extension list (+0x10) gives the script-owner
// extension (the id at the rip-relative load at +0x11); its owner (vtable +0x38 on ext+8) must equal the running
// script's handler (0x140A54D90). With no owner extension at all the game removes nothing, silently: the preset
// create leaves its cars that way (1.9.0). Those, and only those, go through the two steps the routine runs once its
// check passes (0x140B82DB0, then 0x1409EA7E0): no script holds them, so none is left with a stale reference.
using ExtFindFn = void*(void*, int);
using CurFn = void*();
using StepFn = void(void*);
using Step2Fn = void(void*, uint8_t);
int remove_car(const uint8_t handle[16])
{
    if (!g_entity || !g_remove) return -1;
    const auto r = reinterpret_cast<const uint8_t*>(g_remove);
    const auto rel = [&](int at) { return r + at + 4 + *reinterpret_cast<const int32_t*>(r + at); };
    // 8b 15 at +0x11, <rel> at +0x13: the owner extension id; e8 <rel> at +0x1B / +0x36 / +0x43 / +0x55: find, cur, step1, step2
    if (r[0x11] != 0x8B || r[0x12] != 0x15 || r[0x1A] != 0xE8 || r[0x35] != 0xE8 || r[0x42] != 0xE8 || r[0x54] != 0xE9)
        return -1;
    const int ext_id = *reinterpret_cast<const int32_t*>(rel(0x13));
    auto* find = reinterpret_cast<ExtFindFn*>(const_cast<uint8_t*>(rel(0x1B)));
    auto* cur_fn = reinterpret_cast<CurFn*>(const_cast<uint8_t*>(rel(0x36)));
    auto* step1 = reinterpret_cast<StepFn*>(const_cast<uint8_t*>(rel(0x43)));
    auto* step2 = reinterpret_cast<Step2Fn*>(const_cast<uint8_t*>(rel(0x55)));
    char line[200];
    __try {
        auto* e = static_cast<uint8_t*>(g_entity(handle));
        if (!e || e[0x30] != kVehicleType) return 0;
        void* ext = find(e + 0x10, ext_id);
        void* owner = nullptr;
        if (ext) {
            auto* obj = static_cast<uint8_t*>(ext) + 8;
            auto fn = reinterpret_cast<void* (*)(void*)>((*reinterpret_cast<void***>(obj))[0x38 / 8]);
            owner = fn(obj);
        }
        void* cur = cur_fn();
        std::snprintf(line, sizeof line, "rgvi-loadout: delete: owner extension %s, owner %p, running script %p", ext ? "yes" : "none", owner, cur);
        log(line);
        if (ext && owner == cur) { g_remove(e, 0); return 1; }
        if (!ext) { step1(e); step2(e, 0); return 2; }
        return 3;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_remove = nullptr;
        return -1;
    }
}

// rgvi.delete {"car":"<32 hex>"}: a car this plugin had the game build (only those: the game removes only what the
// asker owns) -> rgvi.deleted {"car":"..","result":1|0|-1}. Never the car the player is in: the caller checks.
void VISE_CALL on_delete(void*, vise_str_view_t, vise_str_view_t payload)
{
    resolve();
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    uint8_t handle[16]{};
    size_t at = j.find("\"car\"");
    at = at == std::string_view::npos ? at : j.find('"', at + 5);
    const size_t q = at == std::string_view::npos ? at : j.find('"', at + 1);
    int result = -1;
    std::string car;
    if (q != std::string_view::npos && parse_hex(j.substr(at + 1, q - at - 1), handle, 16)) {
        car = std::string(j.substr(at + 1, q - at - 1));
        result = remove_car(handle);
    }
    char line[160];
    std::snprintf(line, sizeof line, "rgvi-loadout: delete: %s", result == 1 ? "asked the game" : result == 2 ? "removed (nobody held it)" : result == 3 ? "another script holds it: left" : result == 0 ? "not a vehicle" : "unavailable");
    log(line);
    std::snprintf(line, sizeof line, "{\"car\":\"%s\",\"result\":%d}", car.c_str(), result);
    g_api.emit_event("rgvi.deleted", line, VISE_EVENT_EMIT_DEFERRED);
}

// rgvi.car.preset {"car":"<32 hex>"} -> rgvi.car.preset.done {"car":"<32 hex>","preset":"XXXXXXXX"}: the preset the car
// was last built with, as the game keeps it (the mod component's +0x2E4, which the preset apply fn 0x143815BE0
// compares and sets); 00000000 when none or unknown (1.7.0)
void VISE_CALL on_car_preset(void*, vise_str_view_t, vise_str_view_t payload)
{
    resolve();
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    uint8_t handle[16]{};
    size_t at = j.find("\"car\"");
    at = at == std::string_view::npos ? at : j.find('"', at + 5);
    const size_t q = at == std::string_view::npos ? at : j.find('"', at + 1);
    uint32_t preset = 0;
    std::string car;
    if (q != std::string_view::npos && parse_hex(j.substr(at + 1, q - at - 1), handle, 16) && g_parts) {
        car = std::string(j.substr(at + 1, q - at - 1));
        preset = read_u32(mod_component(handle), 0x2E4);
    }
    char line[160];
    std::snprintf(line, sizeof line, "{\"car\":\"%s\",\"preset\":\"%08X\"}", car.c_str(), preset);
    g_api.emit_event("rgvi.car.preset.done", line, VISE_EVENT_EMIT_DEFERRED);
}

// fn 0x14034B9A0: the prop-set component of an ECS id (entity +0x9C), or null.
bool cargo_again(const uint8_t handle[16])
{
    if (!g_entity || !g_vehcomp || !g_props) return false;
    __try {
        auto* e = static_cast<uint8_t*>(g_entity(handle));
        if (!e || e[0x30] != kVehicleType) return false;
        const uint32_t id = *reinterpret_cast<uint32_t*>(e + 0x9C);
        const uint64_t props = g_props(id), comp = g_vehcomp(id);
        if (!pointer_like(props) || !pointer_like(comp)) return false;
        auto* flags = reinterpret_cast<uint8_t*>(props + 0x4A9);
        if (!(*flags & 0x80)) return false;
        *flags &= 0x7F;
        *reinterpret_cast<uint8_t*>(comp + 0x5F2) = 0;
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_props = nullptr;
        return false;
    }
}

// rgvi.cargo {"car":"<32 hex>"}: sent every frame while a vehicle is in Rafi's shop; only a change is logged
void VISE_CALL on_cargo(void*, vise_str_view_t, vise_str_view_t payload)
{
    resolve();
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    uint8_t handle[16]{};
    size_t at = j.find("\"car\"");
    at = at == std::string_view::npos ? at : j.find('"', at + 5);
    const size_t q = at == std::string_view::npos ? at : j.find('"', at + 1);
    if (q != std::string_view::npos && parse_hex(j.substr(at + 1, q - at - 1), handle, 16) && cargo_again(handle))
        log("rgvi-loadout: the game had stopped this vehicle's loose cargo; it's on again");
}

// rgvi.untag {"car":"<32 hex>","tag":"XXXXXXXX","on":false|true} -> rgvi.untagged {"result":1|0|-1}: the tag taken
// off, or with "on":true put back (only for the moment the player gets in: what else reads the tag, sirens clearing
// traffic perhaps, isn't known)
void VISE_CALL on_untag(void*, vise_str_view_t, vise_str_view_t payload)
{
    resolve();
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    uint8_t handle[16]{};
    size_t at = j.find("\"car\"");
    at = at == std::string_view::npos ? at : j.find('"', at + 5);
    const size_t q = at == std::string_view::npos ? at : j.find('"', at + 1);
    const uint32_t tag = hash_at(j, "tag");
    int result = -1;
    const bool on = j.find("\"on\":true") != std::string_view::npos;
    if (q != std::string_view::npos && tag && parse_hex(j.substr(at + 1, q - at - 1), handle, 16)) result = untag(handle, tag, on);
    char line[96];
    std::snprintf(line, sizeof line, "rgvi-loadout: tag %08X: %s", tag,
                  result == 1 ? (on ? "put back" : "taken off") : result == 0 ? (on ? "already on" : "not on it") : "unavailable");
    log(line);
    std::snprintf(line, sizeof line, "{\"result\":%d,\"tag\":\"%08X\"}", result, tag);
    g_api.emit_event("rgvi.untagged", line, VISE_EVENT_EMIT_DEFERRED);
}

// License plate text (2.7.0, docs/research/custom-plates.md): what the game's own reset (fn 0x143D45840) does, with our text in place of
// a random one. Mod component +0x508: 8 characters; +0x510 bit 0: build the plate again. Plate data: font +0x88, text +0x90 (a 16-byte string).
struct Known { uint64_t rva; uint8_t n; uint8_t bytes[27]; };
constexpr Known kPlateFns[] = {
    {0x04EC8C40, 27, {0x89, 0xC8, 0x25, 0x00, 0x00, 0x3E, 0x00, 0x3D, 0x00, 0x00, 0x04, 0x00, 0x75, 0x3A,
                      0x81, 0xE1, 0xFF, 0xFF, 0x01, 0x00, 0x0F, 0xAF, 0x0D, 0x89, 0x53, 0xCF, 0x05}}, // its component with the owner at +8
    {0x0037D880, 16, {0x48, 0x83, 0xE1, 0xF0, 0x48, 0x8B, 0x41, 0x28, 0x48, 0x85, 0xC0, 0x74, 0x12, 0x8B, 0x88, 0x54}}, // plate data
    {0x0047EB00, 16, {0x56, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x89, 0xCE, 0x48, 0x39, 0xD1, 0x74, 0x65, 0x44, 0x0F, 0xB6}}, // string assign
    {0x014F3860, 16, {0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0x90, 0x00, 0x00, 0x00, 0x48, 0xC7, 0x44, 0x24, 0x28, 0x04}}, // make what's drawn
    {0x03D3B2B0, 16, {0x48, 0x83, 0xE1, 0xF0, 0x48, 0x8B, 0x41, 0x28, 0x48, 0x85, 0xC0, 0x74, 0x15, 0x49, 0x89, 0xD0}}, // hand it to the model
    {0x012941F0, 16, {0x48, 0x8B, 0x81, 0x88, 0x00, 0x00, 0x00, 0x48, 0x8D, 0x91, 0x80, 0x00, 0x00, 0x00, 0x48, 0x89}}, // the text as drawn
};
struct alignas(16) GameString { char text[15]; uint8_t size; }; // up to 14 characters sit in it; size: 0x80 | length
static_assert(sizeof(GameString) == 16);
int g_plates = -1; // -1 not looked at yet

template <class F> F* plate_fn(int i) { return reinterpret_cast<F*>(g_base + kPlateFns[i].rva); }

bool plates_ok()
{
    if (g_plates < 0 && g_base) {
        g_plates = g_parts && g_entity ? 1 : 0;
        for (const auto& f : kPlateFns)
            if (!matches(g_base + f.rva, f.bytes, f.n)) g_plates = 0;
        if (!g_plates) g_api.log(VISE_LOG_WARN, "rgvi-loadout: the game's plate functions aren't where this build expects them; no plate texts");
    }
    return g_plates == 1;
}

// The vehicle's mod component, plate data and owner. False: not a vehicle, or it has no component. pd stays null when it has no plate.
bool plate_of(const uint8_t handle[16], uint8_t*& mods, void*& owner, uint8_t*& pd)
{
    auto* e = static_cast<uint8_t*>(g_entity(handle));
    if (!e || e[0x30] != kVehicleType) return false;
    const uint32_t ecs = *reinterpret_cast<uint32_t*>(e + 0x9C);
    mods = reinterpret_cast<uint8_t*>(g_mods(ecs));
    if (!mods) return false;
    auto* c = plate_fn<uint8_t*(uint32_t)>(0)(ecs);
    owner = c ? *reinterpret_cast<void**>(c + 8) : nullptr;
    pd = owner ? plate_fn<uint8_t*(void*)>(1)(owner) : nullptr;
    if (pd && !*reinterpret_cast<void**>(pd + 0x88)) pd = nullptr;
    return true;
}

int set_plate(const uint8_t handle[16], const char text[8])
{
    __try {
        uint8_t *mods = nullptr, *pd = nullptr;
        void* owner = nullptr;
        if (!plate_of(handle, mods, owner, pd)) return -1;
        std::memcpy(mods + 0x508, text, 8);
        if (pd) {
            GameString s{};
            std::memcpy(s.text, text, 8);
            s.size = 0x80 | 8;
            plate_fn<void*(void*, const void*)>(2)(pd + 0x90, &s);
            plate_fn<void(void*, uint32_t)>(3)(pd, 0);
            plate_fn<void(void*, void*)>(4)(owner, pd);
        }
        mods[0x510] |= 1;
        return pd ? 1 : 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_plates = 0;
        return -1;
    }
}

bool get_plate(const uint8_t handle[16], char shown[9], char kept[9])
{
    __try {
        uint8_t *mods = nullptr, *pd = nullptr;
        void* owner = nullptr;
        if (!plate_of(handle, mods, owner, pd)) return false;
        std::memcpy(kept, mods + 0x508, 8);
        const char* now = pd ? plate_fn<const char*(void*)>(5)(pd) : nullptr;
        for (int i = 0; now && i < 8 && now[i]; ++i) shown[i] = now[i];
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_plates = 0;
        return false;
    }
}

// The text after "key", as it is (no escapes: what's looked for has none)
std::string_view text_at(std::string_view j, const char* key)
{
    const std::string k = std::string("\"") + key + "\"";
    size_t at = j.find(k);
    at = at == std::string_view::npos ? at : j.find('"', at + k.size());
    const size_t q = at == std::string_view::npos ? at : j.find('"', at + 1);
    return q == std::string_view::npos ? std::string_view{} : j.substr(at + 1, q - at - 1);
}

bool plate_char(char c) { return c == ' ' || (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z'); }

void VISE_CALL on_plate(void*, vise_str_view_t, vise_str_view_t payload)
{
    resolve();
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    const std::string_view car = text_at(j, "car"), text = text_at(j, "text");
    uint8_t handle[16]{};
    char padded[8];
    std::memset(padded, ' ', sizeof padded); // shorter, the game fills it up with random ones
    bool ok = !text.empty() && text.size() <= 8 && text.find_first_not_of(' ') != std::string_view::npos;
    for (size_t i = 0; ok && i < text.size(); ++i) {
        ok = plate_char(text[i]); // a symbol goes through a division its font may not allow for
        padded[i] = text[i];
    }
    if (!parse_hex(car, handle, 16)) return;
    const int result = ok && plates_ok() ? set_plate(handle, padded) : -1;
    g_api.emit_event("rgvi.plate.done", "{\"car\":\"" + std::string(car) + "\",\"result\":" + std::to_string(result) + "}", VISE_EVENT_EMIT_DEFERRED);
}

void VISE_CALL on_plate_ask(void*, vise_str_view_t, vise_str_view_t payload)
{
    resolve();
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    const std::string_view car = text_at(j, "car");
    uint8_t handle[16]{};
    char shown[9]{}, kept[9]{};
    if (!parse_hex(car, handle, 16) || !plates_ok() || !get_plate(handle, shown, kept)) return;
    for (char* s : {shown, kept})
        for (int i = 0; i < 8; ++i)
            if (s[i] && !plate_char(s[i])) s[i] = '?';
    g_api.emit_event("rgvi.plate.text", "{\"car\":\"" + std::string(car) + "\",\"shown\":\"" + shown + "\",\"kept\":\"" + kept + "\"}",
                     VISE_EVENT_EMIT_DEFERRED);
}

uint64_t story_id()
{
    if (!g_story) return 0;
    __try {
        return g_story();
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_story = nullptr;
        return 0;
    }
}

void VISE_CALL on_story(void*, vise_str_view_t, vise_str_view_t)
{
    resolve();
    char line[48];
    std::snprintf(line, sizeof line, "{\"id\":\"%016llX\"}", static_cast<unsigned long long>(story_id()));
    g_api.emit_event("rgvi.story", line, VISE_EVENT_EMIT_DEFERRED);
}

bool matches(uintptr_t at, const uint8_t* bytes, size_t n)
{
    __try {
        return std::memcmp(reinterpret_cast<const void*>(at), bytes, n) == 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    const vise::Host api(host);
    if (const auto st = api.check(); st != VISE_OK) return st;
    if (const auto st = vise::fill_info(info, "rgvi-loadout", kVersion, "Real Garages VI: trunk Loadout on Sunshine cars");
        st != VISE_OK)
        return st;
    g_api = api;
    if (!api.has_events()) {
        api.log(VISE_LOG_WARN, "rgvi-loadout: this VISE has no events; Loadout on Sunshine cars is off");
        return VISE_OK;
    }
    vise_handle_t h{};
    resolve();
    if (g_on && api.has_hooks() && matches(g_base + kEntryOfTypeRva, kEntryOfTypeStart, sizeof kEntryOfTypeStart) &&
        api.register_hook(kModelAllowsRva, &on_model_allows, &g_allows, &h, kModelAllowsStart) == VISE_OK) {
        g_entry = reinterpret_cast<EntryOfTypeFn*>(g_base + kEntryOfTypeRva);
        g_trunks = true;
        if (matches(g_base + kModelInfoRva, kModelInfoStart, sizeof kModelInfoStart)) {
            g_model_info = reinterpret_cast<ModelInfoFn*>(g_base + kModelInfoRva);
            api.register_tick(&on_tick, nullptr, &h);
        } else {
            api.log(VISE_LOG_WARN, "rgvi-loadout: the game's model lookup isn't where this build expects it; trunk sizes "
                                   "left alone");
        }
    } else {
        api.log(VISE_LOG_WARN, "rgvi-loadout: the game's trunk check isn't where this build expects it; vehicles "
                               "without a trunk stay that way");
    }
    if (api.has_hooks() && api.register_hook(kStoreStateRva, &on_store_state, &g_store, &h, kStoreStateStart) == VISE_OK) {
        g_keeps = true;
    } else {
        api.log(VISE_LOG_WARN, "rgvi-loadout: the game's vehicle store isn't where this build expects it; it may put copies "
                               "of your last vehicle back");
    }
    if (!g_on || !api.has_hooks() || api.register_hook(kIsBikeRva, &on_is_bike, &g_is_bike, &h, kIsBikeStart) != VISE_OK ||
        api.register_hook(kStoredEntityRva, &on_stored, &g_stored, &h, kStoredEntityStart) != VISE_OK) {
        api.log(VISE_LOG_WARN, "rgvi-loadout: the Loadout wheel's questions aren't where this build expects them; motorcycles "
                               "only swap guns");
    }
    if (g_base && matches(g_base + kPartFindRva, kPartFindStart, sizeof kPartFindStart) &&
        api.register_tick(&on_tail_tick, nullptr, &h) == VISE_OK) {
        g_tail_ok = true;
        g_doors_ok = api.register_tick(&on_doors_tick, nullptr, &h) == VISE_OK;
    } else {
        api.log(VISE_LOG_WARN, "rgvi-loadout: the game's list of parts isn't where this build expects it; No Plate Holder leaves "
                               "the bracket on, and door paint some rear doors");
    }
    api.subscribe_event("rgvi.loadout", &on_cars, nullptr, &h);
    api.subscribe_event("rgvi.own", &on_own, nullptr, &h);
    api.subscribe_event("rgvi.loadout.hello", &on_hello, nullptr, &h);
    api.subscribe_event("rgvi.create.preset", &on_create, nullptr, &h);
    api.subscribe_event("rgvi.cargo", &on_cargo, nullptr, &h);
    api.subscribe_event("rgvi.untag", &on_untag, nullptr, &h);
    api.subscribe_event("rgvi.car.preset", &on_car_preset, nullptr, &h);
    api.subscribe_event("rgvi.delete", &on_delete, nullptr, &h);
    api.subscribe_event("rgvi.plate", &on_plate, nullptr, &h);
    api.subscribe_event("rgvi.plate.ask", &on_plate_ask, nullptr, &h);
    api.subscribe_event("rgvi.story.ask", &on_story, nullptr, &h);
    g_items = api.has_natives() && api.register_tick(&on_item_tick, nullptr, &h) == VISE_OK && api.subscribe_event("rgvi.item.add", &on_item_add, nullptr, &h) == VISE_OK;
    on_hello(nullptr, {}, {});
    api.log(VISE_LOG_INFO, (std::string("rgvi-loadout ") + kVersion + " loaded").c_str());
    return VISE_OK;
}
