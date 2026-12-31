"""Shared non-layer-owned plumbing helpers for the network-* Python renderers
and tools (FS-166, FS-981).

These are deliberately dumb, defensive shape-coercion helpers plus shell
quoting.  Network meaning (routes, routing style, loopbacks, NAT/NAT66, DNS
policy, firewall allows, prefixes) never lives here; that stays in the owning
layer (FS-985, FS-987).

A repo that needs these imports them from this module instead of re-defining
its own ``_dict``/``_string_list``/``shquote``/``_sh`` copies.
"""

from __future__ import annotations

from typing import Any, Dict, List


def dict_value(value: Any) -> Dict[str, Any]:
    """Return ``value`` if it is a dict, else an empty dict."""
    return value if isinstance(value, dict) else {}


def dict_copy(value: Any) -> Dict[str, Any]:
    """Return a shallow copy of ``value`` if it is a dict, else ``{}``."""
    return dict(value) if isinstance(value, dict) else {}


def dict_list(value: Any) -> List[Dict[str, Any]]:
    """Return the dict entries of a list, or ``[]`` for non-lists."""
    if not isinstance(value, list):
        return []
    return [item for item in value if isinstance(item, dict)]


def string_value(value: Any) -> str | None:
    """Return ``value`` if it is a non-empty string, else ``None``."""
    return value if isinstance(value, str) and value else None


def string_list(value: Any) -> List[str]:
    """Return the non-empty string entries of a list, or ``[]``."""
    if not isinstance(value, list):
        return []
    return [item for item in value if isinstance(item, str) and item]


def shquote(text: str) -> str:
    """POSIX single-quote ``text`` for safe shell interpolation."""
    return "'" + text.replace("'", "'\\''") + "'"


def sh_command(script: str) -> str:
    """Return the argv prefix for running ``script`` through ``sh -c``.

    Always single-quotes the script (the renderer contract asserts the literal
    ``sh -c '...'`` form), escaping embedded single quotes POSIX-style.
    """
    return "sh -c " + shquote(script)
