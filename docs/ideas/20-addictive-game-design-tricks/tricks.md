# Game Mechanics That Make Games Fun — 20 Addictive Game Design Tricks

**Source:** [@gognaa on X](https://x.com/gognaa/status/2137959034422776174) · 2026-12-29 · 20-image carousel

Each trick below carries the original image, its core idea, the diagram, the three build steps, the ready-to-paste AI listing, a reference game, and the common mistake. Machine-readable copy: [`tricks.json`](tricks.json).


---

## 1. Risk and Reward

![Trick 1: Risk and Reward](images/01.jpg)

**Core idea:** Make the dangerous choice pay more than the safe one. Players scare themselves, and they enjoy it.

**Diagram:** Safe: slow, 1 coin. Risky: fast, 3 coins. Figure 1 - Two ways to the same goal. Nobody is forced to be brave.

**How to build it**

a) Give a safe option. Anyone should be able to finish the slow way.
b) Put the prize next to the danger. The reward and the risk belong in the same place.
c) Show both before the choice. A risk only counts if the player saw it coming.

**AI listing (paste into an agent):**

> Add a risky route beside every safe one. It should be faster and hold about three times the reward. Make the danger visible before the player commits.

**Seen in:** Burnout. Driving into oncoming traffic fills your boost.

**Common mistake:** Paying so much for the risk that the safe route is never worth taking.


---

## 2. Press Your Luck

![Trick 2: Press Your Luck](images/02.jpg)

**Core idea:** Let players keep what they have, or bet all of it on one more step.

**Diagram:** Pot grows 10 -> 20 -> 40 -> 80 -> 160; a slip loses it all; 'Bank now, or risk one more?' Figure 2 - The pot keeps growing, and so does the pain of losing it.

**How to build it**

a) Grow the pot. Each step should be worth more than the last.
b) Let them bank any time. One button, always available.
c) Take everything on a slip. The loss has to sting, or there is no bet.

**AI listing (paste into an agent):**

> Add an unbanked score that grows faster with every success. Let the player bank it at any moment. If they get hit first, they lose all of it.

**Seen in:** Tony Hawk's Pro Skater. Land the combo and it counts. Bail and it is gone.

**Common mistake:** Banking automatically. You just removed the decision.


---

## 3. The Combo Meter

![Trick 3: The Combo Meter](images/03.jpg)

**Core idea:** Reward players for not stopping. A timer runs down, and every hit fills it back up.

**Diagram:** Multiplier climbs X1 -> X2 -> X3 -> X4; every hit refills the timer; no hit and the combo dies. Figure 3 - The meter turns single hits into one long streak.

**How to build it**

a) Start a short timer. Begin with 2 seconds and tune from there.
b) Refill it on every hit. Raise the multiplier at the same time.
c) Make the streak loud. Bigger numbers, brighter colours, higher notes.

**AI listing (paste into an agent):**

> Add a combo meter. Each hit raises the multiplier and refills a 2 second timer. When it runs out, the combo ends. Raise the pitch of the hit sound with each step.

**Seen in:** Devil May Cry. Your style rank climbs with variety and falls when you get hit.

**Common mistake:** Letting one repeated move keep the combo alive forever.


---

## 4. Perfect Timing

![Trick 4: Perfect Timing](images/04.jpg)

**Core idea:** Give a much bigger reward for pressing at exactly the right moment.

**Diagram:** Timing window: Early (Good, 1x), Perfect (3x), Late (Good, 1x); outside the window: Nothing. Figure 4 - The same button, worth three times more inside a small window.

**How to build it**

a) Make normal timing work. Beginners still need a good result.
b) Add a small perfect window. Try 80 to 120 ms, then playtest.
c) Celebrate it. A flash, a sound and a clear bonus.

**AI listing (paste into an agent):**

> Add a perfect window of 100 ms to the main action. Hitting it gives triple the effect, a flash and its own sound. Normal timing should still work.

**Seen in:** Sekiro. Deflect just as the blade lands and the enemy loses balance.

**Common mistake:** Hiding the cue. Players can't time what they can't see or hear.


---

## 5. Pick One of Three

![Trick 5: Pick One of Three](images/05.jpg)

**Core idea:** Offer three good upgrades and let players take one. Every run becomes their own.

**Diagram:** Stronger (+1 damage), Faster (+20% speed), Luckier (+1 coin per kill). Pick one. The others are gone. Figure 5 - Three upgrades, one choice, no going back.

**How to build it**

a) Offer three, keep one. More than three slows the game down.
b) Make them change the play. Prefer new behaviour over small number bumps.
c) Pause the action. Give them a moment to think.

**AI listing (paste into an agent):**

> After each level, pause and show three random upgrades. The player keeps one. Each should change how they play. Never show three of the same type.

**Seen in:** Slay the Spire. Most fights end with a choice of three cards.

**Common mistake:** One option that is always the best. Then it isn't a choice.


---

## 6. Synergy

![Trick 6: Synergy](images/06.jpg)

**Core idea:** Let two weak things become something ridiculous together. Players feel like they broke the game.

**Diagram:** Damage: Oil only 10, Fire only 15, Oil + fire 80. Figure 6 - Together they do far more than the sum of the parts.

**How to build it**

a) Give every item a tag. Fire, oil, coins, speed.
b) Make items react to tags. 'Fire does more to anything oily'.
c) Let a few combos go wild. The best stories come from these.

**AI listing (paste into an agent):**

> Give every upgrade one or two tags. Make at least a third of the upgrades react to other tags. Multiply some effects instead of only adding them.

**Seen in:** Balatro. Some jokers add to your score. Others multiply it.

**Common mistake:** Balancing until nothing is ever overpowered.


---

## 7. Hard Counters

![Trick 7: Hard Counters](images/07.jpg)

**Core idea:** Make every strong thing weak to something else, so players keep adapting.

**Diagram:** Cyclic triangle: Fast gets close to Ranged; Ranged outranges Heavy; Heavy survives Fast. Figure 7 - No unit wins everywhere. That keeps all three useful.

**How to build it**

a) Start with three types. Each beats one and loses to one.
b) Make the counter obvious. Shape and colour should say it instantly.
c) Mix them together. One type alone is solved. Two is a puzzle.

**AI listing (paste into an agent):**

> Create three enemy types that counter each other in a loop. Give each a clear shape. Then spawn mixed groups, so no single weapon solves every fight.

**Seen in:** Pokemon. Water beats Fire, Fire beats Grass, Grass beats Water.

**Common mistake:** Counters so strong that the fight is decided before it starts.


---

## 8. One Resource, Two Uses

![Trick 8: One Resource, Two Uses](images/08.jpg)

**Core idea:** Make players spend the same resource on two things they badly need.

**Diagram:** Energy feeds Heal (stay alive) and Attack (end it sooner). There is never enough for both. Figure 8 - One tank feeds both survival and damage.

**How to build it**

a) Merge two resources. Healing and special attacks work well.
b) Keep it scarce. They should rarely afford both.
c) Earn it by playing well. Hitting enemies is better than waiting.

**AI listing (paste into an agent):**

> Use one energy bar for both healing and special attacks. Hitting enemies refills it. Tune it so the player can usually afford only one of the two.

**Seen in:** Hollow Knight. Soul heals you or casts spells. You earn it by attacking.

**Common mistake:** Refilling it for free over time. Players will just hide and wait.


---

## 9. Telegraphed Danger

![Trick 9: Telegraphed Danger](images/09.jpg)

**Core idea:** Warn players before every attack. When they get hit, they blame themselves and try again.

**Diagram:** Attack timeline: Wind up 0.6 s, Strike 0.1 s, Recover 0.8 s. Figure 9 - Wind up, strike, recover. Each part tells the player what to do.

**How to build it**

a) Wind up. Show a clear pose for about half a second.
b) Strike fast. The attack itself can be quick.
c) Leave an opening. The recovery is the player's turn.

**AI listing (paste into an agent):**

> Give every enemy attack three parts: a wind-up of about 0.6 s with its own pose and sound, a fast strike, then a recovery where the enemy is open to attack.

**Seen in:** Punch-Out!. Every opponent gives away the punch before throwing it.

**Common mistake:** Using the same wind-up for two different attacks too early.


---

## 10. The Power Spike

![Trick 10: The Power Spike](images/10.jpg)

**Core idea:** Make players feel weak, then let them be unstoppable for a few seconds.

**Diagram:** Power over time: Hunted -> Hunter -> 10 seconds of glory -> Hunted again. Figure 10 - The spike feels huge because the rest of the line is low.

**How to build it**

a) Build pressure first. Let enemies chase the player.
b) Flip the roles. What hunted them should now run away.
c) End it on a countdown. Warn them before it runs out.

**AI listing (paste into an agent):**

> Add a rare power-up that makes the player unstoppable for 10 seconds. Enemies turn and run. Change the music, and flash a warning in the last 3 seconds.

**Seen in:** Pac-Man. One pellet, and the ghosts start running from you.

**Common mistake:** Handing it out so often that strong becomes normal.


---

## 11. The Comeback

![Trick 11: The Comeback](images/11.jpg)

**Core idea:** Help whoever is losing, so everyone believes they can still win.

**Diagram:** 1st: Banana, 2nd: Boost, 3rd: Shield, Last: Rocket. Further behind, better item. Figure 11 - The further behind you are, the better your luck gets.

**How to build it**

a) Measure the gap. Use distance, score or lives.
b) Hand out a chance, not a win. The player still has to use it well.
c) Fade it as they catch up. No help once the race is close.

**AI listing (paste into an agent):**

> Give better items to players who are further behind, based on distance to the leader. Reduce the help as they catch up. Never let it guarantee a win.

**Seen in:** Mario Kart. Last place gets the best items. First place gets a banana.

**Common mistake:** Slowing the leader for no visible reason. It feels like cheating.


---

## 12. The Closing Space

![Trick 12: The Closing Space](images/12.jpg)

**Core idea:** Shrink the safe area over time. Players are pushed together, and every match builds to a finish.

**Diagram:** Minute 1: explore. Minute 5: bump into people. Minute 10: no place to hide. Figure 12 - The map does the work. Nobody can hide until the end.

**How to build it**

a) Start wide. Give players time to explore.
b) Shrink in steps. Announce each one before it moves.
c) End in a tiny space. The last minute should be chaos.

**AI listing (paste into an agent):**

> Add a safe zone that shrinks in five steps. Show the next zone on the map 30 seconds early. Damage anyone outside, and increase it with each step.

**Seen in:** Fortnite. The storm turns a huge island into one small fight.

**Common mistake:** Closing so fast that players die to the zone and not to each other.


---

## 13. So Close

![Trick 13: So Close](images/13.jpg)

**Core idea:** Show players how near they were when they lost. 'Almost' is why they press retry.

**Diagram:** 'You died here' marker at 94% on a boss health bar ending in 'Boss defeated'. Quote: 'I nearly had it. One more go.' Figure 13 - A loss at 94% feels like a promise.

**How to build it**

a) Track the progress. Distance, boss health or time.
b) Show it when they lose. One bar, one marker, no clutter.
c) Mark their best. Give them a line to beat.

**AI listing (paste into an agent):**

> On the lose screen, show one progress bar with where the player died, their best attempt and the goal. Put the retry button directly under it.

**Seen in:** Cuphead. When a boss beats you, you see how far you got.

**Common mistake:** Faking the near miss. Players notice, and they stop trusting you.


---

## 14. Instant Retry

![Trick 14: Instant Retry](images/14.jpg)

**Core idea:** Put players back in the game in under a second. Hard games stay fun when failing is quick.

**Diagram:** Loop: Play -> Fail -> Learn something. No menus. Back in under 1 second. Figure 14 - The shorter the loop, the more often they go around it.

**How to build it**

a) Cut every screen. No menu, no loading, no confirm.
b) Restart close by. Don't make them replay the easy part.
c) Reset everything cleanly. Same level, same start, every time.

**AI listing (paste into an agent):**

> When the player dies, restart the attempt in under one second with a single button. Don't reload the scene. Reset positions and state in memory.

**Seen in:** Super Meat Boy. You are running again before you can get annoyed.

**Common mistake:** A slow death animation that nobody can skip.


---

## 15. The Surprise Reward

![Trick 15: The Surprise Reward](images/15.jpg)

**Core idea:** Keep most rewards small and make a few of them huge. Not knowing is the fun part.

**Diagram:** Five chests: Small, Small, Jackpot, Small, Small. You never know which chest it is. Figure 15 - Most chests are fine. One of them makes the whole session.

**How to build it**

a) Always give something. An empty chest just feels bad.
b) Make the big one rare. Start around 1 in 20.
c) Build up the reveal. Two seconds of suspense before the prize.

**AI listing (paste into an agent):**

> Make chests drop a small reward most of the time and a huge one about 5% of the time. Guarantee a huge one after 30 chests. Add a short reveal.

**Seen in:** Vampire Survivors. A chest can hold one, three or five upgrades.

**Common mistake:** Selling the surprise for real money. That is gambling, not fun.


---

## 16. Race Your Ghost

![Trick 16: Race Your Ghost](images/16.jpg)

**Core idea:** Let players compete with their own best run. The opponent is always exactly good enough.

**Diagram:** Your best run vs You, now: 0.4 seconds ahead of yourself. Figure 16 - You are racing somebody who plays just like you.

**How to build it**

a) Record the best run. Save position and rotation over time.
b) Play it back see-through. It must never block or distract.
c) Show the gap live. '0.4 s ahead' is all they need.

**AI listing (paste into an agent):**

> Record the player's best run as position and rotation 20 times per second. Replay it as a see-through ghost with no collision. Show the time gap live.

**Seen in:** Trackmania. You restart again and again to beat a ghost by a hair.

**Common mistake:** Only offering the world record. Most players will never get near it.


---

## 17. The Hidden Shortcut

![Trick 17: The Hidden Shortcut](images/17.jpg)

**Core idea:** Hide a faster way. Finding it makes players feel smarter than the game.

**Diagram:** Start -> Finish: 'The road everyone sees' vs 'The gap one player spots'. Figure 17 - The same start and finish, with one path only for the curious.

**How to build it**

a) Leave a small clue. A gap, a coin, a crack in the wall.
b) Make it take skill. Finding it is step one. Using it is step two.
c) Let it save real time. It has to be worth telling a friend.

**AI listing (paste into an agent):**

> Add one hidden shortcut to each level. Hint at it with a small visual clue. It should take skill to use, and save 10 to 15% of the level time.

**Seen in:** Super Mario Bros. Run along the ceiling and you find the warp zone.

**Common mistake:** Hiding it so well that nobody ever finds it.


---

## 18. Tension and Release

![Trick 18: Tension and Release](images/18.jpg)

**Core idea:** Follow every intense moment with a quiet one. Without rest, nothing feels intense.

**Diagram:** Tension over time: Fight -> Breathe -> Boss -> Breathe -> Bigger fight. Figure 18 - Each peak is higher than the last, with room to breathe between.

**How to build it**

a) Plan the peaks. Draw the curve before you build the level.
b) Give real rest. No enemies, softer music, a nice view.
c) Save the highest for last. Each peak should beat the one before.

**AI listing (paste into an agent):**

> Pace each level as peaks and rests. After a big fight, give 20 to 30 seconds with no enemies and calmer music. Make every new peak harder than the last.

**Seen in:** Left 4 Dead. A hidden director builds the pressure, then lets you breathe.

**Common mistake:** Constant action. After five minutes it is only noise.


---

## 19. Tools That Open the World

![Trick 19: Tools That Open the World](images/19.jpg)

**Core idea:** Show players a place they can't reach yet. Later, give them the tool that gets them there.

**Diagram:** Hour 1: too high to reach. Hour 3: you found a grappling hook. Figure 19 - The world didn't change. The player did.

**How to build it**

a) Show the locked place early. They need to remember it.
b) Give a tool, not a key. It should also be fun everywhere else.
c) Lead them back. Pass the old spot soon after they get it.

**AI listing (paste into an agent):**

> Place three areas the player can see but not reach. Later, give them a movement tool that opens all three. The tool must also be useful in normal play.

**Seen in:** Metroid. The Morph Ball turns tiny gaps into new paths.

**Common mistake:** A tool that works on one door and is never used again.


---

## 20. Systems That Collide

![Trick 20: Systems That Collide](images/20.jpg)

**Core idea:** Make simple rules that affect each other. Players will invent things you never planned.

**Diagram:** Fire burns / spreads; Wind; Grass hides you; You glide on (rising air). Figure 20 - Four simple parts, and a dozen things that can happen.

**How to build it**

a) Write rules, not scripts. 'Fire burns grass', everywhere, always.
b) Connect every new thing. Each should touch at least two others.
c) Leave the exploits in. If it's fun and fair, it's a feature.

**AI listing (paste into an agent):**

> Define global rules between elements: fire burns grass, wind spreads fire, water puts it out. Apply them to every object, the player and enemies too.

**Seen in:** Breath of the Wild. Burn the grass, and the rising air lifts your glider.

**Common mistake:** Blocking every clever solution so only yours works.
