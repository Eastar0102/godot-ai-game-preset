# Godot AI Game Preset

AI(Claude Code)와 함께 게임을 만들기 위한 **Godot 4.7 · GDScript 프리셋**입니다.
특정 게임이 아니라, 새 게임을 시작할 때마다 다시 쓰는 도구와 파이프라인을 모았습니다.

> A reusable Godot 4.7 preset for building games together with an AI coding agent:
> an editor plugin to review each scene, self-verifying test/screenshot/autoplay tools, and local AI asset generators.

## 무엇이 들어 있나

- **Studio 에디터 플러그인** (`addons/studio/`)
  게임 흐름을 장면 트리로 보여 주는 도크. 장면마다 스크린샷·작업 상태·메모·AI 요청을 남기고,
  더블클릭하면 실행 중인 게임이 그 장면으로 바로 이동합니다. 수치·텍스트는 선언한 편집 칸으로 data JSON을 직접 고칩니다.
- **AI가 스스로 검증하는 도구** (`tools/`)
  테스트+스모크(`test.ps1`), 장면 스크린샷(`shot.ps1`), 자동 플레이(`playtest.ps1`), 빌드 후 실행 파일 직접 플레이(`build.ps1`).
  사람이 화면을 보지 않아도 에이전트가 결과를 확인할 수 있게 만들었습니다.
- **로컬 AI 에셋 생성** (ComfyUI 연동)
  배경 음악(ACE-Step 1.5, 마디 단위 루프 처리), 캐릭터 초상화·표정 변형, 배경, 스프라이트, 효과음.
  게임마다 다른 내용은 레시피 JSON(`tools/*.json`)으로 분리했습니다.
- **공통 게임 뼈대**
  메뉴 스택, 설정(볼륨·전체 화면·언어), 한국어/영어 현지화, 효과음·음악(크로스페이드·덕킹),
  data JSON 핫리로드, F1 디버그 오버레이, itch.io 배포 스크립트.

## 빠른 시작

필요한 것: Windows, [Godot 4.7](https://godotengine.org/), Python 3.10+
(AI 에셋 도구를 쓰려면 `numpy`, `Pillow`, `soundfile`, `scipy`와 로컬 [ComfyUI](https://github.com/comfyanonymous/ComfyUI))

```powershell
# 1. 프리셋 자체 확인: 템플릿 게임(타이틀 + 설정·크레딧 메뉴)이 테스트를 통과하는지
powershell -ExecutionPolicy Bypass -File tools\test.ps1

# 2. 새 게임 만들기: 키트와 시작 파일이 복사되고, 바로 테스트가 통과하는 빈 게임이 생깁니다
python -I tools/new_game.py create games/my-game --name "My Game" --module mygame

# 3. 프리셋(키트)을 고친 뒤 게임에 반영
python -I tools/new_game.py sync games/my-game
```

`games/`는 git에서 제외되어 있습니다. 게임마다 별도 저장소로 관리하는 것을 권장합니다.

## 구조

| 경로 | 내용 |
|---|---|
| `addons/studio/` | Studio 에디터 플러그인 |
| `src/core/`, `src/ui/`, `src/*.gd` | 오토로드·메뉴·설정·현지화·사운드 등 키트 |
| `src/game/`, `data/` | 템플릿 게임 (새 게임의 시작점) |
| `tools/` | 테스트·스크린샷·빌드·배포·AI 에셋 도구, `kit.json`(키트 파일 목록) |
| `tests/` | 프리셋 자체 테스트 |
| `CLAUDE.md` | AI 에이전트용 작업 지침 (명령·규칙 전체 목록) |

## 라이선스

코드는 [Apache License 2.0](LICENSE)입니다.
포함된 Pretendard 폰트는 [SIL Open Font License](assets/fonts/OFL.txt)를 따릅니다.
AI 에셋 도구로 만든 결과물의 이용 조건은 사용한 모델의 라이선스를 확인하세요.
