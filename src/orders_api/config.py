"""Settings, read from environment variables in this one place.

On App Service the deploy workflow sets the build's settings (commit, pull request number and
title); locally they are empty and the app runs as a local build.
"""

import os
from dataclasses import dataclass

SHORT_HASH_LENGTH = 7
DEFAULT_PORT = 8000
DEFAULT_WORKERS = 2
DEFAULT_LOG_LEVEL = "INFO"
LOCAL_BUILD = "local"


@dataclass(frozen=True)
class Settings:
    """What the app needs to know about itself and how it is served."""

    commit_sha: str = ""
    pr_number: str = ""
    pr_title: str = ""
    log_level: str = DEFAULT_LOG_LEVEL
    port: int = DEFAULT_PORT
    workers: int = DEFAULT_WORKERS

    @property
    def commit_short(self) -> str:
        """The commit as people read it: its first 7 characters, or "local"."""
        return self.commit_sha[:SHORT_HASH_LENGTH] if self.commit_sha else LOCAL_BUILD


def _int(environ: dict[str, str] | os._Environ[str], name: str, default: int) -> int:
    raw = environ.get(name, "").strip()
    if not raw:
        return default
    try:
        return int(raw)
    except ValueError as error:
        raise ValueError(f"{name} must be an integer, got {raw!r}") from error


def load_settings(environ: dict[str, str] | os._Environ[str] | None = None) -> Settings:
    """Read the settings from the environment (or from the mapping given, in tests)."""
    env = os.environ if environ is None else environ
    return Settings(
        commit_sha=env.get("APP_COMMIT_SHA", "").strip(),
        pr_number=env.get("APP_PR_NUMBER", "").strip(),
        pr_title=env.get("APP_PR_TITLE", "").strip(),
        log_level=env.get("LOG_LEVEL", DEFAULT_LOG_LEVEL).strip().upper() or DEFAULT_LOG_LEVEL,
        port=_int(env, "PORT", DEFAULT_PORT),
        workers=_int(env, "WEB_CONCURRENCY", DEFAULT_WORKERS),
    )
