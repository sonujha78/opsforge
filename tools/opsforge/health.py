"""HTTP health checks for the OpsForge stack."""

from __future__ import annotations

import time
import urllib.error
import urllib.request
from dataclasses import asdict, dataclass
from typing import Optional
from urllib.parse import urlparse

DEFAULT_ENDPOINTS: dict[str, str] = {
    "app (via nginx)": "http://127.0.0.1:8080/health",
    "prometheus": "http://127.0.0.1:9090/-/healthy",
    "grafana": "http://127.0.0.1:3000/api/health",
}


@dataclass
class CheckResult:
    """Outcome of a single endpoint check."""

    name: str
    url: str
    ok: bool
    status_code: Optional[int]
    latency_ms: float
    error: Optional[str] = None

    def to_dict(self) -> dict:
        return asdict(self)


def check_endpoint(
    name: str, url: str, timeout: float = 3.0, expected_status: int = 200
) -> CheckResult:
    """Request a URL and report whether it answered with the expected status."""
    if urlparse(url).scheme not in ("http", "https"):
        return CheckResult(
            name, url, False, None, 0.0, "unsupported URL scheme (use http or https)"
        )

    start = time.perf_counter()
    status: Optional[int] = None
    error: Optional[str] = None
    try:
        with urllib.request.urlopen(url, timeout=timeout) as response:
            status = response.status
    except urllib.error.HTTPError as exc:
        status = exc.code
    except (urllib.error.URLError, OSError, ValueError) as exc:
        error = str(getattr(exc, "reason", exc))
    latency_ms = round((time.perf_counter() - start) * 1000, 1)

    if error is None and status != expected_status:
        error = f"unexpected status {status} (expected {expected_status})"
    return CheckResult(name, url, error is None, status, latency_ms, error)


def check_all(endpoints: dict[str, str], timeout: float = 3.0) -> list[CheckResult]:
    """Check every endpoint, in order."""
    return [check_endpoint(name, url, timeout) for name, url in endpoints.items()]
