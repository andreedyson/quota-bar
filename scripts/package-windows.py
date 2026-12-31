"""Build a standalone buyer archive on macOS or Windows with .NET 10."""
import hashlib
import json
from pathlib import Path
import subprocess
import shutil
import zipfile

root = Path(__file__).resolve().parents[1]
project = root / "Windows"
build = root / "build"
output = build / "windows"
archive = build / "QuotaBar-windows-x64.zip"

subprocess.run(["dotnet", "run", "--project", root / "Tests/Windows", "-c", "Release"], check=True)
subprocess.run(["dotnet", "publish", project, "-c", "Release", "-o", output], check=True)
assets = json.loads((project / "obj/project.assets.json").read_text())
files = {
    "QuotaBar.exe": output / "QuotaBar.exe",
    "MULAI-DI-SINI.txt": project / "MULAI-DI-SINI.txt",
    "LICENSE.txt": root / "LICENSE",
    "Licenses/LobeHub.txt": project / "Logos/LICENSE.txt",
}
config = project / "bin/Release/net10.0-windows/win-x64/QuotaBar.runtimeconfig.json"
frameworks = json.loads(config.read_text())["runtimeOptions"]["includedFrameworks"]
sdk = Path(shutil.which("dotnet")).resolve().parent
for runtime in ["NETCore", "WindowsDesktop"]:
    package = f"Microsoft.{runtime}.App.Runtime.win-x64"
    version = next(f["version"] for f in frameworks if f["name"] == f"Microsoft.{runtime}.App")
    folders = [Path(base) / package.lower() / version for base in assets["packageFolders"]]
    folders.append(sdk / "packs" / package / version)
    folder = next(path for path in folders if path.is_dir())
    for notice in folder.iterdir():
        if notice.name.lower().startswith(("license", "third-party-notices")):
            files[f"Licenses/{runtime}-{notice.name}"] = notice

with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as bundle:
    for name, path in files.items():
        bundle.write(path, name)
with zipfile.ZipFile(archive) as bundle:
    if bundle.testzip() is not None:
        raise RuntimeError("ZIP integrity check failed")
digest = hashlib.sha256(archive.read_bytes()).hexdigest()
archive.with_suffix(".zip.sha256").write_bytes(f"{digest}  {archive.name}\n".encode())
print(archive, digest)
