from __future__ import annotations

import sunnify_cli


def test_download_release_parser_accepts_backend_arguments():
    args = sunnify_cli.build_parser().parse_args(
        [
            "download-release",
            "11111111-1111-4111-8111-111111111111",
            "--out",
            "/downloads",
            "--format",
            "flac",
            "--title-only",
            "--no-lyrics",
            "--json",
        ]
    )
    assert args.command == "download-release"
    assert args.mbid == "11111111-1111-4111-8111-111111111111"
    assert args.format == "flac"
    assert args.title_only is True
    assert args.lyrics is False
    assert args.func is sunnify_cli.cmd_download_release
