"""Downloads the CC0 textures and models from Poly Haven into assets/. Run from the repo root."""
import json, os, urllib.request
from concurrent.futures import ThreadPoolExecutor

UA = {"User-Agent": "battlefront-game/0.1"}
TEXTURES = {"stone": "mossy_stone_wall", "block": "medieval_blocks_03", "floor": "monastery_stone_floor", "rock": "mossy_rock", "wood": "old_planks_02",
            "rockface": "rock_boulder_dry", "ruin": "rabdentse_ruins_wall", "timber": "dark_wooden_planks"}
MODELS = ["rock_face_01", "rock_face_02", "rock_moss_set_01", "fern_02", "marble_bust_01", "lion_head", "root_cluster_01", "dead_tree_trunk_02", "wooden_crate_02", "Barrel_01", "stone_fire_pit", "shrub_02",
          "modular_fort_01", "namaqualand_cliff_01", "mountainside", "namaqualand_boulder_02", "rock_moss_set_02", "large_castle_door", "gothic_statue"]
# Scans seen up close or filling the view get 2k textures.
SHARP = set()
HDRI = "kloofendal_overcast_puresky"

def get(url, path=None):
    data = urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60).read()
    if path:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        open(path, "wb").write(data)
    return data

def files(asset):
    return json.loads(get("https://api.polyhaven.com/files/" + asset))

def texture(item):
    name, asset = item
    f = files(asset)
    for kind, key in [("color", "Diffuse"), ("normal", "nor_gl"), ("rough", "Rough")]:
        get(f[key]["1k"]["jpg"]["url"], f"assets/textures/{name}_{kind}.jpg")

def model(asset):
    g = files(asset)["gltf"]["2k" if asset in SHARP else "1k"]["gltf"]
    if os.path.exists(f"assets/models/{asset}/{asset}.gltf"):
        return
    get(g["url"], f"assets/models/{asset}/{asset}.gltf")
    for rel, info in g["include"].items():
        get(info["url"], f"assets/models/{asset}/{rel}")

with ThreadPoolExecutor(8) as ex:
    list(ex.map(texture, TEXTURES.items()))
    list(ex.map(model, MODELS))
get(files(HDRI)["hdri"]["2k"]["hdr"]["url"], "assets/sky/storm.hdr")
