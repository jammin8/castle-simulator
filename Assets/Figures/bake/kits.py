def kit(people, kind, role, weight, **slots):
    return dict(people=people, kind=kind, role=role, weight=weight, slots={k: (v if isinstance(v, list) else [v]) for k, v in slots.items()})
KITS = []
def add(*a, **k): KITS.append(kit(*a, **k))
add("orcs", 0, 0, 3, helm=["helm-4", "helm-4", "helm-5"], torso=["torso-plate", "torso-mail"], arms=["arms-bare", "arms-mail"], legs=["legs-greaves", "legs-fur"], shoulder="shoulder-iron", weapon="weapon-cleaver", off="off-slab")
add("orcs", 0, 0, 3, helm=["helm-5", "helm-4"], torso=["torso-furvest", "torso-mail"], arms=["arms-bare", "arms-woolglove"], legs=["legs-fur", "legs-wraps"], cloak=["cloak-mantle", ""], weapon="weapon-spear", off="off-round")
add("orcs", 0, 0, 2, hair=["", "hair-crop"], torso=["torso-furvest", "torso-jerkin"], arms="arms-bare", legs=["legs-fur", "legs-wraps"], shoulder=["shoulder-iron", "shoulder-leather"], weapon="weapon-greataxe")
add("orcs", 0, 0, 2, helm="helm-4", torso=["torso-mail", "torso-quilt"], arms=["arms-mail", "arms-quilt"], legs=["legs-wraps", "legs-tall"], weapon="weapon-pike")
add("orcs", 0, 0, 2, helm=["helm-2", "helm-5"], torso=["torso-jerkin", "torso-mail"], arms=["arms-bare", "arms-wool"], legs=["legs-tall", "legs-fur"], shoulder=["shoulder-leather", ""], weapon=["weapon-axe", "weapon-mace"], off="off-clad")
add("orcs", 1, 0, 3, helm="helm-5", torso=["torso-jerkin", "torso-tunic"], arms="arms-bare", legs=["legs-fur", "legs-wraps"], back="back-quiver", weapon="weapon-knife", off="off-warbow")
add("orcs", 1, 0, 2, helm="helm-5", torso=["torso-quilt", "torso-furvest"], arms=["arms-bracer", "arms-wool"], legs=["legs-wraps", "legs-fur"], back="back-quiver", weapon="weapon-knife", off="off-warbow")
add("orcs", 2, 0, 3, hair=["", "hair-crop"], torso="torso-apron", arms="arms-bare", legs=["legs-wraps", "legs-tall"], weapon=["weapon-hammer", "weapon-mallet"])
add("orcs", 2, 0, 2, helm=["helm-5", "helm-10"], torso=["torso-jerkin", "torso-apron"], arms=["arms-bare", "arms-wool"], legs=["legs-fur", "legs-wraps"], weapon="weapon-pick")
add("goblins", 0, 0, 3, helm="helm-5", torso=["torso-jerkin", "torso-quilt"], arms=["arms-bracer", "arms-wool"], legs=["legs-wraps", "legs-tall"], weapon="weapon-spear", off="off-round")
add("goblins", 0, 0, 3, helm=["helm-10", "helm-5"], torso=["torso-tunic", "torso-jerkin"], arms=["arms-wool", "arms-bracer"], legs="legs-wraps", weapon=["weapon-cleaver", "weapon-axe"], off="off-buckler")
add("goblins", 0, 0, 2, helm="helm-4", torso=["torso-mail", "torso-quilt"], arms=["arms-mail", "arms-quilt"], legs=["legs-greaves", "legs-wraps"], shoulder=["shoulder-leather", ""], weapon="weapon-glaive")
add("goblins", 0, 0, 2, hair=["hair-short", "", "hair-crop"], torso=["torso-furvest", "torso-tunic"], arms=["arms-bare", "arms-bracer"], legs=["legs-wraps", "legs-fur"], weapon="weapon-knife", off=["off-buckler", "off-knife"])
add("goblins", 1, 0, 3, helm="helm-5", torso=["torso-tunic", "torso-jerkin"], arms="arms-bracer", legs="legs-wraps", back="back-quiver", weapon="weapon-knife", off="off-shortbow")
add("goblins", 1, 0, 2, helm="helm-5", torso=["torso-jerkin", "torso-quilt"], arms=["arms-bare", "arms-wool"], legs=["legs-wraps", "legs-fur"], back="back-quiver", weapon="weapon-knife", off="off-shortbow")
add("goblins", 2, 0, 3, helm=["helm-10", "helm-5"], torso="torso-apron", arms=["arms-woolglove", "arms-bracer"], legs="legs-wraps", weapon=["weapon-mallet", "weapon-pick"])
add("goblins", 2, 0, 2, hair=["", "hair-short"], torso=["torso-apron", "torso-jerkin"], arms=["arms-bare", "arms-bracer"], legs=["legs-tall", "legs-wraps"], weapon="weapon-hammer")
add("clans", 0, 0, 3, helm=["helm-1", "helm-2", "helm-0"], hair=["hair-under", ""], torso=["torso-mail", "torso-furvest"], arms=["arms-wool", "arms-mail"], legs=["legs-fur", "legs-wraps"], cloak=["cloak-mantle", ""], weapon=["weapon-axe", "weapon-broad"], off="off-round")
add("clans", 0, 0, 3, hair=["hair-long", "hair-tail"], torso=["torso-furvest", "torso-jerkin"], arms=["arms-bracer", "arms-wool"], legs=["legs-wraps", "legs-fur"], weapon="weapon-beardaxe", off="off-round")
add("clans", 0, 0, 2, helm=["helm-11", "helm-9"], torso=["torso-quilt", "torso-tunic"], arms=["arms-quilt", "arms-woolglove"], legs=["legs-wraps", "legs-fur"], cloak="cloak-short", weapon="weapon-spear", off="off-round")
add("clans", 0, 0, 2, helm=["helm-2", "helm-0"], hair=["hair-under", ""], torso=["torso-mail", "torso-furvest"], arms=["arms-mail", "arms-wool"], legs=["legs-fur", "legs-tall"], shoulder=["shoulder-leather", ""], weapon="weapon-greataxe")
add("clans", 1, 0, 3, helm=["helm-9", "helm-11"], torso=["torso-tunic", "torso-furvest"], arms="arms-bracer", legs=["legs-wraps", "legs-fur"], back="back-quiver", weapon="weapon-knife", off="off-warbow")
add("clans", 1, 0, 2, hair=["hair-short", "hair-tail", "hair-long"], torso=["torso-jerkin", "torso-furvest"], arms=["arms-bracer", "arms-wool"], legs=["legs-fur", "legs-wraps"], back="back-quiver", weapon="weapon-knife", off="off-warbow")
add("clans", 2, 0, 3, hair=["hair-short", "hair-crop", ""], torso="torso-apron", arms=["arms-bare", "arms-wool"], legs=["legs-wraps", "legs-fur"], weapon=["weapon-hammer", "weapon-mallet"])
add("clans", 2, 0, 2, helm=["helm-10", "helm-11"], torso=["torso-apron", "torso-tunic"], arms=["arms-woolglove", "arms-bracer"], legs="legs-wraps", weapon=["weapon-pick", "weapon-axe"])
add("men", 0, 0, 3, helm=["helm-0", "helm-2"], torso=["torso-surcoat", "torso-mail"], arms="arms-mail", legs=["legs-tall", "legs-greaves"], cloak=["cloak-long", "cloak-long", ""], weapon=["weapon-sword", "weapon-broad"], off="off-kite")
add("men", 0, 0, 3, helm=["helm-1", "helm-0"], torso=["torso-quilt", "torso-surcoat"], arms=["arms-quilt", "arms-woolglove"], legs=["legs-wraps", "legs-tall"], weapon="weapon-spear", off=["off-heater", "off-kite"])
add("men", 0, 0, 2, helm=["helm-8", "helm-1"], torso=["torso-mail", "torso-plate"], arms=["arms-mail", "arms-plate"], legs=["legs-greaves", "legs-tall"], shoulder=["shoulder-steel", ""], weapon="weapon-pike")
add("men", 0, 0, 2, helm=["helm-2", "helm-1"], torso=["torso-plate", "torso-quilt"], arms=["arms-plate", "arms-quilt"], legs=["legs-tall", "legs-greaves"], cloak=["cloak-cowl", ""], weapon=["weapon-mace", "weapon-axe"], off="off-heater")
add("men", 0, 0, 2, helm=["helm-1", "helm-1", "helm-8"], torso=["torso-surcoat", "torso-quilt"], arms=["arms-woolglove", "arms-mail"], legs=["legs-wraps", "legs-tall"], cloak="cloak-short", weapon="weapon-spear", off="off-round")
add("men", 1, 0, 3, helm="helm-9", torso=["torso-quilt", "torso-tunic"], arms="arms-bracer", legs=["legs-wraps", "legs-tall"], back="back-quiver", weapon="weapon-knife", off="off-longbow")
add("men", 1, 0, 2, helm=["helm-1", "helm-10"], torso=["torso-jerkin", "torso-quilt"], arms=["arms-bracer", "arms-wool"], legs=["legs-tall", "legs-wraps"], back="back-quiver", weapon="weapon-knife", off="off-longbow")
add("men", 2, 0, 3, helm=["helm-10", "helm-9"], torso="torso-apron", arms=["arms-wool", "arms-bracer"], legs=["legs-wraps", "legs-tall"], weapon="weapon-mallet")
add("men", 2, 0, 2, hair=["hair-short", "hair-crop"], torso=["torso-apron", "torso-tunic"], arms=["arms-woolglove", "arms-wool"], legs="legs-wraps", weapon=["weapon-hammer", "weapon-pick"])
add("elves", 0, 0, 3, helm="helm-7", hair=["hair-under", ""], torso=["torso-surcoat", "torso-mail"], arms=["arms-plate", "arms-mail"], legs=["legs-greaves", "legs-tall"], shoulder=["shoulder-steel", ""], weapon="weapon-glaive")
add("elves", 0, 0, 3, helm="helm-7", hair=["hair-under", ""], torso=["torso-mail", "torso-plate"], arms=["arms-mail", "arms-plate"], legs=["legs-greaves", "legs-tall"], cloak=["cloak-long", ""], weapon="weapon-sword", off="off-heater")
add("elves", 0, 0, 2, helm="helm-7", torso=["torso-plate", "torso-surcoat"], arms="arms-plate", legs="legs-greaves", cloak=["cloak-long", "cloak-short"], weapon="weapon-spear", off=["off-kite", "off-heater"])
add("elves", 1, 0, 3, helm="helm-9", torso=["torso-tunic", "torso-jerkin"], arms="arms-bracer", legs="legs-tall", back="back-quiver", weapon="weapon-knife", off="off-longbow")
add("elves", 1, 0, 2, hair=["hair-long", "hair-tail"], torso=["torso-jerkin", "torso-surcoat"], arms="arms-bracer", legs=["legs-tall", "legs-greaves"], back="back-quiver", weapon="weapon-knife", off="off-longbow")
add("elves", 2, 0, 3, hair=["hair-tail", "hair-short"], torso="torso-apron", arms=["arms-bracer", "arms-woolglove"], legs="legs-tall", weapon=["weapon-mallet", "weapon-pick"])
add("dwarves", 0, 0, 3, helm=["helm-6", "helm-2"], torso=["torso-mail", "torso-plate"], arms="arms-mail", legs=["legs-tall", "legs-greaves"], weapon=["weapon-axe", "weapon-hammer"], off="off-clad")
add("dwarves", 0, 0, 3, helm="helm-6", torso=["torso-plate", "torso-mail"], arms=["arms-plate", "arms-mail"], legs=["legs-greaves", "legs-tall"], shoulder=["shoulder-steel", ""], weapon="weapon-greataxe")
add("dwarves", 0, 0, 2, helm=["helm-0", "helm-1"], torso=["torso-quilt", "torso-mail"], arms=["arms-quilt", "arms-mail"], legs=["legs-tall", "legs-wraps"], weapon="weapon-spear", off="off-round")
add("dwarves", 1, 0, 3, helm=["helm-9", "helm-10"], torso=["torso-quilt", "torso-jerkin"], arms=["arms-bracer", "arms-quilt"], legs=["legs-tall", "legs-wraps"], back="back-quiver", weapon="weapon-knife", off="off-shortbow")
add("dwarves", 2, 0, 3, hair=["", "hair-short", "hair-tail"], torso="torso-apron", arms=["arms-bare", "arms-woolglove"], legs=["legs-tall", "legs-wraps"], weapon=["weapon-hammer", "weapon-pick"])
add("dwarves", 2, 0, 2, helm=["helm-10", "helm-8"], torso=["torso-apron", "torso-jerkin"], arms=["arms-woolglove", "arms-bracer"], legs="legs-tall", weapon="weapon-mallet")
for p, h, w, c, o in (("orcs", "helm-4", "weapon-broad", "cloak-fur", ""), ("goblins", "helm-4", "weapon-broad", "cloak-short", "off-buckler"), ("clans", "helm-2", "weapon-broad", "cloak-fur", ""), ("men", "helm-12", "weapon-sword", "cloak-long", ""), ("elves", "helm-12", "weapon-sword", "cloak-long", ""), ("dwarves", "helm-6", "weapon-hammer", "cloak-fur", "")):
    l = {"orcs": "legs-greaves", "goblins": "legs-tall", "clans": "legs-fur"}.get(p, "legs-greaves"); m = ["arms-plate"] if p in ("men", "elves", "dwarves") else ["arms-mail"]
    add(p, 0, 1, 1, helm=h, torso="torso-lord", arms=m, legs=l, cloak=c, shoulder="shoulder-iron" if p == "orcs" else "shoulder-steel", weapon=w, off=o)
    add(p, 0, 2, 1, helm={"men": "helm-0", "elves": "helm-7", "dwarves": "helm-6", "clans": "helm-1"}.get(p, "helm-5"), torso=["torso-mail", "torso-surcoat"] if p in ("men", "elves") else "torso-mail", arms="arms-mail", legs=l, cloak="cloak-short", weapon="weapon-banner")
    add(p, 0, 3, 1, helm={"men": "helm-10", "elves": "helm-9", "dwarves": "helm-10", "clans": "helm-11"}.get(p, "helm-5"), torso="torso-quilt", arms="arms-bracer", legs="legs-wraps", back="back-drum", weapon="weapon-stick", off="off-stick")
def split(kits):
    out = []
    for k in kits:
        t = k["slots"].get("torso", [""]); kinds = sorted(set(t))
        for q in kinds: out.append({**k, "weight": k["weight"] * t.count(q) / len(t), "slots": {**k["slots"], "torso": [q]}} if len(kinds) > 1 else k)
    return out
SHUT = {"men": ["helm-14", "helm-14"], "clans": ["helm-15", "helm-14"], "elves": ["helm-17", "helm-17"], "dwarves": ["helm-15", "helm-15"], "orcs": ["helm-16", "helm-16"], "goblins": ["helm-16"]}
WORK = {"men": "helm-1", "clans": "helm-2", "elves": "helm-7", "dwarves": "helm-1", "orcs": "helm-5", "goblins": "helm-5"}
for k in KITS:
    h = k["slots"].get("helm")
    if not h or not any(h) or k["role"]: continue
    h = [WORK[k["people"]] if x == "helm-10" else x for x in h]
    if k["kind"] == 0: h = h * 2 + SHUT[k["people"]] * (2 if len(h) > 1 else 1)
    elif "helm-9" in h: h = h + [WORK[k["people"]]] * 3
    k["slots"]["helm"] = h
for p in SHUT:
    for kind in range(3):
        g = [k for k in KITS if k["people"] == p and k["kind"] == kind and not k["role"]]; bare = [k for k in g if not any(k["slots"].get("helm", []))]; on = [k for k in g if k not in bare]
        if bare and not on: b = bare[0]; on = [{**b, "weight": 1, "slots": {**{q: v for q, v in b["slots"].items() if q != "hair"}, "helm": [WORK[p]]}}]; KITS.extend(on)
        for k in bare: k["weight"] *= .12 * sum(q["weight"] for q in on) / .88 / sum(q["weight"] for q in bare) if bare else 1
KITS[:] = split(KITS)
