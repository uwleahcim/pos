"""What the hub may call outside the house: a name on the internet, and an address that is on it.

Twice the hub calls a name somebody else chose. A manager types the address GloriaFood sends its pushes to,
and the hub knocks there to try the way in (`pos.online.wayin`). A text can carry a link, and the hub looks
at what it leads to (`pos.text_links`). Either name could be made to lead inside: to this machine, to the
house's own network, to a cloud's pages about itself. So both ask the same questions here before they call,
and say the same thing when they do: whether it is a name at all (`HOST`), whether where it leads is on the
internet (`on_the_internet`), and what every such call carries (`OUTSIDE`).

Each of the two looks up where a name leads in its own way, and calls the address it looked at, under the
name: a name that leads somewhere else a moment later is not followed there.
"""

from __future__ import annotations

import ipaddress
import re

HOST = re.compile(r"^(?=.{4,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$")
"""A name on the internet: no number alone, no port, nothing after it."""
OUTSIDE = {"Connection": "close", "Accept-Encoding": "identity"}
"""What every call to a name on the internet says. `Connection: close`: the connection is not kept. It was
made for one name (that name's certificate was checked on it), it is filed under the address, and two
names can lead to one address (every Cloudflare Tunnel's do): kept, the next name's call would go out on
it, to be answered by the first name's holder, or by Cloudflare with 421. `identity`: nothing packed is
asked for, so what is read is what comes."""
_NOT_OUTSIDE = (ipaddress.ip_network("64:ff9b::/96"), ipaddress.ip_network("2002::/16"))
"""Addresses that stand for another, which may be inside: they are not called either."""


def on_the_internet(address: str) -> bool:
    """Whether an address is one on the internet: not this machine, not a network inside a building, not
    a link's own, not a cloud's pages about itself (169.254.169.254), not one kept back for anything else."""
    try:
        ip = ipaddress.ip_address(address)
    except ValueError:
        return False
    if isinstance(ip, ipaddress.IPv6Address):
        if ip.ipv4_mapped is not None:
            ip = ip.ipv4_mapped
        elif any(ip in net for net in _NOT_OUTSIDE):
            return False
    return ip.is_global and not ip.is_multicast
