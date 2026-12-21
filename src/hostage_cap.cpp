// hostage_cap - metamod plugin that owns a map's hostage count at runtime.
//
// Two jobs, both at map load:
//
//   1. CAP DOWN  The engine spawns every hostage_entity found in the .bsp.  When
//      the map already spawned "hostage_cap" of them, the spawn is superceded and
//      the entity removed, so the map can never exceed the cap.
//
//   2. FILL UP   If the map has FEWER hostages than the cap and a saved set
//      exists in addons/amxmodx/configs/hostages/<map>.cfg (the file the AMXX
//      suite writes with /hostage_save), the missing hostages are created at the
//      saved points.  No .bsp edit, no external tool.
//
// Saved set format, one point per line, '//' or ';' starts a comment:
//     x y z yaw
//
// Console commands (registered on the first map load, when the engine table is
// already known — Meta_Attach runs before GiveFnptrsToDll, so registering there
// silently did nothing).  All of them act on the running server: no restart, no
// map change, no external tool:
//     hostage_cap [n]                       show the cap, or set it (next map load)
//     hostage_status                        map, cap, world count, saved points
//     hostage_add                           create one where you stand (the only human)
//     hostage_add <x> <y> <z> [yaw]         create a hostage here and now
//     hostage_add <player>                  create one where a player stands
//     hostage_del <n> | <player>            take a hostage out of play for good
//     hostage_move <n> <player>             move hostage n to a player's place
//     hostage_move <n> <x> <y> <z> [yaw]    move hostage n to a point
//     hostage_save                          write <map>.cfg from the world
//     hostage_load                          re-read <map>.cfg (next map load)
//     hostage_reset                         delete <map>.cfg
//
// A hostage this plugin creates mid-round stands still: the game DLL builds its
// hostage manager at map load, and only the hostages it knows walk.  That is why
// the cap and the saved set are applied at map load, and why hostage_add is for
// placing a point (add, move, save, then change the map).
//
// Console output (one block per map load), so the result is easy to check:
//   hostage_cap: map load, cap=3
//   hostage_cap: hostage_entity 1 spawned
//   hostage_cap: hostage_entity 2 spawned
//   hostage_cap: map ready, 2 hostage(s) in the world, 0 skipped (cap 3)
//   hostage_cap: created hostage 3 at -1065.8 718.4 -415.9 (saved point 3)
//
// The count comes from the world (pfnFindEntityByString), not from spawns this
// plugin happened to observe: on this engine the map's own hostages never reach
// the pfnSpawn hook, so a spawn counter read 0 on a map that plainly had two.
// Debug: "hostage_cap_debug 1" logs every spawn the hook is given.
//
// Engine function pointers: this build of metamod (mm-p) does not export the
// meta_engfuncs data symbol.  It requires plugins to export GiveFnptrsToDll and
// hands the engine table over through it, so that is where g_eng comes from.
// The undecorated "GiveFnptrsToDll" export name comes from hostage_cap.def,
// because __stdcall decorates the symbol to "GiveFnptrsToDll@8".
//
// NOTE: the cap counts spawns since the map's worldspawn.  Removing a hostage at
// runtime does not give its slot back until the next map load.

#include "extdll.h"          // edict_t, DLL_FUNCTIONS, etc.
#include "meta_api.h"        // metamod plugin API
#include "cvardef.h"         // cvar_t, FCVAR_*

#include <cstring>
#include <cstdio>
#include <cstdlib>

// Metamod globals provided at attach/query time.
meta_globals_t   *gpMetaGlobals    = NULL;
gamedll_funcs_t  *gpGamedllFuncs  = NULL;
mutil_funcs_t    *gpMetaUtilFuncs = NULL;

// Engine functions, handed over by metamod in GiveFnptrsToDll.
static enginefuncs_t *g_eng = NULL;
static globalvars_t  *g_globals = NULL;   // maxEntities, for bounded entity walks

// Per-map state, reset whenever a new map's worldspawn spawns.
static int g_spawned    = 0;   // hostage_entity spawns allowed this map
static int g_skipped    = 0;   // spawns refused because the cap was reached
static int g_created    = 0;   // hostages this plugin created from the cfg
static int g_cvarRegistered = 0;
static int g_cmdRegistered  = 0;

// Saved set for this map.
static char  g_gamedir[256] = "";
static char  g_map[64]      = "";
static char  g_cfgPath[512] = "";
static float g_points[64][4];
static int   g_pointCount   = 0;
static int   g_cfgFound     = 0;   // a saved set with points already existed

// The cap is a console command, not a cvar: this engine refuses a command whose
// name is already a var ("Cmd_AddMallocCommand: already defined as a var"), and a
// command is the only way to apply a change in the same breath instead of on the
// next map load.  2 is the compiled default, and what a fresh server starts with.
static float     g_capValue = 2.0f;

// The cap is mirrored into a plain var under another name: the AMXX suite reads it
// (get_cvar_num("hostage_cap_value")) so it can never create past the cap, and
// admins can put it in server.cfg without clashing with the hostage_cap command.
static cvar_t g_capCvar   = { "hostage_cap_value", "2", FCVAR_SERVER | FCVAR_EXTDLL, 2.0f, NULL };
static cvar_t g_debugCvar = { "hostage_cap_debug", "0", FCVAR_EXTDLL, 0.0f, NULL };

// Plugin_info.name is what metamod's "meta list" prints as the description.
plugin_info_t Plugin_info = {
    META_INTERFACE_VERSION,
    "Buxna Taoci Metamod",
    "1.5",
    "2026-11-25",
    "skuny",
    "Buxna Taoci AMXX",
    "hostage_cap",
    PT_ANYTIME,
    PT_ANYTIME,
};

static double CapValue(void)
{
    return g_capValue < 1.0f ? 2.0 : (double)g_capValue;
}

// ---------------------------------------------------------------------------
// saved set: addons/amxmodx/configs/hostages/<map>.cfg
// ---------------------------------------------------------------------------

static int FileExists(const char *path)
{
    FILE *f = fopen(path, "r");
    if (!f)
        return 0;
    fclose(f);
    return 1;
}

// The engine reports the mod directory ("cstrike") relative to the server's
// working directory (the folder that holds valve/ and cstrike/), but some builds
// report the whole path instead — and a path built from the wrong one simply
// never opens.  So every candidate is tried for reading, and the first one that
// exists wins; a write goes to that same file, or to cstrike/... when there is
// no file yet.
static int BuildCfgPath(int forWrite)
{
    char candidates[3][512];
    int  count = 0;

    if (g_gamedir[0])
        snprintf(candidates[count++], sizeof candidates[0],
                 "%s/addons/amxmodx/configs/hostages/%s.cfg", g_gamedir, g_map);
    snprintf(candidates[count++], sizeof candidates[0],
             "cstrike/addons/amxmodx/configs/hostages/%s.cfg", g_map);
    snprintf(candidates[count++], sizeof candidates[0],
             "addons/amxmodx/configs/hostages/%s.cfg", g_map);

    for (int i = 0; i < count; i++)
    {
        if (FileExists(candidates[i]))
        {
            snprintf(g_cfgPath, sizeof g_cfgPath, "%s", candidates[i]);
            return 1;
        }
    }

    // Nothing there yet: write beside the game (cwd holds valve/ and cstrike/).
    snprintf(g_cfgPath, sizeof g_cfgPath, "%s",
             forWrite && count > 1 ? candidates[1] : candidates[0]);
    return 0;
}

static void LoadPoints(void)
{
    g_pointCount = 0;
    g_cfgFound = 0;

    if (!BuildCfgPath(0))
    {
        LOG_CONSOLE(PLID, "hostage_cap: no saved set yet (looked for %s)", g_cfgPath);
        return;
    }

    FILE *f = fopen(g_cfgPath, "r");
    if (!f)
        return;

    char line[256];
    while (fgets(line, sizeof line, f))
    {
        char *p = line;
        while (*p == ' ' || *p == '\t') p++;
        if (*p == '\0' || *p == '\n' || *p == '\r' || *p == '/' || *p == ';' || *p == '#')
            continue;

        float x, y, z, yaw = 0.0f;
        int n = sscanf(p, "%f %f %f %f", &x, &y, &z, &yaw);
        if (n < 3)
            continue;

        if (g_pointCount >= 64)
            break;

        g_points[g_pointCount][0] = x;
        g_points[g_pointCount][1] = y;
        g_points[g_pointCount][2] = z;
        g_points[g_pointCount][3] = (n >= 4) ? yaw : 0.0f;
        g_pointCount++;
    }
    fclose(f);

    if (g_pointCount > 0)
        g_cfgFound = 1;

    LOG_CONSOLE(PLID, "hostage_cap: loaded %d saved point(s) from %s", g_pointCount, g_cfgPath);
}

// ---------------------------------------------------------------------------
// the world's hostages
// ---------------------------------------------------------------------------

// One step of the search.  pfnFindEntityByString has no bound, and a search that
// hands the same edict back would spin the server forever (that is exactly what
// the first v1.2 run did on de_aztec_0, which has no hostages at all).  A step
// that does not advance is the end of the list.
static const char *ClassNameOf(edict_t *e)
{
    if (!e || !g_globals || !g_globals->pStringBase)
        return "";
    return g_globals->pStringBase + e->v.classname;
}

// A removed entity keeps its classname until the engine frees the slot, so the
// edicts this plugin removed are remembered and never counted or found again.
static edict_t *g_ignored[128];
static int      g_ignoredCount = 0;

static int IsIgnored(edict_t *e)
{
    for (int i = 0; i < g_ignoredCount; i++)
        if (g_ignored[i] == e)
            return 1;
    return 0;
}

static void IgnoreEntity(edict_t *e)
{
    if (!e || IsIgnored(e))
        return;
    if (g_ignoredCount < (int)(sizeof g_ignored / sizeof g_ignored[0]))
        g_ignored[g_ignoredCount++] = e;
}

// A slot this plugin removed can be handed straight back by the next
// pfnCreateNamedEntity (the cap's skipped hostage is the usual donor), and a
// freshly created hostage there must not stay hidden behind that memory.
static void UnignoreEntity(edict_t *e)
{
    for (int i = 0; i < g_ignoredCount; i++)
        if (g_ignored[i] == e)
        {
            g_ignored[i] = g_ignored[--g_ignoredCount];
            return;
        }
}

static int IsHostage(edict_t *e)
{
    return e && !IsIgnored(e) && std::strcmp(ClassNameOf(e), "hostage_entity") == 0;
}

// On this engine pfnFindEntityByString can hand back an edict that does not
// match the class asked for (de_aztec_0 reported "1 hostage" with none in the
// map), so every candidate is checked against its own classname before it is
// accepted.
// The world's entity list, the one the engine hands to ServerActivate.  The
// engine's own pfnFindEntityByString is not usable here: on this build it hands
// back edicts that do not match the class asked for and never reaches an end —
// walking it in a plain loop produced "2265 hostages" and a 5 GB cfg on
// de_aztec_0 (which has no hostages at all).  The array is exact and finite.
static edict_t *g_edicts     = NULL;
static int      g_edictCount = 0;

// index of the next hostage after `after` (start with -1), or -1.
static int NextHostageIndex(int after)
{
    if (!g_edicts)
        return -1;

    for (int i = after + 1; i < g_edictCount; i++)
        if (IsHostage(&g_edicts[i]))
            return i;
    return -1;
}

// How many hostage_entity the world actually holds.
static int CountHostages(void)
{
    int count = 0;
    for (int i = NextHostageIndex(-1); i >= 0; i = NextHostageIndex(i))
        count++;
    return count;
}

// ---------------------------------------------------------------------------
// entity creation
// ---------------------------------------------------------------------------

// Create one hostage at a saved point and let the game DLL spawn it through its
// own pfnSpawn, which is the path CHostage::Spawn takes: that is what registers
// the entity with the engine's hostage manager.  This engine table has no
// pfnDispatchSpawn, so the game DLL entry point is called directly.
static edict_t *SpawnHostageAt(const float *p)
{
    if (!g_eng)
        return NULL;

    int className = g_eng->pfnAllocString("hostage_entity");
    if (!className)
        return NULL;

    edict_t *e = g_eng->pfnCreateNamedEntity(className);
    if (!e)
        return NULL;

    UnignoreEntity(e);

    e->v.origin[0] = p[0];
    e->v.origin[1] = p[1];
    e->v.origin[2] = p[2];
    e->v.angles[1] = p[3];
    e->v.angles[0] = 0.0f;
    e->v.angles[2] = 0.0f;

    if (gpGamedllFuncs && gpGamedllFuncs->dllapi_table && gpGamedllFuncs->dllapi_table->pfnSpawn)
        gpGamedllFuncs->dllapi_table->pfnSpawn(e);
    else
        return NULL;

    return e;
}

// Fill up to the cap from the saved set, starting at the point that follows the
// ones the map already placed (map hostages 1..N match saved points 1..N).
static void FillUpToCap(void)
{
    double cap = CapValue();
    int want = (int)cap - g_spawned;

    if (want <= 0 || g_pointCount <= 0)
        return;

    int available = g_pointCount - g_spawned;
    if (available <= 0)
    {
        LOG_CONSOLE(PLID, "hostage_cap: cap is %.0f but the saved set only has %d point(s)",
                    cap, g_pointCount);
        return;
    }
    if (available < want)
        want = available;

    for (int i = 0; i < want; i++)
    {
        int idx = g_spawned;              // next point the map does not have
        if (!SpawnHostageAt(g_points[idx]))
        {
            LOG_CONSOLE(PLID, "hostage_cap: could not create hostage at saved point %d", idx + 1);
            break;
        }
        g_spawned++;
        g_created++;
        LOG_CONSOLE(PLID, "hostage_cap: created hostage %d at %.1f %.1f %.1f (saved point %d)",
                    g_spawned, g_points[idx][0], g_points[idx][1], g_points[idx][2], idx + 1);
    }
}

// ---------------------------------------------------------------------------
// console commands
// ---------------------------------------------------------------------------

static int   ArgCount(void)      { return g_eng ? g_eng->pfnCmd_Argc() : 0; }
static const char *Arg(int i)    { return g_eng ? g_eng->pfnCmd_Argv(i) : ""; }
static float ArgFloat(int i)     { const char *s = Arg(i); return s ? (float)atof(s) : 0.0f; }

static int LowerChar(int c)
{
    return (c >= 'A' && c <= 'Z') ? c + 32 : c;
}

// Does hay contain needle, ignoring case?
static int ContainsNoCase(const char *hay, const char *needle)
{
    if (!hay || !needle || !needle[0])
        return 0;

    for (const char *p = hay; *p; p++)
    {
        const char *a = p;
        const char *b = needle;
        while (*a && *b && LowerChar((unsigned char)*a) == LowerChar((unsigned char)*b))
        {
            a++;
            b++;
        }
        if (!*b)
            return 1;
    }
    return 0;
}

// A player in the server: "#<userid>" or a piece of the name, ignoring case.
// This is how a hostage is placed where somebody actually stands — the console
// has no position of its own.
static edict_t *FindPlayer(const char *spec)
{
    if (!g_eng || !g_globals || !spec || !spec[0])
        return NULL;

    int isId = (spec[0] == '#');
    int userId = isId ? atoi(spec + 1) : 0;
    int maxClients = g_globals->maxClients;

    for (int i = 1; i <= maxClients && g_edicts && i < g_edictCount; i++)
    {
        edict_t *p = &g_edicts[i];
        if (!(p->v.flags & FL_CLIENT))
            continue;

        if (isId)
        {
            if (g_eng->pfnGetPlayerUserId(p) == userId)
                return p;
            continue;
        }

        const char *name = g_eng->pfnSzFromIndex(p->v.netname);
        if (name && ContainsNoCase(name, spec))
            return p;
    }
    return NULL;
}

// hostage n of the world, 1-based, or NULL.
static edict_t *HostageAt(int n)
{
    if (!g_eng || n < 1)
        return NULL;

    for (int i = NextHostageIndex(-1); i >= 0; i = NextHostageIndex(i))
        if (--n == 0)
            return &g_edicts[i];
    return NULL;
}

// ---- the whole set, live, from the server console -------------------------

// hostage_save [map] - write <map>.cfg from the hostages in the world right now.
static void CmdSave(void)
{
    if (!g_eng || !g_map[0])
        return;

    BuildCfgPath(1);

    FILE *f = fopen(g_cfgPath, "w");
    if (!f)
    {
        LOG_CONSOLE(PLID, "hostage_cap: cannot write %s", g_cfgPath);
        return;
    }

    fprintf(f, "// %s hostage set - x y z yaw\n", g_map);

    int count = 0;
    for (int i = NextHostageIndex(-1); i >= 0; i = NextHostageIndex(i))
    {
        edict_t *ent = &g_edicts[i];
        fprintf(f, "%.1f %.1f %.1f %.1f\n", ent->v.origin[0], ent->v.origin[1],
                ent->v.origin[2], ent->v.angles[1]);
        count++;
    }

    fclose(f);
    LOG_CONSOLE(PLID, "hostage_cap: wrote %d hostage point(s) to %s", count, g_cfgPath);
}

// hostage_load - re-read the saved set of this map.  Nothing is created here: a
// hostage made mid-round does not walk (the game DLL rebuilds its hostage manager at
// map load), so the set is materialised at the next map load instead.
static void CmdLoad(void)
{
    LoadPoints();
    g_spawned = CountHostages();
    LOG_CONSOLE(PLID, "hostage_cap: %d saved point(s) loaded, %d hostage(s) in the world "
                      "- the set is applied at the next map load",
                g_pointCount, g_spawned);
}

// hostage_reset - delete the saved set of this map.
static void CmdReset(void)
{
    BuildCfgPath(0);

    int removed = (g_cfgPath[0] && std::remove(g_cfgPath) == 0);
    g_pointCount = 0;
    g_cfgFound = 0;

    LOG_CONSOLE(PLID, removed ? "hostage_cap: deleted %s" : "hostage_cap: no saved set at %s",
                g_cfgPath);
}

// hostage_add <x> <y> <z> [yaw] | hostage_add <player>
// create one hostage now, this map, no restart.
// The single human in the server, or NULL when there is none or more than one.
// Used for a bare "hostage_add": a server command carries no caller (this engine
// table has no client index for Cmd_*), so the one human playing is "me"; bots
// are skipped, and several humans make the command ambiguous on purpose.
static edict_t *SoleHumanPlayer(void)
{
    if (!g_eng || !g_globals || !g_edicts)
        return NULL;

    edict_t *found = NULL;
    int humans = 0;
    int maxClients = g_globals->maxClients;

    for (int i = 1; i <= maxClients && i < g_edictCount; i++)
    {
        edict_t *p = &g_edicts[i];
        if (!(p->v.flags & FL_CLIENT))
            continue;
        if (p->v.flags & FL_FAKECLIENT)
            continue;

        found = p;
        humans++;
    }

    return humans == 1 ? found : NULL;
}

// Copy a player's current place into a saved-point style { x, y, z, yaw }.
static void PointFromPlayer(edict_t *who, float *point)
{
    point[0] = who->v.origin[0];
    point[1] = who->v.origin[1];
    point[2] = who->v.origin[2];
    point[3] = who->v.v_angle[1];
}

// hostage_add                         - where the human player stands
// hostage_add <x> <y> <z> [yaw]       - at a point
// hostage_add <player>                - where that player stands
static void CmdAdd(void)
{
    float point[4] = { 0.0f, 0.0f, 0.0f, 0.0f };
    edict_t *who = NULL;

    if (ArgCount() >= 4)
    {
        point[0] = ArgFloat(1);
        point[1] = ArgFloat(2);
        point[2] = ArgFloat(3);
        point[3] = ArgCount() >= 5 ? ArgFloat(4) : 0.0f;
    }
    else if (ArgCount() == 2)
    {
        who = FindPlayer(Arg(1));
        if (!who)
        {
            LOG_CONSOLE(PLID, "hostage_cap: no player '%s' in the server", Arg(1));
            return;
        }
    }
    else if (ArgCount() == 1)
    {
        // no point given: "my current place"
        who = SoleHumanPlayer();
        if (!who)
        {
            LOG_CONSOLE(PLID, "hostage_cap: no single human player in the server to place it at "
                              "- hostage_add <player> names one, or hostage_add <x> <y> <z>");
            return;
        }

        LOG_CONSOLE(PLID, "hostage_cap: no point given, using %s's own place",
                    g_eng->pfnSzFromIndex(who->v.netname));
    }
    else
    {
        LOG_CONSOLE(PLID, "hostage_cap: usage: hostage_add [<x> <y> <z> [yaw]] | hostage_add <player>");
        return;
    }

    if (who)
        PointFromPlayer(who, point);

    // Never go past the cap: the extra hostage would be dropped at the next map load
    // anyway, and the count has to stay the number the cap says.
    double cap = CapValue();
    int    inWorld = CountHostages();
    if ((double)inWorld >= cap)
    {
        LOG_CONSOLE(PLID, "hostage_cap: cap is %.0f and %d hostage(s) are already in the world "
                          "- not adding another (hostage_cap <n> first)", cap, inWorld);
        return;
    }

    edict_t *created = SpawnHostageAt(point);
    if (!created)
    {
        LOG_CONSOLE(PLID, "hostage_cap: could not create a hostage at %.1f %.1f %.1f",
                    point[0], point[1], point[2]);
        return;
    }

    LOG_CONSOLE(PLID, "hostage_cap: added a hostage at %.1f %.1f %.1f - index %d, class '%s', %d in the world (edicts %d) "
                      "- hostage_save to keep it, it walks after the next map load",
                point[0], point[1], point[2], g_eng->pfnIndexOfEdict(created),
                ClassNameOf(created), CountHostages(), g_edictCount);
}

// Take a hostage out of play without freeing its edict.  pfnRemoveEntity is not an
// option: it frees the edict while the game DLL's hostage manager still points at it,
// and the next think dereferences freed memory - that was the crash.  This engine
// interface exposes no damage/kill entry point either (DLL_FUNCTIONS here has no
// pfnTakeDamage, no pfnTraceAttack and no Killed), so the game DLL cannot be asked to
// do the removal for us.  What is left is to hide it: invisible, non-solid, not
// targetable, far below the map, and out of this plugin's count.  The edict itself is
// handed back to the engine at the next map load, where nothing is lost.
static void TakeOutOfPlay(edict_t *e)
{
    if (!e || !g_eng)
        return;

    e->v.solid       = 0;            // SOLID_NOT
    e->v.takedamage  = 0;            // DAMAGE_NO
    e->v.movetype    = 0;            // MOVETYPE_NONE
    e->v.effects    |= 128;          // EF_NODRAW
    e->v.flags      |= 0x00000800;   // FL_NOTARGET
    e->v.velocity[0] = e->v.velocity[1] = e->v.velocity[2] = 0.0f;

    float away[3];
    away[0] = e->v.origin[0];
    away[1] = e->v.origin[1];
    away[2] = e->v.origin[2] - 8192.0f;

    e->v.origin[0] = away[0];
    e->v.origin[1] = away[1];
    e->v.origin[2] = away[2];

    if (g_eng->pfnSetOrigin)
        g_eng->pfnSetOrigin(e, away);

    IgnoreEntity(e);
}

// Write the in-memory set back to the map's cfg (hostage_del drops a point).
static int WritePointsFile(void)
{
    if (!g_eng || !g_map[0])
        return 0;

    BuildCfgPath(1);

    FILE *f = fopen(g_cfgPath, "w");
    if (!f)
    {
        LOG_CONSOLE(PLID, "hostage_cap: cannot write %s", g_cfgPath);
        return 0;
    }

    fprintf(f, "// %s hostage set - x y z yaw\n", g_map);
    for (int i = 0; i < g_pointCount; i++)
        fprintf(f, "%.1f %.1f %.1f %.1f\n", g_points[i][0], g_points[i][1],
                g_points[i][2], g_points[i][3]);
    fclose(f);

    return 1;
}

// hostage_del <n> | hostage_del <player>
// Remove a hostage from this map.  The live hostage is taken out of play and the saved
// point it stood on is deleted, so it is gone now and does not come back at the next
// map load either.
static void CmdDel(void)
{
    if (!g_eng || !g_edicts)
        return;

    int total = CountHostages();
    if (total < 1)
    {
        LOG_CONSOLE(PLID, "hostage_cap: no hostage to remove on %s", g_map);
        return;
    }

    edict_t *victim = NULL;
    int      which  = 0;

    if (ArgCount() >= 2 && !(Arg(1)[0] >= '0' && Arg(1)[0] <= '9'))
    {
        edict_t *who = FindPlayer(Arg(1));
        if (!who)
        {
            LOG_CONSOLE(PLID, "hostage_cap: no player '%s' in the server", Arg(1));
            return;
        }

        // the hostage nearest to that player
        float bestDist = 0.0f;
        int   seen = 0;
        for (int i = NextHostageIndex(-1); i >= 0; i = NextHostageIndex(i))
        {
            edict_t *e = &g_edicts[i];
            float dx = e->v.origin[0] - who->v.origin[0];
            float dy = e->v.origin[1] - who->v.origin[1];
            float dz = e->v.origin[2] - who->v.origin[2];
            float d  = dx * dx + dy * dy + dz * dz;
            seen++;
            if (!victim || d < bestDist)
            {
                victim   = e;
                bestDist = d;
                which    = seen;
            }
        }
    }
    else
    {
        which  = ArgCount() >= 2 ? atoi(Arg(1)) : 1;
        victim = HostageAt(which);
    }

    if (!victim)
    {
        LOG_CONSOLE(PLID, "hostage_cap: no hostage %d (there are %d)", which, total);
        return;
    }

    float at[3];
    at[0] = victim->v.origin[0];
    at[1] = victim->v.origin[1];
    at[2] = victim->v.origin[2];

    TakeOutOfPlay(victim);

    // Drop the saved point it stood on, so the set no longer asks for it.
    int dropped = 0;
    if (!g_cfgPath[0])
        LoadPoints();

    int best = -1;
    float bestDist = 0.0f;
    for (int i = 0; i < g_pointCount; i++)
    {
        float dx = g_points[i][0] - at[0];
        float dy = g_points[i][1] - at[1];
        float dz = g_points[i][2] - at[2];
        float d  = dx * dx + dy * dy + dz * dz;
        if (best < 0 || d < bestDist)
        {
            best     = i;
            bestDist = d;
        }
    }

    if (best >= 0 && bestDist < 128.0f * 128.0f)
    {
        for (int i = best; i + 1 < g_pointCount; i++)
            for (int k = 0; k < 4; k++)
                g_points[i][k] = g_points[i + 1][k];
        g_pointCount--;
        dropped = WritePointsFile();
    }

    LOG_CONSOLE(PLID, "hostage_cap: hostage %d taken out of play%s - %d hostage(s) left in the world",
                which, dropped ? ", its saved point deleted" : " (no saved point matched)",
                CountHostages());
}

// hostage_move <n> <player> | hostage_move <n> <x> <y> <z> [yaw]
// Put hostage n where a player stands right now (their own current place in
// the server), or at explicit coordinates. No restart.
static void CmdMove(void)
{
    int n = atoi(Arg(1));
    edict_t *ent = HostageAt(n);
    if (!ent)
    {
        LOG_CONSOLE(PLID, "hostage_cap: no hostage %d", n);
        return;
    }

    if (ArgCount() >= 5)
    {
        ent->v.origin[0] = ArgFloat(2);
        ent->v.origin[1] = ArgFloat(3);
        ent->v.origin[2] = ArgFloat(4);
        ent->v.angles[0] = 0.0f;
        ent->v.angles[1] = ArgCount() >= 6 ? ArgFloat(5) : ent->v.angles[1];
        ent->v.angles[2] = 0.0f;
    }
    else if (ArgCount() == 3)
    {
        edict_t *who = FindPlayer(Arg(2));
        if (!who)
        {
            LOG_CONSOLE(PLID, "hostage_cap: no player '%s' in the server", Arg(2));
            return;
        }

        ent->v.origin[0] = who->v.origin[0];
        ent->v.origin[1] = who->v.origin[1];
        ent->v.origin[2] = who->v.origin[2];
        ent->v.angles[0] = 0.0f;
        ent->v.angles[1] = who->v.v_angle[1];
        ent->v.angles[2] = 0.0f;
        LOG_CONSOLE(PLID, "hostage_cap: hostage %d moved to %s's place", n, Arg(2));
    }
    else
    {
        LOG_CONSOLE(PLID, "hostage_cap: usage: hostage_move <n> <player> | hostage_move <n> <x> <y> <z> [yaw]");
        return;
    }

    LOG_CONSOLE(PLID, "hostage_cap: hostage %d is at %.1f %.1f %.1f",
                n, ent->v.origin[0], ent->v.origin[1], ent->v.origin[2]);
}

// The cap has to react to the cvar being changed, and this engine will not let a
// server command share a cvar's name ("Cmd_AddMallocCommand: already defined as
// a var"), so a hostage_cap command cannot exist.  A metamod StartFrame hook
// watches the value instead: the first frame after "hostage_cap 3" fills the map,
// no map load or hostage_load needed.  Lowering the cap does not remove hostages
// already in the world - a live CHostage cannot be deleted safely (see above).
// hostage_cap [n] - show the cap, or set it and apply it to the running map.
// Lowering it does not remove hostages already in the world (a live CHostage
// cannot be deleted safely); raising it fills from the saved points at once.
static void CmdCap(void)
{
    if (ArgCount() < 2)
    {
        LOG_CONSOLE(PLID, "hostage_cap: cap is %.0f (usage: hostage_cap <n>)", CapValue());
        return;
    }

    float want = ArgFloat(1);
    if (want < 1.0f)
        want = 1.0f;
    if (want > 32.0f)
        want = 32.0f;

    g_capValue = want;
    if (g_eng)
        g_eng->pfnCVarSetFloat("hostage_cap_value", want);

    LOG_CONSOLE(PLID, "hostage_cap: cap is now %.0f, %d hostage(s) in the world "
                      "- the new cap applies at the next map load",
                CapValue(), CountHostages());
}

// hostage_status - the one line that says what this map has.
static void CmdStatus(void)
{
    LoadPoints();
    LOG_CONSOLE(PLID, "hostage_cap: map %s, cap %.0f, %d hostage(s) in the world, %d saved point(s) [%s]",
                g_map[0] ? g_map : "?", CapValue(), CountHostages(), g_pointCount, g_cfgPath);
}

// ---------------------------------------------------------------------------
// engine-side helpers
// ---------------------------------------------------------------------------

// The cvar and the server commands both need the engine table, and this metamod
// build only hands it over in GiveFnptrsToDll — after Meta_Attach — so
// registering there was a silent no-op (which is why hostage_cap_dump never
// answered).  Register on first use instead; both halves are idempotent.
static void RegisterEngineBits(void)
{
    if (!g_eng)
        return;

    if (!g_cvarRegistered)
    {
        g_eng->pfnCVarRegister(&g_capCvar);
        g_eng->pfnCVarRegister(&g_debugCvar);
        g_cvarRegistered = 1;

        // a value already in server.cfg/console wins over the compiled default
        double fromCvar = g_eng->pfnCVarGetFloat("hostage_cap_value");
        if (fromCvar >= 1.0)
            g_capValue = (float)fromCvar;
    }

    if (!g_cmdRegistered)
    {
        g_eng->pfnAddServerCommand("hostage_cap",    CmdCap);
        g_eng->pfnAddServerCommand("hostage_status", CmdStatus);
        g_eng->pfnAddServerCommand("hostage_add",    CmdAdd);
        g_eng->pfnAddServerCommand("hostage_move",   CmdMove);
        g_eng->pfnAddServerCommand("hostage_del",    CmdDel);
        g_eng->pfnAddServerCommand("hostage_save",   CmdSave);
        g_eng->pfnAddServerCommand("hostage_load",   CmdLoad);
        g_eng->pfnAddServerCommand("hostage_reset",  CmdReset);
        g_cmdRegistered = 1;
    }
}

// The map's short name.  The serverinfo buffer has no "map" key on this engine
// (which is why the first v1.2 build built paths like ".../hostages/.cfg"), but
// the globals carry it as a string table entry.
static void ResolveMapName(void)
{
    snprintf(g_map, sizeof g_map, "%s", "");

    if (g_globals && g_globals->pStringBase && g_globals->mapname)
    {
        const char *name = g_globals->pStringBase + g_globals->mapname;
        if (name[0])
            snprintf(g_map, sizeof g_map, "%s", name);
    }

    if (!g_map[0] && g_eng)
    {
        char *info = g_eng->pfnGetInfoKeyBuffer(NULL);
        const char *m = info ? g_eng->pfnInfoKeyValue(info, "map") : NULL;
        if (m && m[0])
            snprintf(g_map, sizeof g_map, "%s", m);
    }

    // maps/de_dust2.bsp -> de_dust2
    char *slash = std::strrchr(g_map, '/');
    if (!slash)
        slash = std::strrchr(g_map, '\\');
    if (slash)
        memmove(g_map, slash + 1, std::strlen(slash));

    char *dot = std::strrchr(g_map, '.');
    if (dot)
        *dot = 0;
}

// ---------------------------------------------------------------------------
// hooks
// ---------------------------------------------------------------------------

// Spawn hook: called by the engine for every entity the map spawns.
// ReHLDS API functions return int, so skip/keep decisions use RETURN_META_VALUE.
static int SpawnHook(edict_t *pent)
{
    if (!pent || !g_eng)
        RETURN_META_VALUE(MRES_IGNORED, 0);

    RegisterEngineBits();

    const char *cn = g_eng->pfnSzFromIndex(pent->v.classname);

    if (g_eng->pfnCVarGetFloat("hostage_cap_debug") >= 1.0)
        LOG_CONSOLE(PLID, "hostage_cap: spawn classname=%s", cn ? cn : "(none)");

    if (cn && std::strcmp(cn, "worldspawn") == 0) {
        g_spawned = 0;
        g_skipped = 0;
        g_created = 0;
        g_ignoredCount = 0;

        // A hostage created from the console runs the game's own spawn, which
        // precaches its model and voice lines — and that would abort the server
        // outside a spawn function.  Precache them here, at map load, so
        // hostage_add is safe in the middle of a round.
        g_eng->pfnPrecacheModel("models/hostage.mdl");
        g_eng->pfnPrecacheModel("models/scientist.mdl");
        char snd[64];
        for (int i = 1; i <= 5; i++) {
            snprintf(snd, sizeof snd, "hostage/hos%d.wav", i);
            g_eng->pfnPrecacheSound(snd);
        }

        LOG_CONSOLE(PLID, "hostage_cap: map load, cap=%.0f", CapValue());
        RETURN_META_VALUE(MRES_IGNORED, 0);
    }

    if (cn && std::strcmp(cn, "hostage_entity") == 0) {
        double cap = CapValue();

        if ((double)g_spawned >= cap) {
            // Skip the real spawn and remove the half-created entity so it does not
            // linger in the world (and so the engine's hostage manager never sees it).
            g_skipped++;
            g_eng->pfnRemoveEntity(pent);
            IgnoreEntity(pent);
            LOG_CONSOLE(PLID, "hostage_cap: hostage_entity %d skipped (cap %.0f)",
                        g_spawned + 1, cap);
            RETURN_META_VALUE(MRES_SUPERCEDE, 0);
        }

        g_spawned++;
        LOG_CONSOLE(PLID, "hostage_cap: hostage_entity %d spawned", g_spawned);
    }

    RETURN_META_VALUE(MRES_IGNORED, 0);
}

// ServerActivate runs once per map, after every map entity has spawned.
static void ServerActivateHook(edict_t *pEdictList, int edictCount, int clientMax)
{
    g_edicts     = pEdictList;
    // pfnServerActivate reports how many edicts the world uses *now*; a hostage
    // created later gets the next free slot, which can be far beyond that (639
    // against 478 on cs_bikini). The array itself is maxEntities long.
    g_edictCount = (g_globals && g_globals->maxEntities > edictCount)
                 ? g_globals->maxEntities
                 : edictCount;

    RegisterEngineBits();

    // the var is the saved cap: server.cfg/console can set it, hostage_cap mirrors into it
    if (g_eng && g_cvarRegistered)
    {
        double fromCvar = g_eng->pfnCVarGetFloat("hostage_cap_value");
        if (fromCvar >= 1.0)
            g_capValue = (float)fromCvar;
    }

    if (g_eng) {
        if (!g_gamedir[0])
            g_eng->pfnGetGameDir(g_gamedir);

        // every map, not just the first one: a static name from the last map
        // would send the saved set of cs_bikini to cs_italy's file.
        ResolveMapName();
        g_cfgPath[0] = 0;
    }

    if (!g_eng)
        RETURN_META(MRES_IGNORED);

    // Count what is really in the world.  The map's own hostages are not passed
    // to this plugin's pfnSpawn hook on this engine, so the spawn counter read 0
    // on a map that plainly had two; the world does not lie.
    g_spawned = CountHostages();

    LOG_CONSOLE(PLID, "hostage_cap: map ready, %d hostage(s) in the world, %d skipped (cap %.0f)",
                g_spawned, g_skipped, CapValue());

    // Cap down happens at spawn: SpawnHook supercedes the surplus entity, so by
    // the time this runs the world already holds at most the cap.  Removing them
    // here as well only produced a loop — a removed edict keeps its classname
    // until the engine frees the slot, so the same one was "removed" forever.

    LoadPoints();
    FillUpToCap();

    if (g_created)
        LOG_CONSOLE(PLID, "hostage_cap: map ready, %d hostage(s) total (%d from the saved set)",
                    g_spawned, g_created);

    // A hostage map with no usable saved set gets one written from the hostages
    // it spawned, so every map starts with a file you can edit in game.
    if (!g_cfgFound && g_spawned > 0)
        CmdSave();

    RETURN_META(MRES_IGNORED);
}

// ---------------------------------------------------------------------------
// metamod entry points
// ---------------------------------------------------------------------------

// Required by this metamod build: it calls this before Meta_Query and passes the
// live engine function table, which is what the spawn hook needs.
C_DLLEXPORT void WINAPI GiveFnptrsToDll(enginefuncs_t *pengfuncsFromEngine,
                                       globalvars_t *pGlobals)
{
    if (pengfuncsFromEngine)
        g_eng = pengfuncsFromEngine;
    if (pGlobals)
        g_globals = pGlobals;

    // Register the console commands as early as the engine table exists, so
    // server.cfg's "hostage_cap <n>" line lands on the command, not on nothing.
    RegisterEngineBits();
}

// GetEntityAPI: metamod asks us to fill the game DLL function table.  We only
// override pfnSpawn and pfnServerActivate; everything else stays NULL (metamod
// falls through to the real game DLL).
C_DLLEXPORT int GetEntityAPI(DLL_FUNCTIONS *pFunctionTable, int interfaceVersion)
{
    if (!pFunctionTable)
        return FALSE;

    pFunctionTable->pfnSpawn          = SpawnHook;
    pFunctionTable->pfnServerActivate = ServerActivateHook;
    return TRUE;
}

C_DLLEXPORT int GetEntityAPI2(DLL_FUNCTIONS *pFunctionTable, int *interfaceVersion)
{
    return GetEntityAPI(pFunctionTable, interfaceVersion ? *interfaceVersion : 0);
}

C_DLLEXPORT int Meta_Query(char *interfaceVersion, plugin_info_t **plinfo,
                           mutil_funcs_t *pMetaUtilFuncs)
{
    *plinfo = &Plugin_info;
    gpMetaUtilFuncs = pMetaUtilFuncs;
    return TRUE;
}

C_DLLEXPORT int Meta_Attach(PLUG_LOADTIME now, META_FUNCTIONS *pFunctionTable,
                            meta_globals_t *pMGlobals, gamedll_funcs_t *pGamedllFuncs)
{
    gpMetaGlobals  = pMGlobals;
    gpGamedllFuncs = pGamedllFuncs;

    if (pFunctionTable)
        pFunctionTable->pfnGetEntityAPI = GetEntityAPI;

    // The cvar and the commands are registered later, on the first hook call:
    // the engine table arrives in GiveFnptrsToDll, after this.
    RegisterEngineBits();

    g_spawned = 0;
    g_skipped = 0;
    g_created = 0;
    return TRUE;
}

C_DLLEXPORT int Meta_Detach(PLUG_LOADTIME now, PL_UNLOAD_REASON reason)
{
    return TRUE;
}

C_DLLEXPORT void Meta_Init(void)
{
}
