import os
import time

from tools.opsforge.backup import find_latest_backup, verify_archive, verify_backup_dir


def _failed(report):
    return {c.name for c in report.checks if not c.passed}


def test_good_archive_passes_all_checks(tmp_path, make_archive):
    report = verify_archive(make_archive(tmp_path))
    assert report.ok
    assert _failed(report) == set()


def test_missing_checksum_file_fails(tmp_path, make_archive):
    report = verify_archive(make_archive(tmp_path, with_checksum=False))
    assert _failed(report) == {"checksum"}


def test_tampered_archive_fails_checksum(tmp_path, make_archive):
    archive = make_archive(tmp_path)
    with open(archive, "ab") as handle:
        handle.write(b"tamper")
    assert "checksum" in _failed(verify_archive(archive))


def test_not_a_tar_file_fails(tmp_path, make_archive):
    archive = make_archive(tmp_path)
    archive.write_bytes(b"this is not a tarball")
    assert "archive readable" in _failed(verify_archive(archive))


def test_missing_required_member_fails(tmp_path, make_archive):
    archive = make_archive(tmp_path, members={"manifest.txt": "only this"})
    report = verify_archive(archive)
    assert _failed(report) == {"required files"}
    assert "config/compose.yaml" in report.checks[-2].detail


def test_unsafe_path_is_rejected(tmp_path, make_archive):
    archive = make_archive(tmp_path, members={"manifest.txt": "x", "../evil.txt": "boom"})
    assert "safe paths" in _failed(verify_archive(archive))


def test_old_archive_fails_freshness(tmp_path, make_archive):
    archive = make_archive(tmp_path)
    old = time.time() - 48 * 3600
    os.utime(archive, (old, old))
    assert _failed(verify_archive(archive, max_age_hours=26)) == {"freshness"}


def test_require_volume(tmp_path, make_archive):
    archive = make_archive(tmp_path)
    assert "required files" in _failed(verify_archive(archive, require_volume=True))

    with_volume = make_archive(
        tmp_path,
        name="opsforge-backup-20261202-130000.tar.gz",
        members={"manifest.txt": "x", "config/compose.yaml": "y", "grafana-data.tar.gz": "z"},
    )
    assert verify_archive(with_volume, require_volume=True).ok


def test_find_latest_backup_picks_newest_name(tmp_path, make_archive):
    make_archive(tmp_path, name="opsforge-backup-20261201-010000.tar.gz")
    newest = make_archive(tmp_path, name="opsforge-backup-20261202-010000.tar.gz")
    assert find_latest_backup(tmp_path) == newest


def test_empty_or_missing_folder_fails(tmp_path):
    assert not verify_backup_dir(tmp_path).ok
    assert not verify_backup_dir(tmp_path / "does-not-exist").ok
