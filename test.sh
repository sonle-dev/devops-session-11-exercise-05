#!/usr/bin/env bash
# Kiểm tra nginx-edge.conf bằng Docker với chứng chỉ TỰ KÝ: ./test.sh
set -euo pipefail
cd "$(dirname "$0")"
D=my-ecommerce.com
trap 'docker compose down -t 1 >/dev/null 2>&1; rm -f certs/*.pem' EXIT
fail() { echo "FAIL: $1"; exit 1; }

mkdir -p certs
MSYS_NO_PATHCONV=1 openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
  -subj "/CN=$D" -addext "subjectAltName=DNS:$D" \
  -keyout certs/privkey.pem -out certs/fullchain.pem 2>/dev/null

docker compose up -d >/dev/null 2>&1
C=(-s --ssl-no-revoke --cacert certs/fullchain.pem --resolve "$D:8495:127.0.0.1")
B="https://$D:8495"
curl "${C[@]}" --retry 15 --retry-all-errors --retry-delay 1 -o /dev/null "$B/"

echo "== 1. nginx -t"
docker compose exec -T nginx nginx -t 2>&1

echo "== 2. File tĩnh qua HTTPS, không qua Gateway"
out=$(curl "${C[@]}" "$B/products"); echo "$out"
[[ $out == *"Frontend tinh"* ]] || fail "file tĩnh"

echo "== 3. /api/ -> Gateway"
out=$(curl "${C[@]}" "$B/api/orders"); echo "$out"
[[ $out == "GATEWAY path=/api/orders" ]] || fail "api"

echo "== 4. Rate limit: 100 request dồn dập từ một IP"
sleep 3
codes=$(curl "${C[@]}" -Z --parallel-max 50 -o /dev/null -w '%{http_code}\n' "$B/api/x?n=[1-100]" | sort | uniq -c); echo "$codes"
grep -q ' 200' <<<"$codes" && grep -q ' 429' <<<"$codes" || fail "rate limit"

echo "== PASS"
