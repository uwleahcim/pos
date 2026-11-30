"""What a text carries, made into what a screen shows, inside the hub's API as the hub holds it in (CI's hub
job, infra/hub/ci/hub-check.sh).

`pos.text_media` hands a stranger's sound, video or PDF to ffmpeg and to poppler's programs, in a folder of
its own under /tmp. In the hub's API that is a /tmp kept in memory, under a root nothing can write to, with
no capability and a most of processes: this runs the programs for real there, on files made here."""

import io
import math
import struct
import sys
import wave

from PIL import Image

from pos.text_media import Tools

tools = Tools()
there = tools.about()
if not all(there.values()):
    sys.exit(f"the image lacks a program a text needs: {there}")

tone = io.BytesIO()
with wave.open(tone, "wb") as file:
    file.setnchannels(1)
    file.setsampwidth(2)
    file.setframerate(8000)
    file.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(i * 0.35))) for i in range(8000)))

mp3 = tools.sound(tone.getvalue())
assert mp3 and (mp3[:3] == b"ID3" or mp3[0] == 0xFF), "a sound did not come out as an MP3"
heard = tools.look(mp3)
assert heard and heard["sound"] and not heard["video"], heard

sheets = [Image.new("RGB", (425, 550), (255 - 40 * n,) * 3) for n in range(2)]
paper = io.BytesIO()
sheets[0].save(paper, "PDF", save_all=True, append_images=sheets[1:])
assert tools.pages(paper.getvalue()) == 2, "a PDF's pages were not counted"
page = tools.page(paper.getvalue(), 2)
assert page and page[:2] == b"\xff\xd8", "a PDF's page did not come out as a picture"

print(f"text media ran: a tone as an MP3 of {len(mp3)} bytes ({heard['seconds']} s), a PDF of 2 pages, its")
print(f"second page as a JPEG of {len(page)} bytes")
