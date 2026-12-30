# 소금빵 가게 시뮬레이션 (salt-bread-game)

- 엔진: Godot 4.7.2, GDScript (물리: Jolt)
- 실행: Godot에서 `project.godot` 열고 F5
- 배포: 웹은 `--export-release "Web" ../sites/salt-bread-game/index.html`, PC 버전은 올릴 때마다 `tools/build_desktop.sh "바뀐 점" …` (자동 업데이트용 game.pck·version.json). 설치 zip 은 처음·엔진 변경·project.godot 변경 때만 `--zip`

## 문서 위치
- `docs/PLAN.md` — 기획서. 기획이 바뀌면 여기부터 수정
- `docs/PROGRESS.md` — 기능 체크리스트, 확인 방법, 날짜별 변경 내용, 남은 버그

## 작업 규칙
- 한 단계가 끝날 때마다 PROGRESS.md 갱신
- 기획과 다르게 만들어야 하면 먼저 묻고, OK하면 PLAN.md도 수정
- 사용자가 직접 확인하기 전에는 완료 체크하지 않기
- 레시피·가격·굽기 시간·배치 같은 값은 코드가 아니라 `data/game_data.json`에
- 3D 모델은 우선 상자 같은 기본 도형으로
