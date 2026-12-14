# -*- coding: utf-8 -*-
from __future__ import annotations

import argparse
import json
import math
import statistics
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from typing import Any
from urllib import error, request


@dataclass
class Result:
    ok: bool
    latency_ms: float
    status: int | None
    error: str | None


def _request(
    url: str,
    method: str = "GET",
    payload: dict[str, Any] | None = None,
    headers: dict[str, str] | None = None,
    timeout: float = 10.0,
) -> tuple[int | None, bytes]:
    data = json.dumps(payload, ensure_ascii=False).encode("utf-8") if payload is not None else None
    all_headers = {"Content-Type": "application/json"}
    if headers:
        all_headers.update(headers)
    http_request = request.Request(url, data=data, headers=all_headers, method=method)
    try:
        with request.urlopen(http_request, timeout=timeout) as response:
            return response.status, response.read()
    except error.HTTPError as exc:
        return exc.code, exc.read()
    except Exception as exc:
        return None, str(exc).encode("utf-8")


def login(base_url: str, username: str, password: str, timeout: float) -> str:
    status, body = _request(
        f"{base_url}/api/auth/token",
        method="POST",
        payload={"username": username, "password": password},
        timeout=timeout,
    )
    if status != 200:
        raise RuntimeError(f"login failed: HTTP {status}: {body[:300]!r}")
    data = json.loads(body.decode("utf-8"))
    token = data.get("access_token")
    if not token:
        raise RuntimeError("login response has no access_token")
    return token


def one_request(base_url: str, path: str, token: str, timeout: float) -> Result:
    started = time.perf_counter()
    status, body = _request(
        f"{base_url}{path}",
        headers={"Authorization": f"Bearer {token}"},
        timeout=timeout,
    )
    latency = (time.perf_counter() - started) * 1000
    if status is None:
        return Result(False, latency, None, body.decode("utf-8", "replace")[:200])
    ok = 200 <= status < 400
    return Result(ok, latency, status, None if ok else f"HTTP {status}")


def percentile(values: list[float], fraction: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    index = min(len(ordered) - 1, max(0, math.ceil(fraction * len(ordered)) - 1))
    return ordered[index]


def worker(
    base_url: str,
    paths: list[str],
    token: str,
    count: int,
    timeout: float,
) -> list[Result]:
    results: list[Result] = []
    for index in range(count):
        results.append(one_request(base_url, paths[index % len(paths)], token, timeout))
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description="Нагрузочный тест REST API MusicRental")
    parser.add_argument("--base-url", default="http://127.0.0.1:5000")
    parser.add_argument("--username", default="admin")
    parser.add_argument("--password", default="Admin123!")
    parser.add_argument("--users", type=int, default=20)
    parser.add_argument("--requests", type=int, default=200)
    parser.add_argument(
        "--paths",
        default="/api/health,/api/instruments?page=1&per_page=20,/api/rentals?page=1&per_page=20",
        help="Список путей через запятую",
    )
    parser.add_argument("--timeout", type=float, default=10.0)
    parser.add_argument("--max-error-rate", type=float, default=0.01)
    parser.add_argument("--max-p95-ms", type=float, default=5000.0)
    parser.add_argument("--json-out", default="")
    args = parser.parse_args()

    base_url = args.base_url.rstrip("/")
    paths = [item.strip() for item in args.paths.split(",") if item.strip()]
    if not paths:
        raise SystemExit("--paths не должен быть пустым")
    if args.users < 1 or args.requests < 1:
        raise SystemExit("--users и --requests должны быть больше нуля")

    token = login(base_url, args.username, args.password, args.timeout)
    for path in paths[: min(3, len(paths))]:
        one_request(base_url, path, token, args.timeout)

    per_worker = max(1, math.ceil(args.requests / args.users))
    started = time.perf_counter()
    results: list[Result] = []
    with ThreadPoolExecutor(max_workers=args.users) as pool:
        futures = [
            pool.submit(worker, base_url, paths, token, per_worker, args.timeout)
            for _ in range(args.users)
        ]
        for future in as_completed(futures):
            results.extend(future.result())
    elapsed = time.perf_counter() - started

    latencies = [item.latency_ms for item in results]
    errors = [item for item in results if not item.ok]
    error_rate = len(errors) / len(results) if results else 1.0
    report = {
        "base_url": base_url,
        "paths": paths,
        "users": args.users,
        "requests": len(results),
        "elapsed_seconds": round(elapsed, 3),
        "requests_per_second": round(len(results) / elapsed, 2) if elapsed else 0.0,
        "error_count": len(errors),
        "error_rate": round(error_rate, 4),
        "latency_ms": {
            "min": round(min(latencies), 2) if latencies else 0.0,
            "mean": round(statistics.fmean(latencies), 2) if latencies else 0.0,
            "median": round(statistics.median(latencies), 2) if latencies else 0.0,
            "p95": round(percentile(latencies, 0.95), 2),
            "p99": round(percentile(latencies, 0.99), 2),
            "max": round(max(latencies), 2) if latencies else 0.0,
        },
        "status_counts": {
            str(status): sum(1 for item in results if item.status == status)
            for status in sorted({item.status for item in results if item.status is not None})
        },
    }
    print(json.dumps(report, ensure_ascii=False, indent=2))
    if args.json_out:
        with open(args.json_out, "w", encoding="utf-8") as file:
            json.dump(report, file, ensure_ascii=False, indent=2)

    failed = error_rate > args.max_error_rate or report["latency_ms"]["p95"] > args.max_p95_ms
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
