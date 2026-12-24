# Bylund Professions

Level a profession on WoW: Forever without wasting gold or time. Choose a profession and the skill you want, scan the auction
house, and Bylund Professions works out three routes, from the cheapest to the fastest, tells you what they cost, helps you buy everything and then guides
you step by step until you are there.

![A started route: the skill bar, the current step, what comes next and what is left to buy](docs/route-started.png)

More screenshots and an example route: **https://bylundgg.com/addons/bylund-professions**

## Install

1. Download the zip from [bylundgg.com](https://bylundgg.com/addons/bylund-professions).
2. Unzip it and put the `BylundProfessions` folder in `World of Warcraft\_forever_\Interface\AddOns`.
3. Restart the game.

There is nothing else to install. If you use **Code > Download ZIP** here instead, the folder is called
`bylund-professions-forever-main`: rename it to `BylundProfessions`.

## Support

All support, bug reports and feature requests go through the Discord server: **https://discord.gg/jhtQpjRaYW**.
More addons and news: **https://bylundgg.com/**. The version and game build are on the *About* tab; please include
them when you report a problem.

## How it works

1. **Plan.** Open Bylund Professions with the minimap button (`/bprof` also works). Click a profession on the start page, also
   one you have not learned yet, and drag the target to the skill you want.
2. **Scan.** Press *Scan* at the auction house. It prices the recipes first and then the materials.
3. **Look at the offer.** You see what to pay now, what a vendor gives back for the things you craft, the number of
   crafts and the route. Right-click a recipe you do not want and the route is worked out again.
4. **Buy.** You get a shopping list for one part of the route at a time. The buy button takes it row by row. The first click shows the real price, the second click
   pays it. At a vendor, one click buys everything on the list that the vendor sells.
5. **Follow the guide.** A small box shows the next thing to do: visit the trainer, empty the mailbox, use a recipe,
   craft. Steps tick themselves off.

Nothing is bought without your click, and a purchase that costs much more than planned is stopped until you accept it.

| Start page | Guide box |
|---|---|
| ![A card for every profession](docs/professions.png) | ![The guide box with the current step](docs/guide-box.png) |

## Professions

Alchemy, Blacksmithing, Cooking, Enchanting, Engineering, First Aid, Leatherworking and Tailoring, up to skill 300.

## Three routes

You get three routes to the same goal and choose with a click. Each one shows its price, the number of crafts and how many
times you go to the auction house.

- **Balanced** (standard): a bit more gold when it saves a lot of work.
- **Cheapest:** the least gold, no matter how much work it is.
- **Fastest:** the least work, even if it costs more gold.

An example with real prices, Tailoring 1 to 150:

| | Cost after selling | Crafts |
|---|---|---|
| Cheapest | 3g 75s | 939 |
| Balanced | 5g 11s | 195 |
| Fastest | 13g 98s | 161 |

Under *Settings* you choose how much silver the balanced route may spend to save you one craft.

## Two ways to shop

Choose under *Options* or *Settings* before you start the route.

| | In rounds (standard) | All at once |
|---|---|---|
| You buy for | about 50 skill points at a time | the whole route, or as much as fits |
| Extra materials for bad luck | only when they are cheap | yes, a safety margin you choose |
| Gold up front | less | everything |
| Bag space | never more than fits | never more than fits: a long route is split |
| Left in your bags at the end | little | often more |
| Trips to the auction house | one per round, and a few more if you are unlucky | the fewest |

**In rounds** counts again before every round: your skill, what is left in your bags and how lucky you have been. You choose
how many points a round is, from 10 to 100. **All at once** fits when you want to do all the shopping first and then only craft.

## Selling what you make

After each round the guide has a step for selling what you have made: open any vendor and the button in the guide sells it with
one click. If your bags fill up while you craft, you can sell at a vendor right away. It only sells what the route has made, never something you had before or something a later step needs. To keep
the items or put them on the auction house, click the next step instead.

## Yellow and green recipes

They do not always give a skill point. Bylund Professions counts the extra crafts this should take. If the materials still run out, the guide tells you how many more to buy. The Legacy perk *Working
Overtime* is included. The game does not publish the exact chance, so Bylund Professions estimates it: it falls evenly from
100% at yellow to 0% at grey.

## Recipes from vendors

Some recipes are only cheap because a vendor far away sells them. By default Bylund Professions sends you there only when it saves
more than the trip is worth, 5 gold unless you change it, or when nothing else gives skill. Recipes sold in your faction's
cities count as on the way. Under *Settings* you can also choose always the cheapest route, or never.

## Materials you already have

What is in your bags and bank is not bought again. With the addon Syndicator installed, turn on *Use my alts' items* under *Options* to
count your other characters too. It covers characters of the same faction and ruleset on the same WoW account.

## Looks

Under *Settings* you can choose how Bylund Professions looks: *Match my UI*, the standard *Blizzard* windows, *Adventure Guide*,
*Profession colors*, or the flat *Modern dark*, *Midnight blue* and *Slate gray* with an accent color of your choice.
The size of the window and the guide, and the price limit, are there too.

## Commands

The minimap button does the same: click for the window, right-click for the guide.

| Command | What it does |
|---|---|
| `/bprof` | opens or closes the window |
| `/bprof guide` | opens or closes the guide box |
| `/bprof minimap` | shows or hides the minimap button |

## Good to know

- The interface and the names of recipes and items are in English, whatever language the game uses.
- Recipes with a cooldown, a reputation requirement or soulbound materials are not used in the route.
- The value of what you craft is what a vendor pays. Auction house prices for it are not counted.
- Prices are your own scans. Scan again when they are old; Bylund Professions tells you.

## For developers

The addon is plain Lua without a build step. The files are loaded in the order in `BylundProfessions.toc`, and each file
starts with a comment that says what it does.

| Part | Files |
|---|---|
| Recipe data, generated | `Data/` |
| The route: chance, cost, choice of recipes. Pure Lua without game calls | `Model.lua`, `Catalog.lua` |
| Your choices, the auction house scan and saved prices | `Planner.lua`, `Scan.lua`, `Prices.lua` |
| The started route, buying and the guide | `Route.lua`, `Buy.lua`, `Guide.lua` |
| Windows and looks | `UI_*.lua`, `Looks.lua`, `Libs/BylundUI/` |
| All text | `Locale.lua` |

The tests run outside the game, with Python and [lupa](https://pypi.org/project/lupa/):

```
pip install lupa
python Tools/tests/run.py
```

One of them plays through whole routes in a simulated game. `Tools/gen_data.py` makes new recipe data after a patch (it needs
What's Training and its Recipe Sources installed), and `Tools/build_release.py` builds the zip.

## License

Bylund Professions is free software: GNU General Public License, version 3 or later, see `LICENSE`. You may use, change and
share it, as long as you keep the attribution, mark your changes and share under the same license.
Copyright (C) 2026 Andreas Bylund.

Recipe data comes from:

- the game's data files, through [wago.tools](https://wago.tools)
- **What's Training** and its Recipe Sources by Sveng, for trainers, fees and vendor locations. MIT license, see
  `Data/LICENSE-WhatsTraining.txt`
- **LibPeriodicTable-3.1**, for which materials vendors sell. LGPL 2.1

World of Warcraft is a trademark of Blizzard Entertainment. Bylund Professions is not made or endorsed by Blizzard.
