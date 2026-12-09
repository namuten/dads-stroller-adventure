# Stage 4 설계 — Blender 에셋 연동

원본 명세: [spec.md](spec.md) (Part 1 §7, Stage 4). 아래 세부는 내 판단.

## 방식

- `tools/blender/build_assets.py`를 Blender 백그라운드 모드로 실행해 Low Poly 모델 6개를 코드로 생성 → `assets/models/*.glb`
  - 재현 가능: `blender -b --factory-startup --python tools/blender/build_assets.py -- assets/models`
- 좌표 규칙: Blender +Y = 앞(Godot -Z), Z 위, 미터. 원점은 Godot에서 놓을 기준점과 같게 맞춰 코드 오프셋 최소화
- 애니메이션: 파일마다 장면 타임라인 1개를 glTF 애니메이션으로 내보냄(`export_animation_mode='SCENE'`). 팔다리·바퀴는 피벗 Empty에 키프레임
  - Dad: 걷기(다리 교차, 1초 루프) — 손은 유모차 손잡이에 고정
  - Stroller: 바퀴 회전(1초 1회전)
  - Daughter: 손 흔들기 + 고개 까딱(2초 루프)
  - Godot에서 이동 속도에 맞춰 재생 속도 조절, 멈추면 정지
- 어린이집 간판 글자는 한글 폰트 문제로 GLB에 넣지 않고 Godot Label3D 유지

## 에셋

| 파일 | 내용 | Godot 배치 |
|---|---|---|
| Dad.glb | 아빠(파란 셔츠, 남색 바지, 머리카락), 걷기 | 플레이어 원점 기준 z=+0.55 |
| Stroller.glb | 분홍 바구니·차양·바퀴 4개·손잡이, 바퀴 회전 | 플레이어 원점 |
| Daughter.glb | 노란 모자 쓴 딸(앉은 자세), 손 흔들기 | 바구니 좌석 (0, 0.72, -0.95) |
| GinkgoTree.glb | 줄기·가지·노란 잎 덩어리 | 기존 나무 위치 |
| GinkgoFruit.glb | 은행 열매 1알 | 열매 더미/낙하 열매에 여러 개 배치 |
| Kindergarten.glb | 건물·지붕·창문·문·해님·미끄럼틀·게이트 | 어린이집 노드 원점 |

## 대체 동작

`scripts/model_loader.gd`가 GLB 존재 여부를 확인. 없으면 기존 기본 도형 모델을 그대로 생성한다(Blender 없이도 실행).
