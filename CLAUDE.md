> 문서·UI 규칙은 docs/STYLE.md(mac-app 공통 규칙 복사본)를 따른다(말투 "~해요", 메뉴·설정 모양). 다르게 할 때는 여기에 이유를 적는다.
> 이 저장소만으로 작업을 이어갈 수 있다. 이 Mac 밖에 있어야 하는 것은 아래 "다른 Mac에서 이어서 하기".

# Epp 개발 메모

Epp(Eddie's app)는 따로 있던 메뉴바 앱들을 **기능(module)** 으로 모은 macOS 메뉴바 앱이다.
Swift Package 하나로, Xcode 없이 Command Line Tools만으로 빌드한다. Apple 실리콘, macOS 14 이상.

## 사용자

- 코딩을 잘 모르는 분이다. 한국어로, 쉬운 말로 설명한다.
- 지금 어느 단계인지와 남은 단계를 순서대로 알려 준다. 사소한 기술 결정은 무난한 쪽으로 정하고 무엇을 골랐는지 말한다.
- GitHub에 올리기와 새 버전 내기는 하기 전에 꼭 확인받는다.

## 지켜야 할 것

- 옛 단독 앱(Clocky, Floaty, Grabby, Keepy, Peeky)은 코드를 Epp로 옮겼고 GitHub 저장소는 지웠다(2026-12-06). 아래 "원본: …"은 기록용이다.
- **사용자의 실제 앱·데이터를 건드리지 않는다.** 시험은 디버그 빌드 `Epp Dev`(번들 ID `com.eddieee.Epp.dev`, 데이터 `~/Library/Application Support/Epp Dev/`)로 한다.
- **기능은 처음에 모두 꺼져 있다.** 꺼진 기능은 객체를 만들지 않는다(타이머·단축키·창 없음).
- 사용자 문구는 한국어로 쓰고 영어 번역을 함께 넣는다.
- Apple 계정이 필요한 기능(iCloud, 공증, Developer ID 서명)은 만들지 않는다.

## 명령

```bash
./scripts/test.sh                 # 번역 빠짐 확인 + 빌드 + 자체 점검(본체 + 모든 기능) + 타이머 단위 시험(swift test). 실제 설정·데이터는 안 건드림
./scripts/run.sh                  # Epp Dev 빌드 후 켜기
./scripts/run.sh keepy            # Keepy 하나만 단독으로 켜기(개발·시험용)
./scripts/build-app.sh            # build/Epp.app (릴리스)
EPP_DEBUG=1 ./scripts/build-app.sh  # build/Epp Dev.app (디버그, -showInDock YES 인자 동작)
./scripts/make-signing-cert.sh    # (한 번) 이 Mac 전용 서명 인증서 "Epp Local Signing". 백업 ~/.config/epp/codesign.p12(+.pass)
swift scripts/make-icon.swift     # Resources/AppIcon.icns, docs/images/icon.png 다시 그리기
./scripts/e2e-update.sh           # 앱 안 업데이트를 이 Mac 안에서 끝까지 시험(시험 키·로컬 서버, Epp Dev). 1분쯤
"build/Epp Dev.app/Contents/MacOS/Epp" -debugCycleModules keepy,clocky,floaty,grabby -debugCycleTimes 10 -enabledModules '()'
                                  # 기능 켜기/끄기 반복 뒤 남은 객체·단축키·창 확인(CYCLE OK). 메뉴바(peeky)는 실제 메뉴바를 건드려 뺀다
./scripts/release.sh              # 점검 → dmg + .sig → 태그 push → gh release (main에서만, 하기 전에 사용자 확인)
swift scripts/sign-update.swift public  # 업데이트 서명 키의 공개 키 출력
```

## 업데이트·릴리스

- 업데이트 코드 `Sources/Epp/AppUpdater.swift`는 `../mac-app/shared/AppUpdater.swift` 복사본이다(Gitty와 같이 쓰는 원본). 되도록 여기서 고치지 않는다.
  mac-app이 있는 Mac에서 원본이 바뀌면 다시 복사한다(`../mac-app/scripts/sync-shared.sh Epp`). 없으면 여기 것이 기준. Epp 값은 `UpdaterSetup.swift`에만.
- 하루 한 번 GitHub(`eddieee-git/mac-app-epp`) 최신 릴리스를 묻고, 기본은 Epp를 쓰지 않을 때 알아서 설치한다.
  설정 → 일반 → 업데이트, 메뉴의 "업데이트 확인…". **저장소가 비공개인 동안에는 릴리스를 찾지 못한다**(공개 API라서).
- 디버그 빌드(Epp Dev)는 `-debugUpdateURL`을 줬을 때만 확인한다(`AppUpdater.shouldRun`).
- **코드 서명**: `scripts/sign-app.sh`가 "Epp Local Signing" 인증서로 서명하고 서명 조건을 `identifier + certificate leaf`로 정한다
  (같은 인증서로 서명한 Epp만 권한·키체인 열쇠를 이어받는다). 인증서가 없으면 임시 서명(번들 ID만). 인증서를 믿게 하는
  `security add-trusted-cert`는 사용자가 직접 실행한다(암호를 물음). **인증서를 잃으면 권한을 다시 허용해야 하니 `~/.config/epp`를 통째로 백업한다.**
- **업데이트 서명 키**: 비밀 키는 저장소 밖 `~/.config/epp/update-signing.key`(`EPP_UPDATE_KEY`로 바꿀 수 있음). 공개 키는 `UpdaterSetup.swift`.
  **읽어서 출력하거나 커밋하지 않는다. 잃어버리면 설치된 Epp가 새 버전을 자동으로 받지 못하니 따로 백업한다.**
- 릴리스 순서: Info.plist 버전(+`CFBundleVersion`) 올리기 → `docs/releases/v<버전>.md` → 커밋·main push → `./scripts/release.sh`
  → `gh api repos/eddieee-git/mac-app-epp/releases/latest --jq '.tag_name, .assets[].digest'`가 `shasum -a 256 build/Epp-<버전>.dmg`와 같은지.

## 다른 Mac에서 이어서 하기

2026-12-06부터 작업 Mac은 이 가상 머신(Eddies-Virtual-Machine) 하나다. 처음 만들던 Mac은 쓰지 않는다.
`~/.config/epp`를 그 Mac에서 옮겨 왔다(인증서 가져오기·믿게 하기 끝). 가상 머신 밖 백업은 사용자가 따로 둔다.
이 Mac 단독 점검(2026-12-06): test.sh·e2e-update.sh 통과, 인증서 서명·업데이트 키 짝 확인, gh 로그인(repo 권한), Homebrew(/opt/homebrew).

저장소만 있으면 빌드·시험·실행은 된다. 필요한 것: Apple 실리콘 Mac, macOS 14+, Command Line Tools(`xcode-select --install`).

```bash
git clone https://github.com/eddieee-git/mac-app-epp.git && cd mac-app-epp
./scripts/test.sh && ./scripts/run.sh
```

**저장소에 넣지 않는 것(비밀)**: `~/.config/epp/` — 업데이트 서명 키(`update-signing.key`)와 코드 서명 인증서(`codesign.p12` + `.pass`).
- 릴리스(`release.sh`)를 그 Mac에서 하려면 이 폴더를 안전하게(USB·암호 걸린 압축 등) 옮긴다. 읽어서 출력하거나 커밋하지 않는다.
- 인증서 넣기: `security import ~/.config/epp/codesign.p12 -k ~/Library/Keychains/login.keychain-db -P "$(cat ~/.config/epp/codesign.p12.pass)" -T /usr/bin/codesign`
  그다음 인증서 믿게 하기(사용자가 직접): `security find-certificate -c "Epp Local Signing" -p > /tmp/epp-cert.pem && security add-trusted-cert -r trustRoot -p codeSign -k ~/Library/Keychains/login.keychain-db /tmp/epp-cert.pem`
- 인증서가 없으면 빌드는 임시 서명으로 된다(시험은 되지만, 그 빌드로 릴리스하면 설치된 Epp의 권한이 풀린다). **새 인증서를 만들지 않는다**(`make-signing-cert.sh`는 처음 한 번만).

## 구조

```
Sources/EppKit/     모든 기능이 같이 쓰는 부품
  EppModule.swift     기능 약속(EppModule), 기능 정보(EppModuleInfo), 본체가 넘겨주는 것(EppContext)
  HotKey.swift        KeyCombo, 전역 단축키(번호 자동 배정, 처리기 하나)
  EppLanguage.swift   언어(설정의 "language"), 다시 열기, esc로 닫히는 창
  EppPermissions.swift 권한 상태·요청(손쉬운 사용, 화면 기록), 기능이 알리는 필요(EppPermissionNeed)
  EppLog.swift        공통 진단 로그
  EppShortcuts.swift  단축키 줄(EppShortcutRow), 기능이 알리는 전역 단축키(EppShortcutInfo)
  EppSettings.swift   기능 설정 틀(EppSettingsPage, EppSettingsTab), 시작하기(EppStepList), 권한 줄(EppPermissionRow)
Sources/Epp/        본체
  main.swift          Dock 아이콘(설정 "showInDock", 기본 끔), --self-test, --only <id>(단독 실행), 하나만 실행
  AppDelegate.swift   메뉴바 아이콘·메뉴(기능마다 하위 메뉴, 더블클릭하면 설정), Dock 메뉴, 앱 메뉴, epp:// 주소, DockIcon
  ModuleList.swift    들어 있는 기능 목록(순서대로 메뉴·설정에 나옴)
  ModuleManager.swift 켜기/끄기, 기능별 저장소(UserDefaults "<번들 ID>.<id>", 폴더 "<Epp>/<이름>")
  SettingsWindow.swift 설정 창: 왼쪽 설정 검색 + 일반 + 기능 목록, 오른쪽 고른 쪽(기능은 EppSettingsPage)
  SelfTest.swift      본체 점검(공통 업데이트 포함) 후 모든 기능의 runSelfTest()
  AppUpdater.swift    공통 업데이트(../mac-app/shared 복사본) / UpdaterSetup.swift: Epp 값(저장소, 공개 키)
Modules/<이름>/     기능 하나 (예: Modules/Keepy)
```

## 새 기능 옮기는 순서

1. `Modules/<이름>/`에 기존 앱의 `Sources/<이름>/*.swift`를 복사한다. 빼는 것: `main.swift`, `AppDelegate.swift`, `AppUpdater.swift`, `AppAbout.swift`, `UpdaterSetup.swift`, `AppRelauncher.swift`.
2. `<이름>Module.swift`를 만들어 `EppModule`을 따른다. 기존 `AppDelegate`의 내용을 옮긴다:
   - 시작 → `start()`, 끝낼 때 저장 → `stop()` (타이머·단축키·창을 모두 멈춘다)
   - 메뉴바 메뉴의 고유 항목 → `fillMenu(_:)` (설정…/업데이트/종료는 본체가 붙인다)
   - 설정 창 → `settingsTabs()`, 시작 안내 창 → `makeGettingStarted()` (아래 "화면 규칙". 정보·로그인·언어·업데이트는 뺀다)
   - URL 스킴 → `handle(url:)` (`epp://<id>/<명령>`)
3. 저장 위치를 바꾼다: `UserDefaults.standard` → `context.defaults`, `Application Support/<이름>` → `context.dataDirectory`.
4. 언어: 기능의 `Localization`은 `EppTranslations(pairs)`를 쓰고(사전은 `("한국어", "English"),` 꼴), `L()`은 `Localization.translations.text`.
   언어 확인은 `EppLanguage.isKorean`(기능마다 언어 변수·바뀜 알림을 두지 않는다. 언어는 Epp를 다시 열어야 바뀐다). 단축키는 EppKit의 `HotKey(combo:action:)`.
5. `Package.swift`의 `modules`와 `Sources/Epp/ModuleList.swift`에 한 줄씩 더한다.
6. `./scripts/test.sh` → `./scripts/run.sh <id>`로 단독 확인 → `./scripts/run.sh`로 함께 확인.

## 규칙과 함정

- **보안**
  - 개인 내용(클립보드 기록 등)을 디스크에 쓸 때는 `EppCrypto(account: "<기능>-<무엇>")`로 암호화한다. 키는 키체인(서비스 = 번들 ID).
    예전 평문 파일은 그대로 읽고 다음 저장 때 암호화한다. 읽지 못한 파일은 덮어쓰지 말고 옆에 남긴다(`history-unreadable-…`).
    인증서로 서명한 Epp가 새로 만든 키는 Epp만 읽는다. 임시 서명일 때 만든 키는 다른 앱도 묻지 않고 읽는다.
    열쇠는 기능마다 다르지만 키체인 항목은 **하나**(`epp-keys`, 이름 "Epp keys")에 묶어 둔다. 예전처럼 따로 있던 항목(account = 기능 열쇠 이름)은
    처음 쓸 때 묶음으로 옮기고 지운다(데이터는 같은 열쇠라 다시 암호화하지 않는다).
    **새 빌드(업데이트)마다 키체인이 한 번 묻는다**: Apple 인증서가 없어 키체인 "파티션"이 Team ID가 아닌 빌드 지문(cdhash)으로 잡힌다.
    "항상 허용"을 누르면 그 빌드 지문이 더해진다. 항목을 하나로 묶어 한 번만 묻게 했다. Apple 계정 없이는 없앨 수 없다.
    확인: `"build/Epp Dev.app/Contents/MacOS/Epp" -debugCryptoCheck <이름>` → `security dump-keychain -a`로 접근 목록을 본 뒤 그 키를 지운다.
  - 새 `EppCrypto(account:)`를 만들면 `DataBackup.keyAccounts`에도 더한다(모두 내보내기에 열쇠가 들어가야 새 Mac에서 열린다).
    지금: keepy-history, floaty-locked-notes, grabby-captures. 자체 점검은 실제 키체인 대신 시험용 열쇠(`EppCrypto(testKey:)`)를 쓴다.
  - `epp://` 주소는 웹페이지도 연다. `handle(url:)`은 **창 열기처럼 해가 없는 명령만** 받고 모르는 명령은 무시한다(기본 동작으로 넘기지 않는다).
    묻지 않고 화면을 찍거나 데이터를 지우는 명령은 넣지 않는다. 본체가 10초에 5번으로 막는다(`RateGate`).

- **설정 Form에는 `.scrollContentBackground(.hidden)`**. Form이 그리는 배경은 바탕화면 색이 묻어나 남색으로 보인다(시스템 설정은 회색). `EppSettingsPage`가 기능 탭에 붙여 준다.
- **긴 글에 `.fixedSize(horizontal: false, vertical: true)`를 GroupBox 안에서 쓰지 않는다.** 폭 없이 재져 한 글자씩 줄이 바뀌고 창 전체가 밀렸다.
- **SwiftUI `ForEach`에 기능 타입 목록(`[any EppModule.Type]`)을 바로 넣으면 컴파일러가 죽는다.** `ModuleList.infos`(값 목록)를 쓴다.
- **Swift 6.4(macOS 27.2 SDK, 2026-12-10)**: 27.2 SDK에서 SwiftUI `@State`가 매크로(SwiftUIMacros)가 됐는데 이 플러그인은 Xcode에만 있다.
  그래서 스크립트가 `scripts/sdk-env.sh`를 읽어 `@State` 매크로가 없는 SDK 중 가장 새것(지금 26.5)을 스스로 고른다(SDKROOT를 주면 그대로).
  `swift build`를 손으로 돌릴 때는 `source scripts/sdk-env.sh`부터. 타이머 시험의 TestingMacros는 CLT `usr/lib/swift/host/plugins/testing`에 있어
  test.sh가 `-plugin-path`로 알려 준다. 빌드 결과 폴더는 `.build/out/Products/…`(`build-app.sh`는 `--show-bin-path`로 찾는다).
- 시험용 UserDefaults는 `UserDefaults(suiteName: UserDefaults.testSuiteName("<이름>"))`, 끝나면 `UserDefaults.removeTestSuite(이름)`.
  이름만 주면 ~/Library/Preferences에 빈 plist가 시험마다 쌓인다(값을 지워도 남는다). 임시 폴더 경로를 이름으로 쓰면 거기에 생긴다.
- 기능의 `@AppStorage` 키는 본체 UserDefaults에 저장되므로 `<id>.` 접두어를 붙인다(예: `keepy.settingsTab`).
- 손쉬운 사용·화면 기록 권한은 Epp 하나에 주어진다. 기존 단독 앱 권한과는 별개다.
- 전역 단축키는 모두 Epp 한 앱이 등록한다. 기능끼리 같은 키를 쓰면 먼저 등록한 기능이 받는다.

## Keepy (Modules/Keepy)

원본: ../Keepy 0.1.2 (커밋 2801840). 바뀐 점:
- `AppDelegate` → `KeepyModule`. 앱 아이콘으로 열기(copyOnly), 로그인 항목으로 켜졌는지 확인은 뺐다.
- 설정(`AppSettings`)은 `KeepyModule`이 `context.defaults`로 만들어 기록 저장소·기록 창에 넘긴다(전역값 없음).
- 설정: 일반 · 제외 앱 · 단축키 (정보·로그인·언어·업데이트는 본체로).
- 시작 안내 창(WelcomeWindow)을 지우고 설정 맨 위 시작하기 상자로 바꿨다. 권한 없이 붙여 넣으면 `context.showGettingStarted()`.
- 단축키 겹침 경고에 단독 Keepy 앱(`com.eddieee.Keepy`)도 넣었다.
- 기록(history.json, blobs/)은 `EppCrypto(account: "keepy-history")`로 암호화. 고정하지 않은 기록은 `historyMaxAgeDays`(기본 30일)가 지나면 지운다(시작할 때·한 시간마다).
- **여러 개 붙여 넣기**(2026-12-10): 기록 창에서 ⌘클릭(넣고 빼기)·⇧클릭(이어서)·⇧↑↓로 고르고 ↩(또는 아래 「N개 붙여 넣기」 버튼).
  고른 게 있으면 그냥 눌러도 넣고 빼기만 한다(하나도 없으면 예전처럼 바로 붙여 넣기). 고른 차례(줄 오른쪽 번호)대로 붙여 넣는다. esc는 고르기 먼저 취소.
  `PasteBatch.steps`: 이미지·파일은 하나씩, 이어서 고른 글은 줄바꿈으로 이어 한 번에(Return을 보내지 않는다 — 채팅 앱에서 보내짐).
  하나 올리고 ⌘V → `batchGap`(0.35초) 뒤 다음. 앞 앱이 바뀌면 멈춘다. 복사만 할 때(설정·권한 없음)는 모두 한 클립보드에 함께 올린다.

## Peeky (Modules/Peeky)

원본: ../Peeky 0.3.4 (커밋 9911bf1). 바뀐 점:
- `AppDelegate` → `PeekyModule`. 그룹 아이콘·‹ › 버튼·구분선은 Peeky가 직접 만든다(Peeky의 일). `stop()`에서 모두 지우고 구분선은 펼친 뒤 지운다.
- 자기 `HotKey.swift`를 지우고 EppKit `HotKey(keyCode:modifiers:action:)`을 쓴다. **기능마다 Carbon 처리기를 따로 두면 번호가 겹쳐 다른 기능의 단축키가 불린다.**
- `Preferences.shared`, `PeekyStorage.defaults`·`logPath`는 `PeekyModule.init`에서 Epp가 준 값으로 채운다.
  `NSStatusItem Preferred Position …`(`StatusItemPlacement`)만은 macOS가 앱의 기본 UserDefaults에서 읽으므로 그대로 둔다.
- 아이콘마다 보이기 / 그룹(`assignments`) / 숨기기(`hiddenOnlyIDs`, 그룹 바엔 없음): `Preferences.placement`·`setPlacement`·`wantsHidden`.
  숨기거나 그룹에 넣은 게 생기면 "메뉴바에서 숨기기"가 저절로 켜지고, 없으면 꺼진다. 옮기는 중 마우스를 쓰면 손을 멈출 때 이어서 한다(`runWhenMouseIdle`).
- **그룹 쓰기**(`useGroups`, 기본 켬): 끄면 `placement`가 그룹 아이콘을 「숨기기」로 돌려주고 `activeGroups`가 비어 그룹 아이콘·단축키·메뉴가 없어진다.
  배정(`assignments`)은 지우지 않아 다시 켜면 그룹으로 돌아온다. 아이콘 탭과 그룹 탭 맨 위에 같은 토글.
- 그룹을 지우면 그 아이콘은 남은 첫 그룹으로 간다(원본은 배정을 지워 아이콘 바에서 빠졌다 — Epp에서 고침, 점검 있음).
- 숨기기가 Epp 아이콘까지 밀어내지 않게 `context.hostStatusItems()`를 보호 목록에 넣는다. Epp 아이콘은 `autosaveName = "EppMain"`, 처음 자리는 오른쪽 끝에서 170.
- 오른쪽 클릭 메뉴의 "Peeky 종료"와 업데이트 항목을 뺐다(종료는 Epp 메뉴). 설정에서 로그인·언어·업데이트·정보를 뺐다.
- 진단 로그: 자기 로그 파일·설정을 없애고 `ItemStore.log` → `EppLog.write("메뉴바", …)`.
- `Preferences.shared`는 처음 쓸 때 PeekyStorage로 만들고, `PeekyModule.init`이 Epp가 준 저장소로 바꿔 넣는다.
- **macOS 27부터 구분선 늘리기가 안 먹는다**(메뉴바가 창 하나로 그려져 구분선만 길어지고 아이콘은 그대로. 사용자 보고 2026-12-07).
  27에서는 `NativeMenuBarVisibility`가 비공개 MenuBarClientCore의 「시험 모드」 허용 목록(`MBAssessmentModeAssertion`)으로 숨긴다(Hidden Bar와 같은 방법).
  접으면 남길 앱 번들 ID(`PeekyModule.nativeAllowedBundles`)만 주고 나머지는 macOS가 숨긴다. 펼치면 푼다. ⌘끌기 정리는 하지 않는다.
  한계: 앱 단위, 시스템 항목(시계·제어 센터)은 늘 보임, 잡는 동안 시계로 알림 센터가 안 열림.
  **`/Applications` 안의 Epp만 된다**(~/Applications·build에서 켜면 자기 아이콘까지 숨는다. 그래서 밖에서는 예전 방법 = 안 먹음).
  시험: Epp Dev를 `/Applications`에 복사해 켜고 끝나면 지운다(`lsregister -u`도). 로그 첫 줄 `native=ok`면 이 방법.

## Floaty (Modules/Floaty) = 스티커

원본: ../Floaty (커밋 62a4ae5). 바뀐 점:
- `AppDelegate` → `FloatyModule`. 메뉴바 아이콘(압정 메모지)·⌥클릭 새 스티커·한 번만 실행(SingleInstance)은 뺐다. 메뉴는 Epp의 "스티커 ▸".
- 앱 메뉴(파일 ⌘N·⌘D·⌘S·⌘P, 편집의 찾기·서식 없이 붙여넣기, 서식, 윈도우 ⌘\`)는 `mainMenus()`로 넘기고 본체가 합친다.
- 스티커 알람은 `EppAlertBoard`에 올린다. 타이머가 켜져 있으면 스티커는 앞으로 나와 깜빡이기만 하고 소리는 타이머가 낸다.
- 언어는 Epp를 따른다(`Localization.language` = `EppLanguage`). 바로 바뀌던 언어 고르기는 뺐다.
- `KeyCombo`·`HotKey`는 EppKit 것. `HotKey.swift`에는 `HotKeyAction`과 기본값(`KeyCombo.defaults`, `renameDefault`, `migrated`, `matches`)만.
  단축키 편집기는 원래 것(전역 6개 + 스티커 안 제목 변경, 겹침 확인, 입력하는 동안 등록 풀기)을 그대로 쓴다.
- 알람 알림은 `EppNotifications.post(moduleID: "floaty", identifier: <스티커 id>)`, 누르면 `handleNotification`.
- 저장하지 못한 스티커가 있으면 `shouldQuit()`이 끄기 전에 묻는다.
- 제목 끌기는 `performDrag` 대신 직접 옮긴다(`TitleDragArea.trackDrag`, 자리 계산 `StickyDrag`). `performDrag`는 다른 모니터로 넘어가고
  돌아올 때 마우스와 스티커가 어긋났다(사용자 보고 2026-12-07). 화면 전체 좌표로 잡은 거리를 지키고, 마우스가 있는 화면의 메뉴바 위로만 못 가게 막는다.
- 스티커를 띄울 때(모두 보이기 ⌃⌘H, 새로 만들기, 열기)는 `NSApp.activate`를 부르지 않는다. 부르면 캡처 보관함 같은 다른 Epp 창도 앞으로 나온다
  (사용자 요청 2026-12-22). ⌘H로 Epp를 숨긴 상태면 `unhideKeepingOthersBack`이 다른 창을 맨 뒤로 보낸다. 묻는 창(지우기 확인 등)은 그대로 activate.
- 잠근 스티커는 `EppCrypto(account: "floaty-locked-notes")`로 암호화. 예전 방식("FLTYENC1", 키체인 `com.eddieee.Floaty`)은 읽기만 하고 다음 저장 때 바뀐다.

## Clocky (Modules/Clocky) = 타이머

원본: ../Clocky 0.3.2 (커밋 e1732f4). 바뀐 점:
- `AppDelegate` → `ClockyModule`. 샌드박스 옮기기·받아 둔 dmg 정리·Applications로 옮기라는 안내는 뺐다(Epp에는 해당 없음).
- 메뉴바에 남은 시간은 **보여 줄 것이 있을 때만** 따로 띄운다(타이머가 돌거나 알람이 1시간 안). 없으면 그 항목을 지운다.
- 저장은 `ClockyStorage.defaults`·`folder`(Epp가 준 값). 캘린더 캐시는 `<Epp>/Clocky/Calendars`, 내 소리는 `<Epp>/Clocky/Sounds`.
- 캘린더: Info.plist 설명 문구와 `Resources/Epp.entitlements`(강화 런타임에서 캘린더 읽기)를 본체에 넣었다. 권한 줄은 Epp 일반 → 권한(`.calendar`).
  Mac 캘린더를 켤 때 묻는 흐름(캘린더 탭)은 그대로 둔다.
- 단위 시험은 `Tests/ClockyTests`(Swift Testing). `scripts/test.sh`가 Command Line Tools 경로를 알려 주고 `swift test`로 돌린다.
  옛 GUI 시험(Tests/GUI, gui-test.sh)과 업데이트·샌드박스 시험은 가져오지 않았다.
- **마지막 타이머 하나는 지울 수 없다**(일부러. 화면이 늘 고른 타이머 하나를 보여 준다. `ClockStore.removeTimer`). 하나뿐이면 ✕가 꺼지고 ⌘⌫도 아무 일이 없다.
  사용자가 "삭제가 안 된다"고 물은 적이 있다(2026-12-08). ✕를 「처음으로 되돌리기」로 바꾸는 안을 냈고 답은 없었다.
- 스톱워치(모드 `.stopwatch`): `stopwatchStart`(벽시계)·`stopwatchAccumulated`·`laps`를 저장해 다시 켜도 이어서 잰다. 재는 동안 초마다 깨어나고, 타이머·알람이 없으면 메뉴바에 ⏱ 시간.
- 울리는 캘린더 일정 알림은 `calendarAutoDismissMinutes`(기본 10분, 0 = 끄지 않음) 뒤 저절로 꺼진다(`ClockStore.autoDismissEvents`, 다른 기능의 알람은 해당 없음).
- 영어 사전은 `ClockySettings.swift` 안 `enum Localization`. 시험에서 언어를 바꿀 때는 `EppLanguage.isKorean = false`.

## Grabby (Modules/Grabby) = 캡처

원본: ../Grabby (커밋 ec8f086). 바뀐 점:
- `AppDelegate` → `GrabbyModule`. 메뉴바 아이콘·시작 안내 창(WelcomeWindow)·업데이트·한 번만 실행은 뺐다. 메뉴는 Epp의 "캡처 ▸".
- `AppPresence`(창이 열리면 일반 앱으로 바꾸기)를 뺐다. Dock·앱 메뉴는 Epp의 "Dock에 아이콘 보이기"를 따른다.
- 앱 메뉴(파일: 캡처 창 열기·저장 ⌘S, 윈도우: 최소화 ⌘M 등)는 `mainMenus()`.
- 알림 `Toast`는 `EppToast`를 부르는 얇은 껍데기. 탭 창 제목은 "캡처 보관함".
- 보관함(이미지·표시·목록)과 띄운 캡처는 `CaptureFiles`로 암호화해서 쓰고 읽는다. 끌어다 놓기·Finder에서 보기는 `exportURL`(임시 평문 사본, 켤 때·끌 때 지움).
- 저장은 `GrabbyStorage.defaults`·`folder`. 탭 보관함 `<Epp>/Grabby/Captures`, 띄운 캡처 `<Epp>/Grabby/Pins`.
  `AppSettings.shared`는 처음 쓸 때 GrabbyStorage로 만들고, `GrabbyModule.init`이 Epp가 준 저장소로 바꿔 넣는다.
- 동작 기록(`EventLog`)은 따로 파일을 쓰지 않고 `EppLog.write("캡처", …)`(진단 로그를 켰을 때만).
- 화면 기록 권한이 없을 때 캡처하면 시스템에 묻고 `context.showGettingStarted()`로 캡처 설정(시작하기)을 연다. 권한 줄은 Epp 일반 → 권한.
- 정보 탭의 보관함 크기·캡처 폴더 열기는 저장 탭으로 옮겼다. 점검은 업데이트·AppPresence 묶음을 뺐다.
- **스크롤 캡처**(⇧⌘7, `ScrollCapture.swift`): 화면을 멈추지 않고 영역을 고른다(끌기 또는 창 누르기). 그 영역만 계속 찍어
  `ScrollStitcher`가 줄 지문으로 겹친 만큼(dy)을 찾아 잇는다. 위 고정(제목 줄)은 처음 움직일 때 같은 줄로, 아래 고정은 같은 줄 +
  처음 이을 때 맨 아래에 맞지 않는 띠(macOS 26 창의 둥근 모서리, 45px쯤)로 정한다. 오른쪽 16pt(스크롤 막대)는 비교하지 않는다(이음매에 막대 조각이 남을 수 있다).
  자동으로 내리기는 손쉬운 사용 권한이 있을 때 커서를 가운데로 옮기고 pixel 스크롤 이벤트를 보낸다. 4번 못 이으면 끝(처음부터 못 이으면 직접 내리기로).
  Epp 창(테두리·막대)은 `SCContentFilter(excludingApplications: Epp)`로 찍히지 않는다. 최대 20000px.
- **확대경**(설정 일반 「확대경 보이기」, 기본 켬, `showLoupe`): 영역을 고를 때 마우스 주변 20pt를 8배로(보간 없이) 화면 구석에 보여 준다(`LoupeView`).
  멈춘 화면 이미지에서 잘라 그려 캡처 결과에 찍히지 않는다. 자리는 오른쪽 아래 → 마우스가 60pt 안으로 오면 왼쪽 아래 → 위 구석(`LoupeView.origin`, 점검 있음).
  끌기·손잡이 크기 바꾸기 중에는 고른 크기도, 방향키로 옮기면 움직인 모서리를 보여 준다. 꺼도 C 색 복사는 된다(예전 커서 옆 돋보기를 이것으로 바꿨다).
- 보관함 탭 오른쪽 클릭: 「이 캡처 저장…」(고르지 않은 탭도, 부분 선택과 상관없이 전체. `save(_:)`)·「모두 저장…」(한 장씩 한 폴더에) + 닫기 3개.
- **키체인 창 없이 시험하기**: Epp Dev를 임시 폴더에 복사해 번들 ID·이름을 바꾸고(`com.eddieee.Epp.check`, URL 스킴은 뺀다) `sign-app.sh`로 서명한 뒤
  `--only grabby -captureFolder <폴더>`로 켠다. 폴더에는 평문 `<UUID>.png`와 `index.json`(CaptureItem 배열, 새것부터)을 넣어도 읽는다.
  끝나면 앱·설정(`defaults`)·키체인 항목(서비스 = 그 번들 ID)·`Application Support/<이름>`을 지우고 `lsregister -u`.
- 동영상 녹화는 없다. 사용자가 지금은 필요 없다고 했다(2026-12-11).
- **형광펜은 두 가지**: `.highlight`(H, 끌면 네모)와 `.marker`(G, 펜처럼 긋기. 2026-12-25 추가). 긋기는 굵기 `markerWidths`(10·18·28), ⇧는 45도 단위로 곧게(`markerPoints`),
  한 획 안에서 겹쳐도 진해지지 않는다. 손잡이 없이 옮기기·색·굵기만 바꾼다. 도구가 늘어 보관함 창 최소 폭은 740.
- 끌 때(`GrabbyModule.stop`) `CaptureStore.flush()`는 **보관함 창을 닫은 뒤에** 부른다. 창을 닫으면서 그린 표시를 저장하기 때문이다(먼저 불러서 표시가 사라지던 버그를 0.1.17에서 고침).
- 그린 표시를 누르면 고르고 끌면 옮긴다. 고른 네모·타원·형광펜·모자이크·흐림은 손잡이 8개, 선·화살표는 두 끝으로 크기·모양을 바꾼다(`Annotation.handles`·`reshaped`, Shift로 정사각형·45도). 눈으로 확인: `-debugAnnotations YES`.

## Viewer (Modules/Viewer) = 이미지 보기

새로 만든 기능(원본 앱 없음). ACDSee처럼 왼쪽 폴더 · 위 작은 그림 줄 · 아래 큰 이미지. 같은 폴더 이미지를 ← →로 넘겨 보는 게 주 용도.
- 파일: `ViewerSettings`(즐겨찾기·바탕·폴더별 정렬·마지막 폴더/파일), `ImageFiles`(목록·작은 그림·EXIF 정보·별표), `ImageStage`(AppKit 확대·비교),
  `ViewerModel`(넘기기·미리 읽기 5장·휴지통 되돌리기·슬라이드쇼), `ViewerWindow`(창·키·SwiftUI 화면), `ViewerModule`.
- 키: ← → 이미지, ↑ ↓ 폴더, Space 크게 보기, + - 0 9 확대, R/⇧R 돌리기, S 별표, I 정보, C 비교, P 슬라이드쇼, E 캡처로 표시, T 화면에 띄우기,
  ⌘C 복사, ⌘⌫ 휴지통, ⌘R Finder, Return 기본 앱. **글자 키는 키 자리(keyCode)로 읽는다**(한글 입력 중이면 I가 "ㅑ"로 와서 안 먹었다. `keyName`).
- 별표는 Finder 태그 "Epp ★"(파일에 붙어서 다른 앱에서도 보인다). 휴지통은 `NSWorkspace.recycle`, 알림의 되돌리기로 제자리.
- 다른 기능 잇기: `.annotateImage`·`.pinImage` → 캡처(보관함에 넣기·화면에 띄우기). Finder "다음으로 열기"·Dock에 끌어 놓기 → `.openImage`(Info.plist `CFBundleDocumentTypes`, Alternate).
- 즐겨찾기 기본에 캡처 보관함은 넣지 않았다(암호화돼 있어 이미지로 못 읽는다).
- Finder로 열기는 **quarantine 표시가 붙은 파일**(미리보기가 저장한 것 0082, 받은 것)이면 macOS가 막는다("Not Opened", syspolicyd `temporarySigning type=3`). dmg로 설치해 Gatekeeper 평가를 받은 Epp만 그렇고 build의 Epp Dev는 안 막혀 여기서는 재현이 안 된다. 공증 없이는 못 고친다. 설정 일반 "Finder에서 열리지 않을 때"에 안내하고 창 안 ⌘O로 열게 한다.
  설정 "Finder에서도 열리게 표시 지우기"(`clearQuarantine`, 기본 끔)를 켜면 늘 있는 곳·즐겨찾기·연 적 있는 폴더(`openedFolders`, 최근 50개)의
  **바로 안 이미지 파일만** 표시를 지운다(폴더를 열 때 + 1분마다, `ImageFiles.clearQuarantine`). 하위 폴더·이미지 아닌 파일·링크는 건드리지 않는다.
- 시험: `-debugViewerFolder <폴더>`로 그 폴더를 열고 켠다.
- 아이콘만 있는 버튼에는 `.accessibilityLabel`을 준다. 안 주면 영어 기본 이름이나 아이콘 이름("rectangle.split.2x1")으로 읽힌다.

## Scroll (Modules/Scroll) = 스크롤

새로 만든 기능(원본 앱 없음). macOS의 "자연스러운 스크롤"은 마우스·트랙패드에 한꺼번에 걸려서, 스크롤 신호를 중간에서 바꿔 따로 정하게 한다.
- `ScrollTap`: `CGEvent.tapCreate(.cgSessionEventTap, .headInsertEventTap, .defaultTap)`로 scrollWheel만 받는다. 손쉬운 사용 권한이 없으면 만들어지지 않아 3초마다 다시 해 본다.
  macOS가 처리기를 끄면(`tapDisabledByTimeout`) 바로 다시 켠다. **Epp 자신이 보낸 스크롤(`eventSourceUnixProcessID` = 자기 pid, 스크롤 캡처의 자동 내리기)은 건드리지 않는다.**
- 종류: `scrollWheelEventIsContinuous == 0`이면 마우스 휠, 아니면 트랙패드·매직 마우스(매끄러운 마우스·Logi Options+ 휠도 여기로 갈 수 있다).
- `ScrollRewriter.rewrite`(순수 함수, 점검 있음): 원하는 방향(Mac식/Windows식)이 macOS 설정(`com.apple.swipescrolldirection`, 없으면 켬)과 다르면 line·fixed·point 값을 모두 뒤집는다.
  휠 줄 수(0 = macOS 그대로, 1~10)를 정하면 한 칸을 그 줄 수로 고정한다(1줄 = 10점, macOS가 줄 단위 신호를 만들 때 쓰는 값).
- 기본: 휠 Windows식 · macOS 그대로, 트랙패드 Mac식. 메뉴 "스크롤 ▸"에 둘의 Windows식 켬/끔과 「휠 한 칸에 ▸」(macOS 그대로·1~10줄, 설정과 같은 값).
- 시험: 실제 휠 없이 다른 프로세스에서 줄·픽셀 스크롤을 보내고 듣기만 하는 탭(`.cgAnnotatedSessionEventTap`)으로 바뀐 값을 본다. `epp://scroll/settings`(또는 `-debugURL`)로 설정을 연다.

## Snap (Modules/Snap) = 창 정리

새로 만든 기능(원본 앱 없음). 단축키로 앞에 있는 앱의 창(AX `kAXFocusedWindowAttribute`)을 옮긴다. 손쉬운 사용 권한 필요.
- 기본 단축키(사용자가 정함): ⌥⌘← →는 왼쪽·오른쪽 반, **같은 키를 계속 누르면 ½ → ⅓ → ⅔ → ½**(`SnapLayout.halfCycle`, 설정으로 끌 수 있음).
  ⌃⌥⌘← →는 이전·다음 화면(화면 안 비율 그대로 옮김, 끝에서 반대쪽 끝으로). ⌃⌥D F G는 왼쪽·가운데·오른쪽 ⅓. 모두 단축키 탭에서 바꾼다.
  ⌥⌘← →는 브라우저·편집기의 탭 넘기기와 겹친다(Epp가 먼저 받는다).
- 자리 계산은 `SnapLayout`(순수 함수, 점검 있음). 좌표는 주 화면 왼쪽 위 원점(AX와 같음), 영역은 `visibleFrame`(메뉴바·Dock 뺌).
  이미 그 자리인지는 위쪽·한쪽 끝 4pt, 폭 20pt까지 봐준다(터미널은 글자 칸에 맞춰 폭을 줄인다).
- 옮기기: 크기 → 자리 → 크기. Chrome 등은 `AXEnhancedUserInterface`를 옮기는 동안만 끈다(켜져 있으면 천천히 움직인다).
- 단축키 저장은 `[동작: KeyCombo?]`(키 없음 = 기본값, nil = 지움). 주소로는 창을 옮기지 않는다(`epp://snap/settings`만).
- 시험: TextEdit 창을 앞에 두고 CGEvent로 키를 보낸다. **방향키는 `.maskNumericPad`·`.maskSecondaryFn`을 같이 줘야** 실제 키보드와 같다. 앞 앱이 바뀌면 다른 창이 옮겨진다.

## 화면 규칙 (모든 기능이 같게)

- **기능 이름은 하는 일로**: 화면에는 앱 이름(Keepy, Peeky) 대신 기능 이름을 쓴다. `EppModuleInfo`의 `nameKo`/`nameEn`.
  클립보드(Keepy) · 메뉴바(Peeky) · 타이머(Clocky) · 스티커(Floaty) · 캡처(Grabby) · 이미지 보기(Viewer) · 스크롤(Scroll) · 창 정리(Snap).
  코드 폴더·클래스·id·`storageName`(데이터 폴더, 로그 이름)은 옛 이름 그대로 둔다(바꾸면 저장한 설정과 데이터를 못 찾는다).
  화면 문구에 앱 이름을 쓰지 않는다. 기능이 아니라 앱 전체를 말할 때는 "Epp".
- **권한은 Epp 한 곳에서**: Mac은 권한을 Epp 앱 하나에 준다. 기능은 `static var permissionNeeds`로 무엇을 왜 쓰는지만 알리고,
  Epp 설정 → 일반 → **권한**이 켜진 기능의 필요를 모아 한 줄씩 보여 준다(`EppPermissions.shared`). 기능 설정에는 권한 칸을 두지 않는다.
  시작하기 단계의 권한 줄에는 "권한 열기" 버튼(`context.openPermissions`)을 단다.

본체가 틀을 그리고, 기능은 내용만 넘긴다. 기능이 자기 설정 창·시작 안내 창을 따로 만들지 않는다.

- **기능마다 따로 두지 않는 것 (Epp 일반에 한 번만)**: 로그인 시 실행, Dock, 언어, 권한, 진단 로그(`EppLog`, `~/Library/Logs/<Epp 이름>.log`),
  데이터 폴더(Finder에서 보기), 업데이트, 정보.
  **단축키는 기능마다 자기 단축키 탭에서만** 본다(사용자가 정했다. 일반에 모아 보이지 않는다). 기능은 `globalShortcuts()`로 알리기만 하고,
  켠 다른 기능과 같은 키면 본체가 그 기능의 단축키 탭 위에 경고를 띄운다(`EppSettingsPage`의 `shortcutClashes`).
  기능 설정에는 그 기능에만 뜻이 있는 것만 둔다.
- **로그**: `EppLog.write("<기능 이름>", …)`(진단 로그를 켰을 때만), 오류는 `EppLog.error`(시스템 로그에도). 개인 내용(복사한 글 등)은 적지 않는다.
- **단축키 탭**: 첫 섹션 "전역 단축키"(키 하나를 고르는 건 `EppShortcutRow`, footer는 `EppShortcutText.footer`), 그다음 "<창> 안에서" 키 목록.
- **설정**: `settingsTabs()`가 `[EppSettingsTab]`을 돌려준다. 본체가 `EppSettingsPage`로 그린다:
  머리(아이콘·이름·설명) → 시작하기 상자 → 위쪽 탭 → 고른 탭의 `Form`(`.grouped`).
  - 탭 순서: **일반**(id `general`) · (기능 고유 탭) · **단축키**(id `shortcuts`). 단축키가 없으면 단축키 탭을 빼도 된다.
  - 로그인 시 실행, 언어, Dock, 업데이트, 정보는 본체 일반 쪽에만 둔다.
  - 탭마다 `keywords`에 그 탭의 설정 이름(`L("…")` 그대로)을 넣는다. 설정 창 왼쪽 위 **설정 검색**이 이걸로 찾는다.
  - 창 도구 막대(`.searchable(placement: .toolbar)`)를 쓰지 않는다. 다른 쪽까지 모양이 바뀐다. 목록을 거르는 검색은 그 목록 바로 위에 둔다.
- **시작하기**: `makeGettingStarted()`가 `EppStepList`(3단계 안팎 + 짧은 footer)를 돌려준다. 끝낸 단계는 체크로 바뀐다.
  처음 켤 때 본체가 그 기능 설정을 연다. 닫으면 숨고, 메뉴 "시작 안내"(본체가 붙임)나 `context.showGettingStarted()`로 다시 연다.
- **Epp 아이콘 더블클릭 = 설정**: 메뉴가 열린 직후(더블클릭 간격 안) 아이콘을 다시 눌러 메뉴가 닫히면 설정을 연다(`menuDidClose`). 한 번 누르면 메뉴 그대로.
- **메뉴바 아이콘을 늘리지 않는다**: 짧은 상태(타이머 남은 시간 등)는 `context.setStatusText(_:)`로 Epp 아이콘 옆에 붙인다.
  따로 항목이 꼭 필요하면 설정으로 고르게 한다(타이머의 "Epp 아이콘과 따로 보이기", 기본 끔). 시험: `-debugStatusText "⏰04:59"`.
- **처음 켤 때**: 켠 기능이 없으면 일반 맨 위에 환영 문구. 일반 목록에서 켜면 쪽이 넘어가지 않고 그 줄에 "설정 열기"가 생긴다.
- **빠른 검색**: 기능은 `search(_ query: EppSearchQuery) -> [EppSearchResult]`로 맞는 내용을 최근 것부터 돌려준다(잠근 것·비밀은 빼고).
  본체 `QuickSearch`(⌃⌥E, 일반 → 빠른 검색)가 기능마다 6개씩 모아 보여 준다. 창은 앞의 앱을 그대로 두는 패널. 시험: `-debugQuickSearch "말"`.
- **빠른 검색 명령**: 기능은 `commands(_ query:)`로 바로 실행할 것을 돌려준다(맨 위 "실행" 칸). `query.matchesCommand("이름", …)`, 시간은 `query.duration`.
- **기능 잇기**: `context.send(EppRequest)`로 다른 기능에 부탁하고 `handle(request:)`로 받는다(예: `.makeSticky(text:)` → 스티커).
  받을 기능이 꺼져 있으면 본체가 그 기능 설정(켜기 버튼)을 연다.
- **설정 옮기기**: `SettingsBackup`이 본체·기능 UserDefaults를 `.eppsettings`(plist)로 내보내고 가져온다. `NS…`·업데이트 시각 같은 키는 뺀다.
- **창**: 관리·목록 창(스티커 관리, 타이머 목록, 캡처 보관함, Epp 설정)은 `EppWindows.prepare(창, autosaveName:)`로 같은 모양·동작
  (닫기·최소화·크기 조절, 지금 데스크톱에 열기, 자리 기억 `Epp.<이름>`, Epp를 쓰는 동안 스티커 위에 뜸). 열 때는 `EppWindows.show`.
  창 제목과 여는 메뉴 이름을 같게: "<기능> <무엇>"(스티커 관리…, 타이머 목록…, 캡처 보관함…).
- **테마**: Epp 하나(설정 → 일반 → 테마, `EppAppTheme` → `NSApp.appearance`). 기능마다 테마 설정·창별 appearance를 두지 않는다.
- **단축키 입력**: 키 하나를 고르는 칸은 모두 `EppShortcutRow`(같은 기능 안 겹침은 `validate`로). 입력하는 동안 `HotKey.pauseAll()`로
  모든 전역 단축키를 잠시 풀어서 지금 쓰는 키를 눌러도 입력칸이 받는다. 기능이 "입력 중" 표시를 따로 두지 않는다.
- **짧은 알림**: `EppToast.show(글, symbol:/image:, action:, place:)` 하나만 쓴다(모양·위치·시간이 같게). 기능이 따로 토스트 창을 만들지 않는다.
- **알람**: 울릴 시각이 있는 기능은 `EppAlertBoard.shared.publish`로 올린다. 타이머가 켜져 있으면 타이머가 타이머 알람과 똑같이 울리고
  (`hasRinger`), 알린 기능은 자기 소리·알림을 내지 않는다. 끄기·다시 울림은 양쪽에 전해진다(`ringerDid`/`sourceDismissed`).
  타이머가 꺼져 있으면 알린 기능이 스스로 울린다. 알람 id는 시각이 바뀌면 새로(`<기능>|<id>|<초>`).
- **메뉴**: `fillMenu`에는 주 동작(열기) → 고유 항목만. 본체가 끝에 "시작 안내", "<이름> 설정…"을 붙인다.
- **앱 메뉴**(화면 맨 위 왼쪽): 기능은 `mainMenus()`로 `EppMainMenu(.file/.edit/.format/.window, 메뉴)`만 넘긴다.
  본체가 Epp · 파일 · 편집 · 서식 · 윈도우 순서로 합치고, 같은 동작·같은 키는 한 번만 넣는다. `NSApp.mainMenu`를 직접 바꾸지 않는다.
- **알림**: `EppNotifications.post`로 보내고 `handleNotification(identifier:)`로 받는다. 알림 센터 처리기는 본체 하나다.
  알림을 쓰면 `permissionNeeds`에 `.notifications`를 넣는다.
- **끝내기 전 확인**: 저장하지 못한 내용이 있으면 `shouldQuit()`에서 묻는다. `stop()`에서는 저장하고 창·타이머·관찰을 모두 거둔다.

## 남은 일

- [x] 0.1.9 릴리스(2026-12-06, 이 가상 머신에서 처음 냄): 창 정리, 접근성 이름. dmg·.sig SHA-256이 GitHub 릴리스와 같음, 인증서 서명 확인함.
- [x] 0.1.10 릴리스(2026-12-07): 스티커를 다른 모니터로 끌 때 어긋나던 것 고침. dmg·.sig SHA-256이 GitHub 릴리스와 같음, 인증서 서명 확인함.
- [x] 0.1.11 릴리스(2026-12-08): macOS 27 메뉴바 숨기기(MenuBarClientCore). dmg·.sig SHA-256이 GitHub 릴리스와 같음, 인증서 서명 확인함.
- [x] 0.1.12 릴리스(2026-12-11): 클립보드 여러 개 붙여 넣기. 26.5 SDK로 냄. dmg·.sig SHA-256이 GitHub 릴리스와 같음, 인증서 서명 확인함.
- [x] 0.1.13 릴리스(2026-12-11): 캡처 확대경. 자체 점검·타이머 단위 시험(48개) 통과. dmg·.sig SHA-256이 GitHub 릴리스와 같음, 인증서 서명 확인함.
- [x] 0.1.14 릴리스(2026-12-12): 스크롤 메뉴 「휠 한 칸에 ▸」. 자체 점검·타이머 단위 시험(48개) 통과. dmg·.sig SHA-256이 GitHub 릴리스와 같음, 인증서 서명 확인함.
- [x] 0.1.15 릴리스(2026-12-22): 스티커를 띄울 때 스티커만 나오게. 자체 점검·타이머 단위 시험(48개) 통과. dmg·.sig SHA-256이 GitHub 릴리스와 같음, 인증서 서명 확인함.
  캡처 보관함 창은 Epp Dev 사본의 번들 ID·이름을 바꿔(`com.eddieee.Epp.check`) 키체인 창 없이 확인하고 지웠다.
- [x] 0.1.16 릴리스(2026-12-24): 캡처 보관함 탭 오른쪽 클릭 저장. 자체 점검·타이머 단위 시험(48개) 통과. dmg·.sig SHA-256이 GitHub 릴리스와 같음, 인증서 서명 확인함.
- [x] 0.1.17 릴리스(2026-12-25): 캡처 형광펜 긋기(G), 끌 때 그린 표시가 사라지던 버그. 자체 점검·타이머 단위 시험(48개) 통과. dmg·.sig SHA-256이 GitHub 릴리스와 같음, 인증서 서명 확인함.
- [x] Swift 6.4 빌드·시험(2026-12-11): 스크립트가 SDK를 스스로 고르고, 타이머 단위 시험이 다시 돈다(48개 통과). test.sh는 시험이 실패하면 멈춘다.
  2026-12-12 다시 확인(macOS 27.2.1, CLT Swift 6.4.2): test.sh 통과(48개), `EPP_DEBUG=1 ./scripts/build-app.sh` 통과, 둘 다 MacOSX26.5를 고름.
  세 앱의 SDK 고르기는 공통 파일로 두지 않음(이유는 `../mac-app/CLAUDE.md` "알아 둘 것"). **빌드는 한 번에 하나만** — 같은 `build/`를 두 세션이 동시에 쓰면 한쪽이 실패한다.
- [x] 캡처: 영역 캡처(끌기)·띄운 캡처·그리기 (2026-12-06 확인함: ⇧⌘1 → 끌어서 영역 → 그 자리 도구 막대 → 완료로 보관함 탭,
  띄운 캡처 끌어 옮기기, 네모 그리기·눌러서 고르기(손잡이 8개)·옮기기·손잡이로 크기 바꾸기. 그 전에: 전체 화면 캡처, EPPENC1 암호화 저장, Finder 사본, 삭제 확인)
  시험 방법: 뒤에서 조작하는 도구로는 끌기가 안 돼서 CGEvent로 마우스를 보냈다. 앱이 앞으로 오는 사이 보낸 신호는 사라지니 먼저 activate.
- [ ] 이미지 보기: 실제 사진 폴더(데스크톱 등 접근 묻기), Finder "다음으로 열기"
  (2026-12-06 확인함: 폴더 열기, ← → 넘기기, 슬라이드쇼, 버튼 접근성 이름, E → 캡처 보관함에 열림, T → 화면에 띄움)
- [x] 타이머: 캘린더 (2026-12-06 확인함: Epp Dev에 이미 허용돼 있어 묻는 창 없이 Mac 캘린더 목록이 바로 나옴.
  1분 타이머 울림, "끄기"(접근성 버튼)로 끄기, Epp 아이콘 옆 남은 시간 "4:43", 다시 켜도 이어서 셈)
- [ ] 스티커: 알람 알림을 눌러 그 스티커가 열리는지(사용자가 직접. 알림 센터는 자동 조작이 막혀 있다)
  (2026-12-06 확인함: 타이머를 끈 채 알람 시각이 되면 스티커가 "알람 확인" 버튼과 함께 울리고, 누르면 알람이 지워짐.
  Epp Dev는 알림 권한을 물은 적이 없어 알림은 안 뜸 — 알람을 화면에서 걸 때 물음. 앱 메뉴 합치기, 새로 만들기·복제·굵게)
- [ ] 스크롤: 실제 마우스 휠·트랙패드로 방향·줄 수 확인(로지텍 등 매끄러운 휠이 휠로 잡히는지)
- [ ] 스티커: 모니터 두 대에서 제목을 잡고 넘어갔다 돌아와도 마우스와 같이 움직이는지(이 Mac은 화면 하나라 한 화면 안에서 잡은 거리가 그대로인 것과 메뉴바에서 멈추는 것까지 봄)
- [ ] 창 정리: 모니터 두 대에서 다음·이전 화면으로 넘기기 확인(이 Mac은 화면 하나라 "화면이 하나예요" 알림까지만 봄)
- [ ] Peeky를 실제로 켜서 확인: 그룹 아이콘, 끄고 켤 때 아이콘이 깨끗이 사라지는지
  (2026-12-07 확인함, macOS 27.2.1·Epp Dev를 /Applications에서: 「숨기기」한 아이콘 숨김, ‹ ›로 펼치기·접기, Epp 아이콘은 남음)
- [ ] 캡처 확대경: 맨 아래 안내 글(「C 색 복사 · F 전체 화면 · ? 도움말」)이 안 잘리는지 화면에서 보기(줄인 뒤로 못 봄)
- [x] 다른 Mac에서 써 보기: 인증서를 믿게 하지 않은 Mac에서도 dmg로 설치해 권한(손쉬운 사용·화면 기록)이 잘 먹었다(2026-11-25).
- [x] 첫 릴리스 v0.1.0(2026-11-25): 저장소 공개, GitHub 릴리스, dmg SHA-256 확인함. 다음 버전부터 앱 안 자동 업데이트가 동작한다.
- [x] 옛 단독 앱 정리(2026-12-06): GitHub 저장소 mac-app-clocky·keepy·peeky·grabby·floaty와 Floaty-dev를 사용자 확인 뒤 지웠다.
  이 Mac(가상 머신)에는 옛 앱·코드 폴더·데이터가 없었다.
  앞으로는 Epp 하나로 관리한다. 옛 앱 데이터 가져오기는 만들지 않는다(사용자 혼자 쓰므로 필요 없다고 했다. 2026-11-23).
- [x] `../mac-app/scripts/sync-shared.sh`가 Epp에도 AppUpdater를 복사하게 하기(2026-11-26. `../mac-app/scripts/sync-shared.sh Epp`)
