"""Check the dimensions actually written to a CM Movie Maker AVI header."""

import argparse
import struct
import subprocess
import tempfile
from pathlib import Path


def run_test(editor: Path, root: Path) -> None:
    (root / "main.tscn").write_text('[gd_scene format=3]\n\n[node name="Movie" type="Node"]\n', encoding="utf-8")
    for mode, forced, expected in [
        ("canvas_items", True, (640, 360)),
        ("disabled", True, (640, 360)),
        ("canvas_items", False, (480, 270)),
        ("viewport", True, (320, 180)),
    ]:
        (root / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="CM Movie"\nrun/main_scene="res://main.tscn"\n'
            "[display]\nwindow/size/viewport_width=320\nwindow/size/viewport_height=180\n"
            'window/size/window_width_override=480\nwindow/size/window_height_override=270\n'
            f'window/stretch/mode="{mode}"\n',
            encoding="utf-8",
        )
        output = root / f"{mode}-{forced}.avi"
        cmd = [
            str(editor), "--path", str(root), "--cm-user-dir", str(root / "temp"),
            "--write-movie", str(output), "--fixed-fps", "30", "--quit-after", "6",
        ]
        if forced:
            cmd.extend(["--resolution", "640x360"])
        result = subprocess.run(cmd, timeout=60, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        assert result.returncode == 0 and b"ERROR:" not in result.stdout, result.stdout
        with output.open("rb") as stream:
            header = stream.read(512)
        assert header.startswith(b"RIFF") and b"avih" in header, header[:40]
        width, height = struct.unpack_from("<II", header, header.index(b"avih") + 8 + 32)
        assert (width, height) == expected, (mode, forced, (width, height), expected)
        print("PASS", mode, "forced", forced, width, height)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="CM movie ") as folder:
        run_test(args.editor.resolve(strict=True), Path(folder))
