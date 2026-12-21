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
//   rgvi.loadout        in   {"cars":["<32 hex>",..],"bikes":["<32 hex>",..]}: script handles (16 bytes each, as hex)
//                            of Sunshine vehicles. Cars get all three bits, bikes the Loadout and swap bits (no crate).
//   rgvi.loadout.hello  in   any: answered with rgvi.loadout.ready
//   rgvi.loadout.ready  out  {"version":"..","on":true|false}
#include <vise.hpp>

#include <windows.h>

#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <string_view>

namespace {

constexpr const char* kVersion = "1.0.0";

// fn 0x1407BA630: entity from a script handle (16 bytes), or null; checks the entity class itself.
constexpr uint64_t kEntityFromHandleRva = 0x007BA630;
constexpr uint8_t kEntityFromHandleStart[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x96, 0xCC, 0xC7, 0xFF,
                                              0x48, 0x85, 0xC0, 0x74, 0x1E, 0x48, 0x89, 0xC6, 0x48, 0x8B,
                                              0x00, 0xBA, 0xF1, 0xD2, 0x1D, 0x29};
// fn 0x144EB3780: the CVehicleLockComponent of an entity (by its ECS id at entity +0x9C), or null.
constexpr uint64_t kLockComponentRva = 0x04EB3780;
constexpr uint8_t kLockComponentStart[] = {0xB8, 0x11, 0x05, 0x00, 0x00, 0x48, 0x8D, 0x15, 0x24, 0xBC, 0xD0, 0x05,
                                           0xC4, 0xE2, 0x78, 0xF7, 0xC1, 0x4C, 0x69, 0xC0, 0x38, 0x02, 0x00, 0x00};

constexpr uint32_t kLoadoutBit = 0x20000; // word +0x14
constexpr uint32_t kSwapBit = 0x2000;     // word +0x18
constexpr uint32_t kCrateBit = 0x8;       // word +0x18
constexpr uint8_t kVehicleType = 2;       // entity +0x30

using EntityFromHandleFn = void*(const void* handle16);
using LockComponentFn = uint8_t*(uint32_t ecs);

vise::Host g_api(nullptr);
EntityFromHandleFn* g_entity = nullptr;
LockComponentFn* g_lock = nullptr;
bool g_on = false;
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

// Sets the bits on one vehicle; returns whether it was a vehicle with the component.
bool apply(const uint8_t handle[16], bool bike)
{
    auto* e = static_cast<uint8_t*>(g_entity(handle));
    if (!e || e[0x30] != kVehicleType) return false;
    uint8_t* lock = g_lock(*reinterpret_cast<uint32_t*>(e + 0x9C));
    if (!lock) return false;
    auto* w14 = reinterpret_cast<volatile uint32_t*>(lock + 0x14);
    auto* w18 = reinterpret_cast<volatile uint32_t*>(lock + 0x18);
    const uint32_t want18 = bike ? kSwapBit : (kSwapBit | kCrateBit);
    if ((*w14 & kLoadoutBit) != kLoadoutBit) *w14 = *w14 | kLoadoutBit;
    if ((*w18 & want18) != want18) *w18 = *w18 | want18;
    return true;
}

// Each 32-hex-digit string in the array after "key".
int apply_list(std::string_view j, const char* key, bool bike)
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
        if (ok && apply(h, bike)) ++n;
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
        log("rgvi-loadout 1.0.0: Sunshine cars get the trunk Loadout");
    } else {
        g_api.log(VISE_LOG_WARN, "rgvi-loadout: the game's vehicle records aren't where this build expects them "
                                 "(another game version?); Loadout on Sunshine cars is off");
    }
}

void VISE_CALL on_cars(void*, vise_str_view_t, vise_str_view_t payload)
{
    resolve();
    if (!g_on) return;
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    const int n = apply_list(j, "cars", false) + apply_list(j, "bikes", true);
    if (n != g_last_count) {
        g_last_count = n;
        char line[96];
        std::snprintf(line, sizeof line, "rgvi-loadout: Loadout on %d Sunshine vehicle(s)", n);
        log(line);
    }
}

void VISE_CALL on_hello(void*, vise_str_view_t, vise_str_view_t)
{
    resolve();
    g_api.emit_event("rgvi.loadout.ready",
                     std::string("{\"version\":\"") + kVersion + "\",\"on\":" + (g_on ? "true" : "false") + "}",
                     VISE_EVENT_EMIT_DEFERRED);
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
    api.subscribe_event("rgvi.loadout", &on_cars, nullptr, &h);
    api.subscribe_event("rgvi.loadout.hello", &on_hello, nullptr, &h);
    on_hello(nullptr, {}, {});
    api.log(VISE_LOG_INFO, "rgvi-loadout 1.0.0 loaded");
    return VISE_OK;
}
