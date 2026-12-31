#!/bin/bash
# RIZZ Notch 맥 설치. 다시 실행하면 최신 버전으로 바뀌고, 노치의 업데이트 버튼도 이 파일을 쓴다
# 관리자 암호를 쓰지 않고, 보안 설정을 바꾸지 않는다
set -euo pipefail

VERSION="0.19.1"
SHA="9e47f87a07e0eaeb78974b11f07f476239506c9eea64b325692f66897f58f982"
FROM="${RIZZ_BASE:-https://github.com/glowup-rizz-tools/rizz-notch/releases/download/v0.19.1}"
NAME="RIZZ Notch"
ID="com.glowuprizz.notch.mac"
WORK=""
APP=""
STOPPED=""
PREVIOUS=""

# 노치의 업데이트 버튼이 진행 막대와 실패한 이유를 보여 줄 수 있게 적어 둔다
progress() { if [ -n "${RIZZ_PROGRESS:-}" ]; then echo "$1" > "$RIZZ_PROGRESS" || true; fi; }

fail() {
  echo "설치 실패: $1" >&2
  progress "실패 $1"
  # 켜져 있던 앱을 끈 뒤에 실패했으면 다시 켠다
  if [ -n "$STOPPED" ] && [ -d "$APP" ]; then open_app || true; fi
  exit 1
}

# 켜져 있는 노치를 끄고, 정말 꺼질 때까지 기다린다.
# -a가 없으면 pkill은 자기를 실행한 앱을 건너뛴다. 업데이트 버튼으로 돌 때는 그게 바로 꺼야 할 노치다
stop_app() {
  pkill -a -x "$NAME" 2>/dev/null || return 0
  STOPPED=1
  for _ in $(seq 1 25); do pgrep -a -x "$NAME" >/dev/null 2>&1 || return 0; sleep 0.2; done
  pkill -9 -a -x "$NAME" 2>/dev/null || true
  sleep 1
}

# 방금 끈 앱은 맥이 바로 다시 켜 주지 않을 때가 있다
open_app() { for _ in 1 2 3 4 5; do
  if [ -n "$PREVIOUS" ]; then open "$APP" --args --rizz-previous-version "$PREVIOUS" && return 0
  else open "$APP" && return 0; fi
  sleep 1
  done; return 1; }

# 받는 도중 끊긴 스크립트가 반만 실행되지 않게 전부 main 안에 둔다
main() {
  [ "$(uname -s)" = Darwin ] || fail "맥에서만 쓸 수 있어요"
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "macOS 14 이상이 필요해요. 맥을 업데이트해 주세요"

  # Aside 안에서는 HOME이 다른 폴더라 계정의 실제 홈을 쓴다
  local home dest got new
  home="$(id -P | cut -d: -f9)"
  dest="${RIZZ_DEST:-/Applications}"
  if [ ! -w "$dest" ]; then
    dest="$home/Applications"
    mkdir -p "$dest" 2>/dev/null || true
  fi
  [ -w "$dest" ] || fail "앱 폴더에 쓸 수 없어요. Aside 작업 권한을 '모두 허용'으로 바꾸고 다시 해 주세요"
  APP="$dest/$NAME.app"

  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  echo "$NAME $VERSION 받는 중"
  progress 10
  curl -fsSL --retry 3 "$FROM/RIZZ-Notch-Mac-$VERSION.zip" -o "$WORK/app.zip" || fail "파일을 받지 못했어요. 인터넷을 확인해 주세요"
  got="$(/usr/bin/openssl dgst -sha256 "$WORK/app.zip" | awk '{print $NF}')"
  # 확인 프로그램이 실패해 빈 값이 나온 경우도 걸러 낸다
  [ "${#got}" -eq 64 ] && [ "$got" = "$SHA" ] || fail "받은 파일이 원본과 달라요. 다시 해 주세요"

  progress 60
  ditto -x -k "$WORK/app.zip" "$WORK/new"
  new="$WORK/new/$NAME.app"
  codesign --verify --strict "$new" 2>/dev/null || fail "앱 파일이 손상됐어요"
  [ "$(plutil -extract CFBundleIdentifier raw "$new/Contents/Info.plist")" = "$ID" ] || fail "다른 앱이 들어 있어요"

  # 기존 앱에 버전 기록이 없던 첫 패치노트 배포도 구분한다.
  if [ -f "$APP/Contents/Info.plist" ]; then
    PREVIOUS="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist" 2>/dev/null || true)"
  fi
  progress 90
  sleep 0.6 # 막대가 다 찬 것을 보고 꺼지게 한다
  if [ -z "${RIZZ_TEST:-}" ]; then stop_app; fi
  if [ -e "$APP" ]; then mv "$APP" "$WORK/old" || fail "이전 앱을 바꾸지 못했어요"; fi
  if ! ditto "$new" "$APP"; then
    rm -rf "$APP"
    if [ -e "$WORK/old" ]; then mv "$WORK/old" "$APP"; fi
    fail "앱을 복사하지 못했어요. 이전 앱은 그대로 두었어요"
  fi

  # 맥이 예전 아이콘을 기억하고 있지 않게 새로 등록한다
  touch "$APP"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" 2>/dev/null || true

  echo "설치 완료: $NAME $VERSION ($APP)"
  [ -n "${RIZZ_TEST:-}" ] || open_app || fail "설치는 됐지만 켜지 못했어요. 응용 프로그램에서 $NAME를 열어 주세요"
}
main
