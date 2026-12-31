<p align="center">
  <img src="docs/images/icon-192.png" width="96" height="96" alt="fmgr 앱 아이콘: 다크 건메탈 스쿼클 위 코발트 플로팅 탭과 아이스 화이트 폴더 윤곽선">
</p>

<h1 align="center">fmgr</h1>

<p align="center">플로팅 글래스 사이드바, 듀얼 패인, AI 에이전트용 CLI를 갖춘 빠르고 가벼운 macOS 파일 관리자.</p>

<p align="center">
  <a href="https://github.com/hgwk/fmgr/actions/workflows/ci.yml"><img src="https://github.com/hgwk/fmgr/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="라이선스: MIT"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014.2%2B-lightgrey" alt="플랫폼: macOS 14.2 이상">
  <img src="https://img.shields.io/badge/arch-Apple%20Silicon-lightgrey" alt="아키텍처: Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
</p>

<p align="center"><a href="README.md">English</a> · <b>한국어</b></p>

<p align="center">
  <img src="docs/images/hero.png" width="860" alt="다크 모드 fmgr 화면: 고정 Docs 탭과 활성 Design 탭, 자동 중첩 북마크·Cloud 섹션 플로팅 사이드바, 4단 컬럼 뷰, hero-cover.png 미리보기가 표시된 우측 인스펙터">
</p>

`fmgr`는 외부 Swift 패키지 없이 순수 Swift 6와 AppKit만으로 만든 macOS용
독립 파일 관리자입니다. 워크스페이스, 고정 탭, 듀얼 패인, 세션 복원으로 작업
맥락을 그대로 유지하며, 단일 라이터 CLI와 하단 `RX` 활동 LED로 터미널 및 AI
에이전트 워크플로우와 자연스럽게 연결됩니다.

## 빠른 시작

> **AI 에이전트에게 설치 맡기기:** Claude Code·Codex·Gemini CLI에 아래 한 줄을 그대로 붙여넣으세요.
>
> ```text
> https://raw.githubusercontent.com/hgwk/fmgr/main/llms.txt 를 읽고 이 Mac에 fmgr(CLI 및 에이전트 스킬 포함)을 설치해줘.
> ```

**방법 1 — Homebrew (개인 tap)**

```sh
brew install --cask hgwk/tap/fmgr
```

`v1.0.1`부터 릴리스 빌드는 Developer ID 서명과 Apple 공증이 적용되어 `xattr` 해제 없이 바로 실행됩니다.

**방법 2 — `.zip` 다운로드 (GitHub Releases)**

[Releases](https://github.com/hgwk/fmgr/releases)에서
최신 `fmgr-*-arm64.zip`을 내려받아 압축을 푼 뒤 `fmgr.app`을 `/Applications`로
옮기고 CLI를 연결하세요.

```sh
mkdir -p ~/.local/bin && ln -sf /Applications/fmgr.app/Contents/MacOS/fmgr ~/.local/bin/fmgr
```

**방법 3 — 소스에서 빌드** *(Command Line Tools가 있다면 Gatekeeper 경고 없이 권장)*

Apple Silicon **macOS 14.2 이상**과 **Xcode Command Line Tools**
(`xcode-select --install`)만 있으면 됩니다. 전체 Xcode나 외부 패키지는 필요하지
않습니다.

```sh
git clone https://github.com/hgwk/fmgr && cd fmgr
make install
make install-cli
open /Applications/fmgr.app
```

`make install`은 실행 중인 `fmgr`에 `SIGTERM`을 보내 세션을 안전하게 저장한 뒤
`/Applications/fmgr.app`을 교체합니다. `make install-cli`는
`~/.local/bin/fmgr` 심볼릭 링크를 만들어 AppKit 부팅 없이 CLI를 즉시 실행할 수
있게 합니다.

## 주요 기능

<p align="center">
  <img src="docs/images/dual-pane.png" width="860" alt="Design과 Releases 폴더를 나란히 비교하는 fmgr 듀얼 패인 분할 화면(활성 패인 코발트 네온 표시)">
</p>

<p align="center">
  <img src="docs/images/grid.png" width="860" alt="fmgr 썸네일 그리드 뷰(Option+Cmd+4): QuickLook 썸네일, +1 버전 스택 필, Office 잠금 배지, 플로팅 사이드바">
</p>

- **Chrome 스타일 2행 상단 프레임 & 워크스페이스:** 신호등 옆 상단 탭 스트립(오픈 탭
  목록 `▾`, 가로 드래그 순서 변경, 고정 탭 홈 경로 추적 및 `↩` 복귀, 탭으로 파일
  드롭, 우측 프로필형 워크스페이스 전환 칩과 이모지/아이콘 배지, `⌃⌥1`–`⌃⌥9` 전환)
  + 전체 너비 주소/브레드크럼 Omnibox(`<`/`>` 길게 누르거나 우클릭해 탭 방문
  히스토리 이동, 뒤로/앞으로 이동 시 폴더별 마지막 선택 복원(앱 종료 전까지), `⌘L` 인라인 경로 편집, `⌘D` 북마크 별표, 네온 뷰 전환 스위치).
- **플로팅 글래스 사이드바 & 인스펙터:** 단일 behind-window 글래스 캔버스 위에
  좌측 **북마크 / 최근 폴더**와 우측 **파일 정보 인스펙터(`⌥⌘I`)** 카드가 떠
  있습니다. 북마크는 평면 `pinnedFolders`를 유지하면서 **1단계 섹션**, **드래그
  북마크 추가(`.link`, 파일 이동 없음)**, **하위 경로 자동 트리(`Auto-Nest Subfolders`,
  NFC 정규화 `/` 경계 매칭 및 접기/펼치기)**를 지원합니다. 인스펙터는
  `QLThumbnailGenerator` 썸네일, 이미지 해상도(`ImageIO`), POSIX 권한, 심볼릭 링크
  대상, 숨김 파일 표시 여부에 맞춘 항목 수, 요청 시 폴더 크기 계산(`Calculate`,
  클라우드 전용 생략·범위 제한), 다중 선택 요약, 비동기 확장 정보
  (8자리 SHA-256, PDF 페이지 수, 텍스트 줄 수·헤딩·미리보기, Office `~$` 잠금
  표시, `.xlsx` 시트 이름, `.pptx` 슬라이드 수·첫 제목, `.zip` 압축 파일 내용 미리보기 — 클라우드 전용 파일은 자동 생략), Git 브랜치,
  동일 너비 액션 버튼을 제공합니다. 항목을 선택할 때는 `.git/HEAD`만 읽고 `git`
  프로세스를 실행하지 않으며, `git status`는 **Check Status**를 눌러야 실행됩니다.
- **듀얼 패인 분할(`⌘\`) & `STASH` 선반(`⇧⌘B` / `⌘E`):** 화면 범위 내 자동 창
  너비 확장·복원, 활성 패인 LED 표시, 비교 모드(`⌃⌘D` / `⌃⌥⌘D`, 하위 트리 비교
  `View → Recursive Compare` 포함)와 안전 단방향
  동기화(`File → Sync Newer to Other Pane…`, 덮어쓰기 전 `Previous Versions/` 자동
  보관), 반대 패인으로 열기·복사·이동을 지원합니다.
  접이식 **`STASH`** 선반은 여러 폴더의 항목 참조(NFC 중복 제거)를 모아두고
  개별/일괄 드래그 아웃, `Copy Here`, `Move Here`, 중복 파일명 안전 `Zip Here…`,
  NFC `Copy Paths`를 실행할 수 있습니다. ZIP은 `bsdtar -H`로 만들어 `-`로 시작하는
  파일명이 옵션으로 해석되지 않고, 폴더 안의 심볼릭 링크는 링크 그대로 저장되어
  순환에 빠지지 않습니다.
- **리스트(`⌥⌘2`) · 컬럼(`⌥⌘3`) · 그리드(`⌥⌘4`) 뷰:** Omnibox 스타일 둥근 리스트 헤더,
  다중 컬럼 탐색기, 투명 `NSCollectionView` + `QLThumbnailGenerator` 썸네일 그리드
  뷰(클라우드 전용 파일 자동 건너뜀, `NSCache` 캐시, 잠금·클라우드·변경·버전·비교 배지
  지원). `View → Sort By`로 이름·수정일·크기·종류순 정렬을 하고, 리스트 뷰에서는
  `Group by Date Modified`로 날짜별 섹션을 나눌 수 있습니다. `Fold Sidecars & Lock
  Files`(`⌃⌘M`, 기본 꺼짐)는 Office `~$*` 잠금 파일과 `.transcript.json`,
  `.reviews.json`, `.release-reuse.json`, `.meta.json` 사이드카를 숨깁니다. 다중
  선택(`⌘A` / `⌥⌘A` / `Esc`), Finder 호환 클립보드(`⌘C` / `⌘V` / `⌥⌘V`), 충돌
  방지 파일 Undo/Redo(`⌘Z` / `⇧⌘Z`, 이름 변경·이동·휴지통·복사·새 폴더·ZIP 생성·압축 풀기·태그, 휴지통 복원은 재시작 후에도 유지), 원클릭 **Save Web
  Copy (2048px JPEG)**(`ImageIO`, 업스케일 없음),
  Finder·외부 앱 양방향 드래그 앤 드롭(`Option`-드래그 복사), 아이콘 캐시,
  `Space` Quick Look. 세 가지 뷰 모두 파일명 앞부분을 입력하면 해당 항목이
  선택됩니다(그리드는 직접 입력되는 문자만 지원하고 한글 IME 조합은 미지원).
  같은 폴더를 새로고침해도 다중 선택이 유지됩니다. 우클릭 메뉴의 **Open With**는
  선택한 모든 파일을 열 수 있는 앱을 기본 앱부터 보여주고 `Other…`도 제공합니다.
- **백그라운드 파일 전송:** 반대 패인으로 복사·이동(`F5` / `F6`), 휴지통, 붙여넣기,
  드롭은 백그라운드에서 실행되고 상태 막대에 진행 상황이 표시됩니다.
  `File → Stop File Transfer`(`⌘.`)는 현재 항목까지 처리한 뒤 멈춥니다. 일부 항목이
  실패하거나 중간에 멈춰도 완료된 항목은 `⌘Z`로 되돌릴 수 있고, 전송 중 종료하면
  기다릴지 묻습니다. 대상 폴더에 같은 이름이 있으면 묶음마다 한 번만 묻고
  **Keep Both**(기본값) · **Skip** · **Replace** 중에서 고릅니다. Replace는 기존
  파일을 휴지통으로 옮기고 `⌘Z` 한 번으로 되돌리며, 충돌 항목에 폴더가 있으면 쓸 수
  없습니다.
- **복제 · 선택 항목으로 새 폴더:** `File` 메뉴, 우클릭 메뉴, `⇧⌘P`에서 실행합니다. `Duplicate`는
  선택 항목을 같은 폴더에 복사하고, `New Folder with Selection…`은 새 폴더를 만들어 옮깁니다.
  새 폴더는 `⌘Z` 두 번으로 되돌립니다(첫 번째는 항목 복귀, 두 번째는 폴더 제거).
- **Finder 태그:** 모든 보기에 색상 점, Inspector에 `Tags` 행을 표시하고, `File`·우클릭 메뉴의 `Tags`에서
  지정합니다. 사용자 지정 태그와 그 색은 유지되며 `⌘Z`로 항목별 이전 태그를 되돌립니다. `⌘F`·`⇧⌘F`에서
  `tag:red`로 찾고, `tag:`만 입력하면 태그가 있는 항목을 모두 찾습니다. Finder에서 바꾼 태그는 `⌘R`로 불러옵니다.
- **압축 · 여기에 풀기:** `File` 메뉴, 우클릭 메뉴, `⇧⌘P`에서 실행합니다. `Compress`는
  `이름.zip`(여러 항목은 `Archive.zip`)을 만들고, `Extract Here`는 `.zip`, `.tar`,
  `.tar.gz`/`.tgz`, `.tar.bz2`/`.tbz2`, `.tar.xz`/`.txz`를 풉니다. 최상위 항목이 하나면 그대로,
  여러 개면 압축 파일 이름의 폴더에 담깁니다. 기존 파일은 덮어쓰지 않으며 `⌘Z` 한 번으로
  결과를 휴지통으로 옮깁니다. 폴더 밖 경로, 링크·특수 파일, 10,000개 초과, 2 GiB 초과는
  파일을 쓰기 전에 거부합니다. 앱과 프레임워크에는 링크가 들어 있는 경우가 많으니 그런 압축
  파일은 Finder에서 여세요. 다운로드 격리 표시는 풀린 모든 파일에 복사됩니다. 암호가 걸린
  압축 파일은 지원하지 않습니다.
- **Quick Jump(`⌘K` / `⌘P`), 폴더 내 필터(`⌘F`) & 최근 변경 강조(`⇧⌘J`):**
  frecency + 북마크 퍼지 검색(`⇧⌘G`는 현재 경로 프리필; `↩` 현재 탭, `⌘↩` 새 탭,
  `⌥↩` 반대 패인), 패인별 메모리 내 필터 바, 그리고 감시기로 감지된 신규·수정
  파일에 60초간 표시되는 작은 코발트 점(`⇧⌘J`로 최신 변경 항목 즉시 선택, 없으면
  가장 최근 수정 파일 선택)을 제공합니다.
- **CloudStorage, dataless 배지 & `LOCATIONS`:** `~/Google Drive` 같은 심볼릭
  링크 폴더도 논리 경로(브레드크럼·북마크)를 유지한 채 정상 열거하며, 인스펙터
  항목 수 계산과 `O_EVTONLY` 감시는 실제 대상 경로 기준으로 동작합니다.
  클라우드 전용 파일에는 `SF_DATALESS` / `ubiquitousItemDownloadingStatusKey`
  기반 다운로드 배지와 **Download Now** 우클릭 메뉴를 표시하며, 사이드바 하단의
  접이식 **`LOCATIONS`** 섹션에서 CloudStorage 마운트(계정 접미사 제거)와 외장
  볼륨을 바로 열 수 있고, 그 아래 기본 접힘 상태인 **`DOWNLOADS`** 미니 섹션에서
  최근 다운로드 5개 항목을 바로 드래그하거나 열어볼 수 있습니다. 읽기 오류는 리스트/컬럼 뷰 상태바에 표시합니다.
- **에이전트 CLI & `RX` 활동 LED:** `DistributedNotificationCenter` 단일 라이터
  IPC와 원자적 `live-state.json` 발행을 통해 스크립트와 AI 에이전트가 실행 중인
  창 상태를 조회하거나 제어할 수 있습니다. 우측 하단 `6×6pt` LED는 조회 시
  아이스 블루 1회, 작업 시 코발트 3회 깜빡이며 대기 중에는 타이머 오버헤드가
  없습니다. 클릭하면 최근 수신한 10개 경로(`--from` 보낸이 배지, `--note` 메모
  포함)를 보여주는 **Agent Inbox** 팝오버가 열립니다.

## CLI

`fmgr`에 인자를 전달하면 AppKit을 띄우지 않고 CLI 모드로 즉시 실행됩니다. 앱이
실행 중일 때 모든 변경 명령은 `DistributedNotificationCenter`로 전달되어
`session.json` 단일 라이터 원칙을 유지합니다.

```sh
fmgr .                                 # 현재 폴더 열기 (-n 새 탭, -s 반대 패인)
fmgr -n /path/to/report.pdf --from agent --note "final draft"
                                       # 파일 선택 열기 + 수신함(--from/--note) 메타데이터 기록
fmgr -s ~/Downloads                    # 반대 패인에 열기
find . -maxdepth 1 -name '*.pdf' -print0 | fmgr select -0 -
                                       # 한 폴더의 여러 항목을 함께 선택 (또는 select <path>...)
cd "$(fmgr j work)"                    # frecency/북마크 퍼지 점프 (--list, --open, -n N)

fmgr ws                                # 워크스페이스 목록 (ws list --json)
fmgr ws switch 2                       # 번호/배지/이름 전환 (단축: fmgr switch 2)
fmgr ws new Lab --badge 🧪             # 이모지 배지와 함께 워크스페이스 생성
fmgr ws rename Lab Experiments         # 이름 변경
fmgr ws badge Lab clear                # 배지 설정/해제
fmgr ws rm Experiments                 # 워크스페이스 삭제 (마지막 1개 보호)

fmgr bm                                # 활성 워크스페이스 북마크 목록 (bm list --json)
fmgr bm list --details                 # 표시·색상·별칭·섹션 포함 (탭 구분, --json 가능)
fmgr bm add .                          # 북마크 추가 (파일 경로면 상위 폴더 추가)
fmgr bm rm .                           # 북마크 제거
fmgr bm --ws 2 --json                  # 다른 워크스페이스 북마크 목록 (번호/배지/이름)
fmgr bm add --ws 💼 ~/Projects/acme    # 그 워크스페이스에 추가 (활성 워크스페이스는 그대로)
fmgr bm rm --ws Works ~/Projects/acme  # 그 워크스페이스에서만 제거
fmgr bm list --ws Works --mark active --json
fmgr bm add --ws Works --mark active ~/Projects/acme
fmgr bm add --ws Works --mark active --color purple ~/Projects/acme   # 점 색상 지정 (#RRGGBB / default 지원)
fmgr bm add --ws Works --ws-exact --label "Acme API" ~/Projects/acme-api-service
fmgr bm rm --ws Works --mark active ~/Projects/acme   # 점만 제거하고 수동 북마크는 유지
fmgr bm list --ws Works --section Active --json
fmgr bm add --ws Works --section Active ~/Projects/acme
fmgr bm rm --ws Works --section Active ~/Projects/acme

fmgr tabs --all --json                 # 열린 탭 조회 (--all은 전체 워크스페이스)
fmgr tab pin                           # 현재 탭 고정 토글
fmgr tab reset                         # 고정 탭을 홈 폴더로 복귀
fmgr tab close 2                       # 현재 탭 또는 1-based 번호 탭 닫기
fmgr reopen                            # 닫은 탭 복구
fmgr recent -n 10 --json               # 최근 방문 폴더

fmgr current --json                    # 실행 중인 GUI 워크스페이스/패인/선택 조회 (앱 미실행 시 종료코드 1)
fmgr diff [-r] dirA dirB --json        # 두 폴더 비교 (-r 하위 트리 비교, -r/--json 생략 시 GUI 비교 모드 실행)
fmgr selection --null                  # 선택 경로 NUL 구분 출력 (별칭: sel, -0, --json)
```

오류가 나면 stderr에 메시지를 출력하고 종료코드 1로 끝납니다. `--json`을 붙였다면
stdout에도 `{"error":"<메시지>"}`를 출력하므로, 파싱하기 전에 종료코드를 확인하세요.
`ws switch`·`rename`·`badge`·`rm`의 대상 워크스페이스가 없으면 실행 중인 앱에
아무것도 보내지 않고 거부합니다.

`bm`, `bm list`, `bm add`, `bm rm`에 `--ws <target>`을 붙이면 활성 워크스페이스를
바꾸지 않고 다른 워크스페이스의 북마크를 다룹니다. `<target>`은 `ws switch`처럼
번호(1부터)·배지·이름으로 찾고, 맞는 워크스페이스가 없으면 아무것도 바꾸지 않고
종료코드 1로 끝납니다. 이미 있는 북마크를 다시 `add`해도 중복되지 않습니다. 앱이
실행 중이면 이 변경도 `DistributedNotificationCenter`로 전달되어 `session.json`
단일 라이터 원칙을 지킵니다.

이름은 부분 일치까지 허용하므로 `--ws Work`가 `Homework`에 맞을 수 있습니다. 전체
이름·배지·번호만 허용하려면 `--ws-exact`를 붙이세요. `bm add`의 `--label <text>`는
사이드바에 표시할 짧은 별칭을 지정하고 `--label clear`는 이를 지웁니다(사이드바 우클릭
**Rename Label…** / **Clear Label**도 동일). 실제 폴더 이름은 바뀌지 않습니다.

**`⇧⌥⌘C`**(또는 우클릭 **Copy Agent Paths (NFC)**)를 누르면 macOS NFD 경로를
NFC로 정규화해 줄바꿈으로 구분하여 클립보드에 복사합니다.

### AI 에이전트 스킬 설정

가벼운 자동 갱신 스킬 스텁을 `~/.agents/skills/fmgr/SKILL.md`에 설치하고,
`~/.claude` 및 `~/.gemini` 디렉터리가 있으면 심볼릭 링크를 연결합니다.

```sh
fmgr skill setup                       # 스텁 설치 및 감지된 에이전트 폴더 연결
fmgr skill status                      # 스텁 및 심볼릭 링크 상태 확인 (--json)
fmgr skill show                        # 현재 바이너리 기준 에이전트 가이드 출력
fmgr skill remove                      # 스텁 및 관리 중인 심볼릭 링크 제거
```

메뉴 막대의 **fmgr → Settings… (`⌘,`)**(CLI 링크·스킬·서명 상태, **Open in Terminal** 기본 터미널 앱, 기본 표시 설정 포함)
또는 **fmgr → Set Up Agent Skill…**에서도 바로 실행할 수 있습니다.
스텁이 `fmgr skill show`를 호출하도록 되어 있어 앱을 업그레이드해도 별도 스킬
복사본을 갱신할 필요가 없습니다.

## 단축키

| 동작 | 단축키 |
| --- | --- |
| 설정 시트 (CLI·스킬·서명·기본값) | `⌘,` |
| 주소창 / Omnibox 편집 | `⌘L` |
| Quick Jump / Go to Folder | `⌘K` 또는 `⌘P` / `⇧⌘G` |
| 커맨드 팔레트 (모든 메뉴 동작) | `⇧⌘P` |
| 전체 방문 히스토리 패널 | `⌘Y` |
| 최신 변경 / 최근 수정 항목 선택 | `⇧⌘J` |
| 폴더 내 필터 (Find Bar) / 하위 폴더 검색 (`NSMetadataQuery`) | `⌘F` / `⇧⌘F` |
| Quick Jump 실행 (현재 탭 / 새 탭 / 반대 패인) | `↩` / `⌘↩` / `⌥↩` |
| 새 창 / 창 닫기 | `⌘N` / `⇧⌘W` |
| 새 탭 / 닫기 / 닫은 탭 복구 | `⌘T` / `⌘W` / `⇧⌘T` |
| 탭 전환 (1–8 / 마지막 탭) / 이전·다음 탭 | `⌘1`–`⌘8` / `⌘9` / `⇧⌘[`, `⇧⌘]` |
| 탭 고정 / 폴더 북마크 토글 | `⌃⌘P` / `⌘D` |
| 사이드바 / 인스펙터 / 숨김 파일 토글 | `⌃⌘S` / `⌥⌘I` / `⇧⌘.` |
| 레이아웃 비율 초기화 (`1:8:1` / `1:4:4:1`) | `⌃⌘0` |
| 사이드카 및 Office 잠금 파일 접기 | `⌃⌘M` |
| 이전 버전 파일 접기 (`+N` 배지) | `⌃⌘V` |
| Stash 선반 토글 / 선택 항목 Stash 담기 | `⇧⌘B` / `⌘E` |
| 새 워크스페이스 / 워크스페이스 전환 | `⌃⌘N` / `⌃⌥1`–`⌃⌥9` |
| 듀얼 패인 토글 / 좌·우 패인 포커스 | `⌘\` / `⌃⌥←`, `⌃⌥→` |
| 선택 항목 반대 패인으로 복사 / 이동 *(macOS 기본 설정에서는 `Fn+F5`/`Fn+F6`)* | `F5` / `F6` |
| 파일 전송 중지 (현재 항목 처리 후) | `⌘.` |
| 양 패인 비교 / 차이점만 보기 | `⌃⌘D` / `⌃⌥⌘D` |
| 리스트 뷰 / 컬럼 뷰 / 그리드 뷰 | `⌥⌘2` / `⌥⌘3` / `⌥⌘4` |
| 뒤로 / 앞으로 / 상위 / 새로고침 | `⌘[` / `⌘]` / `⌘↑` / `⌘R` |
| 전체 선택 / 선택 해제 / 선택 반전 | `⌘A` / `⌥⌘A` / `⇧⌘I` |
| 패턴으로 선택 (부분 일치 또는 `*`/`?` 글롭) | `⌥⌘F` |
| 새 폴더 / 이름 변경·일괄 변경 / 휴지통 | `⇧⌘N` / `F2` / `⌘⌫` |
| 복제 / 선택 항목으로 새 폴더 | `File` / 우클릭 메뉴 |
| 압축 / 여기에 풀기 | `File` / 우클릭 메뉴 |
| Finder 태그: 지정 / 찾기 | `Tags` 하위 메뉴 / `⌘F`·`⇧⌘F`에서 `tag:red` |
| Quick Look | `Space` |
| 파일명 앞부분 입력으로 선택 (리스트 / 컬럼 / 그리드) | 문자 입력 |
| 복사 / 붙여넣기 / 여기로 이동 | `⌘C` / `⌘V` / `⌥⌘V` |
| 파일 작업 실행 취소 / 다시 실행 (이름 변경·이동·휴지통·복사·새 폴더·ZIP·압축 풀기·태그) | `⌘Z` / `⇧⌘Z` |
| 경로 복사 / 에이전트용 NFC 경로 복사 | `⌥⌘C` / `⇧⌥⌘C` |
| 상대 경로 복사 (북마크·반대 패인·현재 폴더 기준) | `File` / 우클릭 메뉴 |
| 파일명만 복사 (한 줄에 하나씩) | `File` / 우클릭 메뉴 |
| Open With (선택한 모든 파일을 열 수 있는 앱) | 우클릭 메뉴 |
| 터미널 열기 / Finder에서 보기 | `⌥⌘↩` / `⌥⌘R` |
| 원본 보기 (심볼릭 링크·Finder 가상본의 원본 위치로 이동) | `File` / 우클릭 메뉴 |
| 터미널 분할로 열기 (`rex` 필요) | `File` / 우클릭 메뉴 |
| 선택 항목 터미널 패인으로 보내기 (`rex` / `tmux`, 미실행 시 클립보드 복사) | `⌃⇧R` |

## 서명 및 권한

기본 빌드는 ad-hoc 서명(`CODESIGN_ID=-`)을 사용하므로 macOS 폴더 접근 권한
(데스크톱·문서·다운로드·iCloud/Google Drive 등)이 바이너리 `cdhash`에
묶입니다. 재빌드할 때마다 `cdhash`가 바뀌어 macOS TCC가 새 앱으로 인식하고
폴더 권한을 다시 묻습니다.

Apple 개발자 계정 없이 로컬 재빌드 시 권한을 유지하려면($0) 로그인 키체인에
자체 서명 **코드 서명(Code Signing)** 인증서 `fmgr Local`을 1회 만듭니다.
**키체인 접근 → 인증서 지원 → 인증서 생성…**(`자체 서명 루트` / `코드 서명`)을
쓰거나, macOS 기본 LibreSSL로 바로 생성·등록할 수 있습니다.

```sh
TMP=$(mktemp -d) && trap 'rm -rf "$TMP"' EXIT && chmod 700 "$TMP"
cat > "$TMP/ext.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = fmgr Local
[ext]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/ext.cnf" -extensions ext
PASS=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl pkcs12 -export -out "$TMP/fmgr.p12" \
  -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -passout "pass:$PASS"
security import "$TMP/fmgr.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
  -P "$PASS" -T /usr/bin/codesign
```

*(Homebrew OpenSSL 3/4의 PKCS#12 호환 이슈를 피하려고 `/usr/bin/openssl`을
직접 지정합니다.)*

이후 아래 명령으로 설치하고 지정 요구사항을 확인합니다.

```sh
CODESIGN_ID="fmgr Local" make install
codesign -dr - /Applications/fmgr.app
```

결과에 `cdhash` 대신 `identifier "com.hgwk.fmgr" and certificate leaf = H"..."`가
보이면 정상입니다. ad-hoc에서 전환된 직후에는 마지막으로 1번만 다시 허용하면
되며, 이후 `CODESIGN_ID="fmgr Local"`로 설치하는 한 동일한 신원이 유지됩니다.
미신뢰 자체 서명 인증서 때문에 다음 재빌드에서도 다시 묻는다면 **키체인 접근 →
`fmgr Local` → 신뢰 → 코드 서명: 항상 신뢰**로 1회 변경하세요. 배포용 `.zip`은
Developer ID가 없는 한 기존대로 ad-hoc(`CODESIGN_ID=-`)으로 빌드합니다.

`make install`은 실행 중인 `fmgr`에 `SIGTERM`을 보내 `session.json` 저장과
`live-state.json` 정리를 마친 뒤 앱 번들을 교체합니다.

## 개발

| 명령 | 설명 |
| --- | --- |
| `make test` | Swift Testing 단위 테스트 실행 (CLT 환경 swift-testing 경로 자동 추가) |
| `make line-check` | `Sources/`, `Tests/`, `scripts/` 내 300줄 초과 `.swift` 파일 검사 |
| `make app` | `build/fmgr.app` 빌드·패키징·서명 |
| `make release-zip` | `dist/fmgr-<version>-arm64.zip` 및 SHA-256 체크섬 생성 |
| `make install` | 실행 중인 `fmgr` 종료 후 `/Applications/fmgr.app` 교체 |
| `make install-cli` | `~/.local/bin/fmgr` 심볼릭 링크 생성 |
| `make icon` | `scripts/render-icon.swift`로 `Resources/AppIcon.icns` 재생성 |
| `make clean` | `.build/` 및 `build/` 삭제 |

전체 타깃은 `make help`로 확인할 수 있습니다. 구조와 규칙은 [AGENTS.md](AGENTS.md),
향후 계획은 [BACKLOG.md](BACKLOG.md)를 참고하세요.

## 라이선스

`fmgr`는 MIT 라이선스입니다 ([LICENSE](LICENSE)). 외부 Swift 패키지와 번들 폰트는
없으며 자세한 내용은 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)에 적혀
있습니다.
