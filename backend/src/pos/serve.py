"""The hub's server: plain http and https, from one process (backend/Dockerfile; docs/tls.md).

`python -m pos.serve` builds the hub once (`pos.api.app:create_app`) and serves it on two ports: plain http
on 8000, as always, and https on 8443 with the hub's own certificate (`pos.tls`). One process, one hub: the
print jobs, the screens' change feed, the sign-in lockouts and the desk-phone watcher live in the process,
and both ports reach the same ones. A call over https says so in its scope (`scheme` is `https`), which is
how the hub tells the two apart (`pos.api.plain`).

The plain server runs the hub's lifespan and holds the signals; the https server is started once the hub
is up, is told to stop by the same signal, and is waited for before the hub lets go of the database. A
hub without a certificate (no secret, nowhere to write it) serves plain http alone, and says so.

The certificate is looked at again once a day, and made again in its last month (`pos.tls.RENEW_DAYS`): the
new one is loaded into the server as it runs, for the connections that come after.
"""

from __future__ import annotations

import argparse
import asyncio
import contextlib
import logging
import ssl
from collections.abc import Generator
from typing import Any

import uvicorn
from uvicorn.lifespan.off import LifespanOff

from .tls import PORT, HubTls, hub_tls

log = logging.getLogger(__name__)

RECHECK = 24 * 3600.0
"""How often the certificate is looked at again."""
KEEP_ALIVE = 75
"""How many seconds a connection nobody calls on is kept open, said to the screens with every answer
(`Keep-Alive: timeout=75`): longer than any screen keeps one (the app lets go of an idle one 15 seconds
before the hub would; an app that does not read the header after 15 seconds, the system's own), so it is
always the screen that closes. When the hub closed first (uvicorn's own 5 seconds), a screen on https did not learn of
it: its next call went out on the connection the hub had let go of and was never answered, and the screen
said "no backend answers" after its two seconds, at every call that came more than five seconds after the
one before it."""


class _Beside(uvicorn.Server):
    """The https server: no signals of its own (the plain server's are the hub's, and the change feed hooks
    them: `pos.api.feed.end_on_stop`), and no lifespan (the hub's runs once, on the plain server)."""

    @contextlib.contextmanager
    def capture_signals(self) -> Generator[None, None, None]:
        yield


class _Plain(uvicorn.Server):
    """The plain server, which runs the hub's lifespan: a stop signal stops the https server too, and the
    hub's lifespan ends only once both have let their connections go."""

    def __init__(self, config: uvicorn.Config) -> None:
        super().__init__(config)
        self.beside: _Beside | None = None
        self.beside_task: asyncio.Task[None] | None = None

    def handle_exit(self, sig: int, frame: Any) -> None:
        super().handle_exit(sig, frame)
        if self.beside is not None:
            self.beside.should_exit = True
            self.beside.force_exit = self.force_exit

    async def shutdown(self, sockets: Any = None) -> None:
        lifespan = self.lifespan
        self.lifespan = LifespanOff(self.config)  # the hub's own, once both servers are done
        try:
            if self.beside is not None:
                self.beside.should_exit = True
            await asyncio.gather(super().shutdown(sockets), self._beside_done())
        finally:
            self.lifespan = lifespan
        if not self.force_exit:
            await lifespan.shutdown()

    async def _beside_done(self) -> None:
        if self.beside_task is not None:
            with contextlib.suppress(Exception):
                await self.beside_task


def _config(app: Any, host: str, port: int, **more: Any) -> uvicorn.Config:
    # No more than 800 callers are served at once on each port (docs/security.md, "How much the hub takes"),
    # and three seconds for what is still held open when the hub is told to stop (backend/Dockerfile). No
    # proxy stands before the hub, so no caller's word about where it came from or how is taken: whether a
    # call came over https is the port's to say (`x-forwarded-proto` from the hub itself said it before).
    return uvicorn.Config(
        app,
        host=host,
        port=port,
        limit_concurrency=800,
        timeout_keep_alive=KEEP_ALIVE,
        # said with every answer, so a screen keeps its connections almost as long and its next call goes out
        # on one that is open already (`keptFor` in the app's hub_tls.dart)
        headers=[("Keep-Alive", f"timeout={KEEP_ALIVE}")],
        timeout_graceful_shutdown=3,
        log_level="info",
        proxy_headers=False,
        **more,
    )


async def _recheck(tls: HubTls, context: ssl.SSLContext, every: float = RECHECK) -> None:
    """Once a day: the certificate made again where it is due, and loaded into the running server."""
    current = tls.certificate
    while True:
        await asyncio.sleep(every)
        try:
            fresh = await asyncio.to_thread(hub_tls)
            if fresh is not None and fresh.certificate != current:
                context.load_cert_chain(fresh.cert_file, fresh.key_file)
                current = fresh.certificate
                log.info("tls: the new certificate is in force")
        except Exception:
            log.exception("tls: the certificate could not be looked at again")


async def serve(app: Any, *, host: str = "0.0.0.0", port: int = 8000, tls_port: int = PORT) -> None:
    """Serves `app` on `port`, and on `tls_port` over https where the hub has a certificate."""
    tls = await asyncio.to_thread(hub_tls)
    plain = _Plain(_config(app, host, port))
    if tls is None:
        await plain.serve()
        return
    context = tls.context()
    beside = _Beside(_config(app, host, tls_port, lifespan="off", ssl_context_factory=lambda _config, _made: context))
    plain.beside = beside
    first = asyncio.create_task(plain.serve())
    while not plain.started and not first.done():
        await asyncio.sleep(0.05)
    if first.done():  # the hub did not start: nothing to serve over https
        await first
        return
    plain.beside_task = asyncio.create_task(_https(beside))
    while not beside.started and not plain.beside_task.done():
        await asyncio.sleep(0.05)
    if beside.started:  # told to the screens once it is there to be reached
        app.state.tls = tls.answer(tls_port)
    else:
        log.warning("tls: the https port %s could not be opened; plain http only", tls_port)
    renewing = asyncio.create_task(_recheck(tls, context))
    try:
        await first
    finally:
        renewing.cancel()
        beside.should_exit = True
        with contextlib.suppress(Exception):
            await plain.beside_task


async def _https(server: _Beside) -> None:
    """The https server, which may not bring the hub down: a port it cannot open leaves plain http serving."""
    try:
        await server.serve()
    except SystemExit:  # uvicorn's word for a port it could not open
        pass


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(prog="python -m pos.serve", description=__doc__.splitlines()[0])
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8000)
    parser.add_argument("--tls-port", type=int, default=PORT)
    args = parser.parse_args(argv)
    from .api.app import create_app

    config = uvicorn.Config(create_app)  # only for the loop the server would choose (uvloop where it is)
    asyncio.run(
        _start(create_app, args.host, args.port, args.tls_port),
        loop_factory=config.get_loop_factory(),
    )


async def _start(factory: Any, host: str, port: int, tls_port: int) -> None:
    await serve(factory(), host=host, port=port, tls_port=tls_port)


if __name__ == "__main__":
    main()
