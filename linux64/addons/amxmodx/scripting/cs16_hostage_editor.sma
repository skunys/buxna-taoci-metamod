/**
 * Hostage Editor — place and remove hostages while playing.
 *
 *   amx_hostage_add [x y z]   spawn a hostage where you aim (or at x y z from the console)
 *   amx_hostage_del [x y z]   remove the hostage you are looking at, the one nearest to
 *                             x y z, or the entity amx_hostage_del <entindex>
 *   amx_hostage_clear         remove every hostage on the map
 *   amx_hostage_count         print how many hostages are on the map
 *   amx_hostage_move [ent]    bring the hostage you look at (or <ent>) to your position
 *   amx_hostage_save          write every hostage on the map to configs/hostages/<map>.cfg
 *   amx_hostage_load          apply that file to the map now
 *   amx_hostage_list          print the saved points of this map, numbered
 *   amx_hostage_unsave <n>    delete saved point n (the number amx_hostage_list prints)
 *   amx_hostage_reset         delete the saved set, back to the map's own hostages
 *
 * The saved file is one line per point, `x y z yaw`, written by this plugin under
 * addons/amxmodx/configs/hostages/<map>.cfg; `;` and `//` lines are ignored when reading.
 * Chat: /hostage_add, /hostage_del, /hostage_count, /hostage_move, /hostage_save, /hostage_load,
 * /hostage_reset, /hostage_list, /hostage_unsave <n>.
 *
 * A saved set is put back on every round start (the engine respawns the map's hostages at
 * the map's own points each round), and re-applying it only moves hostages - it never
 * creates the extra points again, which would stack duplicates round after round.
 *
 * A hostage map with no saved file gets one written on load (and at the first round start if
 * it is still missing) from the hostages the map placed, so every hostage map has a cfg to
 * edit without anyone typing amx_hostage_save first. A map with no hostages gets no file.
 *
 * A saved set is applied on the next map load: the map's own hostages are moved to the
 * saved points, so the placement stays and they keep the engine AI that makes them follow
 * a CT for rescue. Only saved points beyond the map's own hostage count become new
 * entities, and those stand still (their think is cancelled - see HG_MARK). An empty file
 * is ignored (the map's own hostages stay) because a hostage count of 0 would look like a
 * rescue to cs16_round_flow and end the round at spawn.
 *
 * Hostage models are not this plugin's business: cs16_hostage_models.amxx puts the bikini
 * set on every hostage and holds it in its crouch sequence, so nothing here touches
 * pev_model any more.
 *
 * Commands need ADMIN_RCON (same level as the spawn editor). rcon and the server console
 * reach only the concommand versions. Aiming needs a player, so from rcon the hostage has
 * to be named: `amx_hostage_add x y z` places one and `amx_hostage_del x y z` removes the
 * hostage within DEL_RADIUS of that point (the nearest one if several are in range), or
 * `amx_hostage_del <entindex>` removes exactly that entity.
 */
#include <amxmodx>
#include <amxmisc>
#include <engine>
#include <fakemeta>
#include <hamsandwich>

#define ACCESS       ADMIN_RCON
#define MAX_SET      32
#define DEL_RADIUS   96.0    // how close to the given point a hostage must be to be removed
#define TASK_LOAD    7302
#define TASK_REAPPLY 7304

// marks a hostage this plugin created at runtime (amx_hostage_add / saved set). Those have
// no CHostageManager slot, so their think crashes HLDS; the map's own hostages must keep
// their think, because CHostage::HostageThink is what makes them follow for rescue.
//
// It is an entindex table on purpose: pev_iuser1..4 and pev_fuser1..2 on a hostage all
// belong to Prometheus (ducking, ladder, animation, last toucher, frame, fall speed), so a
// mark kept in one of those fields was overwritten by the hostage AI and the runtime
// hostage's think came back on - the crash this table exists to prevent.
new bool:g_created[2048]

#define HG_MARK      g_created   // kept so the old checks read the same way

#define FL_KILLME    (1<<30)

new g_map[32]
new g_file[200]
new Float:g_orig[MAX_SET][3]
new Float:g_ang[MAX_SET][3]

public plugin_init()
{
    register_plugin("Hostage Editor", "1.3", "Buxna")

    // amx_hostage_add / amx_hostage_del / amx_hostage_clear are gone: a hostage made at
    // run time has no hostage-manager slot, so it stands still and can never be rescued.
    // The count belongs to the metamod plugin (hostage_cap), which spawns the missing
    // hostages at map load from this map's saved set in configs/hostages/<map>.cfg.
    register_clcmd("amx_hostage_count", "cmd_count", ACCESS, "- print the hostage count")
    register_clcmd("amx_hostage_move",  "cmd_move",  ACCESS, "[entindex] - bring a hostage to your position")
    register_clcmd("amx_hostage_save",  "cmd_save",  ACCESS, "- save the current hostage set")
    register_clcmd("amx_hostage_load",  "cmd_load",  ACCESS, "- rebuild the set from the saved file")
    register_clcmd("amx_hostage_reset", "cmd_reset", ACCESS, "- forget the saved set")

    // rcon and the server console only reach concommands
    register_concmd("amx_hostage_count", "cmd_count", ACCESS, "- print the hostage count")
    register_concmd("amx_hostage_move",  "cmd_move",  ACCESS, "[entindex] - bring a hostage to the player's position")
    register_concmd("amx_hostage_save",  "cmd_save",  ACCESS, "- save the current hostage set")
    register_concmd("amx_hostage_load",  "cmd_load",  ACCESS, "- rebuild the set from the saved file")
    register_concmd("amx_hostage_reset", "cmd_reset", ACCESS, "- forget the saved set")

    // a chat line reaches none of the registrations above, which are console commands, so
    // the ones that make sense in chat get say forms; coordinates are ignored there (the
    // spot you stand on or the hostage you look at is used)
    register_clcmd("say /hostage_count", "cmd_count", ACCESS, "- print the hostage count")
    register_clcmd("say /hostage_move",  "cmd_move",  ACCESS, "- bring the hostage you look at to you")
    register_clcmd("say /hostage_save",  "cmd_save",  ACCESS, "- save the current set")
    register_clcmd("say /hostage_load",  "cmd_load",  ACCESS, "- apply the saved set now")
    register_clcmd("say /hostage_reset", "cmd_reset", ACCESS, "- delete the saved set")
    register_clcmd("say /hostage_list",  "cmd_list",  ACCESS, "- list the saved points")
    register_clcmd("say /hostage_unsave","cmd_unsave",ACCESS, "<n> - delete one saved point")

    // the saved set itself: list the points and drop one without rewriting the whole set
    register_clcmd("amx_hostage_list",    "cmd_list",   ACCESS, "- list the saved points of this map")
    register_clcmd("amx_hostage_unsave",  "cmd_unsave", ACCESS, "<n> - delete saved point n")
    register_concmd("amx_hostage_list",   "cmd_list",   ACCESS, "- list the saved points of this map")
    register_concmd("amx_hostage_unsave", "cmd_unsave", ACCESS, "<n> - delete saved point n")

    // CHostage::HostageThink drives the follow/rescue AI, so it is left alone for every
    // hostage the map placed. Only hostages this plugin created at runtime are marked
    // (pev_iuser4 == HG_MARK) and get their think cancelled, because they have no hostage
    // manager slot and their think is what used to drop the server.
    RegisterHam(Ham_Think, "hostage_entity", "on_hostage_think", 0)

    // the map's hostages go back to the map's own points every round: put the saved set back
    register_logevent("on_round_start", 2, "1=Round_Start")
}

public plugin_precache()
{
    // hostage_entity's Spawn precaches its own models, and the engine aborts with
    // "Precache can only be done in spawn functions" when a hostage is created at runtime.
    // Precaching those here is what makes amx_hostage_add safe in the middle of a round.
    engfunc(EngFunc_PrecacheModel, "models/hostage.mdl")
    engfunc(EngFunc_PrecacheModel, "models/scientist.mdl")

    // ... and the hostage voice lines, which Spawn also precaches.
    new snd[32]
    for (new i = 1; i <= 5; i++)
    {
        formatex(snd, charsmax(snd), "hostage/hos%d.wav", i)
        engfunc(EngFunc_PrecacheSound, snd)
    }

}



public plugin_cfg()
{
    new dir[160]
    get_configsdir(dir, charsmax(dir))
    get_mapname(g_map, charsmax(g_map))
    formatex(g_file, charsmax(g_file), "%s/hostages/%s.cfg", dir, g_map)

    // fresh map, fresh entities: nothing this plugin created exists yet
    for (new i; i < sizeof g_created; i++)
        g_created[i] = false

    // the map's own hostages are spawned a moment after the round starts
    set_task(2.0, "restore_saved", TASK_LOAD)
}

/** Map hostages: keep the engine AI (follow, rescue). Runtime-spawned ones: cancel the
 *  think, which would dereference AI state this entity never got, after settling it. */
public on_hostage_think(ent)
{
    if (!pev_valid(ent) || ent < 1 || ent >= sizeof g_created || !HG_MARK[ent]) return HAM_IGNORED

    settle_hostage(ent)

    set_pev(ent, pev_nextthink, 0.0)
    return HAM_SUPERCEDE
}

/** Drop a hostage onto the floor under it; falls back to EngFunc_DropToFloor. */
settle_hostage(ent)
{
    if (!pev_valid(ent)) return

    new Float:origin[3]
    pev(ent, pev_origin, origin)

    new Float:start[3], Float:end[3]
    start[0] = origin[0]; start[1] = origin[1]; start[2] = origin[2] + 32.0
    end[0]   = origin[0]; end[1]   = origin[1]; end[2]   = origin[2] - 256.0

    engfunc(EngFunc_TraceLine, start, end, 1, ent, 0)
    new Float:fraction
    get_tr2(0, TR_flFraction, fraction)
    if (fraction < 1.0)
    {
        new Float:hit[3]
        get_tr2(0, TR_vecEndPos, hit)
        origin[2] = hit[2]
        engfunc(EngFunc_SetOrigin, ent, origin)
    }
    else
    {
        engfunc(EngFunc_DropToFloor, ent)
    }

    new flags = pev(ent, pev_flags)
    set_pev(ent, pev_flags, flags | FL_ONGROUND)
}

/** A hostage map with no saved set gets one written from what the map itself placed, so
 *  every hostage map has a cfg to edit (an empty map writes nothing: a set of 0 points would
 *  look like a rescue to cs16_round_flow and end the round at spawn). Returns 1 when the file
 *  exists afterwards. */
seed_saved_if_missing()
{
    if (file_exists(g_file)) return 1

    new total = hostage_count()
    if (!total) return 0

    if (SaveSet() < 0)
    {
        log_amx("[hostage] %s: no saved set and could not write %s", g_map, g_file)
        return 0
    }

    log_amx("[hostage] %s: no saved set - wrote the map's %d hostage(s) to %s",
            g_map, total, g_file)
    return 1
}

/** Replace the map's hostages with the saved set, if there is one. */
public restore_saved()
{
    if (!seed_saved_if_missing()) return

    new total = ReadSet()
    if (!total)
    {
        log_amx("[hostage] %s is empty - keeping the map's own hostages", g_file)
        return
    }

    // No creation here: the metamod hostage_cap plugin owns the cap and spawns the
    // hostage itself at map load, where the game DLL's hostage manager picks it up and
    // it walks.  A hostage this plugin created mid-round never moved, and creating
    // them here is how the map ended up over its cap.
    new moved, created
    place_saved_set(total, moved, created, false)

    log_amx("[hostage] %s: moved %d map hostage(s), %d saved point(s) left to the cap plugin",
            g_map, moved, total - moved)

    if (moved)
        client_print(0, print_chat, "[hostage] map set loaded: %d moved", moved)
}

public cmd_add(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED

    new Float:origin[3], Float:angle[3]

    // a chat line ("say /hostage_add") never carries x y z, so it always places at the player
    new argc = read_argc()
    if (is_chat_cmd()) argc = 1

    if (argc >= 4)
    {
        new sx[24], sy[24], sz[24]
        read_argv(1, sx, charsmax(sx))
        read_argv(2, sy, charsmax(sy))
        read_argv(3, sz, charsmax(sz))
        origin[0] = str_to_float(sx)
        origin[1] = str_to_float(sy)
        origin[2] = str_to_float(sz)
        angle[0] = 0.0
        angle[1] = 0.0
        angle[2] = 0.0
    }
    else
    {
        if (!id)
        {
            console_print(id, "[hostage] from the console use: amx_hostage_add <x> <y> <z>")
            return PLUGIN_HANDLED
        }

        // simple: place the hostage where the player stands, no aim trace
        // (aim_point-based placement crashed the client on this build)
        pev(id, pev_origin, origin)
        new Float:va[3]
        pev(id, pev_v_angle, va)
        angle[0] = 0.0
        angle[1] = va[1]
        angle[2] = 0.0
        origin[2] += 4.0
    }

    if (!spawn_hostage(origin, angle))
    {
        console_print(id, "[hostage] could not create hostage_entity here")
        return PLUGIN_HANDLED
    }

    new count = hostage_count()
    client_print(id, print_chat, "[hostage] spawned at %.0f %.0f %.0f - %d on the map",
                 origin[0], origin[1], origin[2], count)

    // a hostage created at runtime has no CHostageManager slot, so on_hostage_think cancels
    // its think: it stands still and cannot be rescued until it is written into the map
    client_print(id, print_chat, "[hostage] it stands still, no rescue - /hostage_save, then tools/hostage_count.mjs <map> --from-config + changelevel")

    log_amx("[hostage] %d added a hostage at %.0f %.0f %.0f (%d total)",
            id, origin[0], origin[1], origin[2], count)
    return PLUGIN_HANDLED
}

public cmd_del(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED

    new ent
    new argc = read_argc()
    if (is_chat_cmd()) argc = 1     // chat removes the hostage you look at

    if (argc >= 4)
    {
        // amx_hostage_del x y z - the hostage sitting at (or next to) that point
        new sx[24], sy[24], sz[24]
        read_argv(1, sx, charsmax(sx))
        read_argv(2, sy, charsmax(sy))
        read_argv(3, sz, charsmax(sz))

        new Float:origin[3]
        origin[0] = str_to_float(sx)
        origin[1] = str_to_float(sy)
        origin[2] = str_to_float(sz)

        ent = nearest_hostage(origin, DEL_RADIUS)
        if (!ent)
        {
            console_print(id, "[hostage] no hostage within %.0f units of %.0f %.0f %.0f",
                          DEL_RADIUS, origin[0], origin[1], origin[2])
            if (id) client_print(id, print_chat, "[hostage] no hostage at that point")
            return PLUGIN_HANDLED
        }
    }
    else if (argc == 2)
    {
        // amx_hostage_del <entindex>
        new arg[12]
        read_argv(1, arg, charsmax(arg))
        ent = str_to_num(arg)

        if (!is_hostage(ent))
        {
            console_print(id, "[hostage] entity %d is not a hostage", ent)
            return PLUGIN_HANDLED
        }
    }
    else
    {
        if (!id)
        {
            console_print(id, "[hostage] from the console use: amx_hostage_del <x> <y> <z> or amx_hostage_del <entindex>")
            return PLUGIN_HANDLED
        }

        ent = aim_entity(id)
        if (!ent || !is_hostage(ent))
        {
            client_print(id, print_chat, "[hostage] you are not looking at a hostage")
            return PLUGIN_HANDLED
        }
    }

    if (ent < 1 || ent >= sizeof g_created || !HG_MARK[ent])
    {
        client_print(id, print_chat, "[hostage] that is one of the map's own hostages - removing it crashes the server")
        console_print(id, "[hostage] hostage %d is a map hostage and cannot be removed; move it with a saved set instead", ent)
        return PLUGIN_HANDLED
    }

    kill_hostage(ent)

    // a created hostage is removed from the world right away, so the count already dropped
    new left = hostage_count()
    if (id) client_print(id, print_chat, "[hostage] removed %d - %d left on the map", ent, left)
    console_print(id, "[hostage] removed %d - %d left on the map", ent, left)
    log_amx("[hostage] %d removed hostage %d (%d left)", id, ent, left)
    return PLUGIN_HANDLED
}

/**
 * Bring a hostage to the player, so a map's fixed hostage can be placed where you want it.
 * Chat: /hostage_move moves the hostage you are looking at. Console: `amx_hostage_move
 * <entindex>` moves that one, but the destination is a player's position, so it still needs
 * the command to come from a player (`/hostage_move`). The new spot is only kept if you
 * follow it with `amx_hostage_save`; the saved set is re-applied every round start.
 */
public cmd_move(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED

    if (!id)
    {
        console_print(id, "[hostage] amx_hostage_move needs a player: aim at a hostage and use /hostage_move")
        return PLUGIN_HANDLED
    }

    new ent
    if (!is_chat_cmd() && read_argc() >= 2)
    {
        new arg[12]
        read_argv(1, arg, charsmax(arg))
        ent = str_to_num(arg)
        if (!is_hostage(ent)) ent = 0
    }

    if (!ent) ent = aim_entity(id)

    if (!ent || !is_hostage(ent))
    {
        client_print(id, print_chat, "[hostage] look at a hostage first")
        return PLUGIN_HANDLED
    }

    new Float:origin[3], Float:ang[3], Float:newAng[3]
    pev(id, pev_origin, origin)
    pev(id, pev_v_angle, ang)
    newAng[0] = 0.0
    newAng[1] = ang[1]
    newAng[2] = 0.0

    engfunc(EngFunc_SetOrigin, ent, origin)
    set_pev(ent, pev_angles, newAng)
    set_pev(ent, pev_v_angle, newAng)
    settle_hostage(ent)

    pev(ent, pev_origin, origin)
    client_print(id, print_chat, "[hostage] hostage %d moved to you (%.0f %.0f %.0f) - /hostage_save to keep it",
                 ent, origin[0], origin[1], origin[2])
    console_print(id, "[hostage] moved %d to %.1f %.1f %.1f", ent, origin[0], origin[1], origin[2])
    log_amx("[hostage] %d moved hostage %d to %.1f %.1f %.1f", id, ent, origin[0], origin[1], origin[2])
    return PLUGIN_HANDLED
}

/** True when the command came in as a chat line ("say /hostage_add"), not from console. */
is_chat_cmd()
{
    new cmd[8]
    read_argv(0, cmd, charsmax(cmd))
    return equal(cmd, "say") ? 1 : 0
}

/** The hostage closest to a point, 0 when none is within `radius` units. */
nearest_hostage(const Float:origin[3], Float:radius)
{
    new best, Float:bestDist = radius
    new Float:entOrigin[3]
    new ent = -1

    while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "hostage_entity")) > 0)
    {
        pev(ent, pev_origin, entOrigin)

        new Float:dist = vector_distance(origin, entOrigin)
        if (dist <= bestDist)
        {
            bestDist = dist
            best = ent
        }
    }

    return best
}

new g_clearList[64]
new g_clearCount
new g_clearIdx
new g_clearTask

public cmd_clear(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED

    // collect the hostiges first, then remove them one at a time over the next
    // few frames. Removing them all in one frame crashes HLDS on this build
    // (bots/round-end logic trips over the sudden disappearance).
    g_clearCount = 0
    g_clearIdx = 0
    new ent = -1, next, kept
    while ((next = engfunc(EngFunc_FindEntityByString, ent, "classname", "hostage_entity")) > 0)
    {
        // only entities this plugin created (HG_MARK) can be removed: the map's own hostages
        // are tracked by CHostageManager, and deleting one leaves a dangling slot that crashes
        // HLDS on the next hostage think (03:13:34 crash, hostage 127)
        if (pev_valid(next) && next < sizeof g_created && HG_MARK[next] && g_clearCount < 64)
            g_clearList[g_clearCount++] = next
        else if (pev_valid(next))
            kept++
        ent = next
    }

    if (!g_clearCount)
    {
        client_print(id, print_chat, "[hostage] only the map's own %d hostages are here - they cannot be removed safely", kept)
        console_print(id, "[hostage] nothing to clear: %d map hostages stay (removing them crashes the server)", kept)
        return PLUGIN_HANDLED
    }

    if (kept)
        console_print(id, "[hostage] %d map hostage(s) left alone, %d plugin hostage(s) will be removed", kept, g_clearCount)

    client_print(id, print_chat, "[hostage] clearing %d hostages...", g_clearCount)
    log_amx("[hostage] %d clearing %d hostages (staggered)", id, g_clearCount)

    if (g_clearTask) remove_task(g_clearTask)
    g_clearTask = 7303
    set_task(0.1, "task_clear_one", g_clearTask, _, _, "b")
    return PLUGIN_HANDLED
}

public task_clear_one()
{
    if (g_clearIdx >= g_clearCount)
    {
        remove_task(g_clearTask)
        g_clearTask = 0
        g_clearCount = 0
        g_clearIdx = 0
        client_print(0, print_chat, "[hostage] clear done")
        log_amx("[hostage] staggered clear finished")
        return
    }

    new ent = g_clearList[g_clearIdx++]
    if (pev_valid(ent))
        engfunc(EngFunc_RemoveEntity, ent)
}

public cmd_count(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED

    new count = hostage_count()
    client_print(id, print_chat, "[hostage] %d hostages on %s", count, g_map)
    console_print(id, "[hostage] %d hostages on %s", count, g_map)
    return PLUGIN_HANDLED
}

public cmd_save(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED

    new total = SaveSet()
    if (total < 0)
    {
        console_print(id, "[hostage] could not write %s", g_file)
        client_print(id, print_chat, "[hostage] could not write the file, see the server log")
        return PLUGIN_HANDLED
    }

    client_print(id, print_chat, "[hostage] saved %d hostages for %s", total, g_map)
    log_amx("[hostage] %d saved %d hostages for %s to %s", id, total, g_map, g_file)
    return PLUGIN_HANDLED
}

public cmd_load(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED

    if (!file_exists(g_file))
    {
        console_print(id, "[hostage] no saved set for %s (%s)", g_map, g_file)
        return PLUGIN_HANDLED
    }

    new total = ReadSet()

    new moved, created
    place_saved_set(total, moved, created)

    client_print(id, print_chat, "[hostage] loaded %d moved, %d new of %d saved", moved, created, total)
    console_print(id, "[hostage] loaded %d moved, %d new of %d saved from %s", moved, created, total, g_file)
    return PLUGIN_HANDLED
}

/** Put the saved set on the map without throwing away the map's own hostages: they are
 *  moved to the saved origins, which keeps the engine AI that makes a hostage follow a CT
 *  for rescue. Only the saved points the map has no hostage for become new entities, and
 *  those stand still on purpose (on_hostage_think cancels their think). Leftover map
 *  hostages are left where the map put them instead of being deleted. */
place_saved_set(total, &moved, &created, bool:allowCreate = true)
{
    new i
    new ent = -1

    while (i < total && (ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "hostage_entity")) > 0)
    {
        if (!pev_valid(ent)) continue

        engfunc(EngFunc_SetOrigin, ent, g_orig[i])
        set_pev(ent, pev_angles, g_ang[i])
        set_pev(ent, pev_v_angle, g_ang[i])
        settle_hostage(ent)
        moved++
        i++
    }

    if (!allowCreate) return

    // Never go past the cap.  hostage_cap_value is the metamod plugin's var (0 when the
    // plugin is not loaded: then the old behaviour stands, and it cannot know the cap).
    new cap = get_cvar_num("hostage_cap_value")

    for (; i < total; i++)
    {
        if (cap > 0 && moved + created >= cap) break
        if (spawn_hostage(g_orig[i], g_ang[i])) created++
    }
}

/** The map's hostages respawn at the map's own points every round, so the saved set has to
 *  be put back each round start or a placement only lasts until the first round ends. Only
 *  existing hostages are moved here - creating the extra points again every round would
 *  leave a pile of duplicates on the map. */
public on_round_start()
{
    // also covers a map whose hostages only spawned after restore_saved ran
    if (!seed_saved_if_missing()) return
    set_task(1.0, "reapply_saved", TASK_REAPPLY)
}

public reapply_saved()
{
    new total = ReadSet()
    if (!total) return

    new moved, created
    place_saved_set(total, moved, created, false)

    if (moved)
        log_amx("[hostage] %s: put %d hostage(s) back on the saved points (round start)", g_map, moved)
}

public cmd_reset(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED

    if (file_exists(g_file))
        delete_file(g_file)

    client_print(id, print_chat, "[hostage] saved set for %s deleted", g_map)
    console_print(id, "[hostage] saved set for %s deleted (%s)", g_map, g_file)
    return PLUGIN_HANDLED
}

/** The entity under the player's crosshair, 0 when the trace hits nothing. */
aim_entity(id)
{
    new Float:eye[3], Float:vofs[3], Float:ang[3], Float:end[3], Float:fwd[3]

    pev(id, pev_origin, eye)
    pev(id, pev_view_ofs, vofs)
    eye[0] += vofs[0]
    eye[1] += vofs[1]
    eye[2] += vofs[2]

    pev(id, pev_v_angle, ang)
    engfunc(EngFunc_MakeVectors, ang)
    global_get(glb_v_forward, fwd)

    end[0] = eye[0] + fwd[0] * 8192.0
    end[1] = eye[1] + fwd[1] * 8192.0
    end[2] = eye[2] + fwd[2] * 8192.0

    engfunc(EngFunc_TraceLine, eye, end, 0, id, 0)

    return get_tr2(0, TR_pHit)
}

bool:is_hostage(ent)
{
    if (ent <= 0 || !pev_valid(ent)) return false

    new class[32]
    pev(ent, pev_classname, class, charsmax(class))
    return bool:equal(class, "hostage_entity")
}

spawn_hostage(const Float:origin[3], const Float:angle[3])
{
    new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "hostage_entity"))
    if (!pev_valid(ent)) return 0

    set_pev(ent, pev_origin, origin)
    set_pev(ent, pev_angles, angle)
    set_pev(ent, pev_v_angle, angle)

    dllfunc(DLLFunc_Spawn, ent)

    if (!pev_valid(ent)) return 0

    // marks it for on_hostage_think: created here, so no engine AI state to think with
    if (ent > 0 && ent < sizeof g_created)
        HG_MARK[ent] = true

    // re-assert the position after spawn: the engine links the entity into the world
    // during Spawn, and a stale link from the pre-spawn origin is what crashes HLDS
    // when the hostage is later touched by a bot or by +use.
    engfunc(EngFunc_SetOrigin, ent, origin)
    set_pev(ent, pev_angles, angle)
    // make sure the client has a real bounding box to render/collide with
    set_pev(ent, pev_solid, SOLID_BBOX)
    new Float:mins[3] = {-16.0, -16.0, 0.0}
    new Float:maxs[3] = {16.0, 16.0, 72.0}
    engfunc(EngFunc_SetSize, ent, mins, maxs)

    // schedule a think so settle_hostage() runs once the entity is fully in the world
    // (DropToFloor at spawn time often misses because the entity is not linked yet)
    set_pev(ent, pev_nextthink, get_gametime() + 0.1)

    // best-effort settle now too
    settle_hostage(ent)
    if (!pev_valid(ent)) return 0

    return ent
}

/**
 * Remove a runtime hostage (HG_MARK). A map hostage is left alone: it has a CHostageManager
 * slot, so removing the entity (dump 20261124_031334) or killing it (03:24:48) leaves the
 * manager with a dangling slot and HLDS dies on the next hostage think. There is no safe
 * script-side way to delete a hostage the map placed.
 */
kill_hostage(ent)
{
    if (!pev_valid(ent)) return
    if (ent < 1 || ent >= sizeof g_created || !HG_MARK[ent]) return

    HG_MARK[ent] = false     // the slot is reused by the next entity: never leave the mark on
    engfunc(EngFunc_RemoveEntity, ent)
}

hostage_count()
{
    new count
    new ent = -1
    while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "hostage_entity")) > 0)
        count++
    return count
}

public cmd_list(id, level, cid)
{
    if (!cmd_access(id, level, cid, 0)) return PLUGIN_HANDLED

    new total = ReadSet()
    if (!total)
    {
        console_print(id, "[hostage] no saved set for %s (%s)", g_map, g_file)
        if (id) client_print(id, print_chat, "[hostage] no saved set for %s", g_map)
        return PLUGIN_HANDLED
    }

    console_print(id, "[hostage] %s: %d saved point(s) in %s", g_map, total, g_file)
    for (new i; i < total; i++)
        console_print(id, "[hostage] %2d. %.1f %.1f %.1f yaw %.1f",
                      i + 1, g_orig[i][0], g_orig[i][1], g_orig[i][2], g_ang[i][1])

    if (id) client_print(id, print_chat, "[hostage] %d saved point(s), details in the console", total)
    return PLUGIN_HANDLED
}

/** Remove one point from the saved file (1-based index, as amx_hostage_list prints it). */
public cmd_unsave(id, level, cid)
{
    if (!cmd_access(id, level, cid, 2)) return PLUGIN_HANDLED

    new arg[12]
    read_argv(is_chat_cmd() ? 2 : 1, arg, charsmax(arg))
    new n = str_to_num(arg)

    new total = ReadSet()
    if (n < 1 || n > total)
    {
        console_print(id, "[hostage] saved point %d does not exist (%d saved)", n, total)
        if (id) client_print(id, print_chat, "[hostage] no saved point %d", n)
        return PLUGIN_HANDLED
    }

    for (new i = n - 1; i < total - 1; i++)
    {
        g_orig[i][0] = g_orig[i + 1][0]
        g_orig[i][1] = g_orig[i + 1][1]
        g_orig[i][2] = g_orig[i + 1][2]
        g_ang[i][1]  = g_ang[i + 1][1]
    }
    total--

    if (!WriteSet(total))
    {
        console_print(id, "[hostage] could not write %s", g_file)
        return PLUGIN_HANDLED
    }

    client_print(id, print_chat, "[hostage] removed saved point %d - %d left", n, total)
    console_print(id, "[hostage] removed saved point %d - %d left in %s", n, total, g_file)
    log_amx("[hostage] %d removed saved point %d of %s (%d left)", id, n, g_map, total)
    return PLUGIN_HANDLED
}

/** Write g_orig / g_ang back to g_file, 1 on success. */
WriteSet(total)
{
    new dir[160]
    get_configsdir(dir, charsmax(dir))

    new folder[200]
    formatex(folder, charsmax(folder), "%s/hostages", dir)
    if (!dir_exists(folder))
        mkdir(folder)

    new f = fopen(g_file, "wt")
    if (!f) return 0

    fprintf(f, "// %s hostage set - x y z yaw^n", g_map)
    for (new i; i < total; i++)
        fprintf(f, "%.1f %.1f %.1f %.1f^n",
                g_orig[i][0], g_orig[i][1], g_orig[i][2], g_ang[i][1])

    fclose(f)
    return 1
}

/** Load the saved set into g_orig / g_ang, return how many lines were read. */
ReadSet()
{
    new f = fopen(g_file, "rt")
    if (!f) return 0

    new total
    new line[128], sx[24], sy[24], sz[24], syaw[24]

    while (total < MAX_SET && fgets(f, line, charsmax(line)))
    {
        trim(line)
        if (!line[0] || line[0] == ';' || (line[0] == '/' && line[1] == '/')) continue

        new args = parse(line, sx, charsmax(sx), sy, charsmax(sy), sz, charsmax(sz), syaw, charsmax(syaw))
        if (args < 3) continue

        g_orig[total][0] = str_to_float(sx)
        g_orig[total][1] = str_to_float(sy)
        g_orig[total][2] = str_to_float(sz)
        g_ang[total][0] = 0.0
        g_ang[total][1] = syaw[0] ? str_to_float(syaw) : 0.0
        g_ang[total][2] = 0.0
        total++
    }

    fclose(f)
    return total
}

/** Write every hostage on the map, return the count, -1 on a write error. */
SaveSet()
{
    new dir[160]
    get_configsdir(dir, charsmax(dir))

    new folder[200]
    formatex(folder, charsmax(folder), "%s/hostages", dir)
    if (!dir_exists(folder))
        mkdir(folder)

    new f = fopen(g_file, "wt")
    if (!f) return -1

    fprintf(f, "// %s hostage set - x y z yaw^n", g_map)

    new total
    new ent = -1
    new Float:origin[3], Float:angles[3]

    while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "hostage_entity")) > 0)
    {
        pev(ent, pev_origin, origin)
        pev(ent, pev_angles, angles)
        fprintf(f, "%.1f %.1f %.1f %.1f^n", origin[0], origin[1], origin[2], angles[1])
        total++
    }

    fclose(f)
    return total
}
