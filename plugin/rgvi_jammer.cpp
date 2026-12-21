// rgvi-jammer: Rafi's tracker jammer for Real Garages VI (a VISE plugin, game build 1.0.2.1).
//
// How the game jams a tracker at Randy's (docs/research/tracker-jammer.md): twice a second it asks, for each car with
// a tracker, "is this car inside a map zone of type 77?" (fn 0x145289370, called from 0x14301d550). Yes sets the
// "jammed" bit (0x40) on the car's theft record: the tracker icon goes flat grey and the tracker can't call it in.
// Type-77 zones come with the map, and no native makes one. This plugin answers yes for the zones the Real Garages
// script names (Rafi's), and leaves every other answer to the game.
//
// Events (VISE event bus, JSON payloads):
//   rgvi.jammer        in   {"on":true,"x":..,"y":..,"z":..,"r":..}  jam type-77 asks within r m of (x,y,z);
//                           an optional second point "ix","iy","iz" (the garage inside). {"on":false} stops.
//                           A zone not renewed for 5 s is dropped, so a stopped script can't leave it on.
//   rgvi.jammer.hello  in   any: answered with rgvi.jammer.ready
//   rgvi.jammer.ready  out  {"version":".."}
//   rgvi.jammer.state  out  {"jammed":true|false}: the game asked about a car in the zone (and got yes) within 1.5 s
#include <vise.hpp>

#include <windows.h>

#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <string_view>

namespace {

constexpr const char* kVersion = "1.0.0";
constexpr uint64_t kAreaTypeQueryRva = 0x05289370; // bool (const float4* pos, int type)
constexpr int kJamAreaType = 0x4D;
// sub rsp,38 / vmovaps xmm0,[rcx] / lea rcx,[rsp+20] / vmovaps [rcx],xmm0 / call +1A / test rax,rax / setne al
constexpr uint8_t kAreaTypeQueryStart[] = {0x48, 0x83, 0xEC, 0x38, 0xC5, 0xF8, 0x28, 0x01, 0x48, 0x8D, 0x4C, 0x24,
                                           0x20, 0xC5, 0xF8, 0x29, 0x01, 0xE8, 0x1A, 0x00, 0x00, 0x00, 0x48, 0x85,
                                           0xC0, 0x0F, 0x95, 0xC0};

vise::Host g_api(nullptr);
using AreaQueryFn = bool(const float* pos, int type);
AreaQueryFn* g_original = nullptr;

// The zone, written on the script thread and read by game threads: each field is atomic, and g_on is set last.
std::atomic<bool> g_on{false};
std::atomic<float> g_x{0}, g_y{0}, g_z{0}, g_r{0};
std::atomic<bool> g_has_inside{false};
std::atomic<float> g_ix{0}, g_iy{0}, g_iz{0};
std::atomic<ULONGLONG> g_renewed{0};
std::atomic<ULONGLONG> g_last_jam{0};

bool within(const float* p, float x, float y, float z, float r)
{
    const float dx = p[0] - x, dy = p[1] - y, dz = p[2] - z;
    return dx * dx + dy * dy + dz * dz <= r * r;
}

bool on_area_query(const float* pos, int type)
{
    const bool game = g_original(pos, type);
    if (game || type != kJamAreaType || !g_on.load(std::memory_order_acquire) || !pos) return game;
    const float r = g_r.load(std::memory_order_relaxed);
    bool in = within(pos, g_x.load(std::memory_order_relaxed), g_y.load(std::memory_order_relaxed),
                     g_z.load(std::memory_order_relaxed), r);
    if (!in && g_has_inside.load(std::memory_order_relaxed))
        in = within(pos, g_ix.load(std::memory_order_relaxed), g_iy.load(std::memory_order_relaxed),
                    g_iz.load(std::memory_order_relaxed), r);
    if (!in) return false;
    g_last_jam.store(GetTickCount64(), std::memory_order_relaxed);
    return true;
}

// The few fields of a flat JSON object this plugin reads.
bool json_number(std::string_view j, const char* key, float& out)
{
    const std::string k = std::string("\"") + key + "\"";
    const size_t at = j.find(k);
    if (at == std::string_view::npos) return false;
    size_t i = j.find(':', at + k.size());
    if (i == std::string_view::npos) return false;
    ++i;
    while (i < j.size() && (j[i] == ' ' || j[i] == '\t')) ++i;
    const std::string rest(j.substr(i, 40));
    char* end = nullptr;
    const double v = std::strtod(rest.c_str(), &end);
    if (end == rest.c_str() || !std::isfinite(v)) return false;
    out = static_cast<float>(v);
    return true;
}

bool json_true(std::string_view j, const char* key)
{
    const std::string k = std::string("\"") + key + "\"";
    const size_t at = j.find(k);
    if (at == std::string_view::npos) return false;
    size_t i = j.find(':', at + k.size());
    if (i == std::string_view::npos) return false;
    ++i;
    while (i < j.size() && (j[i] == ' ' || j[i] == '\t')) ++i;
    return j.substr(i, 4) == "true";
}

void log(const char* text) { g_api.log(VISE_LOG_INFO, text); }

void VISE_CALL on_zone(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string_view j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    if (!json_true(j, "on")) {
        if (g_on.exchange(false)) log("rgvi-jammer: zone off");
        return;
    }
    float x = 0, y = 0, z = 0, r = 0;
    if (!json_number(j, "x", x) || !json_number(j, "y", y) || !json_number(j, "z", z) || !json_number(j, "r", r) ||
        r <= 0 || r > 2000) {
        log("rgvi-jammer: zone ignored (needs x, y, z and r up to 2000)");
        return;
    }
    float ix = 0, iy = 0, iz = 0;
    const bool inside = json_number(j, "ix", ix) && json_number(j, "iy", iy) && json_number(j, "iz", iz);
    g_x = x; g_y = y; g_z = z; g_r = r;
    g_ix = ix; g_iy = iy; g_iz = iz;
    g_has_inside = inside;
    g_renewed = GetTickCount64();
    if (!g_on.exchange(true, std::memory_order_release)) {
        char line[160];
        std::snprintf(line, sizeof line, "rgvi-jammer: zone on, %.0f m around %.1f %.1f %.1f%s", r, x, y, z,
                      inside ? " and the garage inside" : "");
        log(line);
    }
}

void VISE_CALL on_hello(void*, vise_str_view_t, vise_str_view_t)
{
    g_api.emit_event("rgvi.jammer.ready", std::string("{\"version\":\"") + kVersion + "\"}",
                     VISE_EVENT_EMIT_DEFERRED);
}

void VISE_CALL on_tick(void*, double)
{
    const ULONGLONG now = GetTickCount64();
    if (g_on.load() && now - g_renewed.load() > 5000) {
        g_on = false;
        log("rgvi-jammer: zone dropped (not renewed for 5 s)");
    }
    static bool jammed = false;
    const ULONGLONG last = g_last_jam.load(std::memory_order_relaxed);
    const bool now_jammed = last && now - last < 1500;
    if (now_jammed != jammed) {
        jammed = now_jammed;
        g_api.emit_event("rgvi.jammer.state", jammed ? "{\"jammed\":true}" : "{\"jammed\":false}");
        log(jammed ? "rgvi-jammer: jamming a tracker" : "rgvi-jammer: no tracker jammed");
    }
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    const vise::Host api(host);
    if (const auto st = api.check(); st != VISE_OK) return st;
    if (const auto st = vise::fill_info(info, "rgvi-jammer", kVersion, "Real Garages VI: Rafi's tracker jammer");
        st != VISE_OK)
        return st;
    g_api = api;
    if (!api.has_hooks() || !api.has_events()) {
        api.log(VISE_LOG_WARN, "rgvi-jammer: this VISE has no hooks or events; Rafi's jammer is off");
        return VISE_OK;
    }
    vise_handle_t hook{};
    if (const auto st = api.register_hook(kAreaTypeQueryRva, &on_area_query, &g_original, &hook, kAreaTypeQueryStart);
        st != VISE_OK) {
        api.log(VISE_LOG_WARN, "rgvi-jammer: the game's zone check isn't where this build expects it (another game "
                               "version?); Rafi's jammer is off");
        return VISE_OK;
    }
    vise_handle_t h{};
    api.subscribe_event("rgvi.jammer", &on_zone, nullptr, &h);
    api.subscribe_event("rgvi.jammer.hello", &on_hello, nullptr, &h);
    api.register_tick(&on_tick, nullptr, &h);
    on_hello(nullptr, {}, {});
    api.log(VISE_LOG_INFO, "rgvi-jammer 1.0.0 loaded: hooked the game's zone check");
    return VISE_OK;
}
