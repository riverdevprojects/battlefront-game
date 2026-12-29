"""Downloads the CC0 textures and models from Poly Haven into assets/. Run from the repo root."""
import json, os, urllib.request
from concurrent.futures import ThreadPoolExecutor

UA = {"User-Agent": "battlefront-game/0.1"}
TEXTURES = {"brick": "red_brick_03", "plaster": "beige_wall_001", "paint": "painted_plaster_wall", "floor": "wood_floor_worn",
    "asphalt": "asphalt_02", "tile": "floor_tiles_06", "wood": "wood_table_001", "metal": "metal_plate", "ceiling": "ceiling_interior", "concrete": "concrete_wall_003"}
MODELS = ["bar_chair_round_01", "round_wooden_table_01", "dining_chair_02", "electric_stove", "brass_pot_01", "brass_pan_01", "wooden_bowl_01", "tea_set_01",
    "wooden_crate_02", "Barrel_01", "hanging_industrial_lamp", "wooden_display_shelves_01",
    "CashRegister_01", "wine_bottles_01", "potted_plant_01", "korean_fire_extinguisher_01", "exterior_aircon_unit", "street_lamp_01", "fire_hydrant", "covered_car",
    "metal_trash_can", "trashbag", "utility_box_01", "security_camera_01", "water_manhole_cover", "sofa_02", "metal_office_desk", "vintage_cabinet_01",
    "wooden_lantern_01", "Television_01", "plastic_crate_01", "concrete_road_barrier"]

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
    g = files(asset)["gltf"]["1k"]["gltf"]
    get(g["url"], f"assets/models/{asset}/{asset}.gltf")
    for rel, info in g["include"].items():
        get(info["url"], f"assets/models/{asset}/{rel}")

with ThreadPoolExecutor(8) as ex:
    list(ex.map(texture, TEXTURES.items()))
    list(ex.map(model, MODELS))
