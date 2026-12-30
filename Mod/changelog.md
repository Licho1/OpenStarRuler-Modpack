# Unreleased
- The AI empires make the same number of decisions per game minute at every game speed. Before, they made about nine times fewer at speed 10 than at speed 1, also in the original game. At speed 1 they make about 15 % more decisions than before. The console command `ai_full_speed 0` brings the old behavior back until you start or load a game.
- The AI empires expand faster with two races that cannot send colony ships. A race whose people are built in shipyards (Mechanoid, like the Mono) sets money aside for the population of new colonies, before flagships take it all, and settles the planets first whose resources it needs. A race that lives on motherships (Star Children, like the Nylli) travels to new planets with the slipstream drive of its mothership and takes the closest planet first.
- The AI empires build a few outposts and Defense Platforms at their most valuable planets, near your border, at places that were attacked before and at home. They start when they have large fleets and money to spare. At most one on Easy, two on Normal and Hard, and three on higher difficulties. After they lose one, they wait 10 to 30 minutes before they build the next.
- The AI empires stop your capture of their planets sooner. Fleets that come to help fly straight to the planet, instead of stopping at the edge of the system first.
- The AI empires attack systems that are farther away, and count the time that their fleets save with FTL travel. They can attack with all their fleets, and call them back when you attack one of their planets that is worth more. How fast they notice your attack depends on the difficulty.
- The AI empires supply their planets under attack. New free support ships go to the attacked planet all the time, and the reserve is sent when your fleets arrive, so a valuable planet can hold until its fleets come.
- The dry dock menu (the button below the build queue) also has the arrow icon that orders a flagship in another size. After you choose the size, the dialog to finance the dry dock reacts to the keyboard at once.
- No more stealing in peace: tractor beams cannot take asteroids and artifacts from a system where another empire has a planet or an outpost and you have no planet, or an asteroid with its mining base. The right-click menu tells you who it belongs to. At war you can tow them by hand; Auto-collect stays out of these systems. The AI empires follow the same rule.
- Auto-collect reacts to changes while the tractor ship is on its way. It leaves an artifact where it is when you colonize a planet in that system, brings it to a nearer planet that you got in the meantime, and turns back when the system belongs to another empire now.
- With a planet selected, a right-click builds exactly where you click. Support ships, other ships, stars and artifacts near the cursor no longer get in the way, and on a star the station goes just next to it. Directly on a planet, an asteroid or a station you get its own menu, which now starts with "Build here..." to build right next to it.
- With a fleet selected, a right-click no longer catches your own support ships, so move orders go where you click.
- Clicks go to the point under the cursor also in the exact middle column of the screen and in the highest system of the galaxy. Before, a build menu, a move order or "Tow to..." could use a point far away from it there. Both errors are also in the original game.
- The right-click build menus list only what you can build and pay for right now. An orbital that is limited to one per system, planet or empire can no longer be ordered while your first one is still under construction, neither in these menus nor in the construction tab. The same goes for a second mining base on one asteroid.
- When you are in debt, menus and dialogs offer everything that you can still pay with borrowed money. Before, your debt was counted twice. In multiplayer they no longer offer things that are too expensive to borrow for. Both errors are also in the original game.
- A Solar Engine shows how much energy it gives, in its popup and in its info panel. The build menus show the expected energy before you build one.
- The AI empires look for your weak points. When your main force is far away, they raid a valuable planet that is weakly defended, also behind your border, and leave when your fleets come back. At most about two thirds of their fleets take part, and they wait between two raids. How long they wait depends on the difficulty.
- The AI empires no longer know hidden things: how strong your fleets are when they cannot see them, your hidden ships, where your fleets are going, and how your planets grow or change their owner out of their sight. They judge you by the fleets that they have seen, your points and the military icon in the diplomacy window. When they know too little about you, they send scouts before they start a war.
- The AI empires see where your fleets fly. When a strong fleet flies towards one of their systems, they gather their fleets there before you arrive, and turn back when you only fly past. They know only what they see: position, course and speed, never your orders. How fast they react depends on the difficulty.
- Several fleets of an AI empire take a loyal planet together and share its supply cost. Before, such planets were safe when no single fleet had enough supplies.
- The AI empires fight back when you declare war on them. They attack your systems when they are strong enough, instead of only defending. They also no longer accept peace right after you took their planets or destroyed their fleets, unless you are stronger.
- The AI empires compare their fleets with the defenders before they attack. Before, they sent single fleets against much stronger enemies. The error is also in the original game.
- The AI empires gather their fleets outside your system and attack together. If they see you bring in more fleets than they can beat while they gather, they call the attack off. They do not send all fleets against a weak target.
- The AI empires weigh whether a planet is worth a fight. They give up a cheap planet against a strong attack, gather their fleets to relieve a valuable one, and leave a lost fight together. How fast they react depends on the difficulty. They can no longer abandon a planet that you attack.
- Support ships that are finished after their fleet has left now catch up with it, for you and for the AI. Before, they were often destroyed on the way. The error is also in the original game.
- Scouts on Auto-explore no longer stop for good when everything is explored. They wait and go on by themselves when there is a new system to explore or an anomaly to scan. They also take over when another scout is lost on its way.
- When Auto-explore scouts have nothing else to do, they search nebulas, where ships see only what is close to them. One scout flies through the whole nebula and finds the hidden artifacts, asteroids and anomalies. It leaves when it meets Remnants or enemies, or when something shoots at it, and no other scout goes in while that danger is there. The scout that finds Remnants in a nebula is often lost, because they shoot further than it sees.

# 1.3
- The AI empires are stronger than in the OpenSR Modpack, close to the original game. They build a second factory early again, spend on fleets, colonize without long breaks, give up at most one planet at a time when they are in debt, and build outposts, moon bases and tractor ships only when they can afford them.
- On Hard and higher difficulties, the AI empires build most of the flagships that they order. In the original game more than half of these orders fail, because the new design is too expensive or the money goes to planets first.
- Auto-collect takes parts of the Revenant first, then other artifacts, then asteroids with resources, and asteroids with ore last. Before, it could start with a nearby ore asteroid.
- Fixed a crash in games with two or more AI empires. The AI empires could damage the memory of the game when they ordered outposts at the same moment. The error is also in the OpenSR Modpack.
- Fixed a rare crash in long games. An AI empire could read the orders of a ship at the moment when the ship finished an order. The error is also in the original game.

# 1.2
- "Engage Enemies in System" and "Engage Nearby Enemies" now also attack Remnants and pirates, and "in System" finds enemies anywhere in the system. New fleets start with "Engage Enemies in System": choose "Hold Position" for a fleet that should leave Remnants alone.
- New scouts (designs in the Exploration class) start with "Hold Position", so they do not attack on their own.
- A new engagement range (for example "Flagship Closest Range") or "Keep Distance" applies at once, also to a fleet that is already attacking.
- "Tow to..." also uses tractor ships on Auto-collect. They first deliver what they carry, then tow your object, then go on with Auto-collect. They leave the object where you put it.
- A tow is shown with a line from the ship to the object and on to its destination: while you pick the destination, and when the ship or the object is selected.
- Towed asteroids and artifacts are no longer dropped on top of each other or close to a planet: each one gets its own free spot along the planet's orbit and stays at that distance.
- Order a flagship in any size: click the arrow icon next to the ship in the build list, or Shift+click the ship. A dialog asks for the size and shows the cost. Works for dry docks too.
- Support ship auto-buy spreads the money evenly between your support ship designs in each fleet, instead of buying mostly one design. A design you add catches up with the others; a retired design is no longer bought or rebuilt.
- Support ship auto-buy refills a fleet after a battle, also when the fleet was full before. Ships you bought by hand are replaced first, the rest is filled evenly between your designs.
- Defense ships: money is spread evenly between your support ship designs on each planet and in each fleet, instead of mostly one design.

# 1.1
- Defense ships are no longer lost when a planet is full: they go to the places you defend, then your capital, then the closest planet with room, and wait if there is no room anywhere.
- A selected asteroid or artifact has a "Tow to..." button in its info panel.
- Auto-explore scouts scan debris fields on the far side of a system, and do not fly back into a system where they saw an enemy fleet.
- Right-click on any of your planets offers "Start using defense", whatever is selected.
- Support ship auto-buy keeps the shipyard busy: the next support starts right after the previous one, with no pause.
- Collect and Auto-collect bring asteroids to your planet with the highest labor income. Auto-collect also picks up free asteroids in your own systems.
- Planets tab, Production view: numbers of 10 and more are shown in full (they were cut to "1...").

# 1.0
- First release. Contains the whole OpenSR Modpack v1.2.0 with all its fixes; it does not need the Modpack.
- Tractor beam towing: Tow to..., Collect and Auto-collect for asteroids and artifacts.
- Build stations from the right-click menu.
- Diplomacy popups for war, peace and surrender offers, with the other empire's portrait.
- Alert when a vote turns against you.
- Auto-explore scans unguarded anomalies.
- AI builds tractor ships and collects artifacts.
- Fixes: auto-explore stopping at anomalies, deploying stored defense to other empires' planets, guarded debris moving after its guard dies.
