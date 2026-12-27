"""Check the Blink patch series and, when available, its replayed Chromium source."""
from collections import Counter
import os
from pathlib import Path
import re

paths = {
    "common/renderer_preferences/profile_fingerprint_state.cc": "ProfileFingerprintState::Snapshot",
    "public/common/renderer_preferences/profile_fingerprint_state.h": "ProfileFingerprintState",
    "renderer/core/html/canvas/html_canvas_element.cc": "image_bitmap = Snapshot(kBackBuffer)",
    "renderer/core/offscreencanvas/offscreen_canvas.cc": "OffscreenCanvas::convertToBlob",
    "renderer/modules/canvas/canvas2d/base_rendering_context_2d.cc": "return image_data;",
    "renderer/modules/webaudio/offline_audio_context.cc": "resolver->Resolve(rendered_buffer.Get())",
    "renderer/modules/webgl/webgl_rendering_context_base.cc": "ContextGL()->ReadPixels(",
    "renderer/modules/webgl/webgl2_rendering_context_base.cc": "ContextGL()->ReadPixels(",
}
mutation = re.compile(
    r"Apply(?:Canvas\w*|WebGLReadPixels|AudioChannel)Noise|DeriveNoiseSeed|fp_elem_size"
)
# Account for added and removed call sites per file even on hosts without Chromium.
changes = {name: Counter() for name in paths}
for patch in sorted((Path(__file__).resolve().parents[1] / "patches").glob("*.patch")):
    active = None
    for line in patch.read_text().splitlines():
        if line.startswith("diff --git "):
            active = changes.get(line.split(" b/")[-1].removeprefix("third_party/blink/"))
        elif active is not None and line.startswith(("+", "-")):
            for token in mutation.findall(line):
                active[token] += 1 if line[0] == "+" else -1

for name, counts in changes.items():
    if not counts or any(counts.values()):
        raise SystemExit(f"Unbalanced content mutations in {name}: {counts}")

source = os.environ.get("TITANIUM_REPLAY_SRC")
if source:
    for name, native in paths.items():
        text = (Path(source) / "third_party/blink" / name).read_text()
        if native not in text or mutation.search(text):
            raise SystemExit(f"Unexpected readback path in {name}")
    print("PASS: checked eight replayed Blink files")
else:
    print("Patch accounting passed. Set TITANIUM_REPLAY_SRC for source checks.")
