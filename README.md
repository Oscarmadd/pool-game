# Pool

A browser 8-ball pool game (UK blackball rules by default), built with HTML, JavaScript and Three.js.

Play it at **https://oscarmadd.github.io/pool-game/**

## How it's put together

Everything is in `index.html`. It has four separate parts: physics, the rules engine (`RULESETS`), rendering and input.

## Making changes

Edit `index.html` and push to `main`. GitHub Pages redeploys automatically, usually within a minute or two.

## Game modes

Pick these from the **Rules** menu:

- **UK Blackball**: the default.
- **Blackball + power-ups**: the same rules, but every visit the player at the table gets an attack power-up and the other player gets a defence one. Each has to be used before the shot is struck (press **Use** on the card, or Q). It works online and on one screen, where E is for the player who isn't at the table. The power-ups are in `POWERUPS` in `index.html`.
- **Free play**: no rules, just practice.

Every game is a single frame. When it ends, press **Rematch** to play the same opponent again (the other player breaks; online, both of you have to press it) or **Main menu** to stop. The scoreboard keeps a running tally until you start a new game from the lobby.

Online play (peer to peer, through PeerJS) is under the **Online** button.

## Playing the computer

Open **Match** and set either player to **CPU easy**, **CPU medium** or **CPU hard**. It takes effect straight away and is remembered in this browser. The computer plays every rule set except Free play, including ball in hand, safeties and the power-ups mode. It's for games on one screen only, not online. The code is in section 11 of `index.html`, and the levels are in `CPU_LEVELS`.

## Customisation and challenges

Main menu (or Menu) → **Customise** picks your table cloth and your cue. Green and the classic cue are free; every other cloth and cue is unlocked by a challenge, like winning 3 frames against the computer or potting 10 in a row in training. For Christmas, the **Christmas table** (fairy lights, holly, snowflakes on the cloth) is free for everyone and every match starts on it; set `FESTIVE` to `false` in section 1 afterwards to go back to green. The challenges are `CHALLENGES` in section 1 of `index.html`, and the page is section 16.

Progress comes from your saved stats when you're signed in (so it follows your account, and the same rules decide what counts), and from a count kept in the browser (`pool-chal`), so you still make progress signed out. The higher of the two counts. No database changes are needed. Online, the host's cloth is used for both players, and each player's own cue is shown on their shots.

## Accounts and leaderboards

Optional sign-in (Menu → **Account**) keeps your results and puts you on the **Leaderboards** (full-screen pages from the main menu or Menu): won/lost, win %, pot %, balls and fouls per frame, best visit, clearances and best win streak for online frames and each computer level (kept separate, so easy wins can't pad your online numbers); and training pots by level (best run in a row, pot %). Click a column heading to sort by it. Online frames also give an **Elo rating** (everyone starts at 1000; beating a higher-rated player earns more, losing to a lower-rated one costs more). Both games report each online frame with `report_match`, and a rating only moves once both reports agree on the winner (`matches` table, `supabase/migrations/20261208150000_elo.sql`). Frames that don't count for stats don't count for ratings either. The Account page shows the same numbers for you, plus your last 20 results and whether each was saved. It runs on [Supabase](https://supabase.com), a free hosted database with sign-in, so the game itself stays on GitHub Pages. Until the two settings at the top of section 13 in `index.html` (`SUPABASE_URL`, `SUPABASE_KEY`) are filled in, the Account section is hidden and nothing extra loads.

**Snooker** (the Pool / Snooker switch at the top of the game setup; new games start on pool): a full-size 12ft table measured to the WPBSA sizes (3569 × 1778 mm between the cushion faces, 52.5 mm balls, baulk line 737 mm from the bottom cushion, D radius 292 mm, black spot 324 mm from the top cushion, `snk12` in `TABLES`). Rules are `RULESETS.snooker` in section 1b of `index.html` (reds 16-30, colours 2-7 by value; `game.snk` holds the ball on, scores and breaks; `snkApply` scores and re-spots). It works for Vs CPU, local play, online, training (`snktrain`) and free play (`snkfree`). Its stats are kept apart under `snk_` kinds with their own leaderboards and online rating (`supabase/migrations/20261214150000_snooker.sql`). Not in yet: the miss rule and asking the fouler to play again.

**Coins, boxes and the Shop** (Main menu → Shop, section 16b of `index.html`): players win coins for frames against the computer or online, balls potted, clearances and training pots, plus a daily 50. Coins buy a Standard (100) or Premium (300) box, which spins a reel and gives one cosmetic with a rarity (common, rare, epic, legendary): tables (cloth, rail wood and printed cloths), cues, chalk colours and avatar hats. No duplicates until a rarity is complete; a duplicate refunds some coins. Signed in, coins are worked out from the saved stats (`coins_earned`) and boxes are opened by the database (`open_box`), so the browser can't choose what comes out (`supabase/migrations/20261211140000_coins_boxes.sql`, tables `wallets` and `box_items`). Signed out, or before that migration is run, it all lives in the browser (`pool-wallet`). New box items go in both `BOX_ITEMS` (from the `box` field on `CLOTHS`, `CUES`, `CHALKS`, `BOX_HATS`) and the `box_items` table.

**Avatars** (Main menu → Avatar): everyone can make a face to go next to their name (face shape, skin, hair, eyes, brows, nose, mouth, beard, glasses, hat and colours, with eye size, spacing and height and mouth height nudges). It's kept in the browser, and for signed-in players in `profiles.avatar` (set with `set_avatar`, from `supabase/migrations/20261205220000_avatars.sql`). It shows in the lobby, the scoreboard, the player chips, the frame-over card, the leaderboards and the open games list, and online it travels in the ping so the other player and spectators see it. All the art is drawn in code (section 1d of `index.html`); the editor is section 17.

What gets saved, while you're signed in:

- A frame against the computer, when one player is a person and the other is the computer.
- An online frame, won or lost, when both players are signed in (each player saves their own). If your opponent isn't signed in, it doesn't count for either of you.
- Every training shot.

Two people on one screen isn't saved, and nor is a frame where the admin panel was opened or the computer's level was changed after the break. Players can't write to the tables directly: the game calls database functions that add one result at a time, at most one frame every 15 seconds. That stops casual fiddling, but it's not proof against someone determined to fake a score.

### Setting up Supabase (once)

1. Make a free account at supabase.com and create a **New project** (any name and region; keep the database password somewhere safe).
2. Open **SQL Editor**, paste in all of `supabase/setup.sql` and press **Run**.
3. **Authentication → Sign In / Providers**: switch off **Confirm email**. Accounts are a username and password, with a made-up address behind each one (see below), so there's no email to confirm.
4. (Nothing to do for URL Configuration: no emails are ever sent.)
5. **Project Settings → API Keys**: copy the **publishable** key (`sb_publishable_…`) and the project URL (`https://<id>.supabase.co`) into `SUPABASE_KEY` and `SUPABASE_URL`. The publishable key is meant to be public. Never put the **secret** key in the game.

### Usernames and passwords

People sign in with a **username** (their leaderboard name) and a password. Supabase needs an email for each account, so the game makes one up from the username: `p` + the lower-case username in hex + `@pool.local` (`Oscar` → `p6f73636172@pool.local`). Nothing is ever sent there, so there's no password reset by email. To reset someone's password, run this in the SQL Editor (put in their username and the new password):

```sql
update auth.users set encrypted_password = crypt('new password here', gen_salt('bf'))
where id = (select id from public.profiles where lower(name) = lower('Their name'));
```

### Feedback

The **Feedback** button (main menu, and Menu → Game) lets anyone, signed in or not, send a bug report, idea or other message. It shows only when Supabase is set up. Messages go into the `feedback` table, with the sender's username if they're signed in (or the name they typed), the game's build id, and what they were doing (mode, screen size, browser). Players can only send, never read. Admin accounts (the same ones as the admin panel) get a **Read everyone's feedback** link on the Feedback card, which opens an inbox with Bugs / Ideas filters and Delete; the database checks the account too (`read_feedback` / `delete_feedback`, with the admin list in `is_pool_admin()`, so keep it in step with `ADMIN_IDS` / `ADMIN_NAMES`). You can also read them in the Supabase dashboard under **Table Editor → feedback**. The database allows one message a minute and 10 a day from each person, 1000 characters each, and 300 a day in all.

### Database updates

Later changes to the database are in `supabase/migrations/`, oldest first. If Supabase's GitHub integration isn't set to deploy them, paste each new file into the SQL Editor and run it (they're safe to run twice). The game keeps working on an older database: it just saves less.

- `20261214150000_snooker.sql`: snooker's own stats columns (`snk_` kinds, `train_snk_` levels), the snooker rating (`snk_elo`), `matches.kind`, and new versions of `record_frame`, `record_train`, `coins_earned` and `report_match` that take them.
- `20261204160000_feedback_admin.sql`: lets admin accounts read and delete feedback in the game.
- `20261204150000_feedback.sql`: the feedback box's table and the `send_feedback` function.
- `20261203170000_usernames.sql`: username accounts. Moves existing accounts to sign in with their leaderboard name, and stops names being changed.
- `20261203160000_frame_stats.sql`: per-frame stats for every board (shots, pot %, balls potted, fouls, best visit, clearances, win streaks, time played).

Free Supabase projects pause after about a week with no use. Restore it from the dashboard if the leaderboards stop loading.
