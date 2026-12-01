#!/usr/bin/env bash
# Tries `hubctl firewall` for real, on a machine where the hub's services run (CI's hub job; docs/hub-operations.md,
# "Who reaches the hub"): machines beside the hub, each a network namespace on a wire of its own. One is on
# a network the owner names, one is not, and a third is on a network that is a bridge of the owner's own named
# br-… (as Docker names its own): not named either, so it is turned away like the second.
#
#   sudo infra/hub/ci/firewall-check.sh [command that is hubctl]
#
# Leaves the hub as it found it: the firewall off, the two machines gone.
set -euo pipefail
read -r -a hubctl <<< "${1:-hubctl}"

near() { ip netns exec pos-named curl -fsS -o /dev/null --max-time 4 http://10.201.0.1:8000/health 2> /dev/null; }
far() { ip netns exec pos-other curl -fsS -o /dev/null --max-time 4 http://10.202.0.1:8000/health 2> /dev/null; }
lan() { ip netns exec pos-lan curl -fsS -o /dev/null --max-time 4 http://10.203.0.1:8000/health 2> /dev/null; }
itself() { curl -fsS -o /dev/null --max-time 4 http://127.0.0.1:8000/health; }
say() { printf '%s\n' "$*"; }
fail() { say "FAILED: $*" >&2; exit 1; }

machine() { # $1: its name, $2: the third number of its network
  ip netns add "$1"
  ip link add "$1-hub" type veth peer name "$1-eth"
  ip link set "$1-eth" netns "$1"
  ip addr add "10.$2.0.1/24" dev "$1-hub"
  ip link set "$1-hub" up
  ip -n "$1" addr add "10.$2.0.2/24" dev "$1-eth"
  ip -n "$1" link set "$1-eth" up
  ip -n "$1" link set lo up
}
bridged() { # a machine like the others, on a bridge of the hub's own ($1) that Docker knows nothing of
  ip link add "$1" type bridge
  ip addr add 10.203.0.1/24 dev "$1"
  ip link set "$1" up
  ip netns add pos-lan
  ip link add pos-lan-hub type veth peer name pos-lan-eth
  ip link set pos-lan-eth netns pos-lan
  ip link set pos-lan-hub master "$1"
  ip link set pos-lan-hub up
  ip -n pos-lan addr add 10.203.0.2/24 dev pos-lan-eth
  ip -n pos-lan link set pos-lan-eth up
  ip -n pos-lan link set lo up
}
cleanup() {
  "${hubctl[@]}" firewall off > /dev/null 2>&1 || true
  for name in pos-named pos-other pos-lan; do
    ip link del "$name-hub" 2> /dev/null || true
    ip netns del "$name" 2> /dev/null || true
  done
  ip link del br-poslan 2> /dev/null || true
}
trap cleanup EXIT
cleanup
machine pos-named 201
machine pos-other 202
bridged br-poslan

if ! { near && far && lan && itself; }; then fail "before any rule, the API should answer everybody"; fi
say "before: the API answers all three machines and the hub itself (this is what the audit found)"

# The machine that is on no named network has just reached the API: the hub must say so, and change nothing.
if out=$("${hubctl[@]}" firewall on 10.201.0.0/24 2>&1); then fail "a machine seen today was shut out without a word: $out"; fi
grep -q "10.202.0.2" <<< "$out" || fail "the refusal does not name the machine that would be shut out: $out"
far || fail "a refused change changed something"
say "asked to shut out a machine it saw today, the hub names it and changes nothing"

"${hubctl[@]}" firewall on 10.201.0.0/24 --yes
near || fail "the machine on the named network was shut out"
if far; then fail "the machine on no named network still reaches the API"; fi
# (the rule once let on whatever came in on an interface named br-…, taking it for one of Docker's)
if lan; then fail "the machine on the bridge br-poslan, which is not Docker's and was not named, reaches the API"; fi
itself || fail "the hub no longer reaches its own API (hubctl would be blind)"
status=$("${hubctl[@]}" firewall status)
say "$status"
if grep -q "hubctl firewall apply" <<< "$status"; then fail "status says the rule is not as it should be"; fi
say "on: the named network reaches the API, the two others do not, the hub itself does"

# The hub's own containers still talk to the API (the door hands pushes to it), and still reach out.
door=$(docker ps -q --filter label=com.docker.compose.service=door | head -n 1)
if [[ -n "$door" ]]; then
  docker exec "$door" python -c "import socket; socket.create_connection(('api', 8000), 3).close()" \
    || fail "the door no longer reaches the API"
  say "on: the door still reaches the API"
fi

# As after a restart of the machine: the chain is gone, and what the unit runs puts it back.
iptables -w -D DOCKER-USER -j POS-API
iptables -w -F POS-API
iptables -w -X POS-API
far || fail "with the chain gone the other machine should get through (the check itself is wrong)"
"${hubctl[@]}" firewall apply
if far || lan; then fail "after a restart the rule was not put back"; fi
near || fail "after a restart the named network was shut out"
say "after a restart: put back"

"${hubctl[@]}" firewall off
if ! { near && far && lan && itself; }; then fail "off should be as before"; fi
say "off: as before"
