"""Exercise CM's editor-only JSON test runner against a disposable project."""

import argparse
import json
from pathlib import Path
from subprocess import PIPE, STDOUT, run
from tempfile import TemporaryDirectory

SCENE = """[gd_scene load_steps=2 format=3]

[sub_resource type="GDScript" id="Script"]
script/source = "extends Node
var hits := 0
var motion := Vector2.ZERO
var loaded := false
var elapsed := 0

func _physics_process(_dt):
    elapsed += 1
    if elapsed == 8:
        var late = Node.new()
        late.name = \\"Late\\"
        add_child(late)

func _ready():
    loaded = FileAccess.file_exists(\\"user://sentinel.txt\\")
    var file = FileAccess.open(\\"user://sentinel.txt\\", FileAccess.WRITE)
    file.store_string(\\"persistent\\")
    file.close()

func _input(event):
    if event is InputEventKey and event.pressed and event.keycode==KEY_SPACE:
        hits+=1
    if event is InputEventMouseMotion:
        motion+=event.screen_relative
"

[node name="Fixture" type="Node"]
script = SubResource("Script")

[node name="Start" type="Button" parent="."]
offset_right = 140.0
offset_bottom = 62.0
text = "Test button"

[node name="Other" type="Node" parent="."]
"""


def test_suite(engine: Path, project: Path, render: bool) -> None:
    (project / "project.godot").write_text(
        'config_version=5\n[application]\nconfig/name="CM Probe Fixture"\nrun/main_scene="res://main.tscn"\n',
        encoding="utf-8",
    )
    (project / "main.tscn").write_text(SCENE, encoding="utf-8")

    def case(name, steps, expected=0, timeout=240, display=False, profile=None, realtime=False):
        folder = project / name
        spec = project / f"{name}.json"
        if isinstance(steps, str):
            spec.write_text(steps, encoding="utf-8")
        else:
            spec.write_text(json.dumps({"schema": 1, "steps": steps, "timeout_ticks": timeout}), encoding="utf-8")
        command = [str(engine), "--path", str(project), "--quit-after", "300"]
        if not realtime:
            command.extend(["--fixed-fps", "60"])
        if not display:
            command.append("--headless")
        profile = profile or project / "saved profiles" / name
        command.extend(["--cm-user-dir", str(profile), "--cm-probe", str(spec), "--cm-out", str(folder)])
        result = run(command, timeout=40, stdout=PIPE, stderr=STDOUT, encoding="utf-8", errors="replace")
        report_path = folder / "report.json"
        assert report_path.is_file(), (name, result.returncode, result.stdout)
        report = json.loads(report_path.read_text(encoding="utf-8"))
        assert report["schema"] == 1 and report["ok"] == (expected == 0), (name, report)
        assert report["exit_code"] == result.returncode == expected, (name, result.stdout, report)
        assert expected == 0 or report["failures"] or report["errors"], name
        print("PASS", name, result.returncode)
        return report

    isolated = project / "临时 user files" / "one"
    case("clean", [{"op": "expect", "property": "loaded", "equals": False}], profile=isolated)
    assert (isolated / "sentinel.txt").read_text() == "persistent"
    case("reload", [{"op": "expect", "property": "loaded", "equals": True}], profile=isolated)
    case("separate", [{"op": "expect", "property": "loaded", "equals": False}])
    for invalid in ["relative", "res://user", "user://another", "//example.invalid/data"]:
        cmd = [str(engine), "--headless", "--path", str(project), "--quit", "--cm-user-dir", invalid]
        bad = run(cmd, timeout=15, stdout=PIPE, stderr=STDOUT)
        assert bad.returncode != 0 and b"--cm-user-dir expects" in bad.stdout, (invalid, bad.stdout)
    print("PASS invalid user roots")
    result = case(
        "input",
        [
            {"op": "wait", "frames": 4},
            {"op": "expect", "path": "Missing", "property": "@exists", "equals": False},
            {"op": "tree", "depth": 2, "limit": 2},
            {"op": "focus", "path": "Start"},
            {"op": "expect", "property": "@focus", "path": "Start", "equals": True},
            {"op": "inspect", "path": "Start", "property": "text"},
            {"op": "key", "name": "Space", "down": True},
            {"op": "key", "name": "Space", "down": False},
            {"op": "expect", "property": "hits", "equals": 1},
            {"op": "mouse", "x": 11, "y": -2},
            {"op": "expect", "property": "motion", "equals": [11, -2], "tolerance": 0.01},
            {"op": "action", "name": "ui_left", "down": True},
            {"op": "action", "name": "ui_left", "down": False},
            {"op": "click", "button": 1, "x": 21, "y": 18, "down": True},
            {"op": "click", "button": 1, "x": 21, "y": 18, "down": False},
            {"op": "sample"},
        ],
    )
    tree = result["steps"][2]["tree"]
    assert len(tree["nodes"]) == 2 and tree["truncated"]
    assert result["steps"][5]["value"] == "Test button"
    assert result["steps"][-1]["metrics"]["objects"] > 0
    until = {
        "op": "wait_until", "path": "Late", "property": "@exists", "equals": True, "timeout_ticks": 15,
    }
    late = case("late_child", [until, {"op": "expect", "path": "Late", "property": "@type", "equals": "Node"}])
    assert len(late["steps"]) == 2 and 1 <= late["steps"][0]["waited_ticks"] <= 9
    immediately = case("immediate", [dict(until, path="Start")])
    assert immediately["steps"][0]["waited_ticks"] == 0
    timeout = case("no_child", [dict(until, path="Never", timeout_ticks=4)], 1)
    assert len(timeout["steps"]) == 1 and timeout["steps"][0]["waited_ticks"] == 4
    assert timeout["steps"][0]["value"] is False
    case("unreadable", [dict(until, property="missing", equals=None)], 1)
    case("zero_timeout", [dict(until, timeout_ticks=0)], 2)
    mismatch = case("mismatch", [{"op": "expect", "property": "hits", "equals": 39}], 1)
    assert mismatch["steps"][0]["value"] == 0
    case("missing", [{"op": "inspect", "path": "Absent", "property": "visible"}], 1)
    case("timeout", [{"op": "wait", "frames": 20}], 1, timeout=5)
    case("invalid", '{"schema": ', 2)
    case("types", [{"op": "key", "name": 32, "down": "yes"}], 2)
    case("unsupported", [{"op": "eval", "code": "ignored"}], 2)
    case("invalid_label", [{"op": "capture", "label": "../unexpected"}], 2)
    case("no_display", [{"op": "capture", "label": "headless"}], 2)
    profile_step = {"op": "profile_frames", "frames": 12, "warmup": 3}
    case("too_many_frames", [dict(profile_step, frames=36001)], 2)
    case("bad_warmup", [dict(profile_step, warmup=-1)], 2)
    case("fractional_frames", [dict(profile_step, frames=1.25)], 2)
    no_gpu = case("profile_headless", [profile_step], 2, realtime=True)
    assert "--headless" in no_gpu["failures"][0]["reason"]
    if render:
        synthetic = case("fixed_profile", [profile_step], 2, display=True)
        assert "--fixed-fps" in synthetic["failures"][0]["reason"]
        frames = case(
            "frame_times", [profile_step, dict(profile_step, frames=1, warmup=0), {"op": "sample"}],
            display=True, realtime=True, timeout=900,
        )
        assert len(frames["steps"]) == 3
        for index, count in enumerate([12, 1]):
            sample = frames["steps"][index]["profile"]
            assert sample["frames"] == count
            assert sample["warmup"] == (3 if index == 0 else 0)
            assert sample["size"][0] > 0 and sample["size"][1] > 0
            assert sample["peak_draw_calls"] > 0
            assert sample["adapter"] and sample["renderer"]
            assert 0 < sample["min_ms"] <= sample["p50_ms"] <= sample["p95_ms"] <= sample["p99_ms"] <= sample["max_ms"]
            assert abs(sample["mean_ms"] * sample["fps"] - 1000) < 0.01
            assert abs(sample["mean_ms"] * count - sample["duration_ms"]) < 0.01
        case("profile_timeout", [dict(profile_step, frames=36000)], 1, timeout=8, display=True, realtime=True)
        settings = (project / "project.godot").read_text(encoding="utf-8")
        for mode, expected in (("canvas_items", [640, 360]), ("viewport", [320, 180])):
            (project / "project.godot").write_text(
                settings + "\n[display]\nwindow/size/viewport_width=320\nwindow/size/viewport_height=180\n"
                'window/size/window_width_override=640\nwindow/size/window_height_override=360\n'
                f'window/stretch/mode="{mode}"\n',
                encoding="utf-8",
            )
            scaled = case(
                "scaled_" + mode,
                [profile_step, {"op": "capture", "label": "pixels"}],
                display=True, realtime=True, timeout=900,
            )
            observed = scaled["steps"][0]["profile"]["size"]
            captured = scaled["steps"][1]["size"]
            assert observed == captured == expected, (mode, observed, captured, expected)
        (project / "project.godot").write_text(settings, encoding="utf-8")
        visible = case("visible", [{"op": "wait", "frames": 30}, {"op": "capture", "label": "ui"}], display=True)
        assert (project / "visible" / "ui.png").stat().st_size > 200
        assert visible["steps"][-1]["size"][0] > 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    parser.add_argument("--render", action="store_true")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="CM probe ") as directory:
        test_suite(args.editor.resolve(strict=True), Path(directory), args.render)
