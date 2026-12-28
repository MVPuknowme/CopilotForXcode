"""Check project metadata and optionally inspect the actual Xcode build products."""
import argparse
import json
import os
import platform
import plistlib
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOST = "GitHub Copilot for Xcode"
SERVICE = HOST + " Extension"
BUNDLE_ID = "com.github.CopilotForXcode"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def check_project():
    for path in (ROOT / "bridgeLaunchAgent.plist", ROOT / "launchAgent.plist",
                 ROOT / "ExtensionPoint.appextensionpoint", ROOT / "EditorExtension/Info.plist"):
        require(ET.parse(path).getroot().get("version") == "1.0", f"Invalid plist version in {path}")
        plistlib.loads(path.read_bytes())

    agent = plistlib.loads((ROOT / "bridgeLaunchAgent.plist").read_bytes())
    require(agent["Program"] == f"/Applications/{HOST}.app/Contents/Applications/CommunicationBridge",
            "Launch agent points outside the embedded bridge")
    require(agent["MachServices"].get(agent["Label"]) is True, "Bridge service label mismatch")

    scheme = ROOT / "Copilot for Xcode.xcodeproj/xcshareddata/xcschemes/Copilot for Xcode.xcscheme"
    plan = ET.parse(scheme).find("./TestAction/TestPlans/TestPlanReference[@default='YES']")
    require(plan is not None and plan.get("reference") == "container:TestPlan.xctestplan",
            "Host scheme must use the shared test plan")
    targets = json.loads((ROOT / "TestPlan.xctestplan").read_text())["testTargets"]
    selected = [(t["target"]["containerPath"], t["target"]["identifier"])
                for t in targets if t.get("enabled", True)]
    declared = []
    for package in ("Core", "Tool"):
        manifest = subprocess.check_output(["swift", "package", "--package-path", str(ROOT / package),
                                            "dump-package"])
        declared.extend(("container:" + package, t["name"])
                        for t in json.loads(manifest)["targets"] if t["type"] == "test")
    require(declared and sorted(declared) == sorted(selected),
            f"Check TestPlan.xctestplan for duplicate or missing targets: {set(declared) ^ set(selected)}")
    print(f"Shared test plan includes all {len(declared)} Swift test targets.")


def executable(path):
    require(path.is_file() and os.access(path, os.X_OK) and path.stat().st_size > 0,
            f"Missing or unusable executable: {path}")


def check_bundle(bundle, identifier):
    info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == identifier, f"Unexpected bundle ID in {bundle}")
    executable(bundle / "Contents/MacOS" / info["CFBundleExecutable"])


def check_products(products):
    debug = products.name == "Debug"
    require(debug or products.name == "Release", "Expected a Debug or Release products directory")
    app = products / (HOST + (" Dev" if debug else "") + ".app")
    base = ("dev." if debug else "") + BUNDLE_ID
    embedded = app / "Contents/Applications"
    service = embedded / (SERVICE + ".app")
    check_bundle(app, base)
    check_bundle(service, base + ".ExtensionService")
    check_bundle(app / "Contents/PlugIns/Copilot.appex", base + ".EditorExtension")
    for tool in ("Helper", "CommunicationBridge"):
        executable(embedded / tool)
    if debug:
        check_bundle(products / "SandboxedClientTester.app", BUNDLE_ID + ".SandboxedClientTester")

    for bundle in (app, service):
        for suffix, arch in (("", "x86_64"), ("-arm64", "arm64")):
            server = bundle / "Contents/Resources" / ("copilot-language-server" + suffix)
            executable(server)
            subprocess.run(["lipo", str(server), "-verify_arch", arch], check=True)
    # Launch only the executable selected by SystemUtils on this Mac. No sign-in.
    suffix = "-arm64" if platform.machine() == "arm64" else ""
    native = service / "Contents/Resources" / ("copilot-language-server" + suffix)
    expected = json.loads((ROOT / "Server/package.json").read_text())["dependencies"]["@github/copilot-language-server"]
    version = subprocess.check_output([str(native), "--version"], text=True, timeout=20).strip()
    require(version == expected, f"Expected language server {expected}, found {version}")
    print(f"Native language server {version} on {platform.machine()}.")
    assets = service / "Contents/Resources/webViewDist"
    for resource in ("terminal/terminal.js", "terminal/terminal.html", "diffView/diffView.js",
                     "diffView/diffView.html", "diffView/css/style.css"):
        path = assets / resource
        require(path.is_file() and path.stat().st_size, f"Missing or empty resource: {path}")
    print(f"Verified {products.name} bundles, executables, server architectures and web views.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--products", type=Path, help="Xcode Build/Products/Debug or Release")
    args = parser.parse_args()
    if args.products:
        check_products(args.products)
    else:
        check_project()
