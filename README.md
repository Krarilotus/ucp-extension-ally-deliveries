# Ally Deliveries

UCP3 module for Stronghold Crusader and Crusader Extreme 1.41: repeated goods deliveries to allies.

- **Send Goods** (Allies menu) gets a **Repeat** drop-down: None, Monthly, Quarterly, Yearly. The thumbs-up sends the goods as usual and stores the repeat.
- Every period the module sends the delivery through the game's own send-goods command, with the same checks as the thumbs-up. Multiplayer peers and replays see the normal command.
- A delivery that cannot go out leaves a short message in the game's message line.
- The **Allies** menu shows the repeatedly sent goods under each ally's portrait.
- **Delivery tax** (option, 0–100 %, default 0): each repeat loses this share of its goods, rounded up to whole goods. The manual first delivery is never taxed. The rate travels with the command, so every peer applies the sender's rate.
- Repeats are stored in saved games (Map Extensions). Saves without this module load, and saves with it load without it.

Uses UI for drawing, Chat for the message line and Map Extensions for saved games.

`python tools/check_aobs.py` checks that every game-code pattern is unique in both executables.
