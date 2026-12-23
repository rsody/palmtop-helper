# Palmtop VNC helper for Mac

The Mac side of [Palmtop VNC](https://palmtop.sody.co.kr), the app that uses a Mac from a phone or
tablet on a screen shaped like the device. The app connects to the Screen Sharing built into macOS;
this helper adds the phone-shaped screen, rotation, and typing in Korean, Japanese and Chinese.

## Install

Download [PalmtopHelper.dmg](https://github.com/rsody/palmtop-helper/releases/latest/download/PalmtopHelper.dmg),
open it, double-click **Palmtop Helper** and choose **Install**. The app is signed and notarized.

Or, in Terminal on the Mac:

```sh
curl -fsSL https://raw.githubusercontent.com/rsody/palmtop-helper/main/install.sh | sh
```

Either way it installs into `~/.palmtop` for the current user only, asks for no administrator
password, and starts at login. macOS 13 or later.

Also turn on **System Settings › General › Sharing › Screen Sharing**.

## Remove

Open Palmtop Helper again and choose **Remove**, or in Terminal:

```sh
sh ~/.palmtop/uninstall.sh
```

## What it does

- Makes a virtual display in the shape the app asks for (2x), and removes it when it is not needed.
  A MacBook with the lid shut keeps it ready. On a Mac whose own screen is on, that screen takes
  the phone's shape while the app is connected and goes back afterwards. Create the empty file
  `~/.palmtop/nomirror` to turn this off.
- Listens on TCP 5999 for the app. It answers this Mac, private network addresses (home or office
  LAN, 100.64.0.0/10 such as Tailscale, link-local) and addresses listed one per line in
  `~/.palmtop/allow`. Clipboard text is accepted only from a device that is connected to Screen
  Sharing at that moment.
- Sends nothing anywhere. Logs stay in `~/.palmtop`.

`src/` holds the source of everything in the release archive.

## 한국어

[PalmtopHelper.dmg](https://github.com/rsody/palmtop-helper/releases/latest/download/PalmtopHelper.dmg)
를 받아 열고 **Palmtop Helper** 를 더블클릭한 다음 ‘설치’를 누르면 됩니다. 관리자 암호는 묻지 않고
내 계정 폴더(`~/.palmtop`)에만 설치됩니다. 지울 때는 같은 앱을 다시 열어 ‘지우기’를 누릅니다.
터미널을 쓰려면 위의 설치 명령 한 줄을 붙여 넣어도 됩니다.

문의: contact@hawayoo.com
