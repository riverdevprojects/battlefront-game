"""Downloads the CC0 Poly Haven textures, sky and furniture used by the Tehran Rooftops map into
assets/textures/tehran, assets/sky and assets/models/tehran_*. Run from the repo root:
    python3 tools/fetch_tehran_assets.py
Everything here is CC0 (public domain) from https://polyhaven.com; see assets/LICENSES.md."""
import json, os, urllib.request
from concurrent.futures import ThreadPoolExecutor

UA = {"User-Agent": "battlefront-game/0.1"}
# our name: Poly Haven asset
TEXTURES = {
    "brick": "yellow_brick",            # tan facade brick
    "brick2": "brown_brick_02",         # older, darker brick
    "plaster": "beige_wall_002",        # rendered side walls, stairwell boxes
    "whitewall": "plastered_wall_04",   # interior walls
    "roof": "concrete_floor_worn_001",  # flat concrete roofs, ground
    "bitumen": "bitumen",               # tarred roof membrane
    "alley": "dirty_concrete",          # alley floor
    "terrazzo": "terrazzo_tiles",       # interior "mozaik" floors
    "tiles": "square_tiles_03",         # pool and kitchen tiles
    "rust": "rusty_metal_02",           # coolers, tanks, doors
    "corrugated": "corrugated_iron",    # sheds and awnings
    "concrete": "concrete_wall_008",    # copings, stair flights
    "paving": "brick_floor_003",        # courtyard brick paving
    "parquet": "herringbone_parquet",   # some interior floors
}
MODELS = ["exterior_aircon_unit", "plastic_monobloc_chair_01", "Sofa_01", "ArmChair_01", "WoodenTable_01", "wooden_bookshelf_worn",
          "Shelf_01", "Television_01", "electric_stove", "propane_tank", "painted_wooden_cabinet", "plastic_crate_01",
          "cardboard_box_01", "rollershutter_door", "utility_box_01", "planter_pot_clay", "potted_plant_04", "brass_pot_01",
          "small_wooden_table_01"]
HDRI = "qwantani_sunset_puresky"

def get(url, path=None):
    data = urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=90).read()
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
        out = f"assets/textures/tehran/{name}_{kind}.jpg"
        if not os.path.exists(out):
            get(f[key]["1k"]["jpg"]["url"], out)

def model(asset):
    g = files(asset)["gltf"]["1k"]["gltf"]
    if os.path.exists(f"assets/models/{asset}/{asset}.gltf"):
        return
    for rel, info in g["include"].items():
        get(info["url"], f"assets/models/{asset}/{rel}")
    get(g["url"], f"assets/models/{asset}/{asset}.gltf")

if __name__ == "__main__":
    with ThreadPoolExecutor(6) as ex:
        list(ex.map(texture, TEXTURES.items()))
        list(ex.map(model, MODELS))
    if not os.path.exists("assets/sky/golden.hdr"):
        get(files(HDRI)["hdri"]["2k"]["hdr"]["url"], "assets/sky/golden.hdr")
