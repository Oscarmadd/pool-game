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

Online play (peer to peer, through PeerJS) is under the **Online** button.

## Playing the computer

Open **Match** and set either player to **CPU easy**, **CPU medium** or **CPU hard**. It takes effect straight away and is remembered in this browser. The computer plays every rule set except Free play, including ball in hand, safeties, match play and the power-ups mode. It's for games on one screen only, not online. The code is in section 11 of `index.html`, and the levels are in `CPU_LEVELS`.

## Accounts and leaderboards

Optional sign-in (Menu → **Account**) keeps your results and puts you on the **Leaderboards**: online wins, wins against each computer level, and training pots (best run in a row, by level). It runs on [Supabase](https://supabase.com), a free hosted database with sign-in, so the game itself stays on GitHub Pages. Until the two settings at the top of section 13 in `index.html` (`SUPABASE_URL`, `SUPABASE_KEY`) are filled in, the Account section is hidden and nothing extra loads.

What gets saved, while you're signed in:

- A frame against the computer, when one player is a person and the other is the computer.
- An online frame, won or lost, when both players are signed in (each player saves their own). If your opponent isn't signed in, it doesn't count for either of you.
- Every training shot.

Two people on one screen isn't saved, and nor is a frame where the admin panel was opened or the computer's level was changed after the break. Players can't write to the tables directly: the game calls database functions that add one result at a time, at most one frame every 15 seconds. That stops casual fiddling, but it's not proof against someone determined to fake a score.

### Setting up Supabase (once)

1. Make a free account at supabase.com and create a **New project** (any name and region; keep the database password somewhere safe).
2. Open **SQL Editor**, paste in all of `supabase/setup.sql` and press **Run**.
3. **Authentication → Sign In / Providers → Email**: switch off **Confirm email** if you'd rather people are signed in straight away (Supabase's built-in email only sends a few messages an hour). Leave it on to make people confirm their address.
4. **Authentication → URL Configuration**: set **Site URL** to `https://oscarmadd.github.io/pool-game/`, so confirmation and password-reset links come back to the game.
5. **Project Settings → API Keys**: copy the **publishable** key (`sb_publishable_…`) and the project URL (`https://<id>.supabase.co`) into `SUPABASE_KEY` and `SUPABASE_URL`. The publishable key is meant to be public. Never put the **secret** key in the game.

Free Supabase projects pause after about a week with no use. Restore it from the dashboard if the leaderboards stop loading.
