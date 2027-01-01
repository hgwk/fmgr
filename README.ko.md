<p align="center">
  <img src="docs/images/icon-192.png" width="96" height="96" alt="fmgr 앱 아이콘: 다크 건메탈 스쿼클 위 코발트 플로팅 탭과 아이스 화이트 폴더 윤곽선">
</p>

<h1 align="center">fmgr</h1>

<p align="center">플로팅 글래스 사이드바, 듀얼 패인, AI 에이전트용 CLI를 갖춘 빠르고 가벼운 로컬 macOS 파일 관리자.</p>

<p align="center">
  <a href="https://github.com/hgwk/fmgr/actions/workflows/ci.yml"><img src="https://github.com/hgwk/fmgr/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="라이선스: MIT"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014.2%2B-lightgrey" alt="플랫폼: macOS 14.2 이상">
  <img src="https://img.shields.io/badge/arch-Apple%20Silicon-lightgrey" alt="아키텍처: Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
</p>

<p align="center"><a href="README.md">English</a> · <b>한국어</b></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/hero-light.png">
    <img src="docs/images/hero.png" width="880" alt="플로팅 글래스 사이드바, Chrome 스타일 탭, Finder 태그 도트, 우측 파일 정보 인스펙터가 표시된 fmgr 메인 화면">
  </picture>
</p>

외부 Swift 패키지와 번들 폰트 없이 순수 **Swift 6 + AppKit**으로 만든 macOS 파일 관리자입니다. 로컬 폴더·클라우드 마운트·터미널/AI 에이전트 흐름에 집중하며, SFTP/S3/원격 VFS는 의도적으로 넣지 않았습니다.

## 설치

**Homebrew (권장)**

```sh
brew install --cask hgwk/tap/fmgr
```

`v1.0.1`부터 릴리스 빌드는 Developer ID 서명과 Apple 공증이 적용되어 `xattr` 해제 없이 바로 실행됩니다.

**AI 에이전트에게 설치 맡기기**

```text
https://raw.githubusercontent.com/hgwk/fmgr/main/llms.txt 를 읽고 이 Mac에 fmgr(CLI 및 에이전트 스킬 포함)을 설치해줘.
```

<details>
<summary><b>다른 설치 방법 (GitHub Releases .zip / 소스 빌드)</b></summary>

**GitHub Releases `.zip`**

[Releases](https://github.com/hgwk/fmgr/releases)에서 `fmgr-*-arm64.zip`을 내려받아 압축 해제 후 `fmgr.app`을 `/Applications`에 옮기고 CLI를 연결하세요.

```sh
mkdir -p ~/.local/bin && ln -sf /Applications/fmgr.app/Contents/MacOS/fmgr ~/.local/bin/fmgr
```

**소스 빌드** *(macOS 14.2+, Apple Silicon, Xcode Command Line Tools)*

```sh
git clone https://github.com/hgwk/fmgr && cd fmgr
make install && make install-cli
open /Applications/fmgr.app
```

`make install`은 실행 중인 `fmgr`에 `SIGTERM`을 보내 세션을 저장한 뒤 안전하게 교체합니다.

</details>

## 핵심 기능

| | 제공 내용 |
| --- | --- |
| **작업 맥락 유지** | 워크스페이스(`⌃⌥1`–`⌃⌥9`), 홈 경로 복귀가 되는 Chrome 스타일 고정 탭, 뒤로/앞으로 이동 시 폴더별 선택 복원, 세션 복원 |
| **나란히 비교·작업** | 듀얼 패인(`⌘\`)과 선택형 탐색 동기화, 비교(`⌃⌘D` / 하위 트리 비교)와 `Previous Versions/` 백업 단방향 동기화, 폴더 간 **`STASH`** 선반(`⌘E`) |
| **매일 쓰는 기본기** | 리스트·컬럼·그리드 뷰, 드래그 박스 선택, 색상이 유지되는 Finder 태그·`tag:` 필터, 일괄 이름 변경(`Rules \| Names`), 안전한 `Compress`·`Extract Here`, 백그라운드 전송(다른 디스크로 복사할 때 바이트 진행률 표시, 상태 표시줄 글자를 누르면 Stop 버튼이 있는 진행 현황 팝오버, Keep Both / Skip / Replace, 겹친 파일만 휴지통으로 보내고 교체하는 폴더 Merge), 충돌 안전 Undo/Redo(`⌘Z`) |
| **안전한 미리보기** | 요청 시 폴더 크기 계산(인스펙터, 또는 리스트 뷰 Size 열에 한꺼번에 표시·정렬하는 `View → Calculate Folder Sizes`, `≥`는 일부만 계산된 값), `.zip`·`.xlsx`·`.pptx` 내용 미리보기, PDF 페이지 수, SHA-256, 프로세스 실행 없는 `.git/HEAD` 브랜치 표시(`Check Status` 수동 실행), CloudStorage dataless 배지 |
| **AI 에이전트 연동** | AppKit 부팅 없는 단일 라이터 CLI, `fmgr select -0 -`, `fmgr diff -r`, `live-state.json`, 자동 갱신 `fmgr skill setup`, 우측 하단 `RX` 활동 LED 및 Agent Inbox |

<p align="center">
  <img src="docs/images/dual-pane.png" width="880" alt="좌측 리스트·우측 썸네일 그리드, Finder 태그, 우측 파일 정보 인스펙터를 함께 띄운 fmgr 듀얼 패인 화면">
</p>

<p align="center">
  <img src="docs/images/grid.png" width="880" alt="QuickLook 썸네일, Finder 태그 도트 클러스터, 플로팅 글래스 사이드바가 표시된 fmgr 그리드 뷰">
</p>

### 설계 범위

- 로컬 폴더, 외장 볼륨, CloudStorage 마운트(`~/Google Drive`, iCloud Drive 등)
- 내장 SFTP/S3 클라이언트, Lua 플러그인 런타임, 자체 색인 DB 없음

## CLI 한눈에 보기

```sh
fmgr .                                                       # 폴더 열기 (-n 새 탭, -s 반대 패인)
fmgr -n report.pdf --from agent --note "final draft"         # 파일 선택 열기 + RX 수신함 메타데이터
find . -maxdepth 1 -name '*.pdf' -print0 | fmgr select -0 -  # 한 폴더 여러 항목 다중 선택
cd "$(fmgr j work)"                                          # frecency/북마크 퍼지 점프
fmgr current --json                                          # 실행 중 워크스페이스/패인/선택 조회
fmgr diff -r dirA dirB --json                                # 하위 트리 재귀 비교
fmgr skill setup                                             # 자동 갱신 스킬 스텁 설치
```

<details>
<summary><b>CLI 전체 레퍼런스</b></summary>

인자와 함께 실행하면 AppKit을 띄우지 않고 CLI 모드로 즉시 동작하며, 앱 실행 중 변경 명령은 `DistributedNotificationCenter`로 전달되어 `session.json` 단일 라이터 원칙을 유지합니다.

```sh
fmgr .                                 # 현재 폴더 열기 (-n 새 탭, -s 반대 패인)
fmgr -n /path/to/report.pdf --from agent --note "final draft"
fmgr -s ~/Downloads                    # 반대 패인에 열기
find . -maxdepth 1 -name '*.pdf' -print0 | fmgr select -0 -
                                       # 한 폴더의 여러 항목 선택 (또는 select <path>...)
cd "$(fmgr j work)"                    # 퍼지 점프 (--list, --open, -n N)

fmgr ws                                # 워크스페이스 목록 (ws list --json)
fmgr ws switch 2                       # 번호/배지/이름 전환 (단축: fmgr switch 2)
fmgr ws new Lab --badge 🧪             # 이모지 배지 포함 워크스페이스 생성
fmgr ws rename Lab Experiments         # 이름 변경
fmgr ws badge Lab clear                # 배지 설정/해제
fmgr ws rm Experiments                 # 워크스페이스 삭제 (마지막 1개 보호)

fmgr bm                                # 활성 워크스페이스 북마크 목록 (bm list --json)
fmgr bm list --details                 # 표시·색상·별칭·섹션 포함 (탭 구분, --json 가능)
fmgr bm add .                          # 북마크 추가 (파일은 상위 폴더 추가)
fmgr bm rm .                           # 북마크 제거
fmgr bm --ws 2 --json                  # 활성 전환 없이 다른 워크스페이스 조회
fmgr bm add --ws Works --ws-exact --label "Acme API" ~/Projects/acme-api-service
fmgr bm add --ws Works --mark active --color purple ~/Projects/acme
fmgr bm rm --ws Works --mark active ~/Projects/acme   # 점만 제거, 수동 북마크 유지
fmgr bm list --ws Works --section Active --json
fmgr bm add --ws Works --section Active ~/Projects/acme
fmgr bm rm --ws Works --section Active ~/Projects/acme

fmgr tabs --all --json                 # 열린 탭 조회 (--all 전체 워크스페이스)
fmgr tab pin | reset | close [index]   # 탭 제어
fmgr reopen                            # 닫은 탭 복구
fmgr recent -n 10 --json               # 최근 방문 폴더

fmgr current --json                    # 실행 중 GUI 상태 (미실행 시 종료코드 1)
fmgr diff [-r] dirA dirB --json        # 두 폴더 비교 (-r/--json 생략 시 GUI 비교 실행)
fmgr selection --null                  # 선택 경로 NUL 구분 출력 (별칭: sel, -0, --json)

fmgr skill setup | status [--json] | show | remove
```

오류는 종료코드 `1`과 stderr 메시지로 끝나며, `--json`에서는 stdout에도 `{"error":"<메시지>"}`를 출력하므로 파싱 전에 종료코드를 먼저 확인하세요. `ws switch`·`rename`·`badge`·`rm`·`bm --ws`의 없는 워크스페이스 대상은 실행 중인 앱으로 전송하기 전에 거부합니다.

`--ws`는 부분 일치까지 허용하므로 정확 일치는 `--ws-exact`를 붙이세요. `--label <text>`는 폴더명 변경 없이 사이드바 별칭만 지정합니다(`--label clear` 해제). `⇧⌥⌘C`로 macOS NFD 경로를 NFC로 정규화해 복사할 수 있습니다.

</details>

<details>
<summary><b>단축키</b></summary>

| 동작 | 단축키 |
| --- | --- |
| 설정 시트 (CLI·스킬·서명·기본값) | `⌘,` |
| Omnibox / Quick Jump / Go to Folder | `⌘L` / `⌘K` 또는 `⌘P` / `⇧⌘G` |
| 커맨드 팔레트 (전체 메뉴) / 방문 히스토리 | `⇧⌘P` / `⌘Y` |
| 최신 변경 / 최근 수정 항목 선택 | `⇧⌘J` |
| 폴더 내 필터 / Spotlight 하위 폴더 검색 (`tag:` 지원) | `⌘F` / `⇧⌘F` |
| Quick Jump 실행 (현재 탭 / 새 탭 / 반대 패인) | `↩` / `⌘↩` / `⌥↩` |
| 새 창 / 창 닫기 | `⌘N` / `⇧⌘W` |
| 새 탭 / 닫기 / 닫은 탭 복구 | `⌘T` / `⌘W` / `⇧⌘T` |
| 탭 전환 (1–8 / 마지막) / 이전·다음 탭 | `⌘1`–`⌘8` / `⌘9` / `⇧⌘[`, `⇧⌘]` |
| 탭 고정 / 폴더 북마크 토글 | `⌃⌘P` / `⌘D` |
| 사이드바 / 인스펙터 / 숨김 파일 토글 | `⌃⌘S` / `⌥⌘I` / `⇧⌘.` |
| 레이아웃 비율 초기화 (`1:8:1` / `1:4:4:1`) | `⌃⌘0` |
| 사이드카·Office 잠금 접기 / 이전 버전 접기 | `⌃⌘M` / `⌃⌘V` |
| Stash 선반 토글 / 선택 항목 Stash 담기 | `⇧⌘B` / `⌘E` |
| 새 워크스페이스 / 워크스페이스 전환 | `⌃⌘N` / `⌃⌥1`–`⌃⌥9` |
| 듀얼 패인 토글 / 좌·우 패인 포커스 | `⌘\` / `⌃⌥←`, `⌃⌥→` |
| 반대 패인으로 복사 / 이동 *(macOS 기본 설정에서는 `Fn+F5`/`Fn+F6`)* | `F5` / `F6` |
| 파일 전송 중지 (다른 디스크로 복사 중이면 파일 중간에 즉시, 그 외에는 현재 항목 처리 후) | `⌘.` |
| 양 패인 비교 / 차이점만 보기 | `⌃⌘D` / `⌃⌥⌘D` |
| 탐색 동기화 (같은 이름의 폴더로 들어가거나 나올 때 반대 패인도 함께 이동) | `View → Sync Navigation` |
| 리스트 / 컬럼 / 그리드 뷰 | `⌥⌘2` / `⌥⌘3` / `⌥⌘4` |
| 뒤로 / 앞으로 / 상위 / 새로고침 | `⌘[` / `⌘]` / `⌘↑` / `⌘R` |
| 전체 선택 / 해제 / 반전 / 패턴 선택 | `⌘A` / `⌥⌘A` / `⇧⌘I` / `⌥⌘F` |
| 새 폴더 / 이름 변경·일괄 변경 (`Rules \| Names`) / 휴지통 | `⇧⌘N` / `F2` / `⌘⌫` |
| 복사 / 붙여넣기 / 여기로 이동 / Undo / Redo | `⌘C` / `⌘V` / `⌥⌘V` / `⌘Z` / `⇧⌘Z` |
| Quick Look / 파일명 앞부분 입력 선택 | `Space` / 문자 입력 |
| 폴더 크기 일괄 계산 (리스트 뷰, `⌘R`로 중지·초기화) | `View` 메뉴 |
| 경로 복사 / 에이전트용 NFC 경로 복사 | `⌥⌘C` / `⇧⌥⌘C` |
| 터미널 열기 / Finder에서 보기 | `⌥⌘↩` / `⌥⌘R` |
| 선택 항목 터미널 패인으로 보내기 (`rex` / `tmux`) | `⌃⇧R` |
| 복제, 선택 항목으로 새 폴더, 압축, 여기에 풀기, 태그, 공유(`Share…`), Open With, 상대 경로 복사, 파일명만 복사, 원본 보기 | `File` / 우클릭 메뉴 |

</details>

<details>
<summary><b>압축 해제 안전성 및 Finder 태그 참고</b></summary>

- **Extract Here**는 `.zip`, `.tar`, `.tar.gz`/`.tgz`, `.tar.bz2`/`.tbz2`, `.tar.xz`/`.txz`를 지원합니다. 파일을 쓰기 전에 실제 포맷 확인, `..`/절대경로 차단, 심볼릭 링크·하드링크·특수 파일 차단, 10,000개/2 GiB 제한, 비-상속 삭제 금지 ACL 제거, 모든 추출 파일에 `com.apple.quarantine` 전파를 수행합니다. 암호 압축과 링크가 포함된 `.app`/프레임워크 zip은 거부하므로 Finder에서 여세요.
- **Finder 태그**는 `NSURLTagNamesKey`가 사용자 태그 색을 지우는 동작을 피해 `com.apple.metadata:_kMDItemUserTags`와 FinderInfo 라벨 색을 직접 읽고 씁니다. 로컬 2,000개 초과 폴더는 목록 표시 후 백그라운드로 태그를 읽어 속도를 유지합니다. Finder 등 외부에서 바꾼 태그는 열려 있는 폴더에 자동으로 반영되며, 네트워크 볼륨에서는 `⌘R`을 누르세요.

</details>

<details>
<summary><b>로컬 코드 서명 (Developer ID 없이 폴더 권한 유지)</b></summary>

공식 GitHub 릴리스(`v1.0.1+`)는 Developer ID 서명·Apple 공증이 적용되어 있습니다. 로컬 소스 빌드는 기본 ad-hoc 서명(`CODESIGN_ID=-`)이라 재빌드마다 `cdhash`가 바뀌어 macOS 폴더 권한을 다시 묻습니다. 무비용으로 유지하려면 로그인 키체인에 자체 서명 인증서 `fmgr Local`을 1회 만드세요.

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

이후 `CODESIGN_ID="fmgr Local" make install`로 설치하고 `codesign -dr - /Applications/fmgr.app`에 `certificate leaf = H"..."`가 출력되는지 확인하세요. 계속 권한을 묻는다면 **키체인 접근 → `fmgr Local` → 신뢰 → 코드 서명: 항상 신뢰**로 1회 설정하세요.

</details>

## 개발

```sh
make test        # Swift Testing 단위 테스트 (CLT 경로 자동 포함)
make line-check  # .swift 파일 300줄 이하 검사
make app         # build/fmgr.app 빌드·서명
make install     # 실행 중인 fmgr 안전 종료 후 /Applications/fmgr.app 교체
make install-cli # ~/.local/bin/fmgr 심볼릭 링크 생성
```

구조와 규칙은 [AGENTS.md](AGENTS.md), 향후 계획은 [BACKLOG.md](BACKLOG.md)를 참고하세요.

## 라이선스

MIT ([LICENSE](LICENSE)) · 외부 Swift 패키지 없음 · 번들 폰트 없음 · [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
