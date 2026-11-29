"""Run Sightline's mocked tests.

The game isn't available outside WoW, so these tests load the addon (and its
libraries, in .toc order) into Lua with a mock of the parts of the WoW API it
uses. They catch logic bugs and crashes before you ever /reload. They can't
prove how the real game behaves, so still test in game before a release.

Setup (once):   pip install lupa
Run:            python tests/run_tests.py        (add -v for each test's output)
"""

import sys
from pathlib import Path

try:
    import lupa
except ImportError:
    sys.exit("lupa is not installed. Run:  pip install lupa")

TESTS = Path(__file__).resolve().parent
ROOT = TESTS.parent
ADDON = (ROOT / "Sightline.lua").as_posix()
VERBOSE = "-v" in sys.argv

# The smoke test's mock line that legacy/modern variants replace.
MOCK_LINE = "UIParent = widget(); UISpecialFrames = {}; ColorPickerFrame = widget()"
MODERN = (MOCK_LINE + "; ColorPickerFrame.SetupColorPickerAndShow = function(self, info) "
          "info.swatchFunc(); info.opacityFunc() end; "
          "ColorPickerFrame.GetColorRGB = function() return 0.5,0.5,0.5 end; "
          "ColorPickerFrame.GetColorAlpha = function() return 0.8 end; "
          "Settings = { RegisterCanvasLayoutCategory = function() return {} end, "
          "RegisterAddOnCategory = function() end }")
LEGACY = ("UIParent = widget(); UISpecialFrames = {}; "
          "ColorPickerFrame = { Hide=function() end, SetColorRGB=function() end, "
          "GetColorRGB=function() return 0.2,0.3,0.4 end }; "
          "ShowUIPanel = function(f) LEGACY_PICKER_SHOWN = true end; "
          "OpacitySliderFrame = { GetValue=function() return 0.25 end }; "
          "InterfaceOptions_AddCategory = function() end")


def read(name):
    return (TESTS / name).read_text(encoding="utf-8")


def runtime(pre=""):
    L = lupa.LuaRuntime()
    L.execute(f'arg = {{"{ADDON}"}}')
    if not VERBOSE:
        # Keep the test output to one line per test
        L.execute("print = function() end; io.write = function() end")
    if pre:
        L.execute(pre)
    return L


def smoke_head():
    """Mocks + addon load from smoke.lua, without its scenario steps."""
    src = read("smoke.lua")
    return src[: src.index("local function fire(name, ...)")]


def run(label, fn):
    try:
        fn()
        print(f"PASS  {label}")
        return True
    except Exception as e:  # noqa: BLE001
        first = str(e).strip().splitlines()[0] if str(e).strip() else repr(e)
        print(f"FAIL  {label}\n      {first}")
        return False


def t_smoke(variant):
    def go():
        src = read("smoke.lua")
        src = src.replace(MOCK_LINE, MODERN if variant == "modern" else LEGACY)
        L = runtime("MenuUtil = {}; Menu = {}" if variant == "modern" else "")
        L.execute(src.replace('print("SMOKE OK")', 'SMOKE_DONE = true'))
        assert L.eval("SMOKE_DONE == true"), "smoke test did not finish"
        if variant == "legacy":
            assert L.eval("LEGACY_PICKER_SHOWN == true"), "older color picker was not used"
    return go


def t_file(name, done_marker):
    def go():
        L = runtime()
        src = read(name)
        L.execute(src.replace(f'print("{done_marker}")', "TEST_DONE = true"))
        assert L.eval("TEST_DONE == true"), f"{name} did not finish"
    return go


def t_appended(name, done_marker, pre=""):
    def go():
        L = runtime(pre)
        body = read(name).replace(f'print("{done_marker}")', "TEST_DONE = true")
        body = body.replace(f'io.write("\\n{done_marker}\\n")', "TEST_DONE = true")
        L.execute(smoke_head() + body)
        assert L.eval("TEST_DONE == true"), f"{name} did not finish"
    return go


def main():
    results = [
        run("smoke, older clients (Classic UI fallbacks)", t_smoke("legacy")),
        run("smoke, newer clients (retail/Forever UI)", t_smoke("modern")),
        run("hostile/friendly unit selection", t_file("behavior.lua", "BEHAVIOR OK")),
        run("party list order (threat, roles, hidden values)", t_file("order.lua", "ORDER OK")),
        run("minimap button, Classic-style client", t_appended("minimap.lua", "MINIMAP (LibDBIcon) OK")),
        run("minimap button, retail/Forever-style client",
            t_appended("minimap.lua", "MINIMAP (LibDBIcon) OK", "AddonCompartmentFrame = {}")),
        run("/stm probe diagnostic", t_appended("probe.lua", "PROBE OK")),
    ]
    passed = sum(results)
    print(f"\n{passed}/{len(results)} passed")
    sys.exit(0 if passed == len(results) else 1)


if __name__ == "__main__":
    main()
