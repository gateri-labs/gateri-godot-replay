#!/usr/bin/env python3
"""Check a rendered replay's movie against its frame index (a movie frame is not a tick until the index says so). The index is not trusted: each tick's frame is decoded from the pixels of the stamp's tick strip (16 cells,
black or white, the tick's low 16 bits, in the movie's top-left corner) and must be the frame the index names.

  decode_video.py <movie.avi> <index.json> [--first-divergent-tick=N] [--world-color=R,G,B[,N]]

Checks: the movie holds `frames` frames; marked frames plus ticks are `frames`; the last frame is a ticked one (the movie ends on the last tick, not on a tail drawn after it); the strip of frame `f` reads the tick the
index names for `f`; with --first-divergent-tick, the index marks exactly that tick; with --world-color, every ticked frame shows the world (at least N pixels, default 50, within 40 of
that colour per channel), so a frame drawn after the host's world was torn down (black) fails. ffmpeg decodes the movie. Standard
library only. Exit 0 sound, 1 not (the first failure on stderr), 2 usage.
"""
import json
import subprocess
import sys

CELLS = 16


def fail(message: str) -> None:
    print(f"decode_video: {message}", file=sys.stderr)
    sys.exit(1)


def check_world(movie: str, index: dict, spec: list, width: int, height: int) -> None:
    """Every ticked frame must show the world: at least `N` pixels near the colour (the bare project's disc)."""
    colour, needed = spec[:3], (spec[3] if len(spec) > 3 else 50)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", movie, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True, check=True).stdout
    frame_bytes = width * height * 3
    for frame, tick, *_hashes in index["rows"]:
        pixels = raw[frame * frame_bytes:(frame + 1) * frame_bytes]
        count = sum(1 for at in range(0, frame_bytes, 3)
                    if all(abs(pixels[at + c] - colour[c]) <= 40 for c in range(3)))
        if count < needed:
            fail(f"frame {frame} (tick {tick}) shows {count} world pixels near {colour}, fewer than {needed}: the world was gone when it was drawn")


def main() -> None:
    arguments = [a for a in sys.argv[1:] if not a.startswith("--")]
    options = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    if len(arguments) != 2:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    movie, index_path = arguments
    index = json.load(open(index_path))
    probe = subprocess.run(["ffmpeg", "-v", "error", "-i", movie, "-vframes", "1", "-f", "rawvideo", "-pix_fmt", "gray", "-"],
                           capture_output=True, check=True).stdout
    size = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height",
                           "-of", "csv=p=0", movie], capture_output=True, check=True, text=True).stdout.strip().split(",")
    width, height = int(size[0]), int(size[1])
    if len(probe) != width * height:
        fail("cannot decode the movie's first frame")
    cell = max(4, width // (CELLS * 2))
    # The strip's cells, one sample at each cell's centre.
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", movie, "-f", "rawvideo", "-pix_fmt", "gray", "-"],
                         capture_output=True, check=True).stdout
    frame_bytes = width * height
    if len(raw) % frame_bytes:
        fail("the movie's pixels are not a whole number of frames")
    frames = len(raw) // frame_bytes
    if frames != index["frames"]:
        fail(f"the movie holds {frames} frames, the index {index['frames']}")
    marked = sum(last - first + 1 for first, last in index["unticked"])
    if marked + len(index["rows"]) != frames:
        fail(f"{marked} marked frames and {len(index['rows'])} ticks are not {frames} frames")
    if not index["rows"] or index["rows"][-1][0] != frames - 1:
        fail(f"the movie's last frame ({frames - 1}) is not a ticked frame: it ends on frames drawn after the last tick")
    for frame, tick, *_hashes in index["rows"]:
        base = frame * frame_bytes
        value = 0
        for bit in range(CELLS):
            pixel = raw[base + (cell // 2) * width + bit * cell + cell // 2]
            if pixel > 127:
                value |= 1 << bit
        if value != tick & 0xFFFF:
            fail(f"frame {frame} shows tick {value}, the index says tick {tick}")
    expected = options.get("first-divergent-tick")
    if expected is not None and index["first_divergent_tick"] != int(expected):
        fail(f"the index marks tick {index['first_divergent_tick']} as the first divergent, not {expected}")
    world = options.get("world-color")
    if world is not None:
        check_world(movie, index, [int(v) for v in world.split(",")], width, height)
    ticks = index["ticks"]
    print(f"TOOLKIT_VIDEO_DECODE ok frames={frames} marked={marked} ticks={ticks} "
          f"first_divergent_tick={index['first_divergent_tick']}")


main()
