# Godot AI Game Preset

AI 코딩 에이전트(Claude Code)와 함께 게임을 만들기 위한 **Godot 4.7 · GDScript 프리셋**입니다.
특정 게임이 아니라 새 게임을 시작할 때마다 다시 쓰는 **도구, 에디터 플러그인, 에셋 파이프라인**을 모았습니다.

> A reusable Godot 4.7 preset for making games with an AI coding agent. It ships a Studio editor plugin
> where a person reviews each scene and leaves requests for the agent, self-checking tools (tests, screenshots,
> scripted play-throughs, build-and-play) so the agent can verify its own work, and generators that make music,
> portraits, backgrounds, sprites and sound effects with a local ComfyUI. Windows, Korean/English.

---

## 목차

- [왜 만들었나](#왜-만들었나)
- [작업 흐름](#작업-흐름)
- [요구 사항](#요구-사항)
- [빠른 시작](#빠른-시작)
- [기능 상세](#기능-상세)
  - [1. Studio 에디터 플러그인](#1-studio-에디터-플러그인)
  - [2. 에이전트가 스스로 확인하는 도구](#2-에이전트가-스스로-확인하는-도구)
  - [3. 로컬 AI 에셋 생성](#3-로컬-ai-에셋-생성)
  - [4. 게임 키트 (오토로드·메뉴·데이터)](#4-게임-키트-오토로드메뉴데이터)
  - [5. 빌드와 itch.io 배포](#5-빌드와-itchio-배포)
- [새 게임에서 직접 쓰는 부분](#새-게임에서-직접-쓰는-부분)
- [Claude Code와 함께 쓰기](#claude-code와-함께-쓰기)
- [폴더 구조](#폴더-구조)
- [설계 원칙](#설계-원칙)
- [제한 사항](#제한-사항)
- [라이선스](#라이선스)

---

## 왜 만들었나

AI 에이전트에게 게임을 맡기면 두 가지가 막힙니다.

1. **에이전트는 게임 화면을 볼 수 없습니다.** 코드를 고친 뒤 "잘 될 것 같다"로 끝나기 쉽습니다.
2. **사람의 피드백이 대화창에 흩어집니다.** "3번 레벨 벽 색이 이상해" 같은 말이 어느 장면 이야기인지, 처리됐는지 남지 않습니다.

이 프리셋은 두 문제를 도구로 풉니다.

- 에이전트는 **명령 한 줄로 테스트, 스크린샷, 처음부터 끝까지 자동 플레이, 빌드한 exe 실행**까지 돌려 결과를 직접 확인합니다.
- 사람은 Godot 에디터 안의 **Studio 도크**에서 장면을 골라 보고, 고칠 점을 "AI 요청"으로 남깁니다. 에이전트는 그 요청함을 읽어 처리하고 답을 남깁니다.
- 게임마다 매번 새로 만들던 메뉴, 설정, 현지화, 사운드, 빌드·배포 스크립트는 **키트**로 묶어 `new_game.py` 한 번에 복사합니다.

## 작업 흐름

```
 사람 (Godot 에디터)                          AI 에이전트 (터미널)
 ───────────────────                         ────────────────────
 Studio 도크에서 장면 선택·플레이
 "이 대사 더 짧게" → AI 요청 남기기  ──────▶  studio.py inbox 로 요청 확인
                                             코드·data 수정
                                             test.ps1 / shot.ps1 / playtest.ps1 로 직접 확인
 도크에 답변·상태(확인 필요) 표시   ◀──────  studio.py reply <장면> <번호> "한 일"
 확인 후 완료 처리
                                             build.ps1 → (사람 승인) → publish.ps1
```

## 요구 사항

| 항목 | 필요한 곳 |
|---|---|
| Windows 10/11, PowerShell | 모든 `tools\*.ps1` 스크립트 |
| [Godot 4.7](https://godotengine.org/) (콘솔 실행 파일 포함) | 게임 실행·테스트·빌드. 위치는 `tools\godot_path.ps1`이 찾습니다 |
| Python 3.10+ | `new_game.py`, `studio.py`, 에셋 도구 |
| `numpy`, `Pillow`, `soundfile`, `scipy` | 에셋 생성·후처리 (`pip install numpy pillow soundfile scipy`) |
| `ffmpeg` (PATH) | 음악 루프를 Ogg로 인코딩 (`make_loop.py`) |
| [ComfyUI](https://github.com/comfyanonymous/ComfyUI) `127.0.0.1:8188` | AI 에셋 도구만. SDXL 계열 체크포인트, 음악·효과음은 ACE-Step 1.5 모델 |
| Godot export templates | 빌드만. `tools\install_templates.ps1`로 설치 |

AI 에셋 도구를 쓰지 않으면 Godot과 Python만 있으면 됩니다.

## 빠른 시작

```powershell
git clone https://github.com/Eastar0102/godot-ai-game-preset.git
cd godot-ai-game-preset

# 1. 프리셋 자체 확인: 템플릿 게임(타이틀 + 설정·크레딧 메뉴)이 테스트와 스모크 실행을 통과하는지
powershell -ExecutionPolicy Bypass -File tools\test.ps1          # 마지막 줄 RESULT: PASS

# 2. 새 게임 만들기
python -I tools/new_game.py create games/my-game --name "My Game" --module mygame

# 3. 새 게임 폴더에서 바로 테스트 (빈 게임이지만 통과하는 상태로 만들어집니다)
cd games\my-game
powershell -ExecutionPolicy Bypass -File tools\test.ps1
tools\edit.ps1                                                     # Godot 에디터로 열기
```

`create`가 하는 일:

- 키트 파일(`tools/kit.json` 목록)과 시작 파일(UI 문자열, 크레딧, 오디오 설정, 수치 범위, UI 효과음)을 복사합니다.
- `project.godot`, `export_presets.cfg`, `.gitignore`, 게임 전용 `CLAUDE.md`를 씁니다.
- `src/<module>/game.gd`와 `studio_adapter.gd` 빈 틀을 만듭니다.

`games/`는 이 저장소의 git에서 제외되어 있으니, 게임마다 따로 `git init` 해서 관리하세요.
Godot은 자기 `project.godot`이 있는 하위 폴더를 건너뛰므로 프리셋 프로젝트와 게임이 섞이지 않습니다.

## 기능 상세

### 1. Studio 에디터 플러그인

`addons/studio/` · 에디터 오른쪽 **Studio 도크**와 아래쪽 **Studio 패널**로 구성됩니다.

**도크: 게임 흐름 트리 + 장면 인스펙터**

- 게임을 장면 단위 트리로 보여 줍니다(레벨, 스토리 장면, 음악 트랙, 메뉴 화면 등 게임이 정의).
- 장면마다 상태 점(할 일 / 작업 중 / 확인 필요 / 완료), AI 요청·할 일 배지, 검색, 상태 필터를 둡니다.
- 인스펙터에서 할 수 있는 일:
  - 스크린샷 보기·새로 찍기, 작업 상태 바꾸기, 메모·할 일·기록 남기기
  - 소리 재생과 루프 이음매 듣기, 텍스트 편집
  - **AI 요청** 남기기, 그리고 게임이 정한 버튼(테스트, 스크린샷, 에셋 다시 생성 등) 실행
- **장면 더블클릭**: 게임이 실행 중이면 재시작 없이 그 장면으로 이동하고, 꺼져 있으면 그 장면부터 실행합니다.

**편집 칸 (코드 없이 data 고치기)**

어댑터가 장면별로 편집 칸을 선언하면 도크가 입력 UI를 그려 줍니다.
지원하는 칸은 `text`, `number`, `choice`, `bool`, `grid`(퍼즐 맵 같은 문자 격자를 팔레트로 칠하기), `list`(대사 목록처럼 항목 추가·이동·삭제)입니다.
값은 `data/*.json`에 바로 쓰이는데, **손으로 쓴 JSON 형식(줄바꿈, 정렬, 주석 키)을 그대로 두고 그 값만** 바꿉니다(`json_edit.gd`).
실행 중인 게임은 data 파일을 0.5초 안에 다시 읽으므로 수정이 바로 화면에 보입니다.

**패널**

- 진행 바: 게임이 정한 의미를 표시합니다(비주얼 노벨이면 대사 위치, 퍼즐이면 몇 번째 이동).
- 실시간 게임 상태, 버튼이 실행한 도구의 출력 콘솔, "이 화면 저장" 버튼이 있습니다.

**게임과 연결**

Godot 디버거 통로를 씁니다.
게임 쪽 `src/core/studio_link.gd`가 상태(`studio:state`)를 보내고 이동·탐색·스크린샷 명령(`studio:goto/seek/shot`)을 받습니다.

**작업 기록**

장면별 작업 상태는 `studio/items/<장면 id>.json`에 저장되어 git으로 함께 관리됩니다.
장면 id는 `level/first-split`, `scene/ch1`처럼 안정적인 이름이라 순서를 바꿔도 메모가 따라갑니다.

### 2. 에이전트가 스스로 확인하는 도구

모두 게임 폴더에서 실행합니다(프리셋 루트에서 실행하면 템플릿 게임이 대상).

| 명령 | 하는 일 | 성공 신호 |
|---|---|---|
| `tools\test.ps1` | `tests/test_*.gd` 단위 테스트 + 120프레임 헤드리스 스모크 실행 | exit 0, `RESULT: PASS` |
| `tools\shot.ps1 -Screen title -Lang en` | 원하는 장면·상태까지 가서 스크린샷 PNG 저장 | `shots\*.png` |
| `tools\playtest.ps1 [-Window] [-Exe ...]` | 실제 입력으로 타이틀부터 엔딩까지 자동 플레이. 되돌리기·재시작·일시정지, 에러, 프레임 시간 확인 | `AUTOPLAY: PASS`, `shots\playtest.json` |
| `tools\build.ps1` | 테스트 → 내보내기 → **내보낸 exe를 직접 실행해 스크린샷과 전체 플레이** | `BUILD: PASS` |
| `python -I tools/studio.py inbox` | Studio에 남은 AI 요청과 "확인 필요" 장면 목록 | — |

`shot.ps1` 옵션으로 장면(`-Screen`), 대사 줄(`-Line`), 레벨(`-Level`), 입력 순서(`-Moves`, `-Press`), 언어(`-Lang`), 대기 프레임(`-Frames`)을 정할 수 있습니다.

자동 플레이의 공통 부분(입력 보내기, 조건 기다리기, 확인, 에러·프레임 시간 기록)은 `src/core/autoplay_base.gd`에 있습니다.
게임은 시나리오만 씁니다. 퍼즐 게임이면 솔버의 해답을 입력으로 넣어 모든 레벨을 실제로 풀어 봅니다.

`build.ps1`이 빌드한 exe까지 실행해 보는 이유: 릴리스 빌드는 해제된 노드를 호출하면 에디터와 달리 바로 크래시하고,
웹 빌드는 실행 중에 추가한 오디오 버스가 소리를 내지 않는 등 **에디터에서는 안 보이는 문제**가 있기 때문입니다.

### 3. 로컬 AI 에셋 생성

에셋 도구는 로컬 ComfyUI에 API 형식 워크플로를 보내고 결과를 후처리합니다.
게임마다 다른 내용(프롬프트, 시드, 크기, 출력 위치)은 **레시피 JSON**(`tools/*.json`)에 두고, 도구 코드는 키트로 공유합니다.
좋은 결과가 나온 시드는 레시피에 저장되어 같은 명령으로 다시 만들 수 있습니다.
원본 렌더는 `assets/raw/`(git 제외), 게임이 쓰는 결과만 `assets/`에 남깁니다.

| 도구 | 만드는 것 | 특징 |
|---|---|---|
| `gen_bgm_ai.py` | 배경 음악 | ACE-Step 1.5로 생성 → `make_loop.py`가 **마디 단위로 잘라 이음매 없는 루프**를 만들고 음량을 -18 dBFS로 맞춤. `--takes 4`로 여러 시드 중 가장 안정적인 루프 선택 |
| `gen_portraits_ai.py` | 캐릭터 초상화·표정·의상 | 기본 그림 1장을 기준으로 **표정은 머리 영역만, 의상·포즈는 머리를 남기고 나머지를** 다시 그림 → 얼굴과 몸이 일치. 초록 배경 크로마키로 투명 PNG, 모든 이미지가 같은 크롭이라 교체해도 위치가 맞음 |
| `gen_backgrounds_ai.py` | 장면 배경 | SDXL 와이드 렌더 → 16:9 크롭·리사이즈. `--takes 4`로 비교 시트, `--pick <시드>`로 선택 |
| `gen_sprites_ai.py` | 게임 스프라이트 | SDXL 렌더 → 배경 제거, 외곽 정리, 크기 맞춤 후처리 |
| `gen_sfx_ai.py` | 효과음·징글 | ACE-Step 생성 → 첫 소리 시작점부터 필요한 길이만 자르고 페이드·정규화 |
| `gen_sprites.py`, `gen_sfx.py` | 코드로 그린 스프라이트, 코드로 합성한 효과음 | 외부 모델 없이 결정적(같은 레시피 → 같은 결과) |
| `asset_sets.py` | 에셋 세트 관리 | 같은 에셋의 여러 버전(코드 / AI / 구매 팩)을 `assets/sets/<종류>/<세트>/`에 두고 비교 시트 생성, 한 줄로 교체 |

레시피 예시 (`tools/background_ai_recipes.json`):

```json
{
  "model": { "ckpt": "your-sdxl-model.safetensors", "steps": 28, "cfg": 5.0,
             "sampler": "euler_ancestral", "scheduler": "normal", "width": 1344, "height": 768 },
  "style": "no humans, scenery, anime style background art, detailed, soft lighting",
  "quality": "masterpiece, absurdres",
  "negative": "person, text, watermark, lowres, blurry",
  "out_dir": "assets/backgrounds",
  "out_size": [1280, 720],
  "backgrounds": {
    "classroom": { "prompt": "empty classroom after school, orange sunset light through windows", "seed": 11 }
  }
}
```

```powershell
python -I tools/gen_backgrounds_ai.py classroom --takes 4    # 시드 4개 비교 시트 → shots\backgrounds_classroom.png
python -I tools/gen_backgrounds_ai.py classroom --pick 13    # 마음에 든 시드로 확정 (레시피에 저장)
```

> 에셋을 바꾸면 `data/credits.json`의 출처도 함께 고치세요.
> 사용하는 모델의 라이선스를 확인하고, 배포처(itch.io 등)에 AI 생성물 사용을 표시하세요.

### 4. 게임 키트 (오토로드·메뉴·데이터)

| 구성 | 내용 |
|---|---|
| `DataStore` | `data/*.json` 로드와 **핫리로드**(실행 중 0.5초 안에 반영) |
| `Loc` | 한국어/영어 전환. 게임 텍스트는 `{"ko": ..., "en": ...}`, UI 문자열은 `data/strings.json` |
| `Settings` | 볼륨, 전체 화면, 음소거, 언어 → `user://settings.json`. `Settings.quit(code)`는 소리를 멈춘 뒤 종료 |
| `Sfx` | `Sfx.play("이벤트", 볼륨dB, 음높이)`. 이벤트별 파일 여러 개 중 무작위, `pitch_var`로 음높이 흔들기, `gap`으로 연타 방지, `duck`으로 BGM 낮추기 |
| `Music` | `Music.play("트랙")`. 크로스페이드, 효과음·일시정지 시 덕킹 |
| `Menus` | 메뉴 스택 `open / back / close_all`. Esc = 뒤로, 언어가 바뀌면 메뉴를 다시 그림. 공통 페이지(설정, 크레딧, 확인 창)와 테마 포함 |
| `DebugOverlay` | **F1**: 수치 슬라이더로 실행 중 조정. 슬라이더 범위는 `src/data_ranges.gd` |
| `DevTools` | 명령줄 인자 `--screenshot`, `--frames`, `--press`, `--quit-after`, `--autoplay` (스크린샷·자동 플레이 도구가 사용) |
| 입력 | `src/core/input_actions.gd`: 이동, 되돌리기, 재시작, 일시정지 |
| 테스트 기반 | `tests/test_case.gd`(`assert_true`, `assert_eq`, `assert_almost`), `tests/test_*.gd`의 `test_*` 메서드 자동 실행 |
| 폰트·오디오 | Pretendard 폰트, 웹에서도 동작하도록 미리 정의한 오디오 버스(`default_bus_layout.tres`) |

`src/data_ranges.gd`에 수치 범위를 적어 두면 F1 슬라이더와 data 검증 테스트가 함께 따라옵니다.

```gdscript
const RANGES := {
	"music": {
		"fade_seconds": [0.0, 5.0, 0.1],   # [최소, 최대, 단위]
		"duck_db": [-30.0, 0.0, 1.0],
	},
}
```

### 5. 빌드와 itch.io 배포

- `tools\build.ps1 [-Target windows|web] [-SkipTests]`
  - Windows: `builds\windows\<Game>.exe` + 별도 `.pck`(butler가 작은 패치로 올릴 수 있게)
  - Web: 스레드 없는 빌드라 itch.io에서 별도 헤더 설정 없이 동작
  - 버전이 붙은 zip도 함께 만듭니다.
- `tools\serve_web.ps1`: 웹 빌드를 `http://localhost:8060`에서 미리 확인합니다.
- `tools\publish.ps1 [-Channel windows|web] [-DryRun]`: itch.io 공식 업로더 butler로 업로드합니다.
  - 처음 한 번: `tools\publish.json`에 `{ "itch": "<사용자>/<프로젝트>" }`, `publish.ps1 -InstallButler`, `tools\bin\butler.exe login`(로그인은 사람이 직접)
  - 릴리스 순서: `project.godot`의 `config/version` 올리기 → build → publish(버전이 butler `--userversion`으로 붙음) → git tag

## 새 게임에서 직접 쓰는 부분

키트는 그대로 두고, 게임은 아래만 채웁니다.

1. **게임 코드** `src/<module>/`: 규칙은 순수 함수 파일로 분리합니다. 게임, 솔버·검사기, Studio가 같은 규칙 코드를 씁니다.
2. **data** `data/*.json`: 내용과 수치는 전부 여기에 둡니다(하드코딩하지 않음). 새 수치는 `src/data_ranges.gd`에 범위를 추가합니다.
3. **Studio 어댑터** `src/<module>/studio_adapter.gd`(프로젝트 설정 `studio/adapter`):

```gdscript
@tool
extends RefCounted

func tree() -> Array:                       # 도크에 보일 장면 트리
	return [
		{"id": "screen/title", "label": "타이틀", "kind": "screen"},
		{"id": "music/title", "label": "타이틀 음악", "kind": "music"},
	]

func detail(id: String) -> Dictionary:      # 인스펙터 내용: 제목, 스크린샷, 버튼, 편집 칸
	if id == "music/title":
		return {"title": "타이틀 음악", "fields": [
			{"type": "number", "label": "페이드(초)", "file": "data/music.json",
			 "path": ["fade_seconds"], "value": 1.2, "min": 0.0, "max": 5.0, "step": 0.1},
		]}
	return {"title": "타이틀", "shot": true}

func game_args(id: String) -> Variant:      # 더블클릭 시 그 장면부터 실행할 인자
	return PackedStringArray(["--screen=title"])

func node_from_state(st: Dictionary) -> String:   # 실행 중인 게임 상태 → 지금 장면 id
	return "screen/title"

func run(id: String, action: String, params: Dictionary) -> Dictionary:   # 버튼 → 실행할 도구
	return {}
```

   편집 칸의 `value`는 어댑터가 data 파일에서 읽은 현재 값을 넣습니다. 전체 명세는 `addons/studio/fields.gd` 머리말에 있습니다.

4. **메인 씬 스크립트**의 `studio_state()`(상태 + 진행 바 정보)와 `studio_seek(cmd)`.
5. **검증 장치**: 장르마다 "대신 플레이해 보는" 도구를 하나 만듭니다. 퍼즐이면 모든 레벨을 푸는 솔버, 비주얼 노벨이면 모든 분기를 따라가는 검사기입니다.

키트를 고치고 싶으면 **게임 폴더가 아니라 프리셋 루트에서** 고친 뒤 반영합니다.

```powershell
python -I tools/new_game.py diff games/my-game     # 프리셋과 다른 키트 파일 보기
python -I tools/new_game.py sync games/my-game     # 키트 파일만 덮어쓰기 (게임 코드·data·시작 파일은 건드리지 않음)
```

## Claude Code와 함께 쓰기

[`CLAUDE.md`](CLAUDE.md)는 에이전트용 작업 지침입니다. 구조, 명령, 규칙(내용은 data에, 화면이 바뀌면 스크린샷으로 확인, 배포 전에는 사람에게 묻기 등)이 들어 있습니다.
`new_game.py create`는 게임 폴더에도 그 게임용 `CLAUDE.md`를 만듭니다.

게임 폴더에서 Claude Code를 열고 이렇게 요청하면 됩니다.

- "타이틀 화면에 계속하기 버튼 추가해 줘" → 수정 후 `test.ps1`, `shot.ps1`, `playtest.ps1`로 직접 확인
- "스튜디오 요청 처리해 줘" → `studio.py inbox`를 읽고 장면별 요청을 처리한 뒤 답변 남김
- "2장 배경 음악 더 차분하게 다시 만들어 줘" → 레시피 수정, `gen_bgm_ai.py` 실행, 루프 확인
- "웹 빌드 만들어 줘" → `build.ps1 -Target web`, 배포는 확인을 받은 뒤 진행

에이전트는 에디터 화면을 볼 수 없어서, 플러그인을 고친 경우 헤드리스 에디터로 로드 에러만 확인하고 모양은 사람에게 확인을 부탁하도록 지침에 적혀 있습니다.

## 폴더 구조

```
.
├─ addons/studio/        Studio 에디터 플러그인 (도크, 패널, 편집 칸, JSON 편집, 디버거 연결)
├─ src/
│  ├─ core/              입력, 설정, 음악, Studio 연결, 자동 플레이 기반
│  ├─ ui/                메뉴 스택, 메뉴 페이지, 테마, 공통 메뉴
│  ├─ game/              템플릿 게임 (새 게임의 시작점)
│  └─ *.gd               오토로드: DataStore, Loc, Sfx, DebugOverlay, DevTools / data_ranges.gd
├─ data/                 strings, credits, audio, music (시작 파일)
├─ assets/               폰트(Pretendard), 처리된 UI 효과음
├─ tests/                test_case.gd(테스트 기반), test_kit.gd(프리셋 자체 테스트)
├─ studio/               장면별 작업 상태 (studio/items/)
├─ tools/                검증·빌드·배포 스크립트, AI 에셋 도구, new_game.py, kit.json
├─ CLAUDE.md             에이전트용 작업 지침
└─ games/                새 게임이 만들어지는 곳 (git 제외)
```

`tools/kit.json`이 키트 파일 목록입니다. 여기 있는 파일은 `create`와 `sync`가 게임으로 복사합니다.
목록에 없는 시작 파일(`data/*.json`, `src/data_ranges.gd`, UI 효과음)은 처음 한 번만 복사되고 이후에는 게임 소유가 됩니다.

## 설계 원칙

- **키트에는 게임 전용 코드를 넣지 않습니다.** 게임마다 다른 것은 어댑터, data, 레시피로 뺍니다.
- **편집기를 만들지 말고 칸을 선언합니다.** 새 장르가 필요한 것은 대부분 편집 UI가 아니라 "대신 플레이해 보는 검증 장치"입니다.
- **내용과 수치는 data에만 둡니다.** 핫리로드, F1 슬라이더, 범위 검증 테스트, Studio 편집 칸이 모두 같은 data를 봅니다.
- **확인은 실제 실행으로 합니다.** 테스트 통과로 끝내지 않고 스크린샷, 자동 플레이, 빌드한 exe 실행까지 봅니다.
- **사람의 결정이 필요한 일은 묻습니다.** 배포, 모델 다운로드, 비상업 라이선스 모델 사용은 에이전트가 혼자 진행하지 않도록 지침에 적혀 있습니다.

## 제한 사항

- 스크립트가 PowerShell 기반이라 **Windows 전용**입니다. Godot 4.7 기준으로 만들었습니다.
- AI 에셋 도구는 로컬 GPU와 ComfyUI, 해당 모델이 필요합니다. 모델은 함께 배포하지 않습니다.
- 에셋 레시피 JSON은 게임마다 직접 작성해야 합니다(위 예시 참고).
- 표정이 아닌 구도 변경(앉기, 전신 등)까지 같은 캐릭터로 그리려면 캐릭터 LoRA가 필요합니다.

## 라이선스

코드는 [Apache License 2.0](LICENSE)입니다.
포함된 Pretendard 폰트는 [SIL Open Font License 1.1](assets/fonts/OFL.txt)을 따릅니다.
AI 에셋 도구로 만든 결과물의 이용 조건은 사용한 모델의 라이선스를 따릅니다.
