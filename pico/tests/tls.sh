#!/bin/bash
# Checks the Pico W's TLS settings against OpenSSL servers: which ones it accepts,
# which it must refuse, and how much memory it takes. Needs PICO_SDK_PATH.
set -e
here=$(cd "$(dirname "$0")" && pwd) m=$PICO_SDK_PATH/lib/mbedtls
cd "$(mktemp -d)"
ec="ec -pkeyopt ec_paramgen_curve"
root() { openssl req -x509 -nodes -days 9 -subj "/CN=$1" -newkey $2 -keyout $1.key -out $1.pem 2>/dev/null; }
leaf() { # name, signer, key, digest, host
  openssl req -new -nodes -subj /CN=x -newkey $3 -keyout $1.key -out $1.csr 2>/dev/null
  openssl x509 -req -in $1.csr -CA $2.pem -CAkey $2.key -days 9 -$4 -extfile <(echo "subjectAltName=DNS:$5") -out $1.pem 2>/dev/null
}
root rsaroot rsa:4096; root ecroot "$ec:P-384"; root stranger "$ec:P-256"
leaf rsa rsaroot rsa:2048 sha256 rig.test
leaf ec ecroot "$ec:P-256" sha384 rig.test
leaf unknown stranger "$ec:P-256" sha256 rig.test
leaf other ecroot "$ec:P-256" sha384 other.test
mkdir real test
sh "$here/../board/roots.sh" "$here/../board/roots.pem" > real/roots.der
sh "$here/../board/roots.sh" rsaroot.pem ecroot.pem > test/roots.der
flags="-O1 -w -DMBEDTLS_PLATFORM_MEMORY -I$here/../board -idirafter $m/include"
mkdir o; (cd o; printf '%s\n' "$m"/library/*.c "$here/tls.c" | xargs -P 4 -I{} gcc $flags '-DMBEDTLS_CONFIG_FILE=<mbedtls_config.h>' -c {})
for k in real test; do gcc $flags '-DMBEDTLS_CONFIG_FILE=<mbedtls_config.h>' -Wa,-I$k "$here/../board/roots.c" o/*.o -o tls-$k; done

bad=0
try() { # what, expected, program, certificate, server options
  openssl s_server -accept 18443 -cert $4.pem -key $4.key -quiet $5 >/dev/null 2>&1 & local p=$!
  for _ in $(seq 50); do (exec 3<>/dev/tcp/127.0.0.1/18443) 2>/dev/null && break; sleep .05; done
  local out; out=$(timeout 10 ./tls-$3 18443 rig.test || true)
  kill $p; wait $p 2>/dev/null || true
  if [[ $out == *"; $2"* ]]; then echo "PASS $1: $out"; else echo "FAIL $1: $out"; bad=1; fi
}
[[ $(./tls-real) == "$(grep -c BEGIN "$here/../board/roots.pem") roots"* ]] && echo "PASS the real roots load: $(./tls-real)" || { echo FAIL roots; bad=1; }
try "RSA server" ok test rsa
try "elliptic curve server" ok test ec
try "ChaCha only" refused test ec "-cipher ECDHE-ECDSA-CHACHA20-POLY1305 -tls1_2"
try "TLS 1.1 only" refused test ec "-tls1_1 -cipher ALL:@SECLEVEL=0"
try "unknown authority" refused test unknown
try "certificate for another host" refused test other
try "good certificate, but not a real authority's" refused real ec
exit $bad
