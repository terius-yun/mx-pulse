<p align="center"><img src="assets/icon.png" width="128" alt="MX Pulse 아이콘"></p>

# MX Pulse

[English](README.md) · **한국어**

macOS 알림이 오면 Logitech MX Master 4의 햅틱 모터를 울려 주는 메뉴 막대 앱입니다. 앱마다 다른 진동 패턴을 정할 수 있어서, 소리를 꺼 두고도 어느 앱의 알림인지 손으로 알 수 있습니다.

![패턴 편집 화면: 위에는 마우스의 파형, 아래에는 만들고 있는 패턴](assets/editor.ko.png)

Logitech과 관계없는 개인 프로젝트입니다. MX Master는 Logitech의 상표입니다.

## 할 수 있는 것

- 알림이 오면 마우스가 울립니다. 집중 모드로 가려진 알림도 울리게 할 수 있습니다.
- 앱마다 패턴을 따로 정하거나 진동을 끌 수 있습니다. 알림을 보낸 앱은 목록에 자동으로 올라옵니다.
- 마우스에 들어 있는 파형 16개를 하나씩 눌러 느껴 보고, 이어 붙여 패턴을 만듭니다. 개수 제한은 없습니다.
- 같은 앱에서 알림이 몰려와도 정한 간격(기본 10초)에 한 번만 울립니다.

![앱별 설정: 앱마다 고른 패턴, 기본 패턴, 또는 진동 끔](assets/apps.ko.png)

## 필요한 것

- macOS 15 이상
- MX Master 4 (블루투스로 직접 연결한 상태에서만 시험했습니다)
- 관리자 계정 (알림 감지에 `log stream`을 씁니다)

## 설치

**[MXPulse.dmg 내려받기](https://github.com/terius-yun/mx-pulse/releases/latest/download/MXPulse.dmg)** (애플 실리콘, 인텔 공용)

1. DMG를 열고 MX Pulse를 Applications로 끌어 옮깁니다.
2. MX Pulse를 엽니다. 처음에는 macOS가 실행을 막습니다. Apple 개발자 인증서로 서명하지 않은 앱이기 때문입니다.
3. 시스템 설정 > 개인정보 보호 및 보안으로 가서 아래쪽의 "MX Pulse이(가) 차단되었습니다" 옆 **그래도 열기**를 누릅니다. 한 번만 하면 됩니다.

서명되지 않은 파일을 받기 꺼려지면 직접 빌드할 수 있습니다. Xcode가 설치돼 있어야 합니다.

```sh
git clone https://github.com/terius-yun/mx-pulse.git
cd mx-pulse
scripts/build-app.sh        # build/MXPulse.app
scripts/build-dmg.sh        # build/MXPulse.dmg (선택)
open build/MXPulse.app
```

처음 실행하면 **입력 모니터링** 권한을 요청합니다. 시스템 설정 > 개인정보 보호 및 보안 > 입력 모니터링에서 MX Pulse를 켜면, 앱을 다시 열지 않아도 몇 초 안에 마우스에 연결됩니다.

## 왜 입력 모니터링 권한이 필요한가

진동 명령은 마우스의 HID 장치를 열어서 보냅니다(HID++ 2.0, 기능 `0x19B0`). macOS는 마우스나 키보드 장치를 여는 모든 앱에 이 권한을 요구합니다. 앱은 MX Master 4만 열고, 진동 명령의 응답이 아닌 입력은 읽자마자 버립니다. 키보드는 열지 않습니다. 코드는 `Sources/MXPulseCore/HIDHapticDevice.swift`에서 확인할 수 있습니다.

## 알려진 한계

- **알림 감지는 시스템 로그의 문구에 의존합니다.** 알림 센터가 남기는 로그 한 줄을 읽는데, 공개된 인터페이스가 아니어서 macOS가 바뀌면 깨질 수 있습니다. macOS 27.2에서 확인했습니다. 메뉴의 "알림 감지 점검"으로 지금 동작하는지 확인할 수 있습니다. 이 점검은 스크립트 편집기의 알림을 쓰므로, 스크립트 편집기의 알림이 꺼져 있으면 실패합니다.
- 알림의 제목과 내용은 알 수 없습니다. 규칙은 앱 단위로만 정합니다.
- 마우스는 내장 파형만 재생합니다. 세기와 길이는 바꿀 수 없습니다.
- 파형이 울리는 중에 보낸 다음 파형은 마우스가 무시합니다. 그래서 파형 사이에는 앞 파형의 길이만큼 간격이 자동으로 들어갑니다.
- 명령이 가끔 0.5초쯤 늦게 닿습니다. 파형이 빠지지는 않지만 리듬이 그만큼 밀립니다.
- Logi Bolt 수신기, 다른 펌웨어, 다른 햅틱 마우스는 시험하지 않았습니다.
- 앱이 맨 앞에 있어 배너가 뜨지 않는 알림이 어떻게 처리되는지는 확인하지 못했습니다.
- Windows는 아직 지원하지 않습니다.

앱 화면은 한국어와 영어를 지원합니다. 설정 > 일반에서 바꿀 수 있습니다.

## 개발

Xcode 프로젝트 없이 Swift 패키지로만 돼 있습니다.

```sh
scripts/test.sh                                   # 테스트
swift run MXPulseProbe state                      # 마우스 상태 보기
swift run MXPulseProbe wave 14                    # 파형 하나 울리기
swift run MXPulseProbe pattern 0:280,0:0          # 파형:다음까지(ms) 를 쉼표로 이어 재생
swift run MXPulseProbe watch                      # 감지되는 알림 보기
swift run MXPulseProbe measure                    # 파형별 길이 재기
scripts/make-screenshots.sh                       # assets/ 의 그림 다시 그리기
```

| 폴더 | 내용 |
|---|---|
| `Sources/MXPulseModel` | 파형 목록, 패턴, 설정 파일. 운영체제에 묶이지 않습니다. |
| `Sources/MXPulseCore` | 마우스 통신(HID++), 알림 감지, 패턴 재생, 몰림 방지 |
| `Sources/MXPulse` | 메뉴 막대 앱과 설정 창 (SwiftUI) |
| `Sources/MXPulseProbe` | 확인용 명령줄 도구 |

설정은 `~/Library/Application Support/MXPulse/settings.json`에 저장됩니다.

표준 HID 햅틱 리포트(`0x3C`/`0x3D`)는 일부러 쓰지 않습니다. macOS에서 블루투스로 `0x3D`를 쓰면 마우스 연결이 끊깁니다.

## 라이선스

MIT. `LICENSE` 참고.
