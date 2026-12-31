#!/usr/bin/env bash
# 안내 페이지와 nginx 설정이 정해진 응답을 주는지 확인합니다. 하나라도 틀리면 1로 끝납니다.
#   운영 주소:      ./verify.sh
#   로컬 컨테이너:  ./verify.sh 127.0.0.1 <https 포트> <http 포트>
set -u

HOST=velog-dashboard.kro.kr
SITE=https://$HOST
DIR=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

CURL=(curl -sS --http1.1 --max-time 10)
if [ $# -eq 3 ]; then
  # 로컬에서는 주소와 Host 를 운영과 똑같이 두고 접속할 곳만 바꿉니다. 자체 서명 인증서라 -k 가 필요합니다.
  CURL+=(-k --connect-to "$HOST:443:$1:$2" --connect-to "$HOST:80:$1:$3")
elif [ $# -ne 0 ]; then
  echo "사용법: $0 [주소 https포트 http포트]" >&2
  exit 2
fi

FAILED=0
report() { # 결과(0이면 통과) 설명
  if [ "$1" -eq 0 ]; then echo "통과  $2"; else echo "실패  $2"; FAILED=$((FAILED + 1)); fi
}

request() { # 메서드 주소 [curl 옵션...]
  local method=$1 url=$2
  shift 2
  local verb=(-X "$method")
  [ "$method" = GET ] && verb=()
  : > "$TMP/body"
  STATUS=$("${CURL[@]}" ${verb[@]+"${verb[@]}"} "$@" -D "$TMP/raw" -o "$TMP/body" -w '%{http_code}' "$url") ||
    STATUS="$STATUS, 전송 실패" # 상태 코드를 받았어도 본문이 끊겼으면 실패로 봅니다.
  tr -d '\r' < "$TMP/raw" > "$TMP/head"
}

header() { grep -i "^$1:" "$TMP/head" | sed 's/^[^:]*: *//'; }

expect_status() { # 메서드 경로 기대값 [curl 옵션...]
  local method=$1 path=$2 want=$3
  shift 3
  request "$method" "$SITE$path" "$@"
  [ "$STATUS" = "$want" ]
  report $? "$method $path 응답 $want (받은 값 $STATUS)"
}

expect_file() { # 경로 파일 Content-Type
  expect_status GET "$1" 200
  cmp -s "$TMP/body" "$DIR/$2"
  report $? "$1 본문이 $2 와 같음"
  [ "$(header Content-Type)" = "$3" ]
  report $? "$1 Content-Type $3 (받은 값 $(header Content-Type))"
}

echo "# 안내 페이지"
expect_file / index.html "text/html; charset=utf-8"
[ "$(header Cache-Control)" = "no-cache" ]
report $? "/ 는 매번 새로 확인 (받은 값 $(header Cache-Control))"
[ "$(header Server)" = "nginx" ]
report $? "nginx 버전을 보이지 않음 (받은 값 $(header Server))"
for name in vd_session access_token refresh_token; do
  header Set-Cookie | grep -qxF "$name=; Domain=$HOST; Path=/; Max-Age=0; Secure; HttpOnly; SameSite=Lax"
  report $? "/ 가 $name 쿠키를 지움"
done
[ "$(header Set-Cookie | wc -l | tr -d ' ')" = 3 ]
report $? "/ 의 Set-Cookie 는 세 줄"
! grep -qiE '<(input|textarea|form|script)|id=["'\'']?(access|refresh)\b' "$TMP/body"
report $? "/ 에 입력칸, 스크립트, id access 와 refresh 가 없음"
# 같은 사이트의 파일(src="/...")과 페이지 안에 넣은 글꼴(url(data:...))만 빼고 봅니다.
! sed -E 's#src="/[^/"][^"]*"##g; s#url\(data:[^)]*\)##g' "$TMP/body" |
  grep -qiE 'src=|<link[^>]+href=["'\'']?(https?:)?//|url\(|@import'
report $? "/ 가 다른 곳에서 파일을 불러오지 않음"
for link in https://velog.io/stats https://github.com/Check-Data-Out/velog-dashboard-v2 mailto:hyeon.wo.dev@gmail.com; do
  grep -qF "href=\"$link\"" "$TMP/body"
  report $? "/ 에 $link 링크가 있음"
done

echo "# 나머지 화면"
for path in /main /leaderboards /qr-login /newsletter/unsubscribe /index.html /no-such-page; do
  expect_status GET "$path" 302
  [ "$(header Location)" = "$SITE/" ]
  report $? "$path 가 / 로 이동 (받은 값 $(header Location))"
done

echo "# 이미지와 정적 파일"
expect_file "/badge?username=someone&type=default&assets=views,likes,posts" closed-badge.png image/png
expect_file "/badge?username=someone&type=simple" closed-badge-simple.png image/png
expect_file /badge closed-badge.png image/png
[ "$(header Cache-Control)" = "public, max-age=3600" ]
report $? "/badge 는 한 시간만 캐시 (받은 값 $(header Cache-Control))"
expect_file /opengraph-image.png closed-og.png image/png
expect_file /robots.txt robots.txt "text/plain; charset=utf-8"
expect_file /favicon.png favicon.png image/png

echo "# 뉴스레터 수신거부"
expect_file "/api/user/newsletter-unsubscribe?uid=1&sig=x" unsubscribe.html "text/html; charset=utf-8"
expect_status POST "/api/user/newsletter-unsubscribe?uid=1&sig=x" 200 -d "List-Unsubscribe=One-Click"
[ ! -s "$TMP/body" ]
report $? "수신거부 POST 는 본문이 없음"

echo "# 닫은 주소"
for method in GET POST OPTIONS; do
  for path in /api /api/login /api/stats-refresh /api/stats-refresh/ /API/Stats-Refresh; do
    expect_status "$method" "$path" 410 -H "Origin: https://velog.io" -H "Access-Control-Request-Method: POST"
    ! grep -qi '^access-control-' "$TMP/head"
    report $? "$method $path 에 CORS 허용 헤더가 없음"
  done
done
expect_status POST /monitoring 410
for path in /monitoring /_next/static/chunks/main.js "/_next/image?url=%2Fvelog.png&w=32&q=75" /sitemap.xml; do
  expect_status GET "$path" 410
done

echo "# http 접속"
for path in / "/main?from=mail"; do
  request GET "http://$HOST$path"
  [ "$STATUS" = 301 ] && [ "$(header Location)" = "$SITE$path" ]
  report $? "http://$HOST$path 가 https 로 이동 (받은 값 $STATUS $(header Location))"
done

echo
if [ "$FAILED" -ne 0 ]; then echo "실패 $FAILED 건"; exit 1; fi
echo "모두 통과했습니다."
