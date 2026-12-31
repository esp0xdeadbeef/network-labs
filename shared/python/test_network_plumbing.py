"""Self-check for the shared network-* Python plumbing helpers (FS-166, FS-981).

Run: python3 network-labs/shared/python/test_network_plumbing.py
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from network_plumbing import (  # noqa: E402
    dict_copy,
    dict_list,
    dict_value,
    sh_command,
    shquote,
    string_list,
    string_value,
)


def main() -> None:
    assert dict_value({"a": 1}) == {"a": 1}
    assert dict_value(["not", "dict"]) == {}
    assert dict_value(None) == {}

    src = {"a": 1}
    copied = dict_copy(src)
    assert copied == src and copied is not src
    assert dict_copy(None) == {}

    assert dict_list([{"a": 1}, "x", {"b": 2}]) == [{"a": 1}, {"b": 2}]
    assert dict_list("nope") == []

    assert string_value("x") == "x"
    assert string_value("") is None
    assert string_value(3) is None

    assert string_list(["a", "", 3, "b"]) == ["a", "b"]
    assert string_list(None) == []

    assert shquote("it's") == "'it'\\''s'"
    assert shquote("plain") == "'plain'"

    assert sh_command("echo hi") == "sh -c 'echo hi'"

    print("PASS: network_plumbing helpers")


if __name__ == "__main__":
    main()
