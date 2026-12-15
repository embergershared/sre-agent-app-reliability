"""Settings, read in this one place: environment variables and the build's version file.

The deploy workflow writes `build_info.json` next to this module in the package it ships
(commit, pull request number and title), so the version travels with the code through the slot
swap. Environment variables of the same meaning win over the file; with neither, the app runs as
a local build.
"""

import json
import os
from collections.abc import Mapping
from dataclasses import dataclass, field
from pathlib import Path

SHORT_HASH_LENGTH = 7
DEFAULT_PORT = 8000
DEFAULT_WORKERS = 2
DEFAULT_LOG_LEVEL = "INFO"
LOCAL_BUILD = "local"
BUILD_INFO_PATH = Path(__file__).with_name("build_info.json")

# Environment variable -> key of build_info.json
_BUILD_KEYS = {
    "APP_COMMIT_SHA": "commit_sha",
    "APP_PR_NUMBER": "pr_number",
    "APP_PR_TITLE": "pr_title",
}


@dataclass(frozen=True)
class Settings:
    """What the app needs to know about itself and how it is served."""

    commit_sha: str = ""
    pr_number: str = ""
    pr_title: str = ""
    log_level: str = DEFAULT_LOG_LEVEL
    port: int = DEFAULT_PORT
    workers: int = DEFAULT_WORKERS
    # Application Insights; empty = no telemetry. Out of the repr, so it never lands in a log.
    telemetry_connection_string: str = field(default="", repr=False)

    @property
    def commit_short(self) -> str:
        """The commit as people read it: its first 7 characters, or "local"."""
        return self.commit_sha[:SHORT_HASH_LENGTH] if self.commit_sha else LOCAL_BUILD


def _int(environ: Mapping[str, str], name: str, default: int) -> int:
    raw = environ.get(name, "").strip()
    if not raw:
        return default
    try:
        return int(raw)
    except ValueError as error:
        raise ValueError(f"{name} must be an integer, got {raw!r}") from error


def read_build_info(path: Path) -> dict[str, str]:
    """The build's version file as strings; empty when there is none (a local run)."""
    if not path.is_file():
        return {}
    with path.open(encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise ValueError(f"{path.name} must hold a JSON object")
    return {key: str(value) for key, value in data.items() if value is not None}


def load_settings(
    environ: Mapping[str, str] | None = None, build_info_path: Path | None = None
) -> Settings:
    """Read the settings (tests pass their own environment and version file)."""
    env = os.environ if environ is None else environ
    build = read_build_info(BUILD_INFO_PATH if build_info_path is None else build_info_path)
    version = {
        key: (env.get(variable, "").strip() or build.get(key, "").strip())
        for variable, key in _BUILD_KEYS.items()
    }
    return Settings(
        **version,
        log_level=env.get("LOG_LEVEL", DEFAULT_LOG_LEVEL).strip().upper() or DEFAULT_LOG_LEVEL,
        port=_int(env, "PORT", DEFAULT_PORT),
        workers=_int(env, "WEB_CONCURRENCY", DEFAULT_WORKERS),
        telemetry_connection_string=env.get("APPLICATIONINSIGHTS_CONNECTION_STRING", "").strip(),
    )
