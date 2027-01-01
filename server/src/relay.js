// Relay for RacingGP online races. Players behind different routers cannot reach each other directly,
// so each one opens a WebSocket to this Worker and it passes their packets on.
//
//   wss://…/host         opens a room; the server picks the code
//   wss://…/join/CODE    joins it
//
// The same Worker keeps the online leaderboard, see leaderboard.js.
//
// One room = one Durable Object. It never looks inside the packets and stores nothing.
// Binary frames: 4 bytes little-endian player number, then the packet.
//   from a player: who to send it to (0 = everyone, -n = everyone except n)
//   to a player:   who sent it
// Text frames to a player: JSON, see tell(). A player sends "ping" now and then to show it is alive.
import { DurableObject } from "cloudflare:workers";
import { leaderboard } from "./leaderboard.js";

export { Leaderboard } from "./leaderboard.js";

const LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"; // no I, L, O, 0, 1
const CODE_LENGTH = 5;
const HOST = 1;
// The game allows 4 players and tells the fifth that the room is full
const MAX_SOCKETS = 6;
const REFUSED = 4000;
const MAX_PACKET = 16 * 1024;
// A player's game can freeze for a while when it loads a circuit
const SILENCE_MS = 45_000;
const CHECK_EVERY_MS = 5_000;

export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname.toUpperCase().split("/").filter(Boolean);
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
      return (await leaderboard(request, env)) ?? new Response("RacingGP relay\n");
    }
    if (path[0] === "HOST") {
      for (let attempt = 0; attempt < 5; attempt++) {
        const code = randomCode();
        const reply = await room(env, code).fetch(`https://room/host/${code}`, request);
        if (reply.status !== 409) return reply;
      }
      return new Response("No free room", { status: 503 });
    }
    if (path[0] === "JOIN" && path[1]?.length === CODE_LENGTH && [...path[1]].every((c) => LETTERS.includes(c))) {
      return room(env, path[1]).fetch(`https://room/join/${path[1]}`, request);
    }
    return new Response("Not found", { status: 404 });
  },
};

function room(env, code) {
  return env.ROOMS.get(env.ROOMS.idFromName(code));
}

function randomCode() {
  const bytes = crypto.getRandomValues(new Uint32Array(CODE_LENGTH));
  return Array.from(bytes, (b) => LETTERS[b % LETTERS.length]).join("");
}

export class Room extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.heard = new Map(); // socket -> when it last sent a packet
    this.checked = 0;
    // Answered without waking the room, so a waiting room costs nothing
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  async fetch(request) {
    const [action, code] = new URL(request.url).pathname.split("/").filter(Boolean);
    this.dropSilent();
    const others = this.sockets();
    const open = others.some((s) => idOf(s) === HOST);
    if (action === "host" && open) return new Response("Taken", { status: 409 });

    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server);
    // A WebSocket client cannot read an HTTP error, so accept it and say why in the closing message
    if (action === "join" && (!open || others.length >= MAX_SOCKETS)) {
      server.serializeAttachment({ id: 0 });
      server.close(REFUSED, open ? "full" : "no_room");
      return new Response(null, { status: 101, webSocket: client });
    }
    const id = action === "host" ? HOST : newId(others.map(idOf));
    server.serializeAttachment({ id });
    this.heard.set(server, Date.now());
    tell(server, { type: "welcome", code, id, players: others.map(idOf) });
    for (const s of others) tell(s, { type: "joined", id });
    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(socket, message) {
    const from = idOf(socket);
    if (!from || typeof message === "string") return;
    if (message.byteLength < 4 || message.byteLength > MAX_PACKET) {
      socket.close(1009, "bad packet");
      this.gone(socket);
      return;
    }
    this.heard.set(socket, Date.now());
    const header = new DataView(message);
    const to = header.getInt32(0, true);
    header.setInt32(0, from, true);
    for (const s of this.sockets()) {
      const id = idOf(s);
      if (id !== from && (to === 0 || to === id || (to < 0 && id !== -to))) send(s, message);
    }
    this.dropSilent();
  }

  webSocketClose(socket) {
    this.gone(socket);
  }

  webSocketError(socket) {
    this.gone(socket);
  }

  sockets() {
    return this.ctx.getWebSockets().filter((s) => s.readyState === WebSocket.OPEN && idOf(s) > 0);
  }

  /** Tell the others that a player left. Without the host the room closes. */
  gone(socket) {
    const id = idOf(socket);
    if (!id) return;
    socket.serializeAttachment({ id: 0 }); // only once
    this.heard.delete(socket);
    for (const s of this.sockets()) {
      if (id === HOST) {
        s.serializeAttachment({ id: 0 });
        s.close(4001, "host left");
      } else {
        tell(s, { type: "left", id });
      }
    }
  }

  /** A connection can die without a goodbye. */
  dropSilent() {
    const now = Date.now();
    if (now - this.checked < CHECK_EVERY_MS) return;
    this.checked = now;
    for (const s of this.sockets()) {
      const ping = this.ctx.getWebSocketAutoResponseTimestamp(s)?.getTime() ?? 0;
      // After the room slept, "heard" is empty: start counting now
      if (!this.heard.has(s)) this.heard.set(s, now);
      if (now - Math.max(ping, this.heard.get(s)) > SILENCE_MS) {
        this.gone(s);
        s.close(4002, "silent");
      }
    }
  }
}

function idOf(socket) {
  return socket.deserializeAttachment()?.id ?? 0;
}

function newId(taken) {
  for (;;) {
    const id = 2 + (crypto.getRandomValues(new Uint32Array(1))[0] % 0x7ffffffd);
    if (!taken.includes(id)) return id;
  }
}

function tell(socket, message) {
  send(socket, JSON.stringify(message));
}

function send(socket, data) {
  try {
    socket.send(data);
  } catch {
    // It is closing; webSocketClose follows
  }
}
