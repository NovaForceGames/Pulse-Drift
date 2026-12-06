"""Verify offline native Android app launch and real localized WebView UI."""
from os import environ
import re
import subprocess
from time import monotonic, sleep
from xml.etree import ElementTree as ET

SERIAL = environ["PULSE_QA_ANDROID_SERIAL"]
PACKAGE = "games.novaforce.pulsedrift"
ACTIVITY = PACKAGE + "/.ProductionActivity"
UI = "/sdcard/pulse-ci-window.xml"


def adb(*args, timeout=20, required=True):
    response = subprocess.run(["adb", "-s", SERIAL, *args], text=True,
                              capture_output=True, timeout=timeout)
    if required and response.returncode:
        raise RuntimeError(response.stderr.strip() or response.stdout.strip())
    return response.stdout.strip()


def start():
    response = adb("shell", "am", "start", "-W", "-n", ACTIVITY, timeout=30)
    assert "Status: ok" in response and PACKAGE in response, response


def await_node(text, budget=75):
    end = monotonic() + budget
    last = []
    while monotonic() < end:
        try:
            adb("shell", "uiautomator", "dump", "--compressed", UI, timeout=12)
            # XML is read with Android accessibility and no console credentials.
            root = ET.fromstring(adb("exec-out", "cat", UI))
            last = [n.get("text", "") or n.get("content-desc", "") for n in root.iter("node")]
            for node in root.iter("node"):
                if any(text.casefold() in node.get(attr, "").casefold() for attr in ("text", "content-desc")):
                    return node
        except (ET.ParseError, subprocess.TimeoutExpired, RuntimeError):
            pass
        sleep(1)
    raise AssertionError("Expected Android accessibility text not visible: " + text + "; visible=" + repr(last[:28]))


def locale(tag, label):
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "cmd", "locale", "set-app-locales", PACKAGE, "--user", "0", "--locales", tag)
    applied = adb("shell", "cmd", "locale", "get-app-locales", PACKAGE, "--user", "0")
    assert tag in applied, applied
    start()
    node = await_node(label)
    print("Pulse Drift native Android: offline menu verified for", tag, flush=True)
    return node


assert environ.get("GITHUB_ACTIONS") == "true" and SERIAL == "emulator-5574"
assert adb("shell", "settings", "get", "global", "airplane_mode_on") == "1"
locale("en-US", "LEVEL 1")
turkish = locale("tr-TR", "SEVİYE 1")
bounds = re.fullmatch(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", turkish.get("bounds", ""))
assert bounds, "Level 1 control bounds not available"
x1, y1, x2, y2 = map(int, bounds.groups())
assert x2 > x1 and y2 > y1, "Level 1 control is not visible"
adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))
await_node("Duraklat", budget=25)
adb("shell", "input", "keyevent", "KEYCODE_HOME")
sleep(1)
start()
await_node("DURAKLATILDI", budget=30)
print("Pulse Drift native Android: Level 1 starts and remains paused after return.", flush=True)
locale("de-DE", "LEVEL 1")
print("Pulse Drift native Android: unsupported locale falls back to English.", flush=True)
