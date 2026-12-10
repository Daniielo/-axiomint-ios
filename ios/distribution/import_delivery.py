"""Import a reviewed GitHub device build into the private AltStore catalogue."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from publish import metadata, publish


def import_delivery(repository, destination, base_url):
    def git(*args):
        return subprocess.run(["git", "-C", str(repository), *args], check=True, stdout=subprocess.PIPE).stdout

    git("fetch", "--no-tags", "origin",
        "refs/heads/main:refs/remotes/origin/main",
        "refs/heads/ios-delivery:refs/remotes/origin/ios-delivery")
    ref = git("rev-parse", "refs/remotes/origin/ios-delivery").decode().strip()
    receipt = json.loads(git("show", f"{ref}:delivery.json"))
    main = git("rev-parse", "refs/remotes/origin/main").decode().strip()
    if receipt["source_commit"] != main:
        raise ValueError("La compilación en cola no corresponde al código actual de main.")
    if any(type(receipt[key]) is not int or receipt[key] < 1 for key in ("run", "attempt")):
        raise ValueError("Identificación de compilación inválida.")
    version = f"{receipt['run']}.{receipt['attempt']}"
    ipa = git("show", f"{ref}:AxiomINT-unsigned.ipa")
    if sha256(ipa).hexdigest() != receipt["sha256"]:
        raise ValueError("El SHA-256 del IPA no coincide con el de GitHub.")
    with TemporaryDirectory() as temporary:
        package = Path(temporary) / "AxiomINT-unsigned.ipa"
        package.write_bytes(ipa)
        if metadata(package)["CFBundleVersion"] != version:
            raise ValueError("El número de compilación no coincide con el de GitHub.")
        return publish(package, destination, base_url)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repository", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("base_url")
    args = parser.parse_args()
    print(import_delivery(args.repository, args.destination, args.base_url))
