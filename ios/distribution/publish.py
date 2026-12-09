"""Prepare the static AltStore Classic source for an approved iPhone IPA."""
import argparse
from datetime import datetime, timezone
from hashlib import sha256
import json
from pathlib import Path
import plistlib
import re
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit
from zipfile import ZipFile

BUNDLE = "local.axiomint.privateapp"
SOURCE_ID = "local.axiomint.privateapp.source"
APP = "Payload/AxiomINT.app/"
ICON = Path(__file__).with_name("icon.png")
NUMBER = re.compile(r"[0-9]+(?:\.[0-9]+){0,2}")


def version_number(value):
    if not isinstance(value, str) or not NUMBER.fullmatch(value):
        raise ValueError("Versión inválida en el IPA")
    return tuple(int(part) for part in (value.split(".") + ["0", "0"])[:3])


def metadata(ipa):
    with ZipFile(ipa) as package:
        info = plistlib.loads(package.read(APP + "Info.plist"))
        if (info.get("CFBundleIdentifier") != BUNDLE
                or info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]
                or APP + "AxiomINT" not in package.namelist()):
            raise ValueError("El paquete no es AxiomINT para iPhone físico")
        return info


def publish(ipa, destination, base_url):
    url = urlsplit(base_url)
    if (url.scheme != "https" or not re.fullmatch(r"[a-z0-9-]+\.[a-z0-9-]+\.ts\.net", url.hostname or "")
            or url.username or url.password or url.query or url.fragment or url.path not in ("", "/")):
        raise ValueError("La fuente requiere un origen HTTPS privado de Tailscale")
    info = metadata(ipa)
    version, build, minimum = (info[key] for key in ("CFBundleShortVersionString", "CFBundleVersion", "MinimumOSVersion"))
    release = (version_number(version), version_number(build))
    version_number(minimum)
    content = ipa.read_bytes()
    digest = sha256(content).hexdigest()
    filename = f"AxiomINT-{version}-{build}-{digest[:12]}.ipa"
    base_url = base_url.rstrip("/")
    record = {
        "version": version, "buildVersion": build, "size": len(content), "minOSVersion": minimum,
        "date": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "downloadURL": f"{base_url}/{filename}", "sha256": digest,
    }
    destination.mkdir(parents=True, exist_ok=True)
    source = destination / "source.json"
    history = []
    if source.exists():
        history = json.loads(source.read_text())["apps"][0]["versions"]
        latest = history[0]
        if release <= (version_number(latest["version"]), version_number(latest["buildVersion"])):
            if latest["downloadURL"] == record["downloadURL"] and (destination / filename).read_bytes() == content:
                return source
            raise ValueError("No se publicará un número de versión igual o anterior")
    catalog = {"name": "AxiomINT privado", "identifier": SOURCE_ID, "apps": [{
        "name": "AxiomINT", "bundleIdentifier": BUNDLE, "developerName": "AxiomINT",
        "localizedDescription": "Cliente privado de solo lectura para AxiomINT mediante Tailscale.",
        "iconURL": f"{base_url}/icon.png", "tintColor": "#7AF2CC",
        "versions": [record, *history], "appPermissions": {"entitlements": [], "privacy": {}},
    }]}
    with TemporaryDirectory(dir=destination.parent) as temporary:
        scratch = Path(temporary)
        for name, data in ((filename, content), ("icon.png", ICON.read_bytes()),
                           ("source.json", (json.dumps(catalog, ensure_ascii=False, indent=2) + "\n").encode())):
            path = scratch / name
            path.write_bytes(data)
            path.replace(destination / name)
    return source


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("base_url")
    args = parser.parse_args()
    print(publish(args.ipa, args.destination, args.base_url))


if __name__ == "__main__":
    main()
