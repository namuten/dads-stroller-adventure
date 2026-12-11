# 아빠의 등원 작전 — Claude 작업 안내

- 작업을 시작하기 전에 `docs/HANDOFF.md`를 읽는다 (현재 상태·규칙·구조·명령·다음 할 일).
- 답변과 질문은 한국어로 쓴다.
- 핵심 목표: 배경이 **실제 장소처럼** 느껴질 것. OSM에 없는 값은 지어내서 실제처럼 보이게 하지 말고 `estimated`/`source: "game"`로 표시하고 `docs/map-license.md`에 적는다.
- 집 주소(번지)는 어디에도 넣지 않는다. `스크린샷*.png`(사용자 위치 캡처)는 커밋·삭제하지 않는다.
- 변경 뒤에는 Godot 테스트 4개, `tools/gis/.venv/bin/python -m pytest tools/gis/tests -q`, 자동 조종 완주(`godot --headless --path . -- --autostart --autopilot --quit-at=120` → FINISHED)를 확인한다.
- 지도 데이터를 바꾸면 `build_course.py` → `mesh_input.py` → Blender `build_map.py` → `godot --headless --path . --import` 순서로 다시 만든다.
- `git commit`/`push`/PR은 사용자 확인 후에만. master/main 직접 push 금지. 웹 반영하려면 web/ 다시 빌드해서 같이 커밋.
