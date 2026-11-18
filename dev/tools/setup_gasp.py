"""Build the Godot data from a local Game Animation Sample 5.7 project."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
FILES = (ROOT / "dev/tools/local-data.txt").read_text(encoding="utf-8").splitlines()
HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def prepare_sample(source, dest):
    config = json.loads(source.read_text(encoding="utf-8-sig"))
    if config.get("EngineAssociation") != "5.7":
        raise ValueError("This installer expects the Unreal Engine 5.7 sample.")
    for name in ("Levels/DefaultLevel.umap", "Levels/NPCLevel.umap",
                 "Characters/UEFN_Mannequin/Animations"):
        if not (source.parent / "Content" / name).exists():
            raise ValueError(f"Missing sample content: {name}")
    plugins = config.setdefault("Plugins", [])
    for plugin in plugins:
        if plugin["Name"] == "PythonScriptPlugin":
            plugin["Enabled"] = True
            break
    else:
        plugins.append({"Name": "PythonScriptPlugin", "Enabled": True})
    print("Copying the sample to an isolated workspace...", flush=True)
    dest.mkdir()
    for folder in ("Config", "Content"):
        shutil.copytree(source.parent / folder, dest / folder)
    project = dest / "GameAnimationSample.uproject"
    project.write_text(json.dumps(config), encoding="utf-8")
    return project


def export_sample(source, editor, work, env):
    project = prepare_sample(source, work / "UE")
    cache = work / ".godot"
    cache.mkdir(exist_ok=True)
    script = work / "dev/tools/setup_unreal.py"
    args = [editor, project, f"-ExecutePythonScript={script}", "-unattended",
            "-NoSplash", "-NoMouse", "-NoSound", "-NoP4", "-NoLiveCoding",
            "-RenderOffscreen", "-NoAutoLoadPackages", f"-abslog={work / 'unreal.log'}"]
    print("Exporting with Unreal Editor. Initial loading can take a few minutes.", flush=True)
    with subprocess.Popen(args, cwd=work, env=env, creationflags=HIDDEN,
                          stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT) as proc:
        try:
            last = "Loading"
            started = time.monotonic()
            while proc.poll() is None:
                marker = cache / "step.txt"
                stage = marker.read_text(encoding="utf-8") if marker.exists() else "Loading"
                manifest = Path(env["GASP_ARCHIVE"]) / "manifest.csv"
                if stage == "archive_gasp" and manifest.exists():
                    count = manifest.read_bytes().count(b"\n") - 1
                    stage += f" ({max(0, count)}/1374)"
                if stage and stage != last:
                    print("  " + stage, flush=True)
                    last = stage
                if time.monotonic() - started > 7200:
                    raise RuntimeError("Unreal export timed out")
                time.sleep(2)
        except BaseException:
            proc.kill()
            raise
    if proc.returncode or not (cache / "export.ok").exists():
        raise RuntimeError(f"Unreal export failed at {last}. See unreal.log.")


def copy_tools(work):
    for name in ("dev/tools", "dev/tests", "mechanics", "scenes", "integrations", "ui", "assets"):
        for src in (ROOT / name).rglob("*"):
            if src.is_file() and src.suffix in {".gd", ".gdshader", ".py", ".ttf", ".glb", ".tres", ".tscn", ".txt"}:
                out = work / src.relative_to(ROOT)
                out.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, out)
    (work / "assets/audio").mkdir(exist_ok=True, parents=True)
    for name in ("project.godot", "icon.svg"):
        shutil.copyfile(ROOT / name, work / name)


def environment(work):
    return dict(os.environ, GASP_ARCHIVE=str(work / "archive"),
                NATIVE_MOTION=str(work / ".godot/native"), PYTHONDONTWRITEBYTECODE="1")


def build(work, godot, env):
    # Prevent the editor from importing the source archive or the UE copy.
    for folder in ("UE", "archive"):
        (work / folder / ".gdignore").touch()
    env = dict(env, APPDATA=str(work / ".godot/user"))
    log = work / "build.log"

    def run(*cmd):
        line = subprocess.list2cmdline(cmd)
        print("  " + line, flush=True)
        with log.open("ab") as out:
            out.write(("\n" + line + "\n").encode())
            out.flush()
            start = out.tell()
            result = subprocess.run(cmd, env=env, cwd=work, stdout=out,
                                    stderr=subprocess.STDOUT, creationflags=HIDDEN,
                                    timeout=1800)
        with log.open("rb") as stream:
            stream.seek(start)
            text = stream.read().decode("utf-8", "replace")
        # UE's FBX files reference the artist's original TGA paths. These
        # packers replace the materials with exported PNGs or Godot materials.
        replaces_material = any(str(arg).endswith(("/native_pack.gd", "/pack_bench.gd",
                                                    "/pack_gasp_visuals.gd")) for arg in cmd)
        errors = [row for row in text.splitlines() if row.startswith(("SCRIPT ERROR:", "ERROR:"))]
        if replaces_material:
            errors = [row for row in errors
                      if row != "ERROR: Resource file not found: res:// (expected type: Texture2D)"
                      and not (row.startswith("ERROR: Can't open file from path 'res://")
                               and row.lower().endswith(".tga'."))]
        if result.returncode or errors:
            raise RuntimeError(f"Failed: {line}\n{text[-1200:]}\nSee build.log")

    def gd(script, *args):
        run(godot, "--headless", "--path", ".", "--script", "res://dev/" + script + ".gd",
            "--quit-after", "32000", "--", *args, "--no-mouse-capture")

    def python(script, *args):
        run(sys.executable, "-B", "dev/tools/" + script + ".py", *args)

    for name in ("D.png", "N.png"):
        image = work / ".godot/native" / name
        if not image.is_file() or image.stat().st_size == 0:
            raise RuntimeError(f"Unreal did not export {name}")
    print("Baking animation banks...", flush=True)
    for group in ("neutral", "traversal", "interactions", "library"):
        if group == "library":
            python("index_library")
        flags = [] if group == "neutral" else ["--" + group]
        gd("tools/native_fbx", *flags)
        python("native_features", *flags)
        gd("tools/native_pack" if not flags else "tools/pack_traversal", *flags)

    print("Building the obstacle course, NPCs, audio and character models...", flush=True)
    python("course_layout", "dev/tools/layout.json")
    python("bake_traversal")
    python("bake_benches")
    gd("tools/native_lean")
    gd("tools/pack_gasp_audio", "res://.godot/gasp_audit")
    for name in ("pack_bench", "pack_landscape", "pack_gasp_visuals"):
        gd("tools/" + name)

    print("Validating generated files and decoding all clips...", flush=True)
    python("local_data")
    # For a partial install, test the exact mix that will be on disk.
    for name in FILES:
        if (ROOT / name).is_file():
            shutil.copyfile(ROOT / name, work / name)
    run(godot, "--headless", "--path", ".", "--import", "--", "--no-mouse-capture")
    gd("tests/gasp_library_check")
    run(godot, "--headless", "--path", ".", "--fixed-fps", "60",
        "--quit-after", "90", "--", "--no-mouse-capture")


def executable(override, defaults, label):
    for candidate in [override] if override else defaults:
        if candidate and Path(candidate).is_file():
            return Path(candidate).resolve()
    raise ValueError(f"{label} not found. See docs/setup.md for path overrides.")


def choose_project(path):
    if not path:
        try:
            from tkinter.filedialog import askopenfilename
            path = askopenfilename(title="Select Game Animation Sample 5.7",
                                   filetypes=[("Unreal project", "*.uproject")])
        except ImportError:
            path = input("Path to GameAnimationSample.uproject: ").strip().strip('"')
    if not path:
        raise ValueError("No sample selected.")
    path = Path(path).resolve()
    if path.is_dir():
        path = path / "GameAnimationSample.uproject"
    if not path.is_file() or path.suffix.lower() != ".uproject":
        raise ValueError(f"Unreal project not found: {path}")
    return path


def pending():
    missing = []
    for name in FILES:
        target = ROOT / name
        if not target.resolve().is_relative_to(ROOT):
            raise ValueError(f"Unexpected destination: {name}")
        if not target.exists():
            missing.append(name)
        elif not target.is_file() or not target.stat().st_size:
            raise ValueError(f"Move the invalid file aside first: {target}")
    return missing


def install(work, missing):
    # Exclusive creation also protects files added during the conversion.
    created = []
    try:
        for name in missing:
            target = ROOT / name
            target.parent.mkdir(parents=True, exist_ok=True)
            with (work / name).open("rb") as src, target.open("xb") as dst:
                created.append(target)
                shutil.copyfileobj(src, dst)
    except BaseException:
        for path in created:
            path.unlink(missing_ok=True)
        raise


def main():
    if sys.version_info < (3, 10):
        raise ValueError("Python 3.10+ is required.")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sample", nargs="?", help="GameAnimationSample.uproject or its folder")
    parser.add_argument("--editor", default=os.environ.get("GASP_EDITOR"))
    parser.add_argument("--godot", default=os.environ.get("GODOT"))
    args = parser.parse_args()
    missing = pending()
    if not missing:
        print("All local files are present. Open project.godot in Godot 4.8.")
        return
    source = choose_project(args.sample)
    program_files = Path(os.environ.get("ProgramFiles", "C:/Program Files"))
    steam = Path(os.environ.get("ProgramFiles(x86)", "C:/Program Files (x86)")) / "Steam"
    editor = executable(args.editor, [
        program_files / "Epic Games/UE_5.7/Engine/Binaries/Win64/UnrealEditor-Cmd.exe",
        shutil.which("UnrealEditor-Cmd.exe")], "Unreal Editor 5.7")
    godot = executable(args.godot, [
        steam / "steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe",
        shutil.which("godot")], "Godot 4.8")
    version = subprocess.check_output([godot, "--headless", "--version"], text=True,
                                      creationflags=HIDDEN, timeout=30)
    if not version.strip().startswith("4.8."):
        raise ValueError(f"Expected Godot 4.8, found {version.strip()}")
    if shutil.disk_usage(tempfile.gettempdir()).free < 12 * 1024**3:
        raise ValueError("Free at least 12 GiB on the temporary drive before setup.")
    with tempfile.TemporaryDirectory(prefix="GASP-") as directory:
        # UE cannot match its content mount when TEMP uses an 8.3 alias.
        work = Path(directory).resolve()
        env = environment(work)
        copy_tools(work)
        try:
            if subprocess.call([sys.executable, "-B", "-c", "import numpy"], stderr=subprocess.DEVNULL):
                print("Installing NumPy in the temporary workspace...", flush=True)
                deps = work / ".godot/deps"
                subprocess.run([sys.executable, "-m", "pip", "install", "--target", deps,
                                "--only-binary=:all:", "numpy>=1.26,<3"], check=True)
                env["PYTHONPATH"] = str(deps)
            export_sample(source, editor, work, env)
            build(work, godot, env)
            install(work, missing)
        except (OSError, RuntimeError, subprocess.SubprocessError):
            logs = ROOT / ".godot/setup"
            logs.mkdir(exist_ok=True, parents=True)
            for name in ("unreal.log", "build.log"):
                if (work / name).exists():
                    shutil.copyfile(work / name, logs / name)
            print(f"Setup failed. Available logs are in {logs}", file=sys.stderr)
            raise
    print(f"Installed {len(missing)} files. Open project.godot in Godot 4.8 or use Run.cmd.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
