"""Table for Two bootstrap CLI. Python 3.11+, Docker Compose v2+, no pip install."""

import argparse
import getpass
import hashlib
import http.client
import json
import os
import platform
import re
import shutil
import socket
import subprocess
import sys
import tarfile
import tempfile
import uuid
import zipfile
from contextlib import contextmanager
from pathlib import Path

from tft_recipes import export_recipes, migrate, read_recipes

VERSION = "0.4.10"
IMAGE = "table-for-two:" + VERSION
TAR = f"table-for-two-{VERSION}-linux-amd64.tar"
FILES = {
    TAR,
    "compose.yaml",
    ".env.example",
    "backup.sh",
    "nginx-location.conf",
    "README.md",
    "release.json",
    "SHA256SUMS",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(*args):
    result = subprocess.run(
        args,
        capture_output=True,
        check=False,
        timeout=180,
        encoding="utf8",
        env={**os.environ, "COMPOSE_DISABLE_ENV_FILE": "1"},
    )
    if result.returncode:
        raise RuntimeError(
            f"{args[0]} {args[1]} failed: " + result.stderr[-400:].strip()
        )
    return result.stdout.strip()


def docker(*args):
    return run("docker", *args)


def checksum(file):
    if isinstance(file, Path):
        with file.open("rb") as stream:
            return checksum(stream)
    return hashlib.file_digest(file, "sha256").hexdigest()


def bundle(path, expected, dest=None, version=VERSION):
    tar = f"table-for-two-{version}-linux-amd64.tar"
    files = FILES - {TAR} | {tar}
    with path.open("rb") as f:
        require(checksum(f) == expected, "Deployment ZIP checksum mismatch")
        with zipfile.ZipFile(f) as z:
            require(
                sorted(z.namelist()) == sorted("deploy/" + name for name in files),
                "Unexpected deployment files",
            )
            manifest = json.loads(z.read("deploy/release.json"))
            require(
                manifest["release"] == version
                and manifest["schema"] in ("004", "005", "006", "007","008","009","010")
                and manifest["api"] == 1,
                "Unsupported release",
            )
            sums = {}
            for line in z.read("deploy/SHA256SUMS").decode().splitlines():
                sha, name = line.split("  ")
                sums[name] = sha
            require(
                set(sums) == files - {"SHA256SUMS"}
                and sums[tar] == manifest["sha256"][tar],
                "Incomplete checksums",
            )
            for name in files:
                with z.open("deploy/" + name) as src:
                    if dest:
                        with (dest / name).open("xb") as out:
                            shutil.copyfileobj(src, out)
                        with (dest / name).open("rb") as file:
                            actual = checksum(file)
                    else:
                        actual = checksum(src)
                    if name in sums:
                        require(actual == sums[name], f"Invalid file: {name}")
            return manifest


def matches_image(actual, data, archive):
    """Accept a Docker config ID or its verified single-platform OCI manifest."""
    if actual == data["image_id"]:
        return True
    if not re.fullmatch("sha256:[a-f0-9]{64}", actual):
        return False
    name = f"table-for-two-{data['release']}-linux-amd64.tar"
    if archive.suffix == ".zip":
        with (
            zipfile.ZipFile(archive) as z,
            z.open("deploy/" + name) as src,
            tempfile.TemporaryDirectory() as temp,
        ):
            extracted = Path(temp) / name
            with extracted.open("xb") as dst:
                shutil.copyfileobj(src, dst)
            return matches_image(actual, data, extracted)
    require(checksum(archive) == data["sha256"][name], "Image archive changed")
    with tarfile.open(archive) as tar:

        def read_file(path):
            member = tar.getmember(path)
            require(
                member.isfile() and member.size <= 1024 * 1024, "Invalid OCI metadata"
            )
            with tar.extractfile(member) as f:
                return f.read()

        manifests = json.loads(read_file("index.json"))["manifests"]
        if len(manifests) != 1 or manifests[0]["digest"] != actual:
            return False
        raw = read_file("blobs/sha256/" + actual[7:])
        return (
            "sha256:" + hashlib.sha256(raw).hexdigest() == actual
            and json.loads(raw)["config"]["digest"] == data["image_id"]
        )


def check_domain(name):
    require(
        len(name) <= 253
        and "." in name
        and not name.split(".")[-1].isdigit()
        and all(
            re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", s)
            for s in name.split(".")
        ),
        "Use a plain lowercase DNS name without scheme, port or path",
    )
    return name


def port_free(port):
    with socket.socket() as sock:
        try:
            sock.bind(("127.0.0.1", port))
        except OSError:
            return False
    return True


def check_host():
    require(
        not os.environ.get("DOCKER_HOST"),
        "Unset DOCKER_HOST; use a local Docker context",
    )
    require(
        docker("version", "--format", "{{.Server.Os}}/{{.Server.Arch}}")
        == "linux/amd64",
        "Requires linux/amd64 Docker",
    )
    version = docker("compose", "version", "--short")
    require(
        int(version.lstrip("v").split(".")[0]) >= 2,
        "Docker Compose plugin v2+ required",
    )
    print("Docker Compose", version)
    context = docker("context", "inspect", "--format", "{{.Endpoints.docker.Host}}")
    require(
        not os.environ.get("DOCKER_HOST")
        and context.startswith(("unix://", "npipe://")),
        "Use a local Docker context",
    )


def report(domain, port, base):
    require(1024 <= port <= 65535, "Invalid application port")
    print(
        "Install path",
        base,
        "state present"
        if (base / "state.json").is_file()
        else "no recorded installation",
    )
    while not base.exists():
        base = base.parent
    free = shutil.disk_usage(base).free
    print(
        platform.system(), platform.machine(), f"disk available {free // 1024**2} MiB"
    )
    if Path("/proc/meminfo").exists():
        print(
            *[
                s
                for s in Path("/proc/meminfo").read_text().splitlines()
                if s.startswith(("MemAvailable:", "SwapFree:"))
            ]
        )
    for n in (80, 443, port):
        print("TCP loopback", n, "free" if port_free(n) else "occupied or restricted")
    print(
        "Proxy binaries:", [p for p in ("nginx", "caddy", "apache2") if shutil.which(p)]
    )
    try:
        print("DNS", domain, sorted({v[4][0] for v in socket.getaddrinfo(domain, 443)}))
    except socket.gaierror:
        print("DNS pending; do not expose service yet")
    require(free >= 1024**3, "Need at least 1 GiB free for initial installation")


def proxy_config(domain, port):
    check_domain(domain)
    return f"""{domain} {{
    @down file {{
        root /var/lib/table-for-two-gate
        try_files /{domain}
    }}
    handle @down {{
        header Retry-After 120
        header X-TFT-Maintenance 1
        respond "Table for Two maintenance" 503
    }}
    handle {{
    request_body {{
        max_size 17825792
    }}
    reverse_proxy 127.0.0.1:{port}
    }}
}}
"""


@contextmanager
def lock(base):
    base.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (base / "maintenance.lock").open("a+b") as f:
        if os.name == "nt":
            import msvcrt

            f.seek(0)
            msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl

            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def save(base, state, name="state.json"):
    with tempfile.NamedTemporaryFile("w", dir=base, delete=False, encoding="utf8") as f:
        json.dump(state, f, indent=2)
        f.flush()
        os.fsync(f.fileno())
    os.replace(f.name, base / name)


def api(port, path, data=None, token=None, method=None):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=30)
    try:
        headers = {"Content-Type": "application/json"}
        if token:
            headers["Authorization"] = "Bearer " + token
        conn.request(
            method or ("GET" if data is None else "POST"),
            "/api/v1/" + path,
            json.dumps(data).encode() if data is not None else None,
            headers,
        )
        response = conn.getresponse()
        require(
            200 <= response.status < 300,
            f"API {path.split('?')[0]} returned {response.status}",
        )
        return json.loads(response.read() or b"{}")
    finally:
        conn.close()


def managed(state):
    project = state["project"]
    volume = state["volume"]
    labels = json.loads(
        docker("volume", "inspect", volume, "--format", "{{json .Labels}}")
    )
    require(
        (labels or {}).get("tft.install") == state["install_id"], "Unrecognized volume"
    )
    ids = docker(
        "ps", "-aq", "--filter", "label=com.docker.compose.project=" + project
    ).splitlines()
    require(len(ids) == 1, "Expected exactly one managed container")
    info = json.loads(docker("inspect", ids[0]))[0]
    mounted = [m.get("Name") for m in info["Mounts"] if m["Destination"] == "/data"]
    require(
        mounted == [volume] and info["Image"] == state["image_id"],
        "Wrong mount or image",
    )
    return info


def live(state):
    info = managed(state)
    require(
        info["State"].get("Health", {}).get("Status") == "healthy",
        "Service is not healthy",
    )
    bindings = info["NetworkSettings"]["Ports"]["8000/tcp"]
    require(
        bindings == [{"HostIp": "127.0.0.1", "HostPort": str(state["port"])}],
        "Wrong port mapping",
    )
    require(
        "TFT_SERVER_URL=https://" + state["domain"] in info["Config"]["Env"],
        "Wrong origin",
    )
    meta = api(state["port"], "instance")
    return validate_instance(state, meta)


def validate_instance(state, meta):
    require(
        1 in meta["api_majors"]
        and set(meta["features"])
        >= {"favorites", "menu_filters", "meal_table", "journal", "wishes"},
        "Unexpected API",
    )
    if state["instance_key"]:
        require(
            meta["instance_key"] == state["instance_key"] and meta["initialized"],
            "Family changed or missing",
        )
    require(bool(meta["instance_key"]) == meta["initialized"], "Inconsistent family")
    return meta


def install(base, project, domain, port, package, sha, apply=False):
    require(
        re.fullmatch("[a-z][a-z0-9-]{0,39}", project) and 1024 <= port <= 65535,
        "Invalid project or port",
    )
    check_domain(domain)
    env = {
        "TFT_IMAGE": IMAGE,
        "TFT_SERVER_URL": "https://" + domain,
        "TFT_PORT": str(port),
    }
    require(
        not any(os.getenv(k, v) != v for k, v in env.items()),
        "Conflicting TFT environment",
    )
    check_host()
    manifest = bundle(package, sha)
    wanted = {
        "project": project,
        "domain": domain,
        "port": port,
        "volume": project + "_data",
        "image_id": manifest["image_id"],
        "sha256": sha,
        "release": VERSION,
    }
    if (base / "state.json").exists():
        state = json.loads((base / "state.json").read_text())
        require(
            all(state[k] == v for k, v in wanted.items() if k != "image_id")
            and matches_image(state["image_id"], manifest, package),
            "Installation differs; do not overwrite",
        )
        require(
            state["phase"] == "ready",
            "Interrupted installation; inspect original project before retry",
        )
        live(state)
        print("Existing installation verified; no change")
        return
    require(port_free(port), "Application port occupied")
    require(
        not docker(
            "ps", "-aq", "--filter", "label=com.docker.compose.project=" + project
        ),
        "Existing Compose project",
    )
    require(
        wanted["volume"] not in docker("volume", "ls", "-q").splitlines(),
        "Existing volume, refusing adoption",
    )
    release = base / "releases" / VERSION
    require(not release.exists(), "Unregistered release directory")
    existing = docker("image", "ls", "--no-trunc", "-q", IMAGE)
    require(
        not existing or matches_image(existing, manifest, package),
        "Tag already points to another image",
    )
    print(
        "Plan:",
        VERSION,
        project,
        wanted["volume"],
        release,
        "127.0.0.1:" + str(port),
        "https://" + domain,
        "load TAR" if not existing else "reuse verified image",
    )
    print("Proxy snippets only. Existing sites, DNS and firewall remain untouched.")
    if not apply:
        return
    with lock(base):
        require(
            not (base / "state.json").exists(), "Installation changed during preview"
        )
        release.mkdir(parents=True, mode=0o700)
        require(bundle(package, sha, release) == manifest, "Release changed")
        (release / "Caddyfile.site").write_text(
            proxy_config(domain, port), encoding="ascii"
        )
        snippet = release / "nginx-location.conf"
        (release / "nginx.site").write_text(
            snippet.read_text()
            .replace("127.0.0.1:18080", f"127.0.0.1:{port}")
            .replace(
                "location / {",
                f"""location / {{
    if (-f /var/lib/table-for-two-gate/{domain}) {{
        add_header Retry-After 120 always;
        add_header X-TFT-Maintenance 1 always;
        return 503;
    }}""",
            )
        )
        android = base / "app-releases/android"
        android.mkdir(parents=True, exist_ok=True)
        android.chmod(0o755)
        override = release / "instance.json"
        override.write_text(
            json.dumps(
                {
                    "volumes": {"data": {"external": True, "name": wanted["volume"]}},
                    "services": {
                        "app": {"volumes": [f"{android}:/app-releases/android:ro"]}
                    },
                }
            )
        )
        if not existing:
            docker("image", "load", "-i", str(release / TAR))
        wanted["image_id"] = docker("image", "inspect", IMAGE, "--format", "{{.Id}}")
        require(
            matches_image(wanted["image_id"], manifest, release / TAR),
            "Image ID mismatch",
        )
        (release / ".env").write_text("".join(f"{k}={v}\n" for k, v in env.items()))
        cmd = [
            "docker",
            "compose",
            "-p",
            project,
            "--env-file",
            str(release / ".env"),
            "-f",
            str(release / "compose.yaml"),
            "-f",
            str(override),
        ]
        run(*cmd, "config", "--quiet")
        state = {
            **wanted,
            "install_id": uuid.uuid4().hex,
            "phase": "installing",
            "instance_key": None,
        }
        save(base, state)
        docker(
            "volume",
            "create",
            "--label",
            "tft.install=" + state["install_id"],
            state["volume"],
        )
        labels = json.loads(
            docker("volume", "inspect", state["volume"], "--format", "{{json .Labels}}")
        )
        require(
            (labels or {}).get("tft.install") == state["install_id"],
            "Volume already owned",
        )
        run(
            *cmd,
            "up",
            "--no-build",
            "--pull",
            "never",
            "-d",
            "--wait",
            "--wait-timeout",
            "90",
        )
        require(not live(state)["initialized"], "Unexpected existing household")
        state["phase"] = "ready"
        save(base, state)
        print("Local service healthy. Review proxy configuration before bootstrap.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", type=Path, default=Path("/opt/table-for-two"))
    sub = parser.add_subparsers(dest="action", required=True)
    for name in ("doctor", "install"):
        p = sub.add_parser(name)
        p.add_argument("--domain", required=True, type=check_domain)
        p.add_argument("--port", type=int, default=18080)
        if name == "install":
            p.add_argument("--project", default="tft")
            p.add_argument("--bundle", required=True, type=Path)
            p.add_argument("--sha256", required=True)
            p.add_argument("--apply", action="store_true")
    import tft_maintenance as maintenance
    import tft_upgrade as upgrade

    upgrade.commands(sub)
    maintenance.commands(sub)
    sub.add_parser("status")
    sub.add_parser("bind")
    p = sub.add_parser("bootstrap")
    p.add_argument("--rotate", action="store_true")
    p = sub.add_parser("export-recipes")
    p.add_argument("database", type=Path)
    p.add_argument("destination", type=Path)
    p = sub.add_parser("import-recipes")
    p.add_argument("archive", type=Path)
    p.add_argument("--sha256", required=True)
    p.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    base = args.base.resolve()
    if args.action == "export-recipes":
        count, sha = export_recipes(args.database, args.destination)
        print(count, "recipes; SHA256", sha)
        return
    if args.action in ("doctor", "install"):
        report(args.domain, args.port, base)
        if args.action == "doctor":
            check_host()
        if args.action == "install":
            install(
                base,
                args.project,
                args.domain,
                args.port,
                args.bundle,
                args.sha256,
                args.apply,
            )
        return
    if getattr(args, "upgrade", False):
        return upgrade.execute(base, args)
    if getattr(args, "maintenance", False):
        return maintenance.execute(base, args)
    state = json.loads((base / "state.json").read_text())
    if args.action == "status" and state["phase"] == "maintenance":
        return upgrade.status(state)
    check_host()
    require(state["phase"] == "ready", "Inspect incomplete installation")
    if args.action == "status":
        maintenance.report(base, state)
        meta = live(state)
        print(
            state["release"],
            state["domain"],
            state["volume"],
            "healthy",
            "bound"
            if state["instance_key"]
            else "run bind"
            if meta["initialized"]
            else "uninitialized",
        )
        return
    with lock(base):
        require(
            state == json.loads((base / "state.json").read_text()),
            "Installation changed; retry",
        )
        meta = live(state)
        if args.action == "bootstrap":
            require(
                not meta["initialized"] and sys.stdout.isatty(),
                "Requires uninitialized family and private terminal",
            )
            cid = docker(
                "ps",
                "-q",
                "--filter",
                "label=com.docker.compose.project=" + state["project"],
            )
            print(
                docker(
                    "exec",
                    cid,
                    "python",
                    "-m",
                    "app.setup",
                    *(["--rotate"] if args.rotate else []),
                )
            )
        elif args.action == "bind":
            require(meta["initialized"], "Finish household setup first")
            state["instance_key"] = meta["instance_key"]
            save(base, state)
            print("Bound initialized household")
        else:
            require(
                state["instance_key"] and sys.stdin.isatty(),
                "Bind household and use an interactive terminal",
            )
            recipes = read_recipes(args.archive, args.sha256)
            auth = api(
                state["port"],
                "sessions",
                {
                    "client_kind": "mobile",
                    "username": input("Administrator: "),
                    "password": getpass.getpass(),
                },
            )
            token = auth["access_token"]
            try:
                require(
                    auth["self"]["member"]["is_admin"]
                    and auth["self"]["household"]["instance_key"]
                    == state["instance_key"],
                    "Wrong administrator or household",
                )
                old, new = migrate(
                    lambda path, data=None: api(state["port"], path, data, token),
                    recipes,
                    args.apply,
                )
                print(
                    "Already matched:",
                    old,
                    "created:" if args.apply else "would create:",
                    new,
                )
            finally:
                api(state["port"], "sessions/current", token=token, method="DELETE")


def entry():
    os.umask(0o077)
    try:
        main()
    except (
        ValueError,
        RuntimeError,
        OSError,
        KeyError,
        zipfile.BadZipFile,
        subprocess.TimeoutExpired,
    ) as e:
        sys.exit(str(e))


if __name__ == "__main__":
    entry()
