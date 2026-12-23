# Runs the Bylund Professions tests outside the game: Python + lupa.   python Tools/tests/run.py [model|real|addon|guide|looks|once|rounds]
import os, sys
try:
    from lupa.lua51 import LuaRuntime   # the same version as WoW
except ImportError:
    from lupa import LuaRuntime
HERE = os.path.dirname(os.path.abspath(__file__))
SUITES = {"model": "model_tests.lua", "real": "real_tests.lua", "addon": "addon_tests.lua", "guide": "guide_tests.lua", "looks": "looks_tests.lua",
          "once": "guide_tests.lua", "rounds": "guide_tests.lua"}   # whole routes, for each way of shopping
bad = False
for name in sys.argv[1:] or SUITES:
    lua = LuaRuntime(unpack_returned_tuples=True)
    g = lua.globals()
    g.ADDON_DIR = os.path.dirname(os.path.dirname(HERE)).replace("\\", "/")
    g.PART = name if name in ("once", "rounds") else None
    g.MOCK_PATH = os.path.join(HERE, "mock_wow.lua").replace("\\", "/")
    print("==", name, g._VERSION, flush=True)
    try:
        with open(os.path.join(HERE, SUITES[name]), encoding="utf-8") as f:
            ok = lua.execute(f.read())
    except Exception as e:
        print("LUA ERROR:", e)
        ok = False
    bad = bad or not ok
sys.exit(1 if bad else 0)
