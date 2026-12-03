import json

import pytest

from tools.opsforge.cli import main, parse_endpoints


def test_parse_endpoints_defaults_and_custom():
    assert "grafana" in parse_endpoints(None)
    assert parse_endpoints(["a=http://x/y?z=1"]) == {"a": "http://x/y?z=1"}


@pytest.mark.parametrize("bad", ["nourl", "=http://x", "name="])
def test_parse_endpoints_rejects_bad_values(bad):
    with pytest.raises(ValueError):
        parse_endpoints([bad])


def test_health_exit_code_zero_when_all_ok(server, capsys):
    assert main(["health", "--url", f"app={server}/ok"]) == 0
    assert "[ OK ]" in capsys.readouterr().out


def test_health_exit_code_one_on_failure(server, capsys):
    assert main(["health", "--url", f"app={server}/fail"]) == 1
    assert "[FAIL]" in capsys.readouterr().out


def test_health_json_output(server, capsys):
    main(["health", "--json", "--url", f"app={server}/ok"])
    data = json.loads(capsys.readouterr().out)
    assert data[0]["name"] == "app"
    assert data[0]["ok"] is True


def test_invalid_url_option_exits_with_usage_error(capsys):
    with pytest.raises(SystemExit) as exc:
        main(["health", "--url", "broken"])
    assert exc.value.code == 2


def test_verify_backup_command(tmp_path, make_archive, capsys):
    make_archive(tmp_path)
    assert main(["verify-backup", "--backup-dir", str(tmp_path)]) == 0
    assert main(["verify-backup", "--backup-dir", str(tmp_path / "missing")]) == 1


def test_report_command_writes_file(server, tmp_path, make_archive, capsys):
    make_archive(tmp_path)
    out = tmp_path / "report.md"
    code = main(["report", "--url", f"app={server}/ok",
                 "--backup-dir", str(tmp_path), "--output", str(out)])
    assert code == 0
    assert "**Overall: HEALTHY**" in out.read_text()
