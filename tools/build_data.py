"""Builds Data.lua: every music track in the installed WoW Forever client, its
length, and which tracks the game plays in each zone.

Usage: python tools/build_data.py [--game <WoW folder>] [--listfile <csv>] [--refresh]

Sources:
- The local install (tools/casc.py): which files the build has, and the audio
  itself, read only to measure how long each track runs.
- The community listfile (github.com/wowdev/wow-listfile) for file names.
  Downloaded to tools/cache/ (about 150 MB) unless --listfile points at a copy.
- wago.tools DB2 exports, product wowf, for the zone and building-interior tables.

--refresh downloads the listfile and tables again. Run this after a client
patch that adds music.
"""
import argparse
import csv
import os
import re
import struct
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from casc import Casc  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
CACHE = os.path.join(HERE, "cache")
LISTFILE_URL = "https://github.com/wowdev/wow-listfile/releases/latest/download/community-listfile.csv"
TABLES = ("ZoneMusic", "ZoneIntroMusicTable", "SoundKitEntry", "AreaTable", "Map")

# Folder under sound/music -> the name shown in the addon, in display order.
CATEGORIES = [
    ("forever-new", "Forever"),
    ("forever-classic", "Forever: classic themes"),
    ("zonemusic", "Zone music"),
    ("citymusic", "City music"),
    ("musical moments", "Musical moments"),
    ("event", "Events"),
    ("worldevents", "Events"),
    ("gluescreenmusic", "Login screens"),
    ("classic", "Classic Era"),
    ("cataclysm", "Cataclysm"),
    ("pandaria", "Mists of Pandaria"),
    ("draenor", "Warlords of Draenor"),
    ("legion", "Legion"),
    ("battleforazeroth", "Battle for Azeroth"),
    ("shadowlands", "Shadowlands"),
    ("dragonflight", "Dragonflight"),
    ("warwithin", "The War Within"),
    ("midnight", "Midnight"),
    ("rtc", "Cutscene sounds"),
]
OTHER = "Other"

# Words that mark a variant of a theme, dropped from the end to find its group.
VARIANT = re.compile(r"^(\d+[a-z]?|[a-z]|[a-z]\d+|intro|moment|zone|main|uu|gu|gd|hero|vox)$")
SMALL = {"of", "the", "and", "in", "to", "a", "for", "on"}
FIXES = {
    "ahnqiraj": "Ahn'Qiraj", "zulaman": "Zul'Aman", "zulgurub": "Zul'Gurub", "pvp": "PvP",
    "darnasssus": "Darnassus", "terrokar": "Terokkar", "hyjalextwalk": "Hyjal Exterior Walk",
    "bc": "Burning Crusade", "wotlk": "Wrath of the Lich King", "wow": "World of Warcraft",
    "bccredits": "Burning Crusade Credits", "amb": "Ambient", "zalazanes": "Zalazane's",
    "malornes": "Malorne's", "mournings": "Mourning's", "twilights": "Twilight's",
    "wheelers": "Wheeler's", "weavers": "Weaver's", "soggyplace": "Soggy Place",
    "barrendry": "Barren Dry", "cursedland": "Cursed Land", "evilforest": "Evil Forest",
    "enchantedforest": "Enchanted Forest", "cavernsoftime": "Caverns of Time",
    "darkmoonfaire": "Darkmoon Faire", "ghostmusic": "Ghost Music", "sholazarbasin": "Sholazar Basin",
    "tavernalliance": "Tavern Alliance", "taverndwarf": "Tavern Dwarf", "tavernhorde": "Tavern Horde",
    "tavernhuman": "Tavern Human", "tavernnightelf": "Tavern Night Elf", "tavernorc": "Tavern Orc",
    "tavernpirate": "Tavern Pirate", "taverntauren": "Tavern Tauren", "tavernundead": "Tavern Undead",
    "thunderbluff": "Thunder Bluff", "wanderingisle": "Wandering Isle", "gnomeragon": "Gnomeregan",
    "heros": "Hero's", "guldans": "Gul'dan's", "kelthuzad": "Kel'Thuzad", "nzoth": "N'Zoth",
    "brazens": "Brazen's", "chieftans": "Chieftains", "zf": "Zul'Farrak", "pt": "Part",
    "ext": "Exterior", "int": "Interior", "orch": "Orchestral", "aspirants": "Aspirant's",
    "amaras": "Amara's", "durn": "Durnholde", "fx": "FX", "med": "Medium",
}

# Older files run their words together ("dayevilforest01"). A name is split only
# when every piece of it is in this list.
VOCAB = set("""
a abandoned abomination action adventure ahnqiraj alliance amaras anduin angelic arathi area arena
ashvane aspirants awaken azurespan balloon barren base battle battlefield be before big blood bolt
bone boss brackenhide brazens burn bwonsamdi canticle caverns celestial cellar center chest
chieftans cinderwold city clans classic cold combat company countryside cursed dalaran dark
darkmoon darkness darnassus dawn dawns day death decadence demon desert devouring domination dragon
dry durn durnholde dwarf elderwild eldrendar elves embers emerald enchanted end entrance escape
eternal ethereal evil exodar expo ext exterior faire fire firelands five flight foothills forbidden
forest freehold frostwyrm fx gather general ghost gnomeregan go guldans gustberry hammer haunted
heart heartland herding hero heros highborne highlands highmountain hillsbrad hollow holy hope
horde hub human hunter hyjal in incursion int interior intro ironforge is isle isles journey
jukebox jungle keep kelthuzad khadgar king kingdoms kyrian laila land last life lifepools light
lightbloom lightning liulang loop lordaeron magic main mechagon med melancholy menace merry mill
mistweaver moment moon morass mountain music naxxramas necrolord night nightmare nzoth of orc orch
orgrimmar pandaria path percussive pirate plague plains plunderstorm pole portal primus proscenium
proudmoore pt pvp quiet race raid reach relentless rest reveal revelation revisited ride riders
rise riverglades roof room round sacrifice sans seat serpent shadowgale shadowguard shadowmoon
shattering shipwreck sholazar shore short shrine siege silvermoon song span spider spires spirit
stand start stinger storm stormheim stormrider storms stormsong stormwind stranglethorn sunnyglade
sunset sweetener tarren tauren tavern teldrassil temple tentacle thaldraszus the theme thrall
through thump tinkertown title titans to tranquility transition traversing triangle twilights
unbroken undead undercity underground uni valdrakken volcanic voidstorm voodoo waking walk walking
wandering war warfronts warriors west will wing wish within world worlds zf zuldazar zulgurub
""".split())


def split_run(token):
    """ "dayevilforest" -> ["day", "evil", "forest"], or [token] when it doesn't split."""
    if token in VOCAB or token in FIXES or len(token) < 6:
        return [token]
    n = len(token)
    best = [None] * (n + 1)         # best[i] = fewest words covering token[:i]
    best[0] = []
    for i in range(1, n + 1):
        for j in range(max(0, i - 14), i):
            if best[j] is not None and token[j:i] in VOCAB:
                if best[i] is None or len(best[j]) + 1 < len(best[i]):
                    best[i] = best[j] + [token[j:i]]
    if best[n]:
        return best[n]
    if token[-1] in "bcd" and best[n - 1]:
        return best[n - 1] + [token[-1]]     # a variant letter on the end
    return [token]


# ---------------------------------------------------------------- names
def words(stem):
    """File name without extension -> its words, the mus_xx_ prefix dropped."""
    stem = re.sub(r"_\d{6,}$", "", stem)                 # "name_6865468": the ID repeated
    parts = [p for p in re.split(r"[_\s\-]+", stem.lower()) if p]
    if parts and parts[0] == "mus":
        parts = parts[1:]
        if parts and re.match(r"^(c\d*|\d+)$", parts[0]):
            parts = parts[1:]
    out = []
    for part in parts:
        for piece in re.findall(r"\d+[a-z]?(?![a-z])|\d+|[^\d]+", part):
            if piece[0].isdigit():
                out.append(piece.lstrip("0") or "0")
            else:
                out += split_run(piece)
    return [p for p in out if p != "uni"] or out


def pretty(parts):
    out = []
    for i, p in enumerate(parts):
        if p in FIXES:
            out.append(FIXES[p])
        elif i and len(p) <= 2 and not p.isdigit() and i == len(parts) - 1:
            out.append(p.upper())                        # the variant letter
        elif i and p in SMALL:
            out.append(p)
        else:
            out.append(p[:1].upper() + p[1:])
    return " ".join(out)


def natural(text):
    """Sort key: "Walk 2" before "Walk 11", case ignored."""
    return [int(t) if t.isdigit() else t.lower() for t in re.split(r"(\d+)", text)]


def group_of(parts):
    parts = list(parts)
    while len(parts) > 1 and VARIANT.match(parts[-1]):
        parts.pop()
    return pretty(parts)


# ---------------------------------------------------------------- lengths
MP3_RATES = {3: (44100, 48000, 32000), 2: (22050, 24000, 16000), 0: (11025, 12000, 8000)}
MP3_KBPS_V1 = (0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320)
MP3_KBPS_V2 = (0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160)


def mp3_seconds(raw):
    """Walks the MPEG Layer III frames and adds up their samples."""
    pos = 0
    if raw[:3] == b"ID3":
        size = ((raw[6] & 0x7F) << 21) | ((raw[7] & 0x7F) << 14) | ((raw[8] & 0x7F) << 7) | (raw[9] & 0x7F)
        pos = 10 + size
    n = len(raw)
    total = 0.0
    frames = 0
    while pos + 4 <= n:
        b1, b2 = raw[pos + 1], raw[pos + 2]
        if raw[pos] != 0xFF or (b1 & 0xE0) != 0xE0:
            pos += 1
            continue
        version = (b1 >> 3) & 3
        layer = (b1 >> 1) & 3
        kbps_i = b2 >> 4
        rate_i = (b2 >> 2) & 3
        if version == 1 or layer != 1 or kbps_i in (0, 15) or rate_i == 3:
            pos += 1
            continue
        rate = MP3_RATES[version][rate_i]
        kbps = (MP3_KBPS_V1 if version == 3 else MP3_KBPS_V2)[kbps_i]
        samples = 1152 if version == 3 else 576
        size = (samples // 8) * kbps * 1000 // rate + ((b2 >> 1) & 1)
        total += samples / rate
        frames += 1
        pos += size
    return total if frames > 10 else None


def ogg_seconds(raw):
    """Last page's sample position over the Vorbis sample rate."""
    at = raw.find(b"\x01vorbis")
    last = raw.rfind(b"OggS")
    if at < 0 or last < 0:
        return None
    rate = struct.unpack_from("<I", raw, at + 12)[0]
    granule = struct.unpack_from("<q", raw, last + 6)[0]
    return granule / rate if rate and granule > 0 else None


def seconds(raw, path):
    if raw is None:
        return None
    if raw[:4] == b"OggS":
        return ogg_seconds(raw)
    return mp3_seconds(raw)


# ---------------------------------------------------------------- sources
def fetch(url, dest, refresh):
    if refresh or not os.path.exists(dest):
        print("downloading", url)
        req = urllib.request.Request(url, headers={"User-Agent": "addon-data-build"})
        with urllib.request.urlopen(req, timeout=600) as r, open(dest, "wb") as f:
            while True:
                chunk = r.read(1 << 20)
                if not chunk:
                    break
                f.write(chunk)
    return dest


def table(name, version, refresh):
    path = fetch("https://wago.tools/db2/%s/csv?build=%s" % (name, version),
                 os.path.join(CACHE, "%s-%s.csv" % (name, version)), refresh)
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


# ---------------------------------------------------------------- build
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--game", default=r"D:\Games\World of Warcraft")
    ap.add_argument("--product", default="wowf")
    ap.add_argument("--listfile")
    ap.add_argument("--refresh", action="store_true")
    args = ap.parse_args()
    os.makedirs(CACHE, exist_ok=True)

    store = Casc(args.game, args.product)
    print("build", store.version, "-", len(store.root), "files")

    listfile = args.listfile or fetch(LISTFILE_URL, os.path.join(CACHE, "community-listfile.csv"), args.refresh)
    paths = {}
    with open(listfile, encoding="utf-8", errors="replace") as f:
        for line in f:
            i = line.find(";")
            path = line[i + 1:].strip()
            if path[:12].lower() == "sound/music/":
                fdid = int(line[:i])
                if fdid in store.root:
                    paths[fdid] = path.lower()
    print("music files in this build:", len(paths))

    # Tracks: category, group, name, length.
    order = []
    for key, label in CATEGORIES:
        if label not in order:
            order.append(label)
    order.append(OTHER)
    labels = dict(CATEGORIES)
    tracks = {}
    missing = 0
    for fdid, path in sorted(paths.items(), key=lambda kv: kv[1]):
        parts = path.split("/")[2:]
        folder, stem = parts[0], os.path.splitext(parts[-1])[0]
        w = words(stem)
        if folder == "forever":
            folder = "forever-new" if stem.startswith("mus_c60_") else "forever-classic"
        if stem.startswith("rtc_"):
            folder = "rtc"                  # cutscene effects filed under an expansion's music
        category = labels.get(folder, OTHER)
        if len(parts) > 2:
            group = pretty(words(parts[1]))
        else:
            group = group_of(w)
        raw = store.read(fdid)
        length = seconds(raw, path)
        if length is None:
            missing += 1
            if raw is None:
                continue                    # not downloaded: the game can't play it either
        tracks[fdid] = (category, group, pretty(w), int(round(length or 0)))
    print("tracks:", len(tracks), "- no length:", missing)

    # Zones: what the game itself plays where.
    kits = {}
    for r in table("SoundKitEntry", store.version, args.refresh):
        kits.setdefault(int(r["SoundKitID"]), []).append(int(r["FileDataID"]))
    zone_music = {int(r["ID"]): (int(r["Sounds_0"]), int(r["Sounds_1"]))
                  for r in table("ZoneMusic", store.version, args.refresh)}
    intros = {int(r["ID"]): int(r["SoundID"]) for r in table("ZoneIntroMusicTable", store.version, args.refresh)}
    maps = {int(r["ID"]): (r["MapName_lang"], int(r["InstanceType"])) for r in table("Map", store.version, args.refresh)}
    areas = {int(r["ID"]): r for r in table("AreaTable", store.version, args.refresh)}

    def top(area_id):
        seen = set()
        while area_id in areas and area_id not in seen:
            seen.add(area_id)
            parent = int(areas[area_id]["ParentAreaID"])
            if parent == 0 or parent not in areas:
                return area_id
            area_id = parent
        return area_id

    zones = {}
    for area_id, r in areas.items():
        ids = []
        for kit in zone_music.get(int(r["ZoneMusic"]), ()):
            ids += kits.get(kit, [])
        ids += kits.get(intros.get(int(r["IntroSound"]), 0), [])
        ids = [i for i in ids if i in tracks]
        if ids:
            z = zones.setdefault(top(area_id), [])
            for i in ids:
                if i not in z:
                    z.append(i)

    KIND = {1: "Dungeons", 2: "Raids", 3: "Battlegrounds"}
    by_region = {}
    for area_id, ids in zones.items():
        r = areas[area_id]
        name = r["AreaName_lang"].strip()
        map_name, kind = maps.get(int(r["ContinentID"]), ("", 0))
        junk = name + " " + map_name
        if not name or re.search(r"test|unused|nothing to see|delete me|prototype|designer island|programmer isle|\bdnt\b",
                                 junk, re.I):
            continue
        region = KIND.get(kind) or (map_name if int(r["ContinentID"]) in (0, 1) else "Other places")
        by_region.setdefault(region, {}).setdefault(name, [])
        for i in ids:
            if i not in by_region[region][name]:
                by_region[region][name].append(i)
    region_order = ["Eastern Kingdoms", "Kalimdor", "Dungeons", "Raids", "Battlegrounds", "Other places"]
    # Instance maps carry copies of open-world zones (a phased Duskwood and so on).
    # A zone is listed once, in the first region that has it.
    seen = set()
    for region in region_order:
        for name in list(by_region.get(region, {})):
            if name in seen:
                del by_region[region][name]
            seen.add(name)

    # Per-area music sets, so the addon can play a zone's own music the way the
    # game does: the subzone's set if it has one, else its parent's.
    zm_rows = {int(r["ID"]): r for r in table("ZoneMusic", store.version, args.refresh)}
    intro_rows = {int(r["ID"]): r for r in table("ZoneIntroMusicTable", store.version, args.refresh)}
    sets, intro_sets = {}, {}
    for zm_id, r in zm_rows.items():
        day = [i for i in kits.get(int(r["Sounds_0"]), []) if i in tracks]
        night = [i for i in kits.get(int(r["Sounds_1"]), []) if i in tracks]
        if day or night:
            sets[zm_id] = (int(r["SilenceIntervalMin_0"]) // 1000, int(r["SilenceIntervalMax_0"]) // 1000,
                           day or night, night or day)
    for intro_id, r in intro_rows.items():
        ids = [i for i in kits.get(int(r["SoundID"]), []) if i in tracks]
        if ids:
            intro_sets[intro_id] = (int(r["MinDelayMinutes"]), ids)

    def inherited(area_id, column, known):
        seen = set()
        while area_id in areas and area_id not in seen:
            seen.add(area_id)
            value = int(areas[area_id][column])
            if value in known:
                return value
            area_id = int(areas[area_id]["ParentAreaID"])
        return 0

    area_music = {}     # zone name -> [root area id, set, intro, {subzone name: (set, intro)}]
    world_first = sorted(areas, key=lambda a: (int(areas[a]["ContinentID"]) not in (0, 1), a))
    for area_id in world_first:
        r = areas[area_id]
        name = r["AreaName_lang"].strip()
        if int(r["ParentAreaID"]) == 0 and name and name not in area_music:
            area_music[name] = [area_id, inherited(area_id, "ZoneMusic", sets),
                                inherited(area_id, "IntroSound", intro_sets), {}]
    for area_id in world_first:
        r = areas[area_id]
        name = r["AreaName_lang"].strip()
        root_id = top(area_id)
        root = area_music.get(areas[root_id]["AreaName_lang"].strip()) if root_id in areas else None
        if not name or root_id == area_id or not root or root[0] != root_id:
            continue
        pair = (inherited(area_id, "ZoneMusic", sets), inherited(area_id, "IntroSound", intro_sets))
        if pair != (root[1], root[2]) and name not in root[3]:
            root[3][name] = pair
    area_music = {n: v for n, v in area_music.items() if v[1] or v[2] or v[3]}

    # Building and cave interiors have sets of their own in WMOAreaTable, which
    # doesn't say what zone they stand in. The ones with a name (the subzone text
    # shown inside) are kept by that name, when every interior of that name agrees.
    by_name = {}
    for r in table("WMOAreaTable", store.version, args.refresh):
        name = r["AreaName_lang"].strip()
        zm_id = int(r["ZoneMusic"])
        if name and zm_id in sets and name not in area_music:
            by_name.setdefault(name, set()).add(zm_id)
    interiors = {name: next(iter(found)) for name, found in by_name.items() if len(found) == 1}

    used = set(interiors.values())
    used_intros = set()
    for v in area_music.values():
        used.add(v[1])
        used_intros.add(v[2])
        for s, i in v[3].values():
            used.add(s)
            used_intros.add(i)

    out = [
        "-- Generated by tools/build_data.py from WoW Forever %s. Don't edit by hand." % store.version,
        "local _, NS = ...",
        "NS.DATA_BUILD = %s" % lua_str(store.version),
        "",
        "-- Categories and their groups, in display order. Each group is a flat run of",
        "-- file ID, seconds, name.",
        "NS.LIBRARY = {",
    ]
    count = 0
    for label in order:
        groups = {}
        for fdid, (category, group, name, length) in tracks.items():
            if category == label:
                groups.setdefault(group, []).append((name, fdid, length))
        if not groups:
            continue
        out.append("    { %s, {" % lua_str(label))
        for group in sorted(groups, key=natural):
            row = ", ".join("%d, %d, %s" % (fdid, length, lua_str(name)) for name, fdid, length in sorted(groups[group], key=lambda t: natural(t[0])))
            out.append("        { %s, { %s } }," % (lua_str(group), row))
            count += len(groups[group])
        out.append("    } },")
    out += [
        "}",
        "",
        "-- What the game plays where: region, then zone, then file IDs (day, night and",
        "-- intro music of the zone and everything inside it).",
        "NS.ZONES = {",
    ]
    zone_count = 0
    for region in region_order:
        if region not in by_region:
            continue
        out.append("    { %s, {" % lua_str(region))
        for name in sorted(by_region[region], key=natural):
            out.append("        { %s, { %s } }," % (lua_str(name), ", ".join(str(i) for i in by_region[region][name])))
            zone_count += 1
        out.append("    } },")
    out.append("}")
    ids_of = lambda ids: "{ %s }" % ", ".join(str(i) for i in ids)  # noqa: E731
    out += [
        "",
        "-- The game's zone music sets: [id] = { shortest and longest silence between",
        "-- tracks in seconds, day file IDs, night file IDs (left out when the same) }.",
        "NS.MUSICSETS = {",
    ]
    for zm_id in sorted(used - {0}):
        lo, hi, day, night = sets[zm_id]
        row = "%d, %d, %s" % (lo, hi, ids_of(day))
        if night != day:
            row += ", " + ids_of(night)
        out.append("    [%d] = { %s }," % (zm_id, row))
    out += [
        "}",
        "",
        "-- Intro music: [id] = { minutes before it plays again, file IDs }.",
        "NS.INTROS = {",
    ]
    for intro_id in sorted(used_intros - {0}):
        out.append("    [%d] = { %d, %s }," % (intro_id, intro_sets[intro_id][0], ids_of(intro_sets[intro_id][1])))
    out += [
        "}",
        "",
        "-- Which set and intro each place uses: [zone] = { set, intro, { [subzone] =",
        "-- { set, intro } } }. Only subzones that differ from their zone are listed; 0 = none.",
        "NS.AREAMUSIC = {",
    ]
    for name in sorted(area_music, key=natural):
        _, zset, zintro, subs = area_music[name]
        row = "%d, %d" % (zset, zintro)
        if subs:
            row += ", { %s }" % ", ".join("[%s] = { %d, %d }" % (lua_str(s), subs[s][0], subs[s][1])
                                          for s in sorted(subs, key=natural))
        out.append("    [%s] = { %s }," % (lua_str(name), row))
    out += [
        "}",
        "",
        "-- Named building and cave interiors with a set of their own: [subzone text] = set.",
        "NS.INTERIORS = {",
    ]
    for name in sorted(interiors, key=natural):
        out.append("    [%s] = %d," % (lua_str(name), interiors[name]))
    out.append("}")
    out.append("")
    with open(os.path.join(ROOT, "Data.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    total = sum(t[3] for t in tracks.values())
    print("wrote Data.lua: %d tracks, %d h %d min, %d zones" % (count, total // 3600, total % 3600 // 60, zone_count))


if __name__ == "__main__":
    main()
