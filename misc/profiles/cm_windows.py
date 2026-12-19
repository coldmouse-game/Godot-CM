"""Build the same x64 backend set for CM's Windows editor and export templates.

Run from the repository root with SCons. For example:
    scons profile=misc/profiles/cm_windows.py target=editor
    scons profile=misc/profiles/cm_windows.py target=template_release
    scons profile=misc/profiles/cm_windows.py target=template_debug

Large worlds need a matching double-precision editor and templates. SCons puts
".double" before the architecture in each binary name, so older single builds
can coexist. Pass precision=single explicitly for small-world comparisons or
for a legacy GDExtension built with float real_t.

Keep optimization target-specific (SCons's default). Explicit command-line
overrides still work, including accesskit=yes when the SDK is installed.
"""

from SCons.Script import ARGUMENTS

# Platform detection in SConstruct overwrites profile values for these two
# options unless they are set in ARGUMENTS. Preserve explicit CLI overrides.
ARGUMENTS.setdefault("arch", "x86_64")
ARGUMENTS.setdefault("d3d12", "no")

platform = "windows"
# Keep character-scale precision in both Godot transforms and Jolt positions
# even when connected players are millions of metres apart.
precision = "double"
extra_suffix = "cm"
use_static_cpp = True
debug_symbols = False

# Forward+ with Compatibility available as a diagnostic fallback. No external
# Direct3D 12 or AccessKit SDKs are required to reproduce this profile.
vulkan = True
opengl3 = True
angle = False
accesskit = False

# Desktop 3D co-op uses ENet, scene replication and Jolt. Do not ship XR
# runtimes, camera capture or the WebRTC transport on this target.
module_openxr_enabled = False
module_mobile_vr_enabled = False
module_webrtc_enabled = False
module_camera_enabled = False
module_enet_enabled = True
module_multiplayer_enabled = True
module_jolt_physics_enabled = True
