# 게임 프리셋 (Godot 4.7, GDScript) — AI와 함께 게임을 만드는 도구·파이프라인

이 저장소의 목적은 특정 게임이 아니라 **게임을 AI와 편하게 만드는 재사용 가능한 프리셋**이다. 루트가 프리셋(키트 원본 + 빈 템플릿 게임)이고,
실제 게임은 `games/<이름>/`에 각자 Godot 프로젝트로 만든다(`games/`는 git에서 제외).
사람은 Godot 에디터/게임 창을 옆에 띄워 두고 직접 플레이하며 확인한다. Claude는 아래 명령으로 스스로 검증한다.

## 구조
- 루트 = 프리셋. 에디터로 열면 빈 템플릿 게임(`src/game/`: 타이틀 + 설정·크레딧 메뉴)이 돈다. `tests/test_kit.gd`가 프리셋 자체를 검증한다.
  - 키트 파일(원본): `tools/kit.json`의 목록 — `addons/studio/`, `src/core/`, `src/ui/`, 오토로드(`src/data_store.gd`·`loc.gd`·`sfx.gd`·`debug_overlay.gd`·`dev_tools.gd`), `tests/test_case.gd`, `tools/`의 범용 도구, 폰트·버스 레이아웃·아이콘.
  - 시작 파일(새 게임에 한 번만 복사, 이후 게임 소유): `data/strings.json`·`credits.json`·`audio.json`·`music.json`, `src/data_ranges.gd`, UI 효과음.
- `games/<이름>/`: `new_game.py create`로 만든 게임. 각 폴더에 자기 CLAUDE.md가 있다.
- Godot은 자기 project.godot이 있는 하위 폴더를 건너뛰므로 루트 프로젝트에 games/가 섞이지 않는다. 명령은 **그 게임 폴더에서** 돌린다.

## 새 게임 · 키트 고치기
- 새 게임: `python -I tools/new_game.py create games/<폴더> --name "이름" --module <모듈>` → 키트 + 시작 파일 + project.godot·export_presets·CLAUDE.md + 바로 test.ps1이 통과하는 빈 게임(`src/<모듈>/game.gd`, `studio_adapter.gd`).
- 키트는 **루트에서만** 고친다(게임 폴더의 키트 파일은 sync가 덮어씀). 고친 뒤 `python -I tools/new_game.py sync games/<폴더>` (미리 보기 `diff`), 그 게임의 test.ps1·playtest.ps1로 확인.
- 키트 파일엔 게임 전용 코드를 넣지 않는다. 게임마다 다른 것은 어댑터·data·레시피(`tools/*.json`)로 뺀다. 새 범용 도구를 만들면 kit.json에 추가하고 sync.
- 장르별로 새로 필요한 것은 대부분 "대신 플레이해서 검증하는 장치"다(퍼즐 = 솔버 `levels.ps1 check`, VN = 분기 검사 `check.ps1`).

## Studio (Godot 에디터 플러그인 — 사람이 장면별로 확인·수정·재작업하는 곳)
- `addons/studio/` (범용, `project.godot`의 `[editor_plugins]`). 에디터 오른쪽 **Studio 도크** + 아래 **Studio 패널**.
  - 도크: 게임 흐름 장면 트리(상태 점·AI 요청/할 일 배지·검색·상태 필터) + 선택한 장면 인스펙터(버튼·스크린샷·작업 상태·속성·실행 설정·소리 재생/이음매·텍스트 편집·AI 요청·할 일·메모·기록).
  - 장면 **더블클릭** → 게임이 실행 중이면 재시작 없이 그 장면으로 이동(`goto`), 아니면 그 장면에서 실행(`editor/run/main_run_args`에 `-- <game_args>`를 잠깐 넣고 `play_main_scene`).
  - 아래 패널: **진행 바**(게임이 정한 의미: 대사 위치, 이동 k수째 등), 실시간 게임 상태, 작업 콘솔(버튼이 돌린 도구 출력), "이 화면 저장".
- 게임 연결: Godot 디버거 통로. 게임 쪽 `src/core/studio_link.gd`가 `studio:state`를 보내고 `studio:goto/seek/shot`을 받는다. 에디터 쪽 `addons/studio/debugger.gd`.
- 게임별 부분 (새 게임은 이것만 쓴다):
  - 어댑터 (프로젝트 설정 `studio/adapter`): `tree`/`detail`/`run`/`game_args`/`node_from_state`. 버튼은 그 게임의 도구(shot·test·playtest·build·생성기)를 부른다.
  - **편집 칸**: `detail(id)["fields"]`에 선언하면 도크가 그려 준다 — text·number·choice·bool·grid·list. 각 칸은 `{file, path}`로 data JSON 값을 가리키고 `addons/studio/json_edit.gd`가 손으로 쓴 형식을 그대로 둔 채 그 값만 바꾼다(없는 키는 추가). 목록 항목 칸의 `only_if`(그 키가 있는 항목만), `item_label`의 `{키}` 자리표시. 명세는 `addons/studio/fields.gd` 머리말. 편집기를 만들지 말고 칸을 선언한다.
  - 메인 씬 스크립트: `studio_state()` → 상태 dict(+ `timeline: {kind, label, pos, max, ...}`), `studio_seek(cmd)`.
  - 노드 id는 안정적인 이름(`level/<슬러그>`, `scene/<id>`, `music/title`)이라 순서를 바꿔도 메모가 따라간다. 각 게임의 `tests/test_studio.gd`가 어댑터를 검증한다.
- 작업 상태는 노드마다 `studio/items/<id>.json`(git에 넣음). 스크린샷은 `shots/studio/`(git 제외).
- **AI 요청 처리** ("스튜디오 요청 처리해줘"): 그 게임 폴더에서 `python -I tools/studio.py inbox` → 작업·검증 → `reply <노드> <번호> "무엇을 했는지"` (사람 확인이 필요하면 `status <노드> review`, 기록은 `log`).
- Claude는 에디터 화면을 볼 수 없다: 플러그인을 고치면 `godot --headless --editor --path <프로젝트> --quit-after 400`으로 로드 에러를 확인하고, 보이는 모양은 사람에게 확인을 부탁한다.

## 공통 명령 (PowerShell, 그 게임 폴더에서; 루트에서 돌리면 템플릿 게임 대상)
- 테스트 + 스모크: `powershell -ExecutionPolicy Bypass -File tools\test.ps1` (exit 0 = 통과)
- 자동 플레이: `tools\playtest.ps1 [-Window] [-Exe builds\windows\<Game>.exe]` (`AUTOPLAY: PASS`, 리포트 `shots\playtest.json`). 범용 `src/core/autoplay_base.gd`(tap·wait_until·check·에러·프레임 시간), 게임별 시나리오는 그 게임에.
- 스크린샷: `tools\shot.ps1 [-Screen ..] [-Line i] [-Level N] [-Moves ..] [-Press ui_down,..] [-Lang ko|en] [-Frames 60] [-Out shots\x.png]` → Read로 PNG 확인. test/shot은 먼저 `--import`를 돌린다.
- 빌드: `tools\build.ps1 [-Target windows|web] [-SkipTests]` (`BUILD: PASS`; 이름은 project.godot·export_presets.cfg에서 읽음). 템플릿 없으면 `tools\install_templates.ps1`. 웹 확인 `tools\serve_web.ps1`.
  - 오디오 버스는 `default_bus_layout.tres`에 정의(실행 중 `add_bus()`는 웹에서 소리가 안 남). 릴리스 빌드는 해제된 노드 호출 시 바로 크래시 — 오토로드는 `queue_free()` 금지. 그래서 build.ps1이 exe를 직접 플레이해 본다.
- 배포(itch.io): `tools\publish.ps1 [-Channel windows|web] [-DryRun]` (게임의 `tools\publish.json`, butler 로그인은 사람이). 순서: version 올리기 → build → publish → git tag. **배포 전엔 사용자에게 묻는다.**
- 게임 실행 `tools\run.ps1` / 에디터 `tools\edit.ps1` / Godot 경로 `tools\godot_path.ps1 [-Console]`.

## AI·코드 에셋 도구 (레시피는 각 게임의 tools/*.json, ComfyUI = Comfy Desktop 127.0.0.1:8188, 원본 렌더 `assets/raw/` git 제외)
- 배경 음악 `gen_bgm_ai.py [트랙] [--seed N] [--takes N] [--loop-only]` (ACE-Step 1.5 → `make_loop.py`가 마디 단위 루프·-18 dBFS) — 레시피 `bgm_prompts.json`.
- 캐릭터 초상화 `gen_portraits_ai.py [캐릭터|캐릭터/표정|캐릭터/변형] [--seed N] [--post-only] [--sheet]` (animagine XL, `portrait_ai_recipes.json`, 출력 폴더는 레시피 `out_dir`).
  - 기본 그림 1장 → 표정은 `head_box`만 다시 그림, 옷·포즈 변형은 머리를 남기고 나머지를 다시 그림(얼굴 동일). 초록 배경 크로마키. 구도 변경(앉기·전신)은 캐릭터 LoRA가 필요.
  - `head_box`는 턱까지만; 밖으로 나온 머리(트윈테일)는 캐릭터별로 넓힌다. 청록색 캐릭터는 `key.hue`를 좁힌다.
- 배경 `gen_backgrounds_ai.py [이름..] [--seed N] [--takes N] [--pick SEED]` (`background_ai_recipes.json`, 16:9로 잘라 out_size).
- 스프라이트 `gen_sprites.py`(코드)·`gen_sprites_ai.py`(SDXL+후처리), 효과음 `gen_sfx.py`(코드 합성)·`gen_sfx_ai.py`(ACE-Step), 에셋 세트 비교·교체 `asset_sets.py` (`assets/sets/<종류>/<세트>/`, 설정 `asset_sets.json`).
- 에셋을 바꾸면 그 게임의 `data/credits.json` 출처 줄도 맞춘다. itch.io에 AI 생성물 표시(그림·소리)를 체크하라고 알려 준다.
- 모델 다운로드는 사용자에게 먼저 묻는다. 비상업 라이선스 모델(RMBG-2.0 등)은 쓰지 않는다.

## 공통 규칙
- 사용자와는 한국어로 소통한다. 게임 내 텍스트는 한국어·영어 둘 다(`{"ko":…, "en":…}`), UI 문자열은 `data/strings.json`(두 언어 키가 같아야 함).
- 규칙 로직은 게임의 순수 함수 파일에만 두고, 솔버·검사기·게임·Studio가 같이 쓴다. 규칙을 바꾸면 테스트부터 고친다.
- 내용·수치는 `data/*.json`에만(실행 중인 게임이 0.5초 안에 핫리로드). 새 수치는 `src/data_ranges.gd`에 범위 추가(F1 슬라이더·검증 테스트가 따라옴).
- 화면이 바뀌는 작업이면 `shot.ps1`로 직접 본다. 게임 흐름·입력·메뉴를 바꾸면 playtest.ps1도 돌린다.
- 테스트: `tests/test_*.gd`, `extends "res://tests/test_case.gd"`, 메서드 `test_*`. `class_name` 대신 `preload("res://...")`.
- 종료는 `Settings.quit(code)` (소리를 멈추고 기다렸다 종료). 폰트는 Pretendard. 효과음 `Sfx.play("이벤트"[, 볼륨dB, 음높이])` (audio.json 이벤트에 `pitch_var` 음높이 흔들기·`gap` 연타 방지), 음악 `Music.play("트랙")`.
- 커밋은 사용자가 요청할 때만.

## 메뉴·오토로드 (키트)
- 입력 `src/core/input_actions.gd`(move_*, undo, restart, pause; 메뉴는 `ui_*`). 설정 `Settings`(볼륨·전체 화면·음소거·언어 → `user://settings.json`).
- 메뉴 스택 `Menus.open(builder)`/`back()`/`close_all()`/`is_open()` (언어가 바뀌면 builder 다시 호출, Esc = 뒤로). 페이지 `src/ui/menu_screen.gd`, 테마 `ui_theme.gd`, 공통 페이지 `common_menus.gd`(설정·크레딧·확인창).
- 오토로드: `DataStore`(data 로드·핫리로드), `Loc`(언어), `Settings`, `Sfx`, `Music`(크로스페이드·덕킹), `Menus`, `DebugOverlay`(F1), `DevTools`(`--screenshot`·`--frames`·`--press`·`--quit-after`·`--autoplay`, 나머지 `--screen` 등은 게임이 읽음; 에디터 실행 시 Studio 연결).
