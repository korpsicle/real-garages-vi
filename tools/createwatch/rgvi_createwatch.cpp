// rgvi-createwatch: a dev-only VISE plugin that logs the calls the game's scripts (and mods) make to store, rebuild and
// make vehicles, to see what puts a copy of your last vehicle back. It only listens, through VISE's own native tracer
// with an allow list: no hooks of its own (1.x stood in the game's create queue; both times it was in, the game crashed).
// Never part of a release.   traces\vehicle-calls.log, next to the game's plugins folder
#define _CRT_SECURE_NO_WARNINGS
#include <vise.hpp>
#include <vise/native_tracer.hpp>
#include <vise/core_runtime.h>

#include <windows.h>
#include <algorithm>
#include <cstdio>
#include <string>
#include <vector>

namespace {

const vise_host_api_v1* g_host = nullptr;
vise_native_tracer_api_v1 g_tracer{};
FILE* g_file = nullptr;
uint64_t g_seen = 0;
uint32_t g_lines = 0;
double g_wait = 0;

struct Call { uint64_t hash; const char* name; };
constexpr Call kCalls[] = {
    {0xE964952958DEF7B3, "CREATE_VEHICLE_FROM_SETUP_ASYNC"},
    {0xBAE974AEF471004C, "create task (0x144465AD0)"},
    {0x22F74E670A7452D6, "STORE_VEHICLE_STATE"},
    {0x7C4A420DE0927E91, "ADD_VEHICLE_TO_STORED_VEHICLES"},
    {0xB06B500DCD937238, "ADD_VEHICLE_TO_STORED_STATES"},
    {0xECAB6CD21D966CC2, "BAKE_VEHICLE_SETUP_FROM_STORED_STATE"},
    {0xFDD11D31045E5532, "GET_ALL_STORED_VEHICLE_STATES"},
    {0xD5388D88F2465FEB, "GET_STORED_VEHICLE_STATE_DETAILED"},
    {0xBEDBDBFD91A69E2E, "SET_DETAILED_STORED_VEHICLE_STATE"},
    {0x965BAB901B3D392E, "SET_VEHICLE_TRACKED_FOR_PLAYER"},
    {0x16C336425232BA14, "TRIGGER_PLAYER_STORED_VEHICLE_REQUEST"},
    {0x4696A1E656B0C1F5, "GET_LAST_DRIVEN_VEHICLE"},
};

void say(const char* t) { if (g_host) vise::Host(g_host).log(VISE_LOG_INFO, t); }

std::string traces_dir()
{
    char path[MAX_PATH]{};
    HMODULE self = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCSTR>(&say), &self);
    GetModuleFileNameA(self, path, MAX_PATH);
    std::string dir(path);
    dir = dir.substr(0, dir.find_last_of("\\/"));
    dir = dir.substr(0, dir.find_last_of("\\/")) + "\\traces";
    CreateDirectoryA(dir.c_str(), nullptr);
    return dir;
}

void VISE_CALL on_tick(void* /*user*/, double dt)
{
    g_wait += dt;
    if (g_wait < 0.25 || !g_file || g_lines > 20000) return;
    g_wait = 0;
    static std::vector<vise_native_trace_event_v1> ev(1024);
    const uint32_t n = std::min<uint32_t>(g_tracer.snapshot_recent(g_tracer.ctx, ev.data(), static_cast<uint32_t>(ev.size())), 1024);
    std::sort(ev.begin(), ev.begin() + n, [](const auto& a, const auto& b) { return a.seq < b.seq; });
    SYSTEMTIME t{};
    GetLocalTime(&t);
    bool any = false;
    for (uint32_t i = 0; i < n; ++i) {
        const auto& e = ev[i];
        if (e.seq <= g_seen) continue;
        g_seen = e.seq;
        const char* name = "?";
        for (const Call& c : kCalls) if (c.hash == e.hash) name = c.name;
        std::fprintf(g_file, "%02d:%02d:%02d #%llu %s%s(%u)", t.wHour, t.wMinute, t.wSecond, static_cast<unsigned long long>(e.seq),
                     e.source ? "[source " : "", e.source ? (std::to_string(e.source) + "] " + name).c_str() : name, e.arg_count);
        for (uint32_t a = 0; a < std::min<uint32_t>(e.arg_count, 4); ++a) std::fprintf(g_file, " %llX", static_cast<unsigned long long>(e.args[a]));
        std::fprintf(g_file, " -> %llX\n", static_cast<unsigned long long>(e.result));
        ++g_lines;
        any = true;
    }
    if (any) std::fflush(g_file);
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    vise::Host api(host);
    if (const auto checked = api.check(); checked != VISE_OK) return checked;
    if (const auto filled = vise::fill_info(info, "rgvi-createwatch", "2.0.0", "Real Garages VI dev tool"); filled != VISE_OK) return filled;
    g_host = host;
    using Bridge = int(VISE_CALL*)(void*, uint32_t);
    bool have = false;
    if (HMODULE core = GetModuleHandleA("vise_core.dll"))
        if (auto get = reinterpret_cast<Bridge>(GetProcAddress(core, "vise_core_get_native_tracer_bridge")))
            have = get(&g_tracer, sizeof g_tracer) && g_tracer.version == VISE_NATIVE_TRACER_API_VERSION && g_tracer.size >= sizeof g_tracer;
    if (!have) { say("rgvi-createwatch: off, VISE's tracer isn't available"); return VISE_OK; }
    g_file = std::fopen((traces_dir() + "\\vehicle-calls.log").c_str(), "a");
    if (!g_file) { say("rgvi-createwatch: off, can't write traces\\vehicle-calls.log"); return VISE_OK; }
    g_tracer.set_enabled(g_tracer.ctx, 0);
    g_tracer.clear_filters(g_tracer.ctx);
    g_tracer.clear_records(g_tracer.ctx);
    for (const Call& c : kCalls) g_tracer.add_allow(g_tracer.ctx, c.hash);
    g_tracer.set_flags(g_tracer.ctx, 0 /*named too*/, 1 /*game*/, 1 /*mods*/, 500 /*ms, the same call*/);
    g_tracer.set_enabled(g_tracer.ctx, 1);
    vise_native_trace_stats_v1 st{};
    g_tracer.stats(g_tracer.ctx, &st);
    std::fprintf(g_file, "---- on (game hook %s)\n", st.game_hook_active ? "active" : "not active yet");
    std::fflush(g_file);
    say("rgvi-createwatch 2: listening; traces\\vehicle-calls.log");
    vise_handle_t tick{};
    return api.register_tick(&on_tick, nullptr, &tick);
}
