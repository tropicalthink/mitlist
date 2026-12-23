"""One-off: the app's everyday table (everyday_groceries.dart) as names/everyday.txt."""
import json, re, sys
repo = sys.argv[1]
s = open(f"{repo}/frontend/lib/services/scan/everyday_groceries.dart").read()
i = s.index("const kEverydayGroceries")
rows = [[a or b for a, b in re.findall(r"'([^']*)'|\"([^\"]*)\"", r)]
        for r in re.findall(r"\(\s*((?:(?:'[^']*'|\"[^\"]*\")\s*,?\s*){6})\)", s[i:])]
cat = {x["id"]: x["category"] for x in json.load(open(f"{repo}/frontend/assets/grocery/seed.json"))["items"]}
FIX = dict(eggs="dairy", chicken_breast="meat", turkey_meat="meat", beef="meat", pork="meat", chocolate="snacks",
  honey="spreads", jam="spreads", baking_paper="household", canned_sardines="fish", bean_sprouts="produce",
  sugar_snap_peas="produce", ice_cream="frozen", coconut="produce", feta="dairy", olive_oil="pantry", lime="produce",
  couscous="pantry", red_onions="produce", shallots="produce", pomegranate="produce", ground_cumin="pantry",
  garlic_powder="pantry", onion_powder="pantry", pita_bread="bakery", flour_tortilla="bakery", tofu="dairy",
  peanut_butter="spreads", hummus="spreads", cream_cheese="dairy", oregano="pantry", bay_leaf="pantry",
  coffee_filter="household", facial_tissue="household", dates="snacks", apple_sauce="pantry", maple_syrup="spreads",
  spatzle="pantry", canned_olives="pantry", celery="produce", broth="pantry")
NEW = """Noodles noodles pantry;Passata passata pantry;Almonds almonds snacks;Walnuts walnuts snacks;Peanuts peanuts snacks;Raisins raisins snacks;Light bulbs light_bulbs household;Green onions spring_onions produce;Cherry tomatoes cherry_tomatoes produce;Pickles pickles pantry;Sparkling water sparkling_water beverages;Chorizo chorizo meat;Meatballs meatballs meat;Fish fish fish;Cabbage cabbage produce;Red cabbage red_cabbage produce;Chilies chili_peppers produce;Nuts nuts snacks;Hazelnuts hazelnuts snacks;Pine nuts pine_nuts pantry;Granola granola pantry;Burger buns burger_buns bakery;Cake cake bakery;Pizza dough pizza_dough bakery;Soup soup pantry;Curry paste curry_paste international;Turmeric turmeric pantry;Nutmeg nutmeg pantry;Vegetables vegetables produce;Fruit fruit produce;Snacks snacks snacks;Sweets sweets snacks;Chewing gum chewing_gum snacks;Plasters plasters health;Cotton pads cotton_pads personal care;Painkillers painkillers health;Vitamins vitamins health;Rinse aid rinse_aid household;Freezer bags freezer_bags household;Napkins napkins household;Candles candles household;Matches matches household;Lighter lighter household;Tape tape household;Wrapping paper wrapping_paper household;Birthday card birthday_card household;Flowers flowers flowers;Potting soil potting_soil flowers;Ice cubes ice_cubes frozen;Charcoal charcoal household;Pens pens household;Printer paper printer_paper household;Stamps stamps household;Mashed potatoes mashed_potatoes pantry;Sprinkles sprinkles pantry;Stroopwafels stroopwafels snacks;Smoked sausage smoked_sausage meat;Croquettes croquettes frozen;Maultaschen maultaschen pantry;Comté comte dairy;Reblochon reblochon dairy;Rillettes rillettes meat;Tomate frito tomate_frito pantry;Manchego manchego dairy;Spanish omelette spanish_omelette dairy;Gazpacho gazpacho pantry;Black pudding black_pudding meat;Crumpets crumpets bakery;Coleslaw coleslaw produce;Tomato soup tomato_soup pantry"""
new = {}
for part in NEW.split(";"):
    for c in sorted(set(cat.values()), key=len, reverse=True):
        if part.endswith(" " + c):
            name, id = part[: -len(c) - 1].rsplit(" ", 1)
            new[name] = (id, c)
            break
out = ["# everyday, commonest first: id|category|en|de|fr|es|nl"]
for r in rows:
    id, c = r[0], None
    if not id:
        first = next(n.split("/")[0] for n in r[1:] if n)
        if first not in new:
            id, c = re.sub(r"[^a-z]+", "_", first.lower()), "pantry"
            print("check", r)
        else:
            id, c = new[first]
    out.append("|".join([id, c or FIX.get(id, cat[id]), *r[1:]]))
b = s[s.index("const kEverydayBrands"):i]
open(f"{repo}/intelligence/words/names/everyday.txt", "w").write("\n".join(out) + "\n")
brands = re.findall(r"\('([^']*)',\s*(?:'([^'\n]*)'|\"([^\"\n]*)\"),\s*'([a-z]*)'\)", b)
FILL = {"Babybel": "babybel", "Kiri": "cream_cheese", "La Vache qui rit": "processed_cheese", "Boursin": "herb_cream_cheese",
        "Ricard": "pastis", "Aquarius": "sports_drink", "Chocomel": "chocolate_milk", "Optimel": "drinking_yogurt",
        "Ribena": "syrup", "Gatorade": "sports_drink"}
open(f"{repo}/intelligence/words/names/brands.txt", "w").write("# thing|names|language, empty for all\n" +
    "".join(f"{i or FILL.get(a or c0, '')}|{a or c0}|{l}\n" for i, a, c0, l in brands))
print(len(out) - 1, len(brands))
