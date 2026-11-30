# BagSections

[CurseForge link](https://www.curseforge.com/wow/addons/bagsections)


A bag addon for **World of Warcraft: Forever**. All your bags show as one window, and you
can create named **sections** such as "Essentials" or "Weapon swap". Each section holds only
the items you put in it, so it never has empty slots. Everything else, plus every empty slot,
goes into one big **Rest** area. When you sort, each section is sorted separately.

```
Bags  [search........]  [sort] [⚙] [x]
- Essentials (3) ─────────────────────
 [Hearth][Pick][Campfire]
- Weapon swap (2) ────────────────────
 [Sword][Shield]
Rest (15) ────────────────────────────
 [..][..][..][..][..][..][..][..][..][..]
 [..][..][..][ ][ ]
Reagents ─────────────────────────────
 [..][ ][ ][ ]
3 free / 20                     12g 34s
```

## Install

Copy the `BagSections` folder into
`World of Warcraft\_forever_\Interface\AddOns\`, then `/reload` or restart the game.

## Use

* **Open the bags** the normal way (B, the backpack button, a merchant or mailbox). The
  addon window replaces Blizzard's bags. You can turn that off in the settings.
* **New section:** click the gear icon, then "New section...", or type `/bs new Essentials`.
* **Add an item to a section:** drag it from Rest onto the section. Places you can drop
  it light up blue, the same way Blizzard highlights where an item can go.
* **Move an item between sections:** drag it onto the other section.
* **Remove an item from a section:** drag it onto any Rest slot. It lands in that slot.
* **Rest** shows its slots in bag order, empty slots included, like Blizzard's bag, so you
  can drop items into any empty slot.
* **Alt+Right-click** an item for a menu: add to a section, remove from a section, or choose
  whether the section matches *this exact item* or *every item of this kind*.
* **Collapse:** left-click any header to collapse it to just the header: your sections,
  Rest and Reagents. Click again to expand.
* **Section header right-click:** rename, move up/down, move below/above Rest, pick its
  colour, empty or delete it.
* **Sort:** the sort button, or `/bs sort`. Right-click the sort button to flip the sort
  direction. A sort clicked during combat runs once combat ends.
* Gear you add is matched by exact item, so only that sword goes to the section. Everything
  else is matched by item type: every Hearthstone, every stack of that potion. You can change
  this for gear in the settings, or per item with Alt+Right-click.
* Sections are saved per character. Settings (layout, sizes, appearance, Quest Items, Reagents) are
  shared by all your characters.

### Quest Items section

With **Quest Items section** on (the default; in Settings), quest items go
into their own "Quest Items" section automatically. That includes quest starters and items
whose type is Quest. It's a normal section otherwise: rename it, colour it, or move it
below Rest. Drag a quest item to Rest to keep that item out, or into another section to
put it there instead. Turning the option off removes the section, unless you've added
other items to it by hand. The option applies to the bags and the bank (each has its own
Quest Items section) and to all your characters; loading a profile
keeps it as it is (the profile only decides where the section sits).

### Gather reagents from bags

With **Gather reagents from bags** on (the default; in Settings), crafting reagents in your normal bags
(the items the reagent bag would take) are shown in the **Reagents** section together with
the reagent bag, as one block like the bank's Reagents section: the reagent bag's items,
then the reagents from your bags, then the reagent bag's empty slots. Without a reagent bag
they get a Reagents section of their own. Only items that would otherwise be in Rest move
there; items you've put in a section stay in it. Drag one to Rest to keep that item in
Rest, or back onto the Reagents header to undo that.

### Ammo

A quiver or ammo pouch in one of your bag slots gets an **Ammo** section of its own at the
bottom, after Reagents, the same way the reagent bag does. Its slots are never mixed into
your sections or Rest, and they aren't counted as free bag space in the footer, since they
only take arrows or bullets. Items in it can't be added to a section.

### Move Reagents, Ammo and Keyring freely

Reagents, Ammo and Keyring sit at the bottom of the bags. Turn on **Move Reagents, Ammo and
Keyring freely** (gear menu or Settings; off by default) to place them like your own
sections: right-click their name for *Move up*, *Move down* and *Move above/below Rest*, or
drag them in the semi-compact layout while rearranging. They stay at the bottom until you
move them. In the compact layout, any still at the very end keep their own grid below the
divider. Turning the option off puts them back at the bottom, and turning it on again
brings them back where you had them (in semi-compact, on a row of their own at that spot). Quest Items (and the bank's Reagents) are normal sections
already, so they move either way.

### Profiles

Settings → Profiles... (or the gear menu → Profiles) has *Save sections as profile...*,
*Load profile* and *Delete profile*. A profile saves your list of sections: names, order,
colours, above/below Rest, and whether the Quest Items section is on. It doesn't save which
items are in them. Profiles are shared by all your characters. Loading a profile keeps the
items in any section whose name matches. Sections that aren't in the profile are removed
after asking, and their items go back to Rest.

**Share codes:** Profiles → *Share profile* → pick one, and copy the code it shows
(Ctrl+C). Anyone can paste it into Profiles → *Import profile...* to get that profile,
then load it like any other. Codes only contain sections, their names, colours and
rows, never your items.

### Appearance

While BagSections' page in Settings is open, the bags stay open above it as a live
preview ("Bags (preview)"), so every change shows straight away. They close again when you
leave the page, unless they were already open.

In Settings:
* **Background:** *Dark* (plain dark) or *Blizzard* (Blizzard's own panel background).
  **Background opacity** sets how see-through it is.
* **Blizzard border:** Blizzard's bronze frame border around the bag window (on by
  default). Turn off for a thin plain border.
* **Outline opacity:** how strong the coloured section outlines are in the Compact layout.
* **Section name tooltips:** turn off the tooltips when hovering section names.
* **Text sizes:** *Section name size*, *Gold and currency size* and *Free slots size*.
  Compact layout names are 2 sizes smaller than the setting, to fit on the outlines.

### Currencies

Currencies you track show at the bottom, left of your gold, like in Blizzard's bags. To
track one, open the Currency tab on your character window, click the currency and tick
**Show on Backpack**. Hover a currency for its tooltip. If they don't all fit next to the
gold, they move to their own line above it, and wrap onto more lines if needed.

### Gold

Hover your gold at the bottom of the bags to see the total gold of all your characters on
this ruleset. Hold **Shift** to see each character's gold, you first, then the most gold
first. Each character is added after you log in to it once (see Other characters), and
forgetting a character also removes its gold.

### Layouts

Switch layouts from the gear menu (Layout) or in Settings.

Bags and bank both start in **Semi-compact**.

* **Stacked** (called Default in earlier versions): the layout above. Each section is stacked at
  full width.
* **Semi-compact** (the default): like Stacked, but sections sit side by side in rows, each an equal
  share of the row's width and growing downwards. Out of the box it puts 3 sections per
  row, with Rest on its own row. **Arrange the rows yourself:** gear menu → *Rearrange sections* unlocks the layout,
  and a blue bar under the title shows it's unlocked. Then drag a section's name:
  * drop it between two sections on a row to join that row there (a blue line shows where);
  * drop it between rows, or below the last one, to start a new row there.

  Rest can be moved too, so "Rest on top, then 2, then 3, then 1" is easy. Click the blue
  bar to lock again. The layout is locked by default and after every `/reload`, so moving
  the window never moves sections by accident. A row can hold at most as many sections as
  fit at one slot wide each (8 at 10 columns). *Reset rows* in the Layout menu goes back to
  that 3-per-row starting point. Settings → **Semi-compact: space between rows** and
  **Semi-compact: space between sections side by side** set the gaps between sections (4
  and 12 by default). Turn on **Dynamically size columns** (Layout menu, or Settings →
  *Semi-compact: dynamically size columns*) and the sections on a row take only the width
  their items and name need, left to right, with the last taking what's left: a small
  section that would wrap one item onto a second line widens to fit. Applies to the bank too. Your arrangement also sets the section order used by the other
  layouts, and profiles save it. Reagents, Ammo and Keyring stay full width at the bottom.
* **Compact:** works like Blizzard's combined bag. All sections run through one grid with
  no gaps: each section starts in the slot right after the previous one ends and wraps onto
  the next line. Each section is outlined in its own colour, even across line breaks, with
  its name on its top edge. Slots always line up in the same columns on every row. Compact
  spaces slots a little further apart than Stacked to fit thin outlines between sections,
  so its window is slightly wider. Reagents, Ammo and Keyring sit below a thin divider, apart
  from your sections. Hover a name to see it in full. Change a section's colour
  from its right-click menu (Colour...). Rest is grey and Reagents green. Empty and
  collapsed sections keep a small space so their name stays visible.

  While the window is open, the compact layout **doesn't move things around**. Looting or
  using up an item leaves everything where it is, and a used-up slot stays as a gap until
  you next open the bags. The layout updates when you do something yourself (drag an item
  into a section, sort, change sections) and when you reopen the bags.

```
Bags  [search........]  [sort] [⚙] [x]
┌Rest (17)───────────────────────────┐
│ ▢ ▢ ▢ ▢ ▢ ▢ ▢ ▢ ▢ ▢                │
│ ▢ ▢ ▢ ▢ ▢ ▢ ▢ ┌Consumes (9)────────┤
├───────────────┘ ▢ ▢ ▢              │
│ ▢ ▢ ▢ ▢ ▢ ▢ ▢ ▢ ▢ ▢ ┌Gear (1)──────┤
├─────────────────────┘ ▢            │
```

### Bank

At a banker, BagSections' bank window opens instead of Blizzard's (Settings → **Replace the
default bank**; needs `/reload`). It looks like Blizzard's bank (the stone background, its
border with the banker's portrait, the bank's bag slots along the bottom) and works like
it: right-click items to move them between bank and bags, drag and drop, search and sort.
Every bag slot shows along the bottom: bought ones with their bag (click or drag to swap
it; hovering it glows the bank slots that belong to that bag), the rest with a padlock. **Buy slot** shows the price of the next one; click it (or
a padlocked slot) to buy it. Closing the window ends the conversation with the banker.

It has its own layout, separate from the bags: Stacked, Semi-compact (the default) or Compact, from the
bank window's gear menu or Settings → **Bank layout**. Its size is separate too: Settings →
**Bank columns** (15 by default, half as wide again as the bags) and **Bank scale**.

**Bank sections** work like your bag sections, but are kept separately: creating, renaming
or deleting one in the bank doesn't touch the bags, and the other way round. The first time
you visit a banker, BagSections asks whether to copy your bag sections to the bank. The
bank also has an automatic **Reagents** section that collects crafting reagents, on by
default (Settings → **Reagents section in the bank**, for all your characters). Later, the
bank window's gear menu has **New section...**, **Copy sections from bags** (one, or all
that the bank doesn't have yet) and **Set up bank sections...** to go through the
questions again. Drag an item from your bags onto a bank
section to put it in the bank, in that section.

**Linked sections:** a bank section copied from a bag section (or the other way round) is
linked to it, and they share their items: put an item in one and it's in the other too, so
it lands in the matching section when you deposit or withdraw it. Removing it from one
removes it from both. Names, colours and order stay separate, and deleting one just removes
the link. Sections with the same name in bags and bank are linked automatically, keeping
the items already in either. **New section** in either gear menu also lists the other
side's sections that don't have a partner yet, to make a linked copy.

**Right-click the "Bags" title** (or type `/bs bank`) to look at your bank from anywhere.
Every visit to a bank is remembered (per character), so away from the bank the window shows
that copy, with how long ago it was updated ("Live" while you're at the bank). Hover an
item for its tooltip, or Shift-click to link it in chat; items can only be moved while
you're at the bank. It opens next to the bags until you move it.

### Other characters

Click the **character button** in the bags' title bar (next to the sort button), or the
gear menu's **Other characters**, or type `/bs alts`, and pick a character to look at their
bags and bank, side by side: the bank on the left, the bags on the right, like Blizzard's
bank. The two move and close together; click either title to pick someone else. Characters on other rulesets show their ruleset after the name.

Items are sorted into that character's own sections, in your own layout settings for bags
and bank. It's read only: nothing can be moved, sorted or changed. Every character is
remembered as you play it (bags and gold as they change, the bank on each visit), so log
in to each character once, and visit a bank once with each, to see them. The gear menu's
**Forget** removes a character you've deleted.

### Item counts

Hold **Shift** while hovering any item, in your bags, the bank, a profession window
(reagents and what a recipe makes), a merchant or a chat link, to see how many you have
in your bags and bank. Your other characters who have some are listed below you, one line
each, with a total. Counts come from what BagSections remembers of each character (see
Other characters), so an alt's bank shows what was there on their last visit. Pressing or
letting go of Shift while the tooltip is up updates it. When another character has some of
the item, the tooltip shows a green *<Hold Shift for other characters>* line as a reminder.
Settings → **Item counts on Shift** turns both off.

### Rest position

Settings → **Rest position** sets where *new* sections go, including the Quest Items
section:
* **Rest at bottom** (default): new sections are added above Rest.
* **Rest at top**: new sections are added below Rest, so loot comes in at the top.

Existing sections stay where they are. Move any section with *Move above/below Rest* in its
right-click menu.

Slash commands: `/bs` (open/close), `/bs sort`, `/bs new <name>`,
`/bs add <section>` (adds the item under the mouse), `/bs bank` (view the bank),
`/bs config`.

## How it works

Sections are **virtual**. Items stay wherever the game puts them, and the addon groups them
by section when it draws the window. Inside each section, items are shown in bag order. So
sorting just runs Blizzard's normal sort, and every section ends up sorted on its own. That
is simple and can't break halfway through. The downside: sections only exist in this
window, not in Blizzard's default bags.

[TESTING.md](TESTING.md) is the in-game test checklist.

## Development

```
lua tests/run.lua     # unit tests for section rules and layout
lua tests/smoke.lua   # loads the whole addon against a mocked WoW API
luacheck .
```

Both test files run on plain Lua 5.1 and need no other libraries. CI runs them on every push.

## Releasing

1. Move the `Unreleased` notes in [CHANGELOG.md](CHANGELOG.md) under a new version heading
   with today's date.
2. Set `## Version:` in `BagSections/BagSections.toc` to the same version.
3. Commit, then tag and push: `git tag v1.0.1 && git push origin main v1.0.1`.
4. Build the zip from the tag:
   ```
   git archive --format=zip --output=BagSections-1.0.1.zip v1.0.1 BagSections/
   ```
   It contains just the `BagSections/` folder, without tests, docs or uncommitted files.
5. Upload the zip to CurseForge and paste that version's changelog section into the
   changelog box.
