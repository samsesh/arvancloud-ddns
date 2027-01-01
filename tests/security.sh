#!/bin/bash
set -euo pipefail

repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"

cat > "$tmp/bin/curl" <<'STUB'
#!/bin/bash
args="$*"
if [[ "$args" == *" -w "* ]]; then
  echo 200
  exit 0
fi
method=""
url=""
body=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    -d) body="$2"; shift 2 ;;
    -o|-w|-H) shift 2 ;;
    -s|-L) shift ;;
    http*) url="$1"; shift ;;
    *) shift ;;
  esac
done
if [ "$method" = "GET" ] && [[ "$url" == */dns-records ]]; then
  cat "$DNS_RESPONSE"
elif [[ "$url" == *icanhazip.com* || "$url" == *seeip.org* || "$url" == *ident.me* ]]; then
  echo "$PUBLIC_IP"
else
  printf '%s|%s|%s\n' "$method" "$url" "$body" >> "$CURL_CALLS"
  echo '{}'
fi
STUB
chmod +x "$tmp/bin/curl"
export PATH="$tmp/bin:$PATH"

fail() { echo "FAIL: $*" >&2; exit 1; }

# Multi-level subdomain and explicit -i IP must update the matching record.
cat > "$tmp/dns.json" <<'JSON'
{"data":[{"id":"rec-1","type":"a","name":"a.b","value":[{"ip":"1.2.3.4"}]},{"id":"rec-2","type":"a","name":"a","value":[{"ip":"9.9.9.9"}]}]}
JSON
export DNS_RESPONSE="$tmp/dns.json" PUBLIC_IP="8.8.8.8" CURL_CALLS="$tmp/calls"
: > "$CURL_CALLS"
out=$("$repo_dir/ddns.sh" -a "Apikey test" -d "a.b.example.com" -i "5.6.7.8")
grep -q 'PUT|https://napi.arvancloud.ir/cdn/4.0/domains/example.com/dns-records/rec-1|' "$CURL_CALLS" || fail "expected PUT to rec-1: $(cat "$CURL_CALLS")"
grep -q '"name":"a.b".*"ip":"5.6.7.8"' "$CURL_CALLS" || fail "unexpected body: $(cat "$CURL_CALLS")"

# A quote in the subdomain must not break jq or inject into the filter/body.
cat > "$tmp/dns.json" <<'JSON'
{"data":[{"id":"rec-3","type":"a","name":"foo\"bar","value":[{"ip":"1.2.3.4"}]}]}
JSON
: > "$CURL_CALLS"
"$repo_dir/ddns.sh" -a "Apikey test" -d 'foo"bar.example.com' -i "5.6.7.8" > /dev/null
grep -q 'PUT|https://napi.arvancloud.ir/cdn/4.0/domains/example.com/dns-records/rec-3|' "$CURL_CALLS" || fail "expected PUT to rec-3: $(cat "$CURL_CALLS")"

# With -i equal to the current DNS IP, no write request is sent.
cat > "$tmp/dns.json" <<'JSON'
{"data":[{"id":"rec-1","type":"a","name":"a.b","value":[{"ip":"1.2.3.4"}]}]}
JSON
: > "$CURL_CALLS"
out=$("$repo_dir/ddns.sh" -a "Apikey test" -d "a.b.example.com" -i "1.2.3.4" || true)
case "$out" in *"No action Needed"*) ;; *) fail "expected no-action message: $out" ;; esac
[ ! -s "$CURL_CALLS" ] || fail "unexpected write when IP already matches: $(cat "$CURL_CALLS")"

# install.sh must never print the API key from .env.
mkdir -p "$tmp/install"
cp "$repo_dir/install.sh" "$tmp/install/"
printf 'API_KEY=SUPERSECRET123\nDOMAIN=example.com\nREFRESH_TIME=300\n' > "$tmp/install/.env"
out=$(cd "$tmp/install" && printf 'invalid\n' | bash install.sh 2>&1 || true)
case "$out" in *SUPERSECRET123*) fail "install.sh leaked the API key" ;; esac
case "$out" in *"[redacted]"*) ;; *) fail "expected redacted marker: $out" ;; esac

echo "PASS: ddns.sh subdomain handling, jq injection safety, -i comparison, install.sh secret redaction"
