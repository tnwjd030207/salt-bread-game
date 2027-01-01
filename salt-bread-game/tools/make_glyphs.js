// 게임에 나오는 글자(한글·기호)를 모아 data/glyphs.json 으로 (글꼴 미리 그리기용, main.gd _prewarm_glyphs)
// 실행: node tools/make_glyphs.js  (글자가 많이 바뀌면 다시)
const fs = require("fs"), path = require("path");
const set = new Set();
function scan(dir, ext) {
  for (const f of fs.readdirSync(dir)) {
    const p = path.join(dir, f);
    if (fs.statSync(p).isDirectory()) continue;
    if (!ext.some(e => f.endsWith(e))) continue;
    for (const ch of fs.readFileSync(p, "utf8")) if (ch.codePointAt(0) > 127) set.add(ch);
  }
}
scan("scripts", [".gd"]);
scan("data", [".json"]);
let s = "0123456789,.:·/()+-%원개 ★!?~\"'[]";
for (const ch of s) set.add(ch);
const out = [...set].filter(c => !/[\u{1F000}-\u{1FFFF}]/u.test(c)).sort().join("");
fs.writeFileSync("data/glyphs.json", JSON.stringify({ "_note": "게임에 나오는 글자 (tools/make_glyphs.js 가 만듦). 시작할 때 글꼴을 미리 그려 두는 데 씀", "glyphs": out }));
console.log("glyphs", out.length);
