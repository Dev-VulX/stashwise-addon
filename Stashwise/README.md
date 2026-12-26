# Stashwise

Every character's bags, bank and mail in one place, for World of Warcraft: Forever. It works with Blizzard's own bags, bank, quest log and profession windows instead of replacing them.

## Install

Unzip `Stashwise.zip` straight into `World of Warcraft\_forever_\Interface\AddOns`. You should end up with `AddOns\Stashwise\Stashwise.toc`.

Auctionator is optional. With it installed, Stashwise shows auction prices and crafting profit. Without it, everything else still works.

## First time on each character

Log in once and open the bank once. The game only lets add-ons read a bank while it is open, so until then that character's bank shows as "not read yet" on the Characters tab.

## What it does

- **Tooltips:** hover any item to see how many each character has and where (bags, bank, mail or worn).
- **Quest items:** when you pick up a quest that needs items stored in your own bank or on another character, a pop-up says where they are, so you fetch them instead of farming. Quests with stored items get a small bag mark in the quest log. When you log in on a character holding something another character's quest needs, you're told about that too.
- **Professions and recipes on every character:** open each profession once on each character and Stashwise remembers what it knows. Recipe scrolls (recipes, patterns, plans, formulas, schematics) on any character say on their tooltip who should learn them: the character with that profession and enough skill who doesn't know it yet, plus who has to wait for more skill. Crafted items say which of your characters can make them.
- **Recipes tab:** *Recipe scrolls to hand out* lists every scroll sitting on your characters with where it should go ("Send to Fizz"). *Who knows what* lists every recipe your characters know, who knows it, and how many you could make with everyone's materials. Search and filter by profession.
- **Crafting:** a panel beside the profession window shows how many you can make from your bags and how many with every character's materials, who holds each material, what's still left to gather for the number you plan to make, and (with Auctionator) the cost, sale price and profit. It also lists recipes your other characters' materials would let you make.
- **Bank full stacks:** at the bank, press the Stashwise tab on top of the bank window to move every full stack from your bags into the bank. Partial stacks stay in your bags so they can keep filling. Quest items, ammo and anything in a quiver or special bag stay put. It only moves when you press it.
- **Guild bank (with the Last Watch add-on):** pick a guild bank character on the Settings tab. Last Watch then puts everything that character holds (bags, bank, mail and gold) on the Guild Bank page of lastwatch.gg with the guild's other website data. Open that character's bank once so the bank is counted.
- **Auctions:** Stashwise keeps track of everything you post on the auction house, on every character: what it is, how many, what you asked for it, and how it went. It shows on the Auctions tab and on item tooltips.
- **Vendor list:** when an item comes back unsold 3 tries in a row at about the same price, it goes on your vendor list by itself. Stacks posted together count as one try. A sale, or dropping the price by more than 10%, starts the count over. Items you're keeping, items a quest needs and items vendors won't buy are never added. At a vendor, Stashwise names the ones in your bags; it never sells anything itself.
- **Junk guard:** the game's Sell All Junk button sells every grey item. If a grey item is one you've marked to keep, or one a quest needs, Stashwise warns you at the vendor first.
- **Darkmoon Faire and reputation items (with the Last Watch add-on, 1.30 or newer):** anything the Faire takes, and anything a reputation you're working on takes, stays off your vendor list. With BetterBags, its Auto Sell and Destroy leave them alone too. It's on from the start; the switch is on the Settings tab.
- **Sharing with a friend:** pair up with another player who runs Stashwise. You each see the other's bags, bank and mail on tooltips, in searches, in quest pop-ups and in crafting counts, marked with their name. Press **Ask** on a quest, item or crafting material they hold and they get a pop-up saying what you need and which of their characters has it. If they're offline, the request waits until they log in. Both of you have to say yes, and either of you can stop sharing at any time.
- **One window, ten tabs:**
  - **Items:** search everything on every character, or narrow it to one character or one place. Right-click an item to keep it. Shift-click links it in chat.
  - **Characters:** level, gold, free bag space, estimated rested XP and when it will be full, professions, and when each bank was last read.
  - **Recipes:** recipe scrolls to hand out, and who knows what.
  - **Quests:** quest items found on your characters, and what your other characters need from you.
  - **Upgrades:** gear on one character that another could wear, including items they can wear within a few levels. Soulbound items only count for their owner.
- **Craftable upgrades:** the Upgrades tab also lists gear any of your characters can craft that beats what another character wears (and anything already in storage for that slot), with who can make it and whether your characters have the materials between them. Bind-on-pickup crafts only count for the character who makes them.
  - **Auctions:** five lists. *Listed* (asking price, price each, time left), *Check mail* (over, but that character hasn't opened a mailbox yet), *Didn't sell*, *Vendor list* (choose 2 to 5 tries, or never), and *Sold* (what it sold for and what you got after the cut). Right-click something that didn't sell to put it on the vendor list yourself; right-click it there to take it off.
  - **Worth:** what each character's stored goods are worth and the most valuable stacks.
  - **Sharing:** guildmates who are online with Stashwise are listed; press **Share** next to one. (Someone outside your guild? Type their character's name instead.) Set the name they see you as, sync now, stop sharing, choose whether their items count in quests and crafting, and see the requests they've sent you.
  - **Settings:** turn each feature on or off.
  - **Debug:** a self-test, a log, and a Copy report button.

## Opening it

Click the **Stashwise** tab on top of your backpack, the minimap button (right-click it for settings), or the AddOns button by the minimap. You can also set a key in Options > Keybindings > Stashwise.

## If something looks wrong

Open the **Debug** tab and press **Run self-test**. Every check says OK or NO with a reason. Press **Copy report**, then Ctrl+C, and paste the report into a message. It includes the last 60 log lines, even from before a reload.

## Test all: the add-on checkup

Every Last Watch, Tendwell and Stashwise window has a small **Test all** button. It opens the add-on checkup
and starts right away: it tries every feature of all three add-ons, one at a time, spaced out so the game never
throttles you or drops you: anything that talks to the server waits at least 4 seconds after the last one and
until the send queues are empty. It pauses in combat, and it never posts in chat, invites, mails or moves items.
Any error is caught: a step breaking, an error an add-on records while it runs, or the game blocking an action.
When it's done, click **Save for Claude**. The game reloads and writes the report into
`WTF\Account\<account>\SavedVariables`. Send any one of `LastWatch.lua`, `Tendwell.lua` or `Stashwise.lua`:
each holds the whole report, and the last 10 runs are kept. `/checkup` opens it too.

## Known limits

- Banks are only read while open, so each character's bank list is as fresh as their last bank visit.
- Auctions are read at the auction house and the mailbox. Something posted before Stashwise 0.6.0 is picked up the next time that character opens the auction house. If you empty a mailbox with Stashwise turned off, those sales are missed.
- Finished auctions are kept for 60 days.
- Add-ons can't move items between characters. Stashwise tells you who to log into and what to mail.
- Rested XP is an estimate based on the classic rule (in an inn, 5% of a level every 8 hours, up to 150%).
- Sharing only updates while you're both online. In between, you see what their characters had the last time you were both on.
- The upgrade check compares item level, so it's a pointer, not a stat-weight verdict.

## Errors get saved

An error recorder ships in all of Dave's add-ons (Last Watch, Tendwell, Stashwise, Handiwork, See You Soon, Chat Scribe). Any error one of them hits is saved with the add-on, version, message, where it happened and how often, in that add-on's own file in `WTF\Account\<account>\SavedVariables`. The first time a new error happens, a small notice pops up with a **Show errors** button; to copy the list, click in the window and press Ctrl+A, then Ctrl+C.
