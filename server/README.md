# Online server: race relay and leaderboard

Players at home sit behind different routers and usually cannot reach each other directly. This small server passes
their packets on, so a race over the internet needs only a five-letter room code. It runs on Cloudflare Workers
(one Durable Object per room), never looks inside the packets and stores nothing.

Races on the same network do not use it.

The same Worker keeps the online leaderboard (`src/leaderboard.js`), in one Durable Object with a small SQLite database.
For each player it stores a name, their fastest lap per circuit and setup, and the hash of a random secret that the game
made up. Players remove their own data with "Leave" in the game. Deploying creates the database by itself.

## The running copy

The game uses `wss://racinggp.neil399399.workers.dev` (`racinggp/online/relay_url` in `project.godot`). Cloudflare builds it from this
repository: Workers & Pages → racinggp → Settings → Build, with **Root directory** set to `server`. A push to `master`
deploys it again, which can end races in progress.

## Deploying your own

You need a free Cloudflare account; no credit card.

**In the browser:** open the link below, sign in, connect GitHub when asked and press the create / deploy button.
Cloudflare copies this folder to a new repository in your GitHub account and deploys from there. If the Worker's page
then shows workers.dev as disabled, enable it under Domains.

<https://deploy.workers.cloudflare.com/?url=https://github.com/Neil399399/RacingGP/tree/master/server>

**Or from a terminal** (needs Node.js 22+):

```bash
cd server
npm install
npx wrangler login
npx wrangler deploy
```

Both end with an address such as `https://racinggp.<your-name>.workers.dev`. Opening it shows "RacingGP relay".
Put it in `project.godot`, with `wss://` instead of `https://`:

```ini
[racinggp]
online/relay_url="wss://racinggp.<your-name>.workers.dev"
```

While this is empty, the game only offers races on the same network.

## Free limits

The [free plan](https://developers.cloudflare.com/durable-objects/platform/pricing/) allows 100,000 requests a day, and
20 incoming WebSocket messages count as one. A car sends 20 messages a second, so that is about 7 hours of racing a day
with four players, or 14 hours with two, for all rooms together. Past the limit online rooms and the leaderboard stop
working until 00:00 UTC; there is no bill. The leaderboard shares this allowance: one request to open a circuit's
ranking or send a record, and a database read for each lap stored on that circuit (5 million reads a day are free).

The address is public, as it is part of the game. Somebody could use up the day's allowance with it, but not reach
anything else.

## Testing

```bash
cd server && npm install && npx wrangler dev --port 8787
godot --headless res://tests/online_check.tscn -- ws://localhost:8787   # in another terminal
node server/test_leaderboard.mjs
godot --headless res://tests/leaderboard_check.tscn -- http://localhost:8787   # a minute later: changes are limited
```
