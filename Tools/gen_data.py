#!/usr/bin/env python3
"""Generates Data/Recipes.lua, Data/Items.lua and Data/Npcs.lua for Bylund Professions.

    python Tools/gen_data.py                  # the latest wowf build
    python Tools/gen_data.py 1.60.1.71619     # a given build

Sources
  wago.tools DB2 (product wowf): recipes, yellow/grey limits, materials, products, recipe items, cooldowns, prices.
  What's Training + Recipe Sources (Sveng, MIT license, see Data/LICENSE-WhatsTraining.txt), the installed
  Forever part ("Camelot"): who teaches the recipe, fee, skill needed, ranks and NPC positions. The data is copied
  here; the addon never reads What's Training in the game.
  LibPeriodicTable-3.1 (LGPL-2.1): the list of materials sold by vendors.
The CSV files are cached in %TEMP%\\bylundprofessions_db2\\<build>\\. The output is byte-stable for the same input.
"""
import collections, csv, json, os, re, shutil, sys, tempfile, urllib.request
from lupa import LuaRuntime

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.dirname(HERE)
ADDONS = os.path.dirname(ADDON)
WT = os.path.join(ADDONS, "WhatsTraining")
WTS = os.path.join(ADDONS, "WhatsTraining_RecipeSources")
UA = {"User-Agent": "Mozilla/5.0 gen_data"}
LPT = ("https://raw.githubusercontent.com/doadin/libperiodictable-3-1/130c6a9f73671f4ba80d17caa95f2f4cf3dbf81c/"
       "LibPeriodicTable-3.1-Tradeskill/LibPeriodicTable-3.1-Tradeskill.lua")
# profession -> file name in What's Training. Mining is only there for smelting (intermediates).
PROFS = {129: ("First Aid", "FirstAid"), 164: ("Blacksmithing",) * 2, 165: ("Leatherworking",) * 2,
         171: ("Alchemy",) * 2, 185: ("Cooking",) * 2, 186: ("Mining",) * 2, 197: ("Tailoring",) * 2,
         202: ("Engineering",) * 2, 333: ("Enchanting",) * 2}
SCROLL_SUB = {165: 1, 197: 2, 202: 3, 164: 4, 185: 5, 171: 6, 129: 7, 333: 8}  # subclass of the Recipe class (9)
RANKS = {"Journeyman": 150, "Expert": 225, "Artisan": 300}
COOLDOWN_MS = 60_000
csv.field_size_limit(1 << 30)


def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=180) as r:
        return r.read()


def cached(build, name, url):
    d = os.path.join(tempfile.gettempdir(), "bylundprofessions_db2", build)
    os.makedirs(d, exist_ok=True)
    p = os.path.join(d, name)
    if not os.path.exists(p):
        print("  download", url)
        data = get(url)
        if len(data) < 100 or data[:1] == b"<":
            sys.exit(f"unexpected answer from {url}")
        with open(p, "wb") as f:
            f.write(data)
    return p


def num(row, key):
    v = row.get(key) or "0"
    try:
        return int(v)
    except ValueError:
        return float(v)


def q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ") + '"'


def n(v):
    return f"{v:.10g}" if isinstance(v, float) else str(v)


def write(name, lines):
    with open(os.path.join(ADDON, "Data", name), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"  wrote Data/{name}: {sum(map(len, lines)) // 1024} KB")


def lua():
    return LuaRuntime(unpack_returned_tuples=True, register_eval=False, register_builtins=False)


def seq(t):
    return [t[i] for i in range(1, len(t) + 1)] if t else []


def load_wt():
    """[profession] -> list of records, plus the NPC table and the sources per recipe."""
    L = lua()
    run = L.eval("function(src, ns) local f = assert(load(src)); f('WT', ns) end")
    ns = L.eval("{ L = setmetatable({}, { __index = function(_, k) return k end }) }")
    out = {}
    for pid, (_, fn) in PROFS.items():
        run(open(os.path.join(WT, "Crafting", "Recipes", "Camelot", fn + ".lua"), encoding="utf-8").read(), ns)
        out[pid] = seq(ns.Recipes[pid])
    base = os.path.join(WTS, "Camelot")
    run(open(os.path.join(base, "Data.lua"), encoding="utf-8").read(), ns)
    for _, fn in PROFS.values():
        run(open(os.path.join(base, fn + ".lua"), encoding="utf-8").read(), ns)
    data = L.globals().WhatsTraining_RecipeSourcesData
    return out, data.sources, data.recipes, L


def main():
    build = sys.argv[1] if len(sys.argv) > 1 else json.loads(get("https://wago.tools/api/builds"))["wowf"][0]["version"]
    print("Bylund Professions data for", build)
    stats = collections.Counter()

    def t(name):
        p = cached(build, name + ".csv", f"https://wago.tools/db2/{name}/csv?build={build}")
        with open(p, encoding="utf-8", newline="") as f:
            return list(csv.DictReader(f))

    child = {num(r, "ID"): num(r, "ParentSkillLineID") for r in t("SkillLine")}
    names = {num(r, "ID"): r["Name_lang"] for r in t("SpellName")}
    sparse = {num(r, "ID"): r for r in t("ItemSparse")}
    item_rows = {num(r, "ID"): r for r in t("Item")}
    cooldown = {num(r, "SpellID") for r in t("SpellCooldowns")
                if max(num(r, "RecoveryTime"), num(r, "CategoryRecoveryTime")) > COOLDOWN_MS}

    reagents = {}
    for r in t("SpellReagents"):
        bag = collections.Counter()
        for i in range(8):
            it, c = num(r, f"Reagent_{i}"), num(r, f"ReagentCount_{i}")
            if it > 0 and c > 0:
                bag[it] += c
        if bag:
            reagents[num(r, "SpellID")] = sorted(bag.items())
    creates, learns = {}, {}
    for r in sorted(t("SpellEffect"), key=lambda r: (num(r, "DifficultyID"), num(r, "EffectIndex"))):
        s = num(r, "SpellID")
        if num(r, "Effect") == 24 and num(r, "EffectItemType") > 0:
            creates.setdefault(s, (num(r, "EffectItemType"), max(num(r, "EffectBasePointsF"), 1)))
        elif num(r, "Effect") == 36 and num(r, "EffectTriggerSpell") > 0:
            learns[s] = num(r, "EffectTriggerSpell")

    recipes = {}
    for r in t("SkillLineAbility"):
        line = num(r, "SkillLine")
        prof = line if line in PROFS else child.get(line)
        spell = num(r, "Spell")
        if prof not in PROFS or spell in recipes or not reagents.get(spell):
            continue
        rg, out = reagents[spell], creates.get(spell)
        if any(i not in sparse for i, _ in rg) or (out and out[0] not in sparse):
            stats["skipped: items not in the client"] += 1
            continue
        y, x = num(r, "TrivialSkillLineRankLow"), num(r, "TrivialSkillLineRankHigh")
        rec = {"p": prof, "n": names.get(spell, "?"), "r": rg, "su": max(num(r, "NumSkillUps"), 1), "need": num(r, "MinSkillLineRank")}
        if x >= y and x > 1:
            rec["y"], rec["x"] = y, x
        if out:
            rec["out"], rec["q"] = out
        if spell in cooldown:
            rec["cd"] = True
        recipes[spell] = rec

    # recipe item -> recipe (fallback when What's Training has no "teach")
    effect_spell = {num(r, "ID"): num(r, "SpellID") for r in t("ItemEffect")}
    scroll_of = {}
    for r in t("ItemXItemEffect"):
        it = num(r, "ItemID")
        if it in sparse and num(item_rows.get(it, {}), "ClassID") == 9:
            teach = effect_spell.get(num(r, "ItemEffectID"), 0)
            spell = learns.get(teach) or teach
            if spell in recipes:
                scroll_of[spell] = min(it, scroll_of.get(spell, it))

    wt, sources, wsrc, L = load_wt()
    side = {"Horde": "H", "Alliance": "A"}
    ranks, npcs, groups, group_ids = {}, {}, [], {}

    def npc(sid):
        s = sources[sid]
        if not s or s.kind != "npc":
            return None
        if s.id not in npcs:
            place = None
            for p in seq(s.places):
                pins = seq(p.pins)
                if len(pins) >= 2 and p.map:
                    place = (p.map, pins[0], pins[1])
                    break
            npcs[s.id] = (s.name, side.get(s.side), place)
        return s.id

    def group(ids):
        key = tuple(sorted({i for i in (npc(x) for x in seq(ids)) if i}))
        if not key:
            return None
        if key not in group_ids:
            groups.append(key)
            group_ids[key] = len(groups)
        return group_ids[key]

    for pid, entries in wt.items():
        for e in entries:
            src = set(seq(e.source))
            ws = wsrc[e.spell]
            if e.rank:
                rk = {"cap": RANKS[e.rank], "spell": e.spell, "name": e.rank, "skill": e.skill, "level": e.level or 0}
                if "trainer" in src:
                    rk["cost"] = e.cost
                    rk["t"] = group(ws.trainers) if ws and ws.trainers else None
                elif e.teach:
                    rk["book"] = e.teach
                    row = sparse.get(e.teach)
                    if row:
                        rk["cost"] = num(row, "BuyPrice") // max(num(row, "VendorStackCount"), 1)
                    rk["v"] = group(ws.vendors) if ws and ws.vendors else None
                else:
                    rk["quest"] = True
                ranks.setdefault(pid, []).append(rk)
                continue
            rec = recipes.get(e.spell)
            if not rec:
                stats["What's Training recipe without DB2 data"] += 1
                continue
            rec["need"] = e.skill or 1
            rec["known"] = True
            if e.autoLearned or (not src and (e.skill or 0) <= 1):
                rec["auto"] = True
            if "trainer" in src and e.cost:
                rec["fee"] = e.cost
                if ws and ws.trainers:
                    rec["t"] = group(ws.trainers)
            if e.teach and e.teach in sparse:
                rec["scroll"] = e.teach
                if e.bound:
                    rec["bop"] = True
            # can be bought for gold from a vendor: not reputation or Favor recipes
            if "vendor" in src and e.teach and not e.reputation and not e.merchantFavor:
                rec["sold"] = True
                if ws and ws.vendors:
                    rec["v"] = group(ws.vendors)
            if e.reputation:
                rec["rep"] = True
            if e.spec:
                rec["spec"] = e.spec
            if side.get(e.faction):
                rec["fac"] = side[e.faction]
            if side.get(e.vendorFaction or e.sourceFaction) and "vendor" in src:
                rec["vfac"] = side[e.vendorFaction or e.sourceFaction]
    for spell, rec in recipes.items():
        if "scroll" not in rec and spell in scroll_of:
            it = scroll_of[spell]
            rec["scroll"] = it
            rec["need"] = max(rec["need"], num(sparse[it], "RequiredSkillRank"))
            if num(sparse[it], "Bonding") == 1:
                rec["bop"] = True

    wanted = {}
    for rec in recipes.values():
        for i, _ in rec["r"]:
            wanted[i] = True
        for k in ("out", "scroll"):
            if k in rec:
                wanted[rec[k]] = True
    for rs in ranks.values():
        for rk in rs:
            if rk.get("book") in sparse:
                wanted[rk["book"]] = True
    with open(cached("lpt", "lpt.lua", LPT), encoding="utf-8", errors="replace") as f:
        m = re.search(r'\["Tradeskill\.Mat\.BySource\.Vendor"\]\s*=\s*"([^"]*)"', f.read())
    vendor = {int(e.split(":")[0]) for e in m.group(1).split(",")}

    head = [f"-- Generated by Tools/gen_data.py from wago.tools DB2 (wowf {build}) and What's Training (MIT, Sveng). Do not edit by hand."]
    il = head + [
        "-- [itemID] = { n = name, s = a vendor pays, b = vendor price each, v = true: sold by a vendor, st = stack, bop }",
        "local _, ns = ...", "ns.Items = {"]
    for i in sorted(wanted):
        r = sparse[i]
        b = num(r, "BuyPrice") / max(num(r, "VendorStackCount"), 1)
        fs = [f"n = {q(r['Display_lang'])}"]
        if num(r, "SellPrice") > 0:
            fs.append(f"s = {num(r, 'SellPrice')}")
        if b > 0:
            fs.append(f"b = {n(b)}")
        if i in vendor and b > 0:
            fs.append("v = true")
            stats["vendor materials"] += 1
        if num(r, "Stackable") > 1:
            fs.append(f"st = {num(r, 'Stackable')}")
        if num(r, "Bonding") == 1:
            fs.append("bop = true")
        il.append(f"  [{i}] = {{ {', '.join(fs)} }},")
    il.append("}")
    write("Items.lua", il)

    rl = head + [
        "-- [spell] = { p = profession, n = name, need = skill to learn, y/x = yellow/grey limit (missing = never gives skill), su = points",
        "--   per skill-up, r = { item, count, ... }, out/q = product and count, cd = cooldown, auto = comes with the profession,",
        "--   fee = trainer fee, t = trainer group, scroll = recipe item, bop = the item is soulbound, sold = sold by a vendor",
        "--   for gold, v = vendor group, vfac = the vendor's side, rep = needs reputation, spec = specialization, fac = A/H, nosrc = unknown source }",
        "local _, ns = ...", f'ns.DATA_BUILD = "{build}"', "ns.Professions = {"]
    for pid, (nm, _) in sorted(PROFS.items()):
        fs = [f"n = {q(nm)}"]
        if pid in SCROLL_SUB:
            fs.append(f"sub = {SCROLL_SUB[pid]}")
        if pid == 186:
            fs.append("helper = true")
        rl.append(f"  [{pid}] = {{ {', '.join(fs)} }},")
    rl += ["}", "ns.Ranks = {"]
    for pid in sorted(ranks):
        rl.append(f"  [{pid}] = {{")
        for rk in sorted(ranks[pid], key=lambda r: r["cap"]):
            fs = [f"cap = {rk['cap']}", f"name = {q(rk['name'])}", f"spell = {rk['spell']}", f"skill = {rk['skill']}", f"level = {rk['level']}"]
            fs += [f"{k} = {rk[k]}" for k in ("cost", "t", "book", "v") if rk.get(k)]
            if rk.get("quest"):
                fs.append("quest = true")
            rl.append(f"    {{ {', '.join(fs)} }},")
        rl.append("  },")
    rl += ["}", "ns.Recipes = {"]
    per = collections.Counter()
    for s in sorted(recipes):
        r = recipes[s]
        per[PROFS[r["p"]][0]] += 1
        fs = [f"p = {r['p']}", f"n = {q(r['n'])}", f"need = {r['need']}"]
        if "x" in r:
            fs.append(f"y = {r['y']}, x = {r['x']}")
        if r["su"] > 1:
            fs.append(f"su = {r['su']}")
        fs.append("r = { " + ", ".join(f"{i}, {c}" for i, c in r["r"]) + " }")
        if "out" in r:
            fs.append(f"out = {r['out']}, q = {n(r['q'])}")
        fs += [f"{k} = {r[k]}" for k in ("fee", "t", "scroll", "v", "spec") if r.get(k)]
        fs += [f"{k} = {q(r[k])}" for k in ("fac", "vfac") if r.get(k)]
        fs += [f"{k} = true" for k in ("cd", "auto", "bop", "sold", "rep") if r.get(k)]
        if not r.get("known"):
            fs.append("nosrc = true")
            stats["recipes without a known source"] += 1
        rl.append(f"  [{s}] = {{ {', '.join(fs)} }},")
        for k in ("cd", "fee", "scroll", "sold"):
            if r.get(k):
                stats["recipes with " + k] += 1
    rl.append("}")
    write("Recipes.lua", rl)

    nl = head + ["-- ns.Npcs[id] = { name, side (A/H or nil), map, x, y };  ns.NpcGroups[n] = { id, ... } (trainers or vendors)",
                 "local _, ns = ...", "ns.Npcs = {"]
    for i in sorted(npcs):
        nm, sd, pl = npcs[i]
        nl.append(f"  [{i}] = {{ {q(nm)}, {q(sd) if sd else 'nil'}" + (f", {pl[0]}, {n(pl[1])}, {n(pl[2])}" if pl else "") + " },")
    nl += ["}", "ns.NpcGroups = {"] + [f"  {{ {', '.join(map(str, g))} }}," for g in groups] + ["}"]
    write("Npcs.lua", nl)
    shutil.copyfile(os.path.join(WT, "LICENSE"), os.path.join(ADDON, "Data", "LICENSE-WhatsTraining.txt"))
    for k, v in sorted(stats.items()):
        print(f"  {k}: {v}")
    print("  recipes:", dict(per), "npcs:", len(npcs), "groups:", len(groups))


main()
