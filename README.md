# MIRACLELINK

Click the book button (on your minimap, or floating anywhere on screen), then left-click something in game. A box pops up with that thing's Wowhead Forever link already highlighted. Press Ctrl+C, then paste it into your browser.

## Install
Put the `MIRACLELINK` folder in your WoW Forever AddOns folder (`World of Warcraft\_forever_\Interface\AddOns\`, or whatever your Forever install folder is called), then restart the game or `/reload`.
If it shows as out of date on the character screen, tick "Load out of date AddOns".

## Use
- **Left-click the button** to arm it (it pulses, and a small book follows your mouse). Then **left-click** a bag item, a piece of gear, an NPC, a quest in your quest log or quest dialog, a chat link, or a world object.
- **Price check:** arm it, then **shift-click** an item instead. You get its Booty Bay Broker page for the US PvP Alliance auction house. Works on bag items, gear, vendor and loot items, and item links in chat.
- **Right-click the button** for settings: show the last link again, switch between **minimap button** and **floating button**, reset its position, or hide it.
- **Drag** the button to move it. The minimap button slides around the minimap edge; the floating one goes anywhere.
- **Key Bindings > AddOns > MIRACLELINK** has three binds: arm, look up whatever is under the mouse (Wowhead), and price check whatever item is under the mouse (Booty Bay Broker). The hover binds need no click.

## What you get
| You click | Link |
|---|---|
| Item (bags, gear, vendor, loot, chat) | item page |
| NPC / mob | NPC page |
| Quest (quest log, NPC dialog, chat link) | quest page |
| Spell (via the hover keybind) | spell page |
| Herb, ore, chest, mailbox, buff, talent | Wowhead search for its name |

## Notes
- Your click still does what a left-click normally does. Picking up an item gets undone automatically, but clicking an action bar or spellbook button will cast it, and clicking a loot slot will loot it. Use the hover keybind for those.
- Use left-click on NPCs. Right-click will talk to them or attack them as usual.
- If you miss, it stays armed. Click the button again to cancel.
- Players and hunter pets have no Wowhead pages.
- Shift-clicking a stack would normally open the split-stack box; MIRACLELINK closes it for you.
- Price links point at US PvP Alliance. To use another auction house, change the `realm=` part of `PRICE_URL` at the top of `Core.lua` to the value from a Booty Bay Broker link for that house.

Slash commands: `/ml` or `/miraclelink` (arm), `/ml last`, `/ml minimap`, `/ml floating`, `/ml show`, `/ml hide`, `/ml reset` (put the button back in its default spot).
