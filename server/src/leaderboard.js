// Online leaderboard: every player's fastest laps, kept in one Durable Object with a small database.
//
//   GET    /board/BOARD   the fastest players on a board, each with their best lap
//   PUT    /laps          send laps, or a new name: {name, laps: [{board, car, tyre, drive, time, sectors}]}
//   DELETE /laps          remove the player and all their laps
//
// BOARD is "<circuit>.<start line revision>.<car revision>", so laps that cannot be compared stay apart.
// A player is a secret the game made up, sent as "Authorization: Bearer <64 hex digits>". Only its hash
// is stored and it is never sent to others. The name is not unique. Times are what the game reports:
// the checks below stop nonsense, not a determined cheater.
import { DurableObject } from "cloudflare:workers";

const TOP = 15;
const MAX_LAPS = 50; // in one request
const MAX_BODY = 32 * 1024;
const MAX_BOARDS = 100; // per player; keeps one player from filling the database
const MAX_NAME = 12; // PlayerName.MAX_LENGTH
const MIN_TIME = 20;
const MAX_TIME = 1200;
const CHANGES_PER_MINUTE = 40; // per address

const BOARD = /^[a-z0-9_-]{1,32}\.\d{1,3}\.\d{1,3}$/;
const ID = /^[a-z0-9_-]{1,24}$/;

/** Answers leaderboard requests; null for any other address. */
export async function leaderboard(request, env) {
  const [what, board, more] = new URL(request.url).pathname.split("/").filter(Boolean);
  if (more !== undefined || (what !== "board" && what !== "laps")) return null;
  const store = env.LEADERBOARD.get(env.LEADERBOARD.idFromName("world"));
  const player = await playerOf(request);

  if (what === "board") {
    if (request.method !== "GET") return fail(405, "method");
    if (!BOARD.test(board ?? "")) return fail(400, "board");
    return Response.json(await store.board(board, player));
  }
  if (board !== undefined) return null;
  if (!player) return fail(401, "player");
  const address = request.headers.get("CF-Connecting-IP") ?? "";
  if (request.method === "DELETE") return answer(await store.remove(player, address));
  if (request.method !== "PUT") return fail(405, "method");

  const body = await readBody(request);
  const name = cleanName(body?.name);
  if (!name) return fail(400, "name");
  if (!Array.isArray(body.laps) || body.laps.length > MAX_LAPS || !body.laps.every(isLap)) return fail(400, "laps");
  return answer(await store.submit(player, address, name, body.laps));
}

function answer(result) {
  return result.error ? fail(result.status, result.error) : Response.json(result);
}

function fail(status, error) {
  return Response.json({ error }, { status });
}

/** The hash of the player's secret; "" without a proper one. */
async function playerOf(request) {
  const secret = /^Bearer ([0-9a-f]{64})$/.exec(request.headers.get("Authorization") ?? "")?.[1];
  if (!secret) return "";
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(secret));
  return Array.from(new Uint8Array(hash), (b) => b.toString(16).padStart(2, "0")).join("");
}

async function readBody(request) {
  if (Number(request.headers.get("Content-Length") ?? Infinity) > MAX_BODY) return null;
  try {
    return await request.json();
  } catch {
    return null;
  }
}

function cleanName(name) {
  if (typeof name !== "string") return "";
  // Control and invisible formatting characters could hide or flip a name
  return Array.from(name.replace(/[\p{C}\p{Zl}\p{Zp}]/gu, "").trim()).slice(0, MAX_NAME).join("").trim();
}

function isLap(lap) {
  return (
    lap !== null &&
    typeof lap === "object" &&
    BOARD.test(lap.board) &&
    [lap.car, lap.tyre, lap.drive].every((id) => typeof id === "string" && ID.test(id)) &&
    Number.isFinite(lap.time) &&
    lap.time >= MIN_TIME &&
    lap.time <= MAX_TIME &&
    Array.isArray(lap.sectors) &&
    lap.sectors.length === 3 &&
    lap.sectors.every((s) => Number.isFinite(s) && s > 0) &&
    Math.abs(lap.sectors[0] + lap.sectors[1] + lap.sectors[2] - lap.time) < 0.05
  );
}

export class Leaderboard extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS players (id TEXT PRIMARY KEY, name TEXT NOT NULL) WITHOUT ROWID;
      CREATE TABLE IF NOT EXISTS laps (
        board TEXT NOT NULL, player TEXT NOT NULL, car TEXT NOT NULL, tyre TEXT NOT NULL, drive TEXT NOT NULL,
        time REAL NOT NULL, s1 REAL NOT NULL, s2 REAL NOT NULL, s3 REAL NOT NULL, date INTEGER NOT NULL,
        PRIMARY KEY (board, player, car, tyre, drive)
      ) WITHOUT ROWID;
      CREATE INDEX IF NOT EXISTS laps_of_player ON laps (player);
    `);
    this.changes = new Map(); // address -> changes this minute; only in memory
    this.minute = 0;
  }

  /** Every player's best lap on a board, fastest first. Equal times: whoever was first. */
  ranking(board) {
    // With MIN(), SQLite takes the other columns from the row that has the minimum
    return this.sql
      .exec(
        `SELECT player, name, car, tyre, drive, MIN(time) AS time, s1, s2, s3, date
         FROM laps JOIN players ON players.id = laps.player
         WHERE board = ? GROUP BY player ORDER BY time, date`,
        board,
      )
      .toArray();
  }

  board(board, player) {
    const all = this.ranking(board).map((lap, i) => ({
      rank: i + 1,
      name: lap.name,
      car: lap.car,
      tyre: lap.tyre,
      drive: lap.drive,
      time: lap.time,
      sectors: [lap.s1, lap.s2, lap.s3],
      date: Math.floor(lap.date / 1000),
      me: player !== "" && lap.player === player,
    }));
    return { total: all.length, top: all.slice(0, TOP), me: all.find((lap) => lap.me) ?? null };
  }

  submit(player, address, name, laps) {
    if (this.tooMany(address)) return { status: 429, error: "busy" };
    const boards = new Set(
      this.sql.exec("SELECT DISTINCT board FROM laps WHERE player = ?", player).toArray().map((row) => row.board),
    );
    const sent = new Set(laps.map((lap) => lap.board));
    if (new Set([...boards, ...sent]).size > MAX_BOARDS) return { status: 400, error: "laps" };
    this.sql.exec(
      `INSERT INTO players (id, name) VALUES (?, ?)
       ON CONFLICT DO UPDATE SET name = excluded.name WHERE name <> excluded.name`,
      player,
      name,
    );
    for (const lap of laps) {
      this.sql.exec(
        `INSERT INTO laps VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT DO UPDATE SET time = excluded.time, s1 = excluded.s1, s2 = excluded.s2, s3 = excluded.s3,
           date = excluded.date WHERE excluded.time < time`,
        lap.board, player, lap.car, lap.tyre, lap.drive, lap.time, ...lap.sectors, Date.now(),
      );
    }
    // The place is only shown right after a lap, so there is no need to work it out for a big batch
    if (sent.size !== 1) return { ok: true };
    const all = this.ranking(laps[0].board);
    return { ok: true, board: laps[0].board, rank: all.findIndex((lap) => lap.player === player) + 1, total: all.length };
  }

  remove(player, address) {
    if (this.tooMany(address)) return { status: 429, error: "busy" };
    this.sql.exec("DELETE FROM laps WHERE player = ?", player);
    this.sql.exec("DELETE FROM players WHERE id = ?", player);
    return { ok: true };
  }

  tooMany(address) {
    const minute = Math.floor(Date.now() / 60_000);
    if (minute !== this.minute) {
      this.minute = minute;
      this.changes.clear();
    }
    const count = (this.changes.get(address) ?? 0) + 1;
    this.changes.set(address, count);
    return count > CHANGES_PER_MINUTE;
  }
}
