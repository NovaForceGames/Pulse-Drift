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
        failure = response.stderr.strip() or response.stdout.strip()
        if "device '" + SERIAL + "' not found" in failure:
            raise ConnectionError("Android emulator disconnected during the device test.")
        raise RuntimeError(failure)
    return response.stdout.strip()


def start():
    response = adb("shell", "am", "start", "-W", "-n", ACTIVITY, timeout=30)
    assert "Status: ok" in response and PACKAGE in response, response


def await_node(text, budget=75):
    end = monotonic() + budget
    last = []
    reason = ""
    while monotonic() < end:
        try:
            adb("shell", "rm", "-f", UI)
            dumped = adb("shell", "uiautomator", "dump", UI, timeout=15)
            if "dumped to:" not in dumped:
                reason = dumped
                sleep(1)
                continue
            root = ET.fromstring(adb("exec-out", "cat", UI))
            last = [n.get("text", "") or n.get("content-desc", "") for n in root.iter("node")]
            for node in root.iter("node"):
                if any(text.casefold() in node.get(attr, "").casefold() for attr in ("text", "content-desc")):
                    return node
        except (ET.ParseError, subprocess.TimeoutExpired, RuntimeError) as e:
            reason = str(e)
        sleep(1)
    focus = adb("shell", "dumpsys", "window", required=False)
    print("Synthetic emulator focus:", next((line.strip() for line in focus.splitlines()
          if "mCurrentFocus" in line and PACKAGE in line), "Pulse Drift was not focused"), flush=True)
    pid = adb("shell", "pidof", PACKAGE, required=False)
    if pid and pid.split()[0].isdigit():
        app_log = adb("logcat", "-d", "-t", "1500", "--pid=" + pid.split()[0], required=False)
        relevant = [line for line in app_log.splitlines() if any(word in line for word in
                    ("ERR_", "CONSOLE", "FATAL EXCEPTION", "net::", "chromium", "WebView"))]
        print("Synthetic app diagnostics:", "\n".join(relevant[-18:]), flush=True)
    else:
        print("Pulse Drift process unavailable after Android start.", flush=True)
    raise AssertionError("Expected Android text not visible: " + text + "; dump=" + reason + "; visible=" + repr(last[:28]))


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
