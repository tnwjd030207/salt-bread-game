#!/bin/bash
# PC(Windows) 설치 버전 만들기.
#   tools/build_desktop.sh "바뀐 점 1" "바뀐 점 2" ...   → 자동 업데이트용 game.pck + version.json (올릴 때마다)
#   tools/build_desktop.sh --zip "바뀐 점" ...           → 위 + 처음 받는 설치 파일 zip (엔진이 바뀔 때·처음에만)
# 결과: ../sites/salt-bread-game/desktop/{game.pck, version.json}, ../sites/salt-bread-game/download/SaltBreadShop.zip
set -e
cd "$(dirname "$0")/.."
GODOT="${GODOT:-/c/Users/lsj03/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe}"
ZIP=0
if [ "$1" = "--zip" ]; then ZIP=1; shift; fi
OUT=../sites/salt-bread-game
mkdir -p "$OUT/desktop" "$OUT/download" _build/windows
touch _build/.gdignore

# 0) 효과음 파일 새로 만들기 (assets/sfx, 웹·PC 둘 다 씀. 소리 코드를 바꿨어도 올릴 때 맞춰짐)
"$GODOT" --headless --path . -s tools/bake_sfx.gd 2>&1 | grep -iE "baked|script error" || true

# 1) 버전 올리기: 오늘 날짜.번호 (같은 날이면 번호 +1) + 바뀐 점
node - "$@" <<'JS'
const fs = require("fs");
const notes = process.argv.slice(2);
const old = JSON.parse(fs.readFileSync("version.json", "utf8"));
const d = new Date();
const today = `${d.getFullYear()}.${d.getMonth() + 1}.${d.getDate()}`;
const parts = String(old.version || "").split(".");
const n = parts.slice(0, 3).join(".") === today ? Number(parts[3] || 0) + 1 : 1;
const v = { version: `${today}.${n}`, notes: notes.length ? notes : (old.notes || []) };
fs.writeFileSync("version.json", JSON.stringify(v, null, 2) + "\n");
console.log("version", v.version);
JS

# 2) 게임 파일(.pck)만 내보내기 → 자동 업데이트용
"$GODOT" --headless --path . --export-pack "Windows Desktop" "$OUT/desktop/game.pck" 2>&1 | grep -iE "error" || true

# 3) 사이트에 둘 version.json (크기·SHA-256 은 받은 파일 확인용)
node - "$OUT/desktop/game.pck" "$OUT/desktop/version.json" <<'JS'
const fs = require("fs"), crypto = require("crypto");
const [pck, out] = process.argv.slice(2);
const buf = fs.readFileSync(pck);
const own = JSON.parse(fs.readFileSync("version.json", "utf8"));
const info = { version: own.version, engine: "4.7.2.stable", pck: "game.pck", size: buf.length,
  sha256: crypto.createHash("sha256").update(buf).digest("hex"), notes: own.notes };
fs.writeFileSync(out, JSON.stringify(info, null, 2) + "\n");
console.log("pck", buf.length, "bytes");
JS

# 4) (선택) 처음 받는 설치 파일: 실행 파일 하나(게임 파일 포함) + 안내문 → zip
if [ "$ZIP" = "1" ]; then
  rm -rf _build/windows/*
  "$GODOT" --headless --path . --export-release "Windows Desktop" "_build/windows/SaltBreadShop.exe" 2>&1 | grep -iE "error" || true
  cat > "_build/windows/README.txt" <<'TXT'
소금빵 가게 시뮬레이션 (PC 버전)

1. SaltBreadShop.exe 를 더블클릭하면 시작해요. 설치는 필요 없어요.
   처음에 Windows "PC 보호" 창이 뜨면 [추가 정보] → [실행] 을 눌러요.
2. 켤 때마다 새 버전이 있으면 자동으로 받아요 (인터넷 필요, 몇 초).
3. 저장은 %APPDATA%\godot\app_userdata\소금빵 가게 에 남아서, 새 버전에서도 이어서 해요.
4. 지우려면 이 폴더를 지우면 돼요.
TXT
  rm -f "$OUT/download/SaltBreadShop.zip"
  powershell -NoProfile -Command "Compress-Archive -Path '_build/windows/*' -DestinationPath '$OUT/download/SaltBreadShop.zip' -CompressionLevel Optimal"
  ls -la "$OUT/download/SaltBreadShop.zip" | awk '{print "zip", $5, "bytes"}'
fi
