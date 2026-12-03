from tools.opsforge.health import check_all, check_endpoint


def test_healthy_endpoint(server):
    result = check_endpoint("ok", f"{server}/ok")
    assert result.ok
    assert result.status_code == 200
    assert result.error is None
    assert result.latency_ms >= 0


def test_server_error_is_reported(server):
    result = check_endpoint("fail", f"{server}/fail")
    assert not result.ok
    assert result.status_code == 500
    assert "unexpected status 500" in result.error


def test_expected_status_can_be_changed(server):
    result = check_endpoint("missing", f"{server}/nope", expected_status=404)
    assert result.ok
    assert result.status_code == 404


def test_connection_refused(closed_port_url):
    result = check_endpoint("down", closed_port_url, timeout=1)
    assert not result.ok
    assert result.status_code is None
    assert result.error


def test_non_http_scheme_is_rejected():
    result = check_endpoint("file", "file:///etc/passwd")
    assert not result.ok
    assert "unsupported URL scheme" in result.error


def test_check_all_returns_one_result_per_endpoint(server):
    results = check_all({"a": f"{server}/ok", "b": f"{server}/fail"})
    assert [r.name for r in results] == ["a", "b"]
    assert [r.ok for r in results] == [True, False]
