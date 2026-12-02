"""OpsForge demo service: a small Flask API with health and Prometheus metrics."""

import os
import socket
import time

from flask import Flask, Response, g, jsonify, request
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    Counter,
    Histogram,
    generate_latest,
)

app = Flask(__name__)

START_TIME = time.time()
APP_VERSION = os.getenv("APP_VERSION", "1.0.0")
APP_ENV = os.getenv("APP_ENV", "local")

REQUEST_COUNT = Counter(
    "opsforge_http_requests_total",
    "Total HTTP requests",
    ["method", "endpoint", "status"],
)
REQUEST_LATENCY = Histogram(
    "opsforge_http_request_duration_seconds",
    "HTTP request latency in seconds",
    ["endpoint"],
)


@app.before_request
def start_timer():
    g.start = time.perf_counter()


@app.after_request
def record_metrics(response):
    endpoint = request.url_rule.rule if request.url_rule else "unmatched"
    if endpoint != "/metrics":
        elapsed = time.perf_counter() - getattr(g, "start", time.perf_counter())
        REQUEST_COUNT.labels(request.method, endpoint, response.status_code).inc()
        REQUEST_LATENCY.labels(endpoint).observe(elapsed)
    return response


@app.route("/")
def index():
    return jsonify(message="Welcome to OpsForge", version=APP_VERSION)


@app.route("/health")
def health():
    return jsonify(status="ok", uptime_seconds=round(time.time() - START_TIME, 1))


@app.route("/api/info")
def info():
    return jsonify(
        service="opsforge-app",
        version=APP_VERSION,
        environment=APP_ENV,
        hostname=socket.gethostname(),
    )


@app.route("/metrics")
def metrics():
    return Response(generate_latest(), mimetype=CONTENT_TYPE_LATEST)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
