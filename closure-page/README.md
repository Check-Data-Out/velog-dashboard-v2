# 서비스 종료 안내 페이지

2026년 12월 31일 밤 11시부터 `velog-dashboard.kro.kr`에서 내보내는 정적 안내 페이지와 nginx 설정입니다. 애플리케이션 서버 없이 nginx 한 대로 동작합니다.

| 파일 | 쓰임 |
| --- | --- |
| `index.html` | `/`에서 보여 주는 안내 페이지 |
| `unsubscribe.html` | 이미 보낸 메일의 수신거부 주소를 열었을 때 보여 주는 안내 |
| `closed-badge.png`, `closed-badge-simple.png` | `/badge`의 「종료」 이미지. 기존 배지의 기본 보기(1100x700)와 간단 보기(700x280) 크기에 맞췄습니다 |
| `closed-og.png` | `/opengraph-image.png`의 「종료」 이미지(1200x630) |
| `favicon.png`, `robots.txt` | 기존 주소를 그대로 유지하는 파일 |
| `velog-dashboard.conf` | nginx 설정 |
| `verify.sh` | 응답 확인 스크립트 |

두 HTML 파일에는 화면에 쓰인 글자만 추린 Noto Sans KR(SIL Open Font License)이 들어 있습니다. 글을 고치면서 새로 넣은 글자는 기기의 기본 글꼴로 보입니다.

## 설치

서버에서 이 폴더로 이동해 실행합니다. nginx 설정이 `/etc/nginx/sites-available/default`에 있고 certbot으로 인증서를 받은 Ubuntu 서버를 기준으로 합니다.

뉴스레터 예약 발송을 모두 끈 뒤에 설치합니다. 설치한 뒤에는 수신거부 요청에 성공으로 답하기만 하고 구독 상태를 바꾸지 않습니다.

그다음 `sudo nginx -T`로 지금 설정의 `listen`, `server_name`, 인증서 경로가 `velog-dashboard.conf`와 같은지 확인합니다. 다르면 서버의 값에 맞춥니다.

```shell
# 1. 지금 설정을 백업합니다. sites-enabled 에 두면 함께 읽히므로 sites-available 에 둡니다.
#    다시 설치할 때 원래 설정을 덮어쓰지 않도록 백업이 없을 때만 만듭니다.
BACKUP=/etc/nginx/sites-available/default.before-closure
[ -e "$BACKUP" ] || sudo cp -p /etc/nginx/sites-available/default "$BACKUP"

# 2. 파일을 옮깁니다.
sudo install -d -m 755 /var/www/closure-page
sudo install -m 644 *.html *.png robots.txt /var/www/closure-page/
sudo install -m 644 velog-dashboard.conf /etc/nginx/sites-available/default

# 3. 문법 검사를 통과했을 때만 다시 불러옵니다.
sudo nginx -t && sudo systemctl reload nginx
```

문법 검사가 실패하면 바로 아래의 되돌리기를 실행합니다. 돌고 있는 nginx는 옛 설정으로 계속 응답하지만, 잘못된 파일을 그대로 두면 다음에 nginx가 다시 시작될 때 뜨지 않습니다.

## 확인

`verify.sh`는 서버가 아닌 다른 컴퓨터에서 실행합니다.

```shell
./verify.sh                    # 운영 주소를 확인합니다. 하나라도 틀리면 1로 끝납니다.
sudo certbot renew --dry-run   # 인증서 자동 갱신이 되는지 서버에서 확인합니다.
```

## 되돌리기

원래 설정은 요청을 애플리케이션 서버로 넘깁니다. 문법 검사가 실패했을 때와 애플리케이션 서버가 아직 켜져 있을 때만 되돌립니다. 서버를 내린 뒤에 되돌리면 안내 페이지 대신 오류가 나옵니다.

```shell
sudo cp -p /etc/nginx/sites-available/default.before-closure /etc/nginx/sites-available/default
sudo nginx -t && sudo systemctl reload nginx
```

이미 안내 페이지를 연 브라우저는 로그인 쿠키가 지워졌으므로 되돌린 뒤 다시 로그인해야 합니다.

## 로컬에서 확인

Docker만 있으면 자체 서명 인증서로 같은 설정을 띄워 볼 수 있습니다. 이 폴더에서 실행합니다.

```shell
CERTS=$(mktemp -d)
LIVE="$CERTS/live/velog-dashboard.kro.kr"
mkdir -p "$LIVE"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=velog-dashboard.kro.kr" \
  -keyout "$LIVE/privkey.pem" -out "$LIVE/fullchain.pem"
openssl dhparam -dsaparam -out "$CERTS/ssl-dhparams.pem" 2048
touch "$CERTS/options-ssl-nginx.conf"

docker run -d --rm --name closure-page-test -p 18080:80 -p 18443:443 \
  -v "$CERTS:/etc/letsencrypt:ro" \
  -v "$PWD/velog-dashboard.conf:/etc/nginx/conf.d/default.conf:ro" \
  -v "$PWD:/var/www/closure-page:ro" \
  nginx:alpine

sleep 2   # nginx 가 뜰 때까지 기다립니다.
./verify.sh 127.0.0.1 18443 18080
docker stop closure-page-test
```
