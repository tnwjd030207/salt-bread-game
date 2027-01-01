// 소금빵 가게 멀티플레이 중계 서버 (Node 만 있으면 됨, 설치할 패키지 없음)
// 방장이 방을 만들면 6자리 코드를 주고, 친구가 그 코드로 들어오면 둘 사이 메시지를 그대로 전달한다.
// 게임 내용은 해석하지 않는다 (누가 손님·돈·시간을 계산하는지는 게임이 정함: 방장 기준).
//
// 실행: node relay.js            (기본 127.0.0.1:8790)
//       PORT=8790 HOST=0.0.0.0 node relay.js
// 게임은 ws://주소:포트/ 로 접속 (웹 https 에서는 nginx 등으로 wss 를 붙여 이 포트로 넘김)
//
// 주고받는 메시지 (JSON 글자):
//  게임 → 서버  {"t":"host","name","ver"}            방 만들기 → {"t":"hosted","code","id":1}
//               {"t":"join","code","name","ver"}     들어가기 → {"t":"joined","id","code","host":{"name","ver"}} / {"t":"error","why"}
//               {"t":"send","to":0|id,"d":{...}}    전달 (0 = 나 빼고 모두) → 받는 쪽 {"t":"msg","from","d"}
//               {"t":"kick","id","why"}             (방장만) 내보내기 → 그 사람 {"t":"kicked","why"}
//  서버 → 방장  {"t":"peer","id","name","ver"} 들어옴 / {"t":"left","id"} 나감
//  서버 → 손님  {"t":"closed"} 방장이 나가서 방이 닫힘

"use strict";
const http = require("http");
const crypto = require("crypto");

const PORT = parseInt(process.env.PORT || "8790", 10);
const HOST = process.env.HOST || "127.0.0.1";
const MAX_PLAYERS = parseInt(process.env.MAX_PLAYERS || "2", 10); // 방장 포함
const MAX_MSG = 512 * 1024;        // 한 메시지 최대 크기 (저장 내용을 보낼 때가 가장 큼)
const MAX_ROOMS = 200;
const IDLE_MS = 60 * 1000;         // 이만큼 아무 메시지도 없으면 끊음 (게임은 초당 여러 번 보냄)

const rooms = new Map(); // code -> { host, peers: Map<id, client>, nextId }

function log(...a) { console.log(new Date().toISOString(), ...a); }

// ---------------------------------------------------------------- WebSocket (RFC 6455, 필요한 만큼만)

function encodeFrame(text) {
  const payload = Buffer.from(text, "utf8");
  const len = payload.length;
  let head;
  if (len < 126) { head = Buffer.alloc(2); head[1] = len; }
  else if (len < 65536) { head = Buffer.alloc(4); head[1] = 126; head.writeUInt16BE(len, 2); }
  else { head = Buffer.alloc(10); head[1] = 127; head.writeBigUInt64BE(BigInt(len), 2); }
  head[0] = 0x81; // FIN + text
  return Buffer.concat([head, payload]);
}

function controlFrame(op, payload = Buffer.alloc(0)) {
  const head = Buffer.from([0x80 | op, payload.length]);
  return Buffer.concat([head, payload]);
}

class Client {
  constructor(socket) {
    this.socket = socket;
    this.buf = Buffer.alloc(0);
    this.frag = [];
    this.room = null;
    this.id = 0;
    this.name = "";
    this.ver = "";
    this.last = Date.now();
    this.open = true;
    socket.on("data", (d) => this.onData(d));
    socket.on("close", () => this.onClose());
    socket.on("error", () => this.onClose());
  }

  send(obj) {
    if (!this.open) return;
    try { this.socket.write(encodeFrame(typeof obj === "string" ? obj : JSON.stringify(obj))); } catch (e) { this.close(); }
  }

  close() {
    if (!this.open) return;
    try { this.socket.write(controlFrame(0x8)); } catch (e) { /* 이미 끊김 */ }
    this.socket.end();
    this.onClose();
  }

  onData(d) {
    this.buf = Buffer.concat([this.buf, d]);
    if (this.buf.length > MAX_MSG + 16) { this.close(); return; }
    for (;;) {
      if (this.buf.length < 2) return;
      const b0 = this.buf[0], b1 = this.buf[1];
      const fin = (b0 & 0x80) !== 0, op = b0 & 0x0f, masked = (b1 & 0x80) !== 0;
      let len = b1 & 0x7f, off = 2;
      if (len === 126) { if (this.buf.length < 4) return; len = this.buf.readUInt16BE(2); off = 4; }
      else if (len === 127) { if (this.buf.length < 10) return; const big = this.buf.readBigUInt64BE(2); if (big > BigInt(MAX_MSG)) { this.close(); return; } len = Number(big); off = 10; }
      if (!masked) { this.close(); return; } // 게임(클라이언트)이 보내는 건 늘 가려져 있어야 함
      if (this.buf.length < off + 4 + len) return;
      const mask = this.buf.subarray(off, off + 4);
      const data = Buffer.from(this.buf.subarray(off + 4, off + 4 + len));
      for (let i = 0; i < data.length; i++) data[i] ^= mask[i & 3];
      this.buf = this.buf.subarray(off + 4 + len);
      this.last = Date.now();
      if (op === 0x8) { this.close(); return; }
      if (op === 0x9) { try { this.socket.write(controlFrame(0xA, data)); } catch (e) { /* 무시 */ } continue; }
      if (op === 0xA) continue;
      if (op === 0x1 || op === 0x2 || op === 0x0) {
        this.frag.push(data);
        const total = this.frag.reduce((n, b) => n + b.length, 0);
        if (total > MAX_MSG) { this.close(); return; }
        if (!fin) continue;
        const text = Buffer.concat(this.frag).toString("utf8");
        this.frag = [];
        this.onMessage(text);
      }
    }
  }

  onMessage(text) {
    let m;
    try { m = JSON.parse(text); } catch (e) { return; }
    if (!m || typeof m !== "object") return;
    switch (m.t) {
      case "host": return this.makeRoom(m);
      case "join": return this.joinRoom(m);
      case "send": return this.relay(m);
      case "kick": return this.kick(m);
      case "ping": return this.send({ t: "pong" });
    }
  }

  makeRoom(m) {
    if (this.room) return;
    if (rooms.size >= MAX_ROOMS) { this.send({ t: "error", why: "full_server" }); return; }
    let code;
    do { code = String(crypto.randomInt(0, 1000000)).padStart(6, "0"); } while (rooms.has(code));
    this.id = 1;
    this.name = String(m.name || "방장").slice(0, 12);
    this.ver = String(m.ver || "");
    this.room = { code, host: this, peers: new Map(), nextId: 2 };
    rooms.set(code, this.room);
    this.send({ t: "hosted", code, id: 1 });
    log("room", code, "opened");
  }

  joinRoom(m) {
    if (this.room) return;
    const room = rooms.get(String(m.code || ""));
    if (!room) { this.send({ t: "error", why: "no_room" }); return; }
    if (room.peers.size + 1 >= MAX_PLAYERS) { this.send({ t: "error", why: "room_full" }); return; }
    this.id = room.nextId++;
    this.name = String(m.name || "손님").slice(0, 12);
    this.ver = String(m.ver || "");
    this.room = room;
    room.peers.set(this.id, this);
    this.send({ t: "joined", id: this.id, code: room.code, host: { name: room.host.name, ver: room.host.ver } });
    room.host.send({ t: "peer", id: this.id, name: this.name, ver: this.ver });
    log("room", room.code, "join", this.id);
  }

  relay(m) {
    const room = this.room;
    if (!room || m.d === undefined) return;
    const out = JSON.stringify({ t: "msg", from: this.id, d: m.d });
    const to = parseInt(m.to || 0, 10);
    const everyone = [room.host, ...room.peers.values()];
    for (const c of everyone) {
      if (c === this) continue;
      if (to !== 0 && c.id !== to) continue;
      c.send(out);
    }
  }

  kick(m) {
    const room = this.room;
    if (!room || room.host !== this) return;
    const c = room.peers.get(parseInt(m.id, 10));
    if (!c) return;
    c.send({ t: "kicked", why: String(m.why || "") });
    c.close();
  }

  onClose() {
    if (!this.open) return;
    this.open = false;
    const room = this.room;
    this.room = null;
    if (!room) return;
    if (room.host === this) {
      for (const c of room.peers.values()) { c.send({ t: "closed" }); c.room = null; c.close(); }
      rooms.delete(room.code);
      log("room", room.code, "closed");
    } else {
      room.peers.delete(this.id);
      room.host.send({ t: "left", id: this.id });
      log("room", room.code, "left", this.id);
    }
  }
}

const clients = new Set();

const server = http.createServer((req, res) => {
  res.writeHead(200, { "Content-Type": "text/plain; charset=utf-8" });
  res.end("salt-bread relay ok · rooms " + rooms.size + "\n");
});

server.on("upgrade", (req, socket) => {
  const key = req.headers["sec-websocket-key"];
  if (!key || String(req.headers.upgrade || "").toLowerCase() !== "websocket") { socket.destroy(); return; }
  const accept = crypto.createHash("sha1").update(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest("base64");
  socket.write("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept + "\r\n\r\n");
  socket.setNoDelay(true);
  const c = new Client(socket);
  clients.add(c);
  socket.on("close", () => clients.delete(c));
});

// 조용한 연결 정리
setInterval(() => {
  const now = Date.now();
  for (const c of clients) if (now - c.last > IDLE_MS) c.close();
}, 10000);

server.listen(PORT, HOST, () => log("relay listening on", HOST + ":" + PORT));
