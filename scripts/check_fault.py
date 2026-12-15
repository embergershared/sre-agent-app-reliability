"""Check that the fault patch still does what the demo needs, on a copy of the app.

With the patch applied, lint and tests pass (the pull request's CI is green), the paths of the
deploy's smoke test answer 200 (the swap goes through), and a price quote for a large quantity
answers 500 from the business logic. Run it after any change to src/ or tests/:

    .venv\\Scripts\\python scripts/check_fault.py
"""

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent
PATCH = KIT / "fault" / "next-discount.patch"
COPIED = ("src", "tests", "ruff.toml")

# Runs in the patched copy: prints nothing when every path answers as expected.
PROBE = """
import traceback
from fastapi.testclient import TestClient
from orders_api import service
from orders_api.app import create_app

client = TestClient(create_app(), raise_server_exceptions=False)
expected = {
    "/version": 200, "/health": 200, "/products": 200,
    "/prices/p-100?quantity=1": 200, "/prices/p-100?quantity=49": 200,
    "/prices/p-100?quantity=50": 500,
}
actual = {path: client.get(path).status_code for path in expected}
assert actual == expected, actual
order = {"lines": [{"product_id": "p-100", "quantity": 1}]}
assert client.post("/orders", json=order).status_code == 201
try:
    service.next_discount_at(50)
except ValueError as error:
    frames = [f.filename for f in traceback.extract_tb(error.__traceback__)]
    assert any(name.endswith("service.py") for name in frames), frames
"""


def copy_with_lf(target: Path) -> None:
    """Copy the app with LF line endings, as the repository holds it, whatever the checkout's."""
    ignored = shutil.ignore_patterns("__pycache__", "build_info.json")
    for name in COPIED:
        source = KIT / name
        if source.is_dir():
            shutil.copytree(source, target / name, ignore=ignored)
        else:
            shutil.copy(source, target / name)
    for path in target.rglob("*"):
        if path.is_file():
            path.write_bytes(path.read_bytes().replace(b"\r\n", b"\n"))


def main() -> int:
    python = [sys.executable, "-m"]
    steps = {
        "The patch applies": ["git", "apply", str(PATCH)],
        "Lint passes": [*python, "ruff", "check", "."],
        "Format passes": [*python, "ruff", "format", "--check", "."],
        "Tests pass": [*python, "pytest", "-q"],
        "Only large quantities fail": [sys.executable, "-c", PROBE],
    }
    with tempfile.TemporaryDirectory() as folder:
        copy = Path(folder)
        copy_with_lf(copy)
        # The ceiling keeps git from using a repository above the temporary folder.
        env = os.environ | {
            "PYTHONPATH": str(copy / "src"),
            "GIT_CEILING_DIRECTORIES": str(copy.parent),
        }
        for name, command in steps.items():
            result = subprocess.run(command, cwd=copy, env=env, capture_output=True, text=True)
            if result.returncode != 0:
                sys.stderr.write(f"FAILED: {name}\n{result.stdout}{result.stderr}")
                return 1
            sys.stdout.write(f"ok: {name}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
