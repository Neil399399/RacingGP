// Checks the leaderboard of a running server: node test_leaderboard.mjs [http://localhost:8787]
// Do not point it at the real one: it adds laps (and removes them again at the end).
import assert from "node:assert/strict";

const server = process.argv[2] ?? "http://localhost:8787";
const secret = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("hex");
const call = async (method, path, player, body) => {
  const headers = player ? { Authorization: `Bearer ${player}` } : {};
  const reply = await fetch(server + path, { method, headers, body: body && JSON.stringify(body) });
  return { status: reply.status, ...(await reply.json()) };
};
const board = `test-${Date.now()}.0.1`;
const lap = (time, more = {}) => ({ board, car: "gp1", tyre: "soft", drive: "rwd", time, sectors: [time - 60, 30, 30], ...more });
const [ann, bob] = [secret(), secret()];

assert.deepEqual(await call("GET", `/board/${board}`), { status: 200, total: 0, top: [], me: null });
let r = await call("PUT", "/laps", ann, { name: "Ann", laps: [lap(90)] });
assert.deepEqual([r.status, r.rank, r.total], [200, 1, 1]);
r = await call("PUT", "/laps", bob, { name: "  小明\u202e\n ", laps: [lap(95), lap(88, { tyre: "hard" })] });
assert.deepEqual([r.rank, r.total], [1, 2]);

r = await call("GET", `/board/${board}`, ann);
assert.deepEqual(r.top.map((x) => [x.rank, x.name, x.time, x.tyre, x.me]), [[1, "小明", 88, "hard", false], [2, "Ann", 90, "soft", true]]);
assert.equal(r.me.rank, 2);
assert.ok(!JSON.stringify(r).includes(ann) && !("player" in r.top[0]), "players are not identified");

await call("PUT", "/laps", ann, { name: "Anna", laps: [lap(99)] });
r = await call("GET", `/board/${board}`, ann);
assert.deepEqual([r.me.name, r.me.time], ["Anna", 90], "a slower lap does not replace the best, the name does change");
await call("PUT", "/laps", ann, { name: "Ann", laps: [] });
assert.equal((await call("GET", `/board/${board}`, ann)).me.name, "Ann");

for (const [what, body] of Object.entries({
  "no name": { name: " ", laps: [lap(90)] },
  "no laps": { name: "x" },
  "too fast": { name: "x", laps: [lap(5)] },
  "text as time": { name: "x", laps: [lap(90, { time: "90" })] },
  "sectors that do not add up": { name: "x", laps: [lap(90, { sectors: [10, 10, 10] })] },
  "bad board": { name: "x", laps: [lap(90, { board: "a b" })] },
  "bad car": { name: "x", laps: [lap(90, { car: "<b>" })] },
  "null lap": { name: "x", laps: [null] },
  "too many laps": { name: "x", laps: Array(51).fill(lap(90)) },
})) {
  assert.equal((await call("PUT", "/laps", ann, body)).status, 400, what);
}
assert.equal((await call("PUT", "/laps", "", { name: "x", laps: [] })).status, 401);
assert.equal((await call("GET", "/board/a%20b.0.1")).status, 400);

assert.equal((await call("DELETE", "/laps", bob)).status, 200);
r = await call("GET", `/board/${board}`, ann);
assert.deepEqual(r.top.map((x) => x.name), ["Ann"], "only the player who left is gone");
await call("DELETE", "/laps", ann);
assert.equal((await call("GET", `/board/${board}`)).total, 0);

const statuses = [];
for (let i = 0; i < 41; i++) statuses.push((await call("DELETE", "/laps", ann)).status);
assert.equal(statuses.at(-1), 429, "too many changes in a minute are refused");
console.log("Leaderboard: all good");
